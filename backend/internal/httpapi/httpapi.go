// Package httpapi serves the call operations of docs/openapi.yaml.
package httpapi

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"

	devauth "breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"
	"breakscamwakeup/backend/internal/devjwt"
	"breakscamwakeup/backend/internal/risk"
	"breakscamwakeup/backend/internal/rooms"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/livekit/protocol/auth"
	"github.com/livekit/protocol/livekit"
	"github.com/livekit/protocol/webhook"
	"google.golang.org/protobuf/encoding/protojson"
)

const (
	maxWebhookBytes = 1 << 20
	maxWorkerBytes  = 4 << 10
)

var (
	errInvalid  = errors.New("invalid request")
	errOwnPhone = errors.New("cannot use own phone as trusted contact")
)

type Config struct {
	Calls *calls.Service
	// UserID and UserToken stand in for real sign-in during development.
	UserID    uuid.UUID
	UserToken string
	// JWTSecret also lets the user routes accept a JWT from cmd/devtoken. Without it only UserToken works.
	JWTSecret string
	// Auth enables /v1/auth/* endpoints for development sign-in when configured.
	Auth *devauth.Service
	// Users backs /v1/me. If nil, falls back to Auth.UserStore() or an in-memory store for UserID.
	Users devauth.UserStore
	// ContactToken is for the device that plays a trusted contact. Without it those routes do not exist.
	ContactToken              string
	ContactAccess             func(room string) (calls.Access, error)
	LiveKitKey, LiveKitSecret string
	// SpecPath is the openapi.yaml shown at /dev/docs. Without it those routes do not exist.
	SpecPath string
	// RequireCallOwner refuses incoming LiveKit call rooms without a valid userId in room metadata.
	RequireCallOwner bool
	// TrustCloudflareProxy honors CF-Connecting-IP only when the TCP peer is loopback (e.g. cloudflared).
	TrustCloudflareProxy bool
	Ready                func(context.Context) error
	Log                  *slog.Logger
}

type (
	requestIDKey struct{}
	userIDKey    struct{}
)

type api struct{ Config }

func New(cfg Config) http.Handler {
	if cfg.Users == nil && cfg.Auth != nil {
		cfg.Users = cfg.Auth.UserStore()
	}
	if cfg.Users == nil {
		mem := devauth.NewMemoryStore()
		mem.EnsureUserWithID(cfg.UserID, "")
		cfg.Users = mem
	}
	a := &api{cfg}
	r := chi.NewRouter()
	r.Use(a.observe)
	r.NotFound(func(w http.ResponseWriter, r *http.Request) { fail(w, r, http.StatusNotFound) })
	r.MethodNotAllowed(func(w http.ResponseWriter, r *http.Request) { fail(w, r, http.StatusMethodNotAllowed) })
	r.Get("/healthz", func(w http.ResponseWriter, _ *http.Request) { health(w, http.StatusOK) })
	r.Get("/readyz", a.ready)
	r.Post("/internal/v1/webhooks/livekit", a.liveKitWebhook)
	if a.Auth != nil {
		r.Route("/v1/auth", func(r chi.Router) {
			r.Post("/otp", a.requestOTP)
			r.Post("/otp/verify", a.verifyOTP)
			r.Post("/refresh", a.refreshSession)
			r.With(a.requireUser()).Post("/logout", a.logout)
		})
	}
	r.Route("/v1/me", func(r chi.Router) {
		r.Use(a.requireUser())
		r.Get("/", a.getMe)
		r.Patch("/", a.updateMe)
	})
	r.Route("/v1/calls", func(r chi.Router) {
		r.Use(a.requireUser())
		r.Get("/", a.list)
		r.Get("/{callId}", a.withCall(a.get))
		r.Post("/{callId}/answer", a.withCall(a.answer))
		r.Post("/{callId}/decline", a.withCall(a.decline))
		r.Post("/{callId}/end", a.withCall(a.end))
		r.Post("/{callId}/analysis/start", a.withCall(a.startAnalysis))
		r.Post("/{callId}/analysis/stop", a.withCall(a.stopAnalysis))
		r.Post("/{callId}/interventions", a.withCall(a.startIntervention))
	})
	r.Route("/v1/contacts", func(r chi.Router) {
		r.Use(a.requireUser())
		r.Get("/", a.contacts)
		r.Post("/", a.createContact)
		r.Put("/order", a.reorderContacts)
		r.Patch("/{contactId}", a.withID("contactId", a.updateContact))
		r.Delete("/{contactId}", a.withID("contactId", a.deleteContact))
	})
	r.With(a.requireUser()).Get("/v1/protection", a.protection)
	r.With(a.requireUser()).Get("/v1/interventions/{interventionId}", a.withID("interventionId", a.intervention))
	if a.SpecPath != "" {
		r.Get("/dev/docs", docs)
		r.Get("/dev/docs/openapi.yaml", a.spec)
	}
	if a.ContactToken != "" {
		r.Route("/dev/v1/contact-call", func(r chi.Router) {
			r.Use(a.require(a.ContactToken))
			r.Get("/", a.contactCall)
			r.Post("/answer", a.contactAnswer)
			r.Post("/accept", a.contactDoes(func(_ *http.Request, room string) error { return a.Calls.ContactAccepted(room) }))
			r.Post("/decline", a.contactDoes(func(r *http.Request, room string) error { return a.Calls.ContactLeft(r.Context(), room) }))
		})
	}
	// The service checks the worker's token, because each token belongs to one call.
	r.Post("/internal/v1/calls/{callId}/assessments", a.withCall(a.assess))
	r.Put("/internal/v1/calls/{callId}/analysis-status", a.withCall(a.workerStatus))
	return r
}

// observe logs the route pattern only: no query, body, phone number, or token.
func (a *api) observe(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		id, start := uuid.NewString(), time.Now()
		r = r.WithContext(context.WithValue(r.Context(), requestIDKey{}, id))
		rec := &recorder{ResponseWriter: w, status: http.StatusOK}
		defer func() {
			if p := recover(); p != nil {
				a.Log.Error("panic", "requestId", id)
				fail(rec, r, http.StatusInternalServerError)
			}
			a.Log.Info("request", "requestId", id, "method", r.Method,
				"route", chi.RouteContext(r.Context()).RoutePattern(), "status", rec.status, "ms", time.Since(start).Milliseconds())
		}()
		next.ServeHTTP(rec, r)
	})
}

type recorder struct {
	http.ResponseWriter
	status int
}

func (r *recorder) WriteHeader(status int) {
	r.status = status
	r.ResponseWriter.WriteHeader(status)
}

// requireUser accepts an active auth session token, the static development token, or a devtoken JWT.
func (a *api) requireUser() func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
			if !ok {
				fail(w, r, http.StatusUnauthorized)
				return
			}
			var uid uuid.UUID
			switch {
			case a.Auth != nil:
				if id, valid := a.Auth.VerifyAccess(r.Context(), token); valid {
					uid = id
					break
				}
				if same(token, a.UserToken) || devjwt.Verify(a.JWTSecret, token) == nil {
					uid = a.UserID
					break
				}
				fail(w, r, http.StatusUnauthorized)
				return
			case same(token, a.UserToken) || devjwt.Verify(a.JWTSecret, token) == nil:
				uid = a.UserID
			default:
				fail(w, r, http.StatusUnauthorized)
				return
			}
			next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), userIDKey{}, uid)))
		})
	}
}

func userID(r *http.Request) uuid.UUID {
	uid, _ := r.Context().Value(userIDKey{}).(uuid.UUID)
	return uid
}

func (a *api) require(want string) func(http.Handler) http.Handler {
	return a.requireToken(func(token string) bool { return same(token, want) })
}

func same(token, want string) bool {
	return want != "" && subtle.ConstantTimeCompare([]byte(token), []byte(want)) == 1
}

func (a *api) requireToken(valid func(string) bool) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
			if !ok || !valid(token) {
				fail(w, r, http.StatusUnauthorized)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

type idHandler func(http.ResponseWriter, *http.Request, uuid.UUID) error

func (a *api) withCall(h idHandler) http.HandlerFunc { return a.withID("callId", h) }

func (a *api) withID(param string, h idHandler) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		id, err := uuid.Parse(chi.URLParam(r, param))
		if err != nil {
			err = calls.ErrNotFound
		} else {
			err = h(w, r, id)
		}
		a.problem(w, r, err)
	}
}

// problem answers with the error, if there is one.
func (a *api) problem(w http.ResponseWriter, r *http.Request, err error) {
	switch {
	case err == nil:
	case errors.Is(err, calls.ErrNotFound):
		fail(w, r, http.StatusNotFound)
	case errors.Is(err, calls.ErrConflict):
		fail(w, r, http.StatusConflict)
	case errors.Is(err, calls.ErrDuplicatePhone):
		failMessage(w, r, http.StatusConflict, "มีเบอร์นี้ในรายชื่อแล้ว")
	case errors.Is(err, calls.ErrWorker), errors.Is(err, devauth.ErrUnauthorized):
		fail(w, r, http.StatusUnauthorized)
	case errors.Is(err, calls.ErrTooMany), errors.Is(err, devauth.ErrRateLimited):
		fail(w, r, http.StatusTooManyRequests)
	case errors.Is(err, errOwnPhone):
		failMessage(w, r, http.StatusUnprocessableEntity, "ใช้เบอร์ของตัวเองเป็นคนที่ไว้ใจไม่ได้")
	case errors.Is(err, errInvalid), errors.Is(err, devauth.ErrInvalidOTP), errors.Is(err, calls.ErrUnknownContact), errors.Is(err, calls.ErrInvalidOrder), errors.Is(err, calls.ErrKeyReused):
		fail(w, r, http.StatusUnprocessableEntity)
	default:
		a.unexpected(w, r, err)
	}
}

func (a *api) list(w http.ResponseWriter, r *http.Request) {
	items := []callSummary{}
	for _, c := range a.Calls.List(userID(r)) {
		items = append(items, summary(c))
	}
	write(w, http.StatusOK, map[string]any{"items": items})
}

func (a *api) get(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	c, err := a.Calls.Get(userID(r), id)
	if err == nil {
		tactics := append([]risk.Tactic{}, c.Risk.Tactics...) // never null
		write(w, http.StatusOK, map[string]any{"call": summary(c), "tactics": tactics, "activeInterventionId": c.Help})
	}
	return err
}

func (a *api) answer(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	access, err := a.Calls.Answer(userID(r), id)
	if err == nil {
		writeAccess(w, access)
	}
	return err
}

func writeAccess(w http.ResponseWriter, access calls.Access) {
	write(w, http.StatusOK, map[string]any{"url": access.URL, "token": access.Token, "expiresAt": access.ExpiresAt.UTC()})
}

func (a *api) decline(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	return noContent(w, a.Calls.Decline(r.Context(), userID(r), id))
}

func (a *api) end(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	return noContent(w, a.Calls.End(r.Context(), userID(r), id))
}

func (a *api) startAnalysis(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	c, err := a.Calls.StartAnalysis(r.Context(), userID(r), id)
	if err == nil {
		write(w, http.StatusAccepted, summary(c))
	}
	return err
}

func (a *api) stopAnalysis(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	c, err := a.Calls.StopAnalysis(r.Context(), userID(r), id)
	if err == nil {
		write(w, http.StatusOK, summary(c))
	}
	return err
}

func (a *api) workerStatus(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	var in struct {
		Status calls.AnalysisStatus `json:"status"`
	}
	err := decode(w, r, &in)
	if err == nil && in.Status != calls.AnalysisActive && in.Status != calls.AnalysisUnavailable {
		err = errInvalid
	}
	if err != nil {
		return err
	}
	return noContent(w, a.Calls.WorkerStatus(id, bearer(r), in.Status == calls.AnalysisActive))
}

func (a *api) assess(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	var in struct {
		Sequence      int           `json:"sequence"`
		Risk          risk.Level    `json:"risk"`
		Tactics       []risk.Tactic `json:"tactics"`
		Model         *string       `json:"model"`
		PromptVersion *string       `json:"promptVersion"`
		LatencyMs     *int          `json:"latencyMs"`
	}
	if err := decode(w, r, &in); err != nil {
		return err
	}
	ok := in.Sequence >= 1 && in.Risk.Valid() && in.Tactics != nil && in.Model != nil && in.PromptVersion != nil &&
		in.LatencyMs != nil && *in.LatencyMs >= 0
	seen := map[risk.Tactic]bool{}
	for _, t := range in.Tactics {
		ok = ok && t.Valid() && !seen[t]
		seen[t] = true
	}
	if !ok {
		return errInvalid
	}
	if err := a.Calls.Assess(id, bearer(r), risk.Assessment{Sequence: in.Sequence, Risk: in.Risk, Tactics: in.Tactics}); err != nil {
		return err
	}
	w.WriteHeader(http.StatusAccepted)
	return nil
}

// decode refuses unknown fields, so a worker can never send anything that was said.
func decode(w http.ResponseWriter, r *http.Request, into any) error {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxWorkerBytes))
	d.DisallowUnknownFields()
	if d.Decode(into) != nil || d.Decode(&struct{}{}) != io.EOF {
		return errInvalid
	}
	return nil
}

func bearer(r *http.Request) string {
	token, _ := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	return token
}

func noContent(w http.ResponseWriter, err error) error {
	if err == nil {
		w.WriteHeader(http.StatusNoContent)
	}
	return err
}

func (a *api) liveKitWebhook(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, maxWebhookBytes)
	body, err := webhook.Receive(r, auth.NewSimpleKeyProvider(a.LiveKitKey, a.LiveKitSecret))
	if err != nil {
		fail(w, r, http.StatusUnauthorized)
		return
	}
	var event livekit.WebhookEvent
	if err := (protojson.UnmarshalOptions{DiscardUnknown: true}).Unmarshal(body, &event); err != nil {
		fail(w, r, http.StatusUnprocessableEntity)
		return
	}
	room, who := event.GetRoom().GetName(), event.GetParticipant()
	fromCaller := who.GetIdentity() == rooms.CallerIdentity
	fromContact := who.GetIdentity() == rooms.ContactIdentity
	replaced := who.GetDisconnectReason() == livekit.DisconnectReason_DUPLICATE_IDENTITY
	switch {
	case strings.HasPrefix(room, calls.HelpPrefix):
		switch {
		case event.Event == webhook.EventParticipantJoined && fromContact:
			a.Calls.ContactJoined(room)
		case event.Event == webhook.EventParticipantLeft && fromContact && !replaced, event.Event == webhook.EventRoomFinished:
			err = a.Calls.ContactLeft(r.Context(), room)
		}
	case !strings.HasPrefix(room, rooms.CallPrefix):
	case event.Event == webhook.EventParticipantJoined && fromCaller:
		owner, ok := a.callOwner(event.GetRoom().GetMetadata())
		if !ok {
			err = a.Calls.CloseRoom(r.Context(), room)
			break
		}
		var phone *string
		if p := who.GetAttributes()[livekit.AttrSIPPhoneNumber]; p != "" {
			phone = &p
		}
		err = a.Calls.CallerJoined(owner, room, calls.Connection{SID: who.GetSid(), JoinedAt: joinedAt(who)}, phone)
	case event.Event == webhook.EventParticipantLeft && fromCaller:
		err = a.Calls.CallerLeft(r.Context(), room, who.GetSid(), replaced)
	case event.Event == webhook.EventParticipantJoined && !fromCaller && !fromContact:
		err = a.Calls.UserJoined(r.Context(), room, who.GetIdentity())
	case event.Event == webhook.EventRoomFinished:
		a.Calls.RoomClosed(room)
	}
	if err != nil {
		a.unexpected(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (a *api) callOwner(metadata string) (uuid.UUID, bool) {
	if strings.TrimSpace(metadata) == "" {
		if a.RequireCallOwner || a.UserID == uuid.Nil {
			return uuid.Nil, false
		}
		return a.UserID, true
	}
	var m struct {
		UserID string `json:"userId"`
	}
	if err := json.Unmarshal([]byte(metadata), &m); err != nil {
		return uuid.Nil, false
	}
	id, err := uuid.Parse(m.UserID)
	if err != nil || id == uuid.Nil {
		return uuid.Nil, false
	}
	return id, true
}

func joinedAt(p *livekit.ParticipantInfo) time.Time {
	if ms := p.GetJoinedAtMs(); ms != 0 {
		return time.UnixMilli(ms)
	}
	return time.Unix(p.GetJoinedAt(), 0)
}

func (a *api) ready(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	if err := a.Ready(ctx); err != nil {
		fail(w, r, http.StatusServiceUnavailable)
		return
	}
	health(w, http.StatusOK)
}

type callSummary struct {
	ID             uuid.UUID            `json:"id"`
	CallerPhone    *string              `json:"callerPhone"`
	CallerLabel    *string              `json:"callerLabel"`
	Status         calls.Status         `json:"status"`
	AnalysisStatus calls.AnalysisStatus `json:"analysisStatus"`
	CurrentRisk    risk.Level           `json:"currentRisk"`
	MaxRisk        risk.Level           `json:"maxRisk"`
	StartedAt      time.Time            `json:"startedAt"`
	AnsweredAt     *time.Time           `json:"answeredAt"`
	EndedAt        *time.Time           `json:"endedAt"`
}

func summary(c calls.Call) callSummary {
	return callSummary{ID: c.ID, CallerPhone: c.CallerPhone, Status: c.Status, AnalysisStatus: c.Analysis,
		CurrentRisk: c.Risk.Current, MaxRisk: c.Risk.Max, StartedAt: c.StartedAt.UTC(),
		AnsweredAt: utc(c.AnsweredAt), EndedAt: utc(c.EndedAt)}
}

func utc(t *time.Time) *time.Time {
	if t == nil {
		return nil
	}
	u := t.UTC()
	return &u
}

func (a *api) unexpected(w http.ResponseWriter, r *http.Request, err error) {
	a.Log.Error("request failed", "requestId", r.Context().Value(requestIDKey{}), "error", calls.LogSafe(err))
	fail(w, r, http.StatusInternalServerError)
}

var problems = map[int][2]string{
	http.StatusUnauthorized:        {"unauthorized", "กรุณาเข้าสู่ระบบ"},
	http.StatusNotFound:            {"not_found", "ไม่พบข้อมูล"},
	http.StatusMethodNotAllowed:    {"method_not_allowed", "ทำรายการนี้ไม่ได้"},
	http.StatusConflict:            {"conflict", "สถานะสายตอนนี้ทำรายการนี้ไม่ได้"},
	http.StatusUnprocessableEntity: {"invalid", "ข้อมูลไม่ถูกต้อง"},
	http.StatusTooManyRequests:     {"too_many", "ขอบ่อยเกินไป"},
	http.StatusInternalServerError: {"internal", "ระบบขัดข้อง กรุณาลองใหม่"},
	http.StatusServiceUnavailable:  {"unavailable", "ยังไม่พร้อมใช้งาน"},
}

func fail(w http.ResponseWriter, r *http.Request, status int) {
	failMessage(w, r, status, problems[status][1])
}

func failMessage(w http.ResponseWriter, r *http.Request, status int, message string) {
	id, _ := r.Context().Value(requestIDKey{}).(string)
	write(w, status, map[string]string{"code": problems[status][0], "message": message, "requestId": id})
}

func health(w http.ResponseWriter, status int) { write(w, status, map[string]string{"status": "ok"}) }

func write(w http.ResponseWriter, status int, body any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store") // phone numbers and tokens
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(body)
}
