package httpapi

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/calls"
	"breakscamwakeup/backend/internal/rooms"

	"github.com/google/uuid"
	"github.com/livekit/protocol/auth"
	"github.com/livekit/protocol/livekit"
)

const key, secret, userToken = "test-key", "test-secret-that-is-long-enough-000", "test-user-token"

type noRooms struct {
	*rooms.LiveKit
	jobs   *[]calls.Job
	remove func(context.Context, string, uuid.UUID) error
}

func (noRooms) Dial(context.Context, string, calls.Contact) error { return nil }
func (n noRooms) Remove(ctx context.Context, room string, user uuid.UUID) error {
	if n.remove == nil {
		return nil
	}
	return n.remove(ctx, room, user)
}

func (noRooms) Close(context.Context, string) error              { return nil }
func (noRooms) StopWorker(context.Context, string, string) error { return nil }
func (n noRooms) StartWorker(_ context.Context, _ string, job calls.Job) (string, error) {
	*n.jobs = append(*n.jobs, job)
	return "worker-1", nil
}

func setup(t *testing.T) (http.Handler, *bytes.Buffer) {
	t.Helper()
	h, logs, _ := setupJobs(t)
	return h, logs
}

func setupJobs(t *testing.T) (http.Handler, *bytes.Buffer, *[]calls.Job) {
	t.Helper()
	jobs, logs := &[]calls.Job{}, &bytes.Buffer{}
	h, _ := build(noRooms{jobs: jobs}, logs)
	return h, logs, jobs
}

func setupHelp(t *testing.T, remove func(context.Context, string, uuid.UUID) error) (http.Handler, uuid.UUID) {
	t.Helper()
	return build(noRooms{remove: remove}, &bytes.Buffer{})
}

func build(media noRooms, logs *bytes.Buffer) (http.Handler, uuid.UUID) {
	media.LiveKit = rooms.New("http://127.0.0.1:1", "ws://public.test", key, secret)
	service, user := calls.NewService(media, time.Now), uuid.New()
	service.SetContacts(media, user, []calls.Contact{{ID: uuid.New(), Name: "ลูก", Relationship: "ลูก", Phone: "+66000000001"}})
	return New(Config{Calls: service, UserID: user, UserToken: userToken,
		ContactToken: contactToken, ContactAccess: media.ContactAccess,
		LiveKitKey: key, LiveKitSecret: secret, Log: slog.New(slog.NewTextHandler(logs, nil)),
		Ready: func(context.Context) error { return errors.New("down") }}), user
}

// grantRoom reads which room a token opens.
func grantRoom(t *testing.T, token string) string {
	t.Helper()
	v, err := auth.ParseAPIToken(token)
	if err != nil {
		t.Fatal(err)
	}
	_, claims, err := v.Verify(secret)
	if err != nil {
		t.Fatal(err)
	}
	return claims.Video.Room
}

func do(h http.Handler, method, path, token, body string) (int, map[string]any) {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	if token != "" {
		r.Header.Set("Authorization", token)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	var out map[string]any
	_ = json.Unmarshal(w.Body.Bytes(), &out)
	return w.Code, out
}

func sign(t *testing.T, secret, body string) string {
	t.Helper()
	sum := sha256.Sum256([]byte(body))
	token, err := auth.NewAccessToken(key, secret).SetValidFor(time.Minute).
		SetSha256(base64.StdEncoding.EncodeToString(sum[:])).ToJWT()
	if err != nil {
		t.Fatal(err)
	}
	return token
}

const hook = "/internal/v1/webhooks/livekit"

func event(name, room, identity string) string {
	return `{"event":"` + name + `","room":{"name":"` + room + `"},"participant":{"sid":"PA_1","identity":"` + identity +
		`","attributes":{"sip.phoneNumber":"+66000000000"}}}`
}

func TestCallFlow(t *testing.T) {
	h, logs := setup(t)
	bearer := "Bearer " + userToken
	body := event("participant_joined", "call-a", "caller")
	for range 2 { // LiveKit may deliver an event twice
		if code, _ := do(h, "POST", hook, sign(t, secret, body), body); code != 204 {
			t.Fatal(code)
		}
	}
	_, out := do(h, "GET", "/v1/calls", bearer, "")
	items := out["items"].([]any)
	if len(items) != 1 {
		t.Fatal(items)
	}
	call := items[0].(map[string]any)
	if call["status"] != "ringing" || call["callerPhone"] != "+66000000000" || call["analysisStatus"] != "off" || call["maxRisk"] != "unknown" {
		t.Fatal(call)
	}
	path := "/v1/calls/" + call["id"].(string)
	for _, private := range []string{"/v1/calls", path} {
		r := httptest.NewRequest("GET", private, nil)
		r.Header.Set("Authorization", bearer)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("phone numbers may be cached", private)
		}
	}

	r := httptest.NewRequest("POST", path+"/answer", nil)
	r.Header.Set("Authorization", bearer)
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	var access map[string]any
	_ = json.Unmarshal(w.Body.Bytes(), &access)
	code := w.Code
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("a room token may be cached")
	}
	if code != 200 || access["url"] != "ws://public.test" {
		t.Fatal(code, access)
	}
	v, err := auth.ParseAPIToken(access["token"].(string))
	if err != nil {
		t.Fatal(err)
	}
	registered, claims, err := v.Verify(secret)
	if err != nil {
		t.Fatal(err)
	}
	if left := time.Until(registered.ExpiresAt.Time); left > 5*time.Minute || claims.Identity == rooms.CallerIdentity {
		t.Fatal("token lives too long or plays the caller", left, claims.Identity)
	}
	g := claims.Video
	if !g.RoomJoin || g.Room != "call-a" || g.RoomAdmin || g.RoomCreate || g.RoomList || g.GetCanPublishData() ||
		len(g.CanPublishSources) != 1 || g.CanPublishSources[0] != "microphone" {
		t.Fatalf("token grants too much: %+v", g)
	}
	if code, errBody := do(h, "POST", path+"/decline", bearer, ""); code != 409 || errBody["code"] != "conflict" || errBody["message"] != "สถานะสายตอนนี้ทำรายการนี้ไม่ได้" {
		t.Fatal("decline after answer", code, errBody)
	}
	if code, _ := do(h, "POST", path+"/end", bearer, ""); code != 204 {
		t.Fatal("end", code)
	}
	if code, out := do(h, "GET", path, bearer, ""); code != 200 || out["call"].(map[string]any)["status"] != "ended" {
		t.Fatal(code, out)
	}
	if code, _ := do(h, "POST", path+"/answer", bearer, ""); code != 409 {
		t.Fatal("answer after end", code)
	}
	for _, private := range []string{"+66000000000", userToken, access["token"].(string)} {
		if strings.Contains(logs.String(), private) {
			t.Fatal("private data in logs")
		}
	}
}

func TestUserAuth(t *testing.T) {
	h, _ := setup(t)
	for _, token := range []string{"", userToken, "Bearer ", "Bearer wrong", "Bearer " + userToken + "x"} {
		code, out := do(h, "GET", "/v1/calls", token, "")
		if code != 401 || out["code"] != "unauthorized" || out["requestId"] == "" {
			t.Fatal(token, code, out)
		}
	}
	for _, id := range []string{"not-a-uuid", uuid.NewString()} {
		if code, _ := do(h, "GET", "/v1/calls/"+id, "Bearer "+userToken, ""); code != 404 {
			t.Fatal(id, code)
		}
	}
}

func TestWebhookIsVerified(t *testing.T) {
	h, _ := setup(t)
	body := event("participant_joined", "call-a", "caller")
	for name, token := range map[string]string{
		"missing": "", "wrong secret": sign(t, "another-secret-that-is-long-enough", body), "other body": sign(t, secret, "{}"),
	} {
		if code, _ := do(h, "POST", hook, token, body); code != 401 {
			t.Fatal(name, code)
		}
	}
	// The library cannot issue an expired token, so build one.
	enc := base64.RawURLEncoding.EncodeToString
	sum := sha256.Sum256([]byte(body))
	expired := enc([]byte(`{"alg":"HS256","typ":"JWT"}`)) + "." + enc(fmt.Appendf(nil, `{"iss":%q,"exp":%d,"sha256":%q}`,
		key, time.Now().Add(-time.Hour).Unix(), base64.StdEncoding.EncodeToString(sum[:])))
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(expired))
	expired += "." + enc(mac.Sum(nil))
	if code, _ := do(h, "POST", hook, expired, body); code != 401 {
		t.Fatal("replayed an expired webhook", code)
	}
	large := strings.Repeat(" ", maxWebhookBytes) + body
	if code, _ := do(h, "POST", hook, sign(t, secret, large), large); code != 401 {
		t.Fatal("oversized body", code)
	}
	if code, _ := do(h, "POST", hook, sign(t, secret, "{bad"), "{bad"); code != 422 {
		t.Fatal("bad body", code)
	}
	// Other participants and unrelated rooms never start a call.
	for _, body := range []string{event("participant_joined", "call-a", "someone"), event("participant_joined", "other", "caller")} {
		if code, _ := do(h, "POST", hook, sign(t, secret, body), body); code != 204 {
			t.Fatal(code)
		}
	}
	if _, out := do(h, "GET", "/v1/calls", "Bearer "+userToken, ""); len(out["items"].([]any)) != 0 {
		t.Fatal(out)
	}
}

func TestHealth(t *testing.T) {
	h, _ := setup(t)
	if code, out := do(h, "GET", "/healthz", "", ""); code != 200 || out["status"] != "ok" {
		t.Fatal(code, out)
	}
	if code, out := do(h, "GET", "/readyz", "", ""); code != 503 || out["code"] != "unavailable" {
		t.Fatal(code, out)
	}
}

func TestJoinedAt(t *testing.T) {
	at := time.UnixMilli(1797712389298)
	if got := joinedAt(&livekit.ParticipantInfo{JoinedAt: at.Unix(), JoinedAtMs: at.UnixMilli()}); !got.Equal(at) {
		t.Fatal(got)
	}
	if got := joinedAt(&livekit.ParticipantInfo{JoinedAt: at.Unix()}); got.Unix() != at.Unix() {
		t.Fatal(got)
	}
}

func TestAnalysisFlow(t *testing.T) {
	h, logs, jobs := setupJobs(t)
	user := "Bearer " + userToken
	body := event("participant_joined", "call-a", "caller")
	do(h, "POST", hook, sign(t, secret, body), body)
	_, out := do(h, "GET", "/v1/calls", user, "")
	id := out["items"].([]any)[0].(map[string]any)["id"].(string)
	path, internal := "/v1/calls/"+id, "/internal/v1/calls/"+id
	if code, _ := do(h, "POST", path+"/analysis/start", user, ""); code != 409 {
		t.Fatal("analyzed before the user answered", code)
	}
	do(h, "POST", path+"/answer", user, "")
	for _, p := range []string{"/analysis/start", "/analysis/stop"} {
		if code, _ := do(h, "POST", path+p, "", ""); code != 401 {
			t.Fatal(p, code)
		}
	}
	if code, out := do(h, "POST", path+"/analysis/start", user, ""); code != 202 || out["analysisStatus"] != "starting" {
		t.Fatal(code, out)
	}
	worker := "Bearer " + (*jobs)[0].Token
	good := `{"sequence":1,"risk":"high","tactics":["fear","urgency"],"model":"m","promptVersion":"v1","latencyMs":10}`

	for _, token := range []string{"", user, "Bearer ", "Bearer x"} {
		if code, _ := do(h, "POST", internal+"/assessments", token, good); code != 401 {
			t.Fatal("accepted a result from someone else", code)
		}
		if code, _ := do(h, "PUT", internal+"/analysis-status", token, `{"status":"active"}`); code != 401 {
			t.Fatal("accepted a status from someone else", code)
		}
	}
	if code, _ := do(h, "GET", "/v1/calls", worker, ""); code != 401 {
		t.Fatal("a worker can act as the user", code)
	}
	for _, bad := range []string{"", "{}", good + good, strings.Replace(good, "high", "HIGH", 1), strings.Replace(good, `:1,`, `:0,`, 1),
		strings.Replace(good, "urgency", "fear", 1), strings.Replace(good, "urgency", "other", 1), strings.Replace(good, "10", "-1", 1),
		strings.Replace(good, `["fear","urgency"]`, "null", 1), strings.Replace(good, `"model":"m",`, "", 1),
		strings.Replace(good, `"model"`, `"transcript":"secret words","model"`, 1),
		strings.Replace(good, `"m"`, `"`+strings.Repeat("m", maxWorkerBytes)+`"`, 1)} {
		if code, _ := do(h, "POST", internal+"/assessments", worker, bad); code != 422 {
			t.Fatal(code, bad)
		}
	}
	for _, bad := range []string{"", `{"status":"off"}`, `{"status":"active","x":1}`} {
		if code, _ := do(h, "PUT", internal+"/analysis-status", worker, bad); code != 422 {
			t.Fatal(code, bad)
		}
	}
	if code, _ := do(h, "PUT", internal+"/analysis-status", worker, `{"status":"active"}`); code != 204 {
		t.Fatal(code)
	}
	if code, _ := do(h, "POST", internal+"/assessments", worker, good); code != 202 {
		t.Fatal(code)
	}
	_, out = do(h, "GET", path, user, "")
	call := out["call"].(map[string]any)
	if call["analysisStatus"] != "active" || call["currentRisk"] != "high" || call["maxRisk"] != "high" || len(out["tactics"].([]any)) != 2 {
		t.Fatal(out)
	}
	if code, out := do(h, "POST", path+"/analysis/stop", user, ""); code != 200 || out["analysisStatus"] != "stopped" {
		t.Fatal(code, out)
	}
	if code, _ := do(h, "PUT", internal+"/analysis-status", worker, `{"status":"active"}`); code != 401 {
		t.Fatal("a stopped worker was told to go on", code)
	}
	for _, private := range []string{(*jobs)[0].Token, "secret words", "urgency", id} {
		if strings.Contains(logs.String(), private) {
			t.Fatal("private data in logs")
		}
	}
}
