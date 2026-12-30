package httpapi

import (
	"bytes"
	"context"
	"fmt"
	"log/slog"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"
	"breakscamwakeup/backend/internal/devjwt"
	"breakscamwakeup/backend/internal/rooms"

	"go.yaml.in/yaml/v3"
)

func TestJWT(t *testing.T) {
	secret := strings.Repeat("j", 32)
	token, err := devjwt.Issue(secret, time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	logs := &bytes.Buffer{}
	server := func(jwtSecret string) func(path, token string) int {
		h := New(Config{Calls: calls.NewService(noRooms{}, time.Now), UserToken: userToken, ContactToken: contactToken,
			JWTSecret: jwtSecret, Log: slog.New(slog.NewTextHandler(logs, nil))})
		return func(path, token string) int {
			code, _ := do(h, "GET", path, "Bearer "+token, "")
			return code
		}
	}
	on := server(secret)
	for _, path := range []string{"/v1/calls", "/v1/contacts"} {
		if code := on(path, token); code != 200 {
			t.Fatal("JWT refused", path, code)
		}
		if code := on(path, userToken); code != 200 {
			t.Fatal("the static token stopped working", path, code)
		}
		if code := server("")(path, token); code != 401 {
			t.Fatal("JWT accepted without a secret", path, code)
		}
	}
	if code := on("/dev/v1/contact-call", token); code != 401 {
		t.Fatal("a user JWT reached the contact's routes", code)
	}
	if strings.Contains(logs.String(), token) {
		t.Fatal("token logged")
	}
}

func TestSpecAsksForJWT(t *testing.T) {
	var spec struct {
		Security   []map[string][]string
		Components struct {
			SecuritySchemes map[string]struct {
				BearerFormat string `yaml:"bearerFormat"`
			} `yaml:"securitySchemes"`
		}
	}
	body := getDocs("../../../docs/openapi.yaml", "/dev/docs/openapi.yaml").Body.Bytes()
	if err := yaml.Unmarshal(body, &spec); err != nil {
		t.Fatal(err)
	}
	if len(spec.Security) != 1 || spec.Security[0]["JWT"] == nil || spec.Components.SecuritySchemes["JWT"].BearerFormat != "JWT" {
		t.Fatal("the page does not ask for a JWT", spec.Security)
	}
}

func TestAuthEndpoints(t *testing.T) {
	secret := strings.Repeat("a", 32)
	phone, otp := "+66812345678", "654321"

	// Disabled when Auth is nil -> 404.
	disabled := New(Config{Calls: calls.NewService(noRooms{}, time.Now), UserToken: userToken, Log: slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil))})
	for _, tc := range [][2]string{
		{"/v1/auth/otp", `{"phone":"+66812345678"}`},
		{"/v1/auth/otp/verify", `{"challengeId":"01950000-0000-7000-8000-000000000000","code":"654321"}`},
		{"/v1/auth/refresh", `{"refreshToken":"abc"}`},
		{"/v1/auth/logout", ""},
	} {
		if code, _ := do(disabled, "POST", tc[0], "", tc[1]); code != 404 {
			t.Fatalf("disabled %s = %d, want 404", tc[0], code)
		}
	}

	logs := &bytes.Buffer{}
	authSvc := auth.New(auth.Config{Phone: phone, OTPCode: otp, JWTSecret: secret})
	h := New(Config{
		Calls:     calls.NewService(noRooms{}, time.Now),
		UserToken: userToken,
		JWTSecret: secret,
		Auth:      authSvc,
		Log:       slog.New(slog.NewTextHandler(logs, nil)),
	})

	// Invalid phone -> 422.
	if code, _ := do(h, "POST", "/v1/auth/otp", "", `{"phone":"0812345678"}`); code != 422 {
		t.Fatalf("invalid phone = %d, want 422", code)
	}

	// Unknown phone -> 202, but verify -> 422.
	code, unknownCh := do(h, "POST", "/v1/auth/otp", "", `{"phone":"+66899999999"}`)
	if code != 202 || unknownCh["challengeId"] == "" || unknownCh["expiresAt"] == "" {
		t.Fatalf("unknown phone otp = %d %v", code, unknownCh)
	}
	if code, _ := do(h, "POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+unknownCh["challengeId"].(string)+`","code":"`+otp+`"}`); code != 422 {
		t.Fatalf("unknown phone verify = %d, want 422", code)
	}

	// Configured phone -> 202, wrong code -> 422, valid code -> 200 Tokens.
	code, ch := do(h, "POST", "/v1/auth/otp", "", `{"phone":"`+phone+`"}`)
	if code != 202 {
		t.Fatalf("otp = %d %v", code, ch)
	}
	chID := ch["challengeId"].(string)
	if code, _ := do(h, "POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+chID+`","code":"000000"}`); code != 422 {
		t.Fatalf("wrong otp = %d, want 422", code)
	}
	code, tokens := do(h, "POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+chID+`","code":"`+otp+`"}`)
	if code != 200 || tokens["accessToken"] == "" || tokens["refreshToken"] == "" || tokens["expiresAt"] == "" {
		t.Fatalf("verify = %d %v", code, tokens)
	}
	access1 := tokens["accessToken"].(string)
	refresh1 := tokens["refreshToken"].(string)

	// Access token, static DEV_USER_TOKEN, and devtoken all work on protected routes.
	devTok, err := devjwt.Issue(secret, time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	for _, tok := range []string{access1, userToken, devTok} {
		if code, _ := do(h, "GET", "/v1/contacts", "Bearer "+tok, ""); code != 200 {
			t.Fatalf("GET /v1/contacts with token = %d, want 200", code)
		}
	}

	// Refresh rotates tokens; reusing old refresh token returns 401 and revokes session.
	code, refreshed := do(h, "POST", "/v1/auth/refresh", "", `{"refreshToken":"`+refresh1+`"}`)
	if code != 200 {
		t.Fatalf("refresh = %d %v", code, refreshed)
	}
	access2 := refreshed["accessToken"].(string)
	refresh2 := refreshed["refreshToken"].(string)

	if code, _ := do(h, "POST", "/v1/auth/refresh", "", `{"refreshToken":"`+refresh1+`"}`); code != 401 {
		t.Fatalf("reused refresh = %d, want 401", code)
	}
	if code, _ := do(h, "POST", "/v1/auth/refresh", "", `{"refreshToken":"`+refresh2+`"}`); code != 401 {
		t.Fatalf("refresh after reuse = %d, want 401", code)
	}
	if code, _ := do(h, "GET", "/v1/contacts", "Bearer "+access2, ""); code != 401 {
		t.Fatalf("access after reuse = %d, want 401", code)
	}

	// Concurrent refresh: two requests with the same refresh token -> exactly one 200 and one 401.
	_, ch2 := do(h, "POST", "/v1/auth/otp", "", `{"phone":"`+phone+`"}`)
	_, tok2 := do(h, "POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+ch2["challengeId"].(string)+`","code":"`+otp+`"}`)
	concurrentRefresh := tok2["refreshToken"].(string)

	start := make(chan struct{})
	var wg sync.WaitGroup
	codes := make([]int, 2)
	for i := range 2 {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			codes[i], _ = do(h, "POST", "/v1/auth/refresh", "", `{"refreshToken":"`+concurrentRefresh+`"}`)
		}(i)
	}
	close(start)
	wg.Wait()
	if !((codes[0] == 200 && codes[1] == 401) || (codes[0] == 401 && codes[1] == 200)) {
		t.Fatalf("concurrent refresh codes = %v, want one 200 and one 401", codes)
	}

	// Logout returns 204 and revokes both access and refresh tokens immediately.
	_, ch3 := do(h, "POST", "/v1/auth/otp", "", `{"phone":"`+phone+`"}`)
	_, tok3 := do(h, "POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+ch3["challengeId"].(string)+`","code":"`+otp+`"}`)
	access3 := tok3["accessToken"].(string)
	refresh3 := tok3["refreshToken"].(string)

	if code, _ := do(h, "POST", "/v1/auth/logout", "Bearer "+access3, ""); code != 204 {
		t.Fatalf("logout = %d, want 204", code)
	}
	if code, _ := do(h, "GET", "/v1/contacts", "Bearer "+access3, ""); code != 401 {
		t.Fatalf("access after logout = %d, want 401", code)
	}
	if code, _ := do(h, "POST", "/v1/auth/refresh", "", `{"refreshToken":"`+refresh3+`"}`); code != 401 {
		t.Fatalf("refresh after logout = %d, want 401", code)
	}

	// Logs must never contain phone, OTP, or tokens.
	for _, secretVal := range []string{phone, otp, access1, refresh1, access2, refresh2, access3, refresh3} {
		if strings.Contains(logs.String(), secretVal) {
			t.Fatalf("secret leaked into logs: %q", secretVal)
		}
	}
}

func TestAuthRateLimitHTTP(t *testing.T) {
	secret := strings.Repeat("a", 32)
	phone, otp := "+66812345678", "654321"
	now := time.Unix(1700000000, 0).UTC()
	authSvc := auth.New(auth.Config{Phone: phone, OTPCode: otp, JWTSecret: secret, Now: func() time.Time { return now }})
	h := New(Config{
		Calls:     calls.NewService(noRooms{}, time.Now),
		UserToken: userToken,
		JWTSecret: secret,
		Auth:      authSvc,
		Log:       slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil)),
	})

	postFrom := func(path, remoteAddr, xff, body string) int {
		req := httptest.NewRequest("POST", path, strings.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		req.RemoteAddr = remoteAddr
		if xff != "" {
			req.Header.Set("X-Forwarded-For", xff)
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, req)
		return w.Code
	}

	// Phone rate limit: 3 allowed, 4th -> 429 (same for configured and unknown phone).
	for _, p := range []string{phone, "+66899999999"} {
		for i := range auth.MaxOTPPerPhone {
			if code := postFrom("/v1/auth/otp", fmt.Sprintf("10.0.0.%d:1234", i+1), "", `{"phone":"`+p+`"}`); code != 202 {
				t.Fatalf("phone %s req %d = %d, want 202", p, i+1, code)
			}
		}
		if code := postFrom("/v1/auth/otp", "10.0.0.99:1234", "", `{"phone":"`+p+`"}`); code != 429 {
			t.Fatalf("phone %s req 4 = %d, want 429", p, code)
		}
	}

	// IP rate limit: X-Forwarded-For must be ignored; 11th from same RemoteAddr -> 429.
	for i := range auth.MaxAuthPerIP {
		p := fmt.Sprintf("+668200000%02d", i)
		xff := fmt.Sprintf("203.0.113.%d", i+1)
		if code := postFrom("/v1/auth/otp", "198.51.100.1:4000", xff, `{"phone":"`+p+`"}`); code != 202 {
			t.Fatalf("ip req %d = %d, want 202", i+1, code)
		}
	}
	if code := postFrom("/v1/auth/otp", "198.51.100.1:4001", "203.0.113.250", `{"phone":"+66829999999"}`); code != 429 {
		t.Fatalf("11th otp from same IP with different XFF = %d, want 429", code)
	}

	// Verify IP rate limit: 11th from same RemoteAddr -> 429.
	for i := range auth.MaxAuthPerIP {
		xff := fmt.Sprintf("203.0.113.%d", i+1)
		body := `{"challengeId":"01950000-0000-7000-8000-000000000000","code":"000000"}`
		if code := postFrom("/v1/auth/otp/verify", "198.51.100.2:5000", xff, body); code != 422 {
			t.Fatalf("verify ip req %d = %d, want 422", i+1, code)
		}
	}
	if code := postFrom("/v1/auth/otp/verify", "198.51.100.2:5001", "203.0.113.251", `{"challengeId":"01950000-0000-7000-8000-000000000000","code":"000000"}`); code != 429 {
		t.Fatalf("11th verify from same IP with different XFF = %d, want 429", code)
	}

	// After 15 minutes, limits reset.
	now = now.Add(auth.RateLimitWindow)
	if code := postFrom("/v1/auth/otp", "198.51.100.1:4002", "", `{"phone":"`+phone+`"}`); code != 202 {
		t.Fatalf("after window = %d, want 202", code)
	}
}

func TestMultiUserIsolationAndCallOwnership(t *testing.T) {
	secret := strings.Repeat("a", 32)
	phoneA, phoneB, otp := "+66810000001", "+66810000002", "654321"
	closed := []string{}
	media := noRooms{LiveKit: rooms.New("http://localhost:7880", "ws://localhost:7880", key, secret)}
	svc := calls.NewService(closeRecorder{noRooms: media, closed: &closed}, time.Now)
	authSvc := auth.New(auth.Config{Phones: []string{phoneA, phoneB}, OTPCode: otp, JWTSecret: secret})
	h := New(Config{
		Calls:                svc,
		UserToken:            userToken,
		JWTSecret:            secret,
		Auth:                 authSvc,
		LiveKitKey:           key,
		LiveKitSecret:        secret,
		RequireCallOwner:     true,
		TrustCloudflareProxy: true,
		Log:                  slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil)),
	})

	login := func(phone string) string {
		t.Helper()
		code, ch := do(h, "POST", "/v1/auth/otp", "", `{"phone":"`+phone+`"}`)
		if code != 202 {
			t.Fatalf("otp %s = %d", phone, code)
		}
		code, tok := do(h, "POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+ch["challengeId"].(string)+`","code":"`+otp+`"}`)
		if code != 200 {
			t.Fatalf("verify %s = %d", phone, code)
		}
		return tok["accessToken"].(string)
	}

	tokA := login(phoneA)
	tokB := login(phoneB)

	// User A adds a contact; User B must not see, edit, or delete it.
	code, cBody := send(h, "POST", "/v1/contacts", tokA, "", `{"name":"ญาติA","relationship":"ลูก","phone":"+66890000001"}`)
	if code != 201 {
		t.Fatalf("POST contact A = %d %v", code, cBody)
	}
	contactAID := cBody.(map[string]any)["id"].(string)

	code, listB := send(h, "GET", "/v1/contacts", tokB, "", "")
	if code != 200 || len(listB.([]any)) != 0 {
		t.Fatalf("User B saw User A contacts: %d %v", code, listB)
	}
	if code, _ := send(h, "PATCH", "/v1/contacts/"+contactAID, tokB, "", `{"name":"x"}`); code != 404 {
		t.Fatalf("User B PATCH User A contact = %d, want 404", code)
	}
	if code, _ := send(h, "DELETE", "/v1/contacts/"+contactAID, tokB, "", ""); code != 404 {
		t.Fatalf("User B DELETE User A contact = %d, want 404", code)
	}

	// Incoming call without owner metadata must close the room and not ring anyone when RequireCallOwner is set.
	noOwnerBody := event("participant_joined", "call-no-owner", "caller")
	if code, _ := do(h, "POST", hook, sign(t, secret, noOwnerBody), noOwnerBody); code != 204 {
		t.Fatalf("no-owner webhook = %d", code)
	}
	if len(closed) != 1 || closed[0] != "call-no-owner" {
		t.Fatalf("ownerless room not closed: %v", closed)
	}

	// Incoming call with User A metadata rings ONLY for User A; User B gets 404.
	uidA, ok := authSvc.VerifyAccess(t.Context(), tokA)
	if !ok {
		t.Fatal("failed to read uidA")
	}
	ownedBody := `{"event":"participant_joined","room":{"name":"call-owned","metadata":"{\"userId\":\"` + uidA.String() + `\"}"},"participant":{"sid":"PA_2","identity":"caller"}}`
	if code, _ := do(h, "POST", hook, sign(t, secret, ownedBody), ownedBody); code != 204 {
		t.Fatalf("owned webhook = %d", code)
	}
	_, callsA := do(h, "GET", "/v1/calls", "Bearer "+tokA, "")
	if len(callsA["items"].([]any)) != 1 {
		t.Fatalf("User A did not see owned call: %v", callsA)
	}
	callID := callsA["items"].([]any)[0].(map[string]any)["id"].(string)
	_, callsB := do(h, "GET", "/v1/calls", "Bearer "+tokB, "")
	if len(callsB["items"].([]any)) != 0 {
		t.Fatalf("User B saw User A call: %v", callsB)
	}
	if code, _ := do(h, "GET", "/v1/calls/"+callID, "Bearer "+tokB, ""); code != 404 {
		t.Fatalf("User B GET User A call = %d, want 404", code)
	}

	// User B gets 404 on every call, analysis, and intervention route for User A's call.
	for _, tc := range [][2]string{
		{"/answer", ""},
		{"/decline", ""},
		{"/end", ""},
		{"/analysis/start", ""},
		{"/analysis/stop", ""},
	} {
		if code, _ := do(h, "POST", "/v1/calls/"+callID+tc[0], "Bearer "+tokB, tc[1]); code != 404 {
			t.Fatalf("User B POST /v1/calls/{id}%s = %d, want 404", tc[0], code)
		}
	}
	if code, _ := send(h, "POST", "/v1/calls/"+callID+"/interventions", tokB, "idem-key-user-b-0001", `{}`); code != 404 {
		t.Fatalf("User B POST intervention on User A call = %d, want 404", code)
	}

	// User A answers and starts an intervention; User B gets 404 on GET /v1/interventions/{id}.
	svc.SetDialer(media)
	if code, _ := do(h, "POST", "/v1/calls/"+callID+"/answer", "Bearer "+tokA, ""); code != 200 {
		t.Fatalf("User A answer = %d, want 200", code)
	}
	code, helpBody := send(h, "POST", "/v1/calls/"+callID+"/interventions", tokA, "idem-key-user-a-0001", `{}`)
	if code != 202 {
		t.Fatalf("User A start intervention = %d %v", code, helpBody)
	}
	helpID := helpBody.(map[string]any)["id"].(string)
	if code, _ := do(h, "GET", "/v1/interventions/"+helpID, "Bearer "+tokB, ""); code != 404 {
		t.Fatalf("User B GET User A intervention = %d, want 404", code)
	}

	// User B has their own active call and tries to dial User A's contactId -> rejected (cannot dial A's contact).
	uidB, ok := authSvc.VerifyAccess(t.Context(), tokB)
	if !ok {
		t.Fatal("failed to read uidB")
	}
	if code, _ := send(h, "POST", "/v1/contacts", tokB, "", `{"name":"ญาติB","relationship":"พี่","phone":"+66890000002"}`); code != 201 {
		t.Fatalf("POST contact B = %d", code)
	}
	ownedBodyB := `{"event":"participant_joined","room":{"name":"call-owned-b","metadata":"{\"userId\":\"` + uidB.String() + `\"}"},"participant":{"sid":"PB_1","identity":"caller"}}`
	if code, _ := do(h, "POST", hook, sign(t, secret, ownedBodyB), ownedBodyB); code != 204 {
		t.Fatalf("owned webhook B = %d", code)
	}
	_, callsB = do(h, "GET", "/v1/calls", "Bearer "+tokB, "")
	callBID := callsB["items"].([]any)[0].(map[string]any)["id"].(string)
	if code, _ := do(h, "POST", "/v1/calls/"+callBID+"/answer", "Bearer "+tokB, ""); code != 200 {
		t.Fatalf("User B answer = %d", code)
	}
	if code, _ := send(h, "POST", "/v1/calls/"+callBID+"/interventions", tokB, "idem-key-user-b-0002", `{"contactId":"`+contactAID+`"}`); code == 202 {
		t.Fatalf("User B dialed User A contact: got 202")
	}

	// First phone in DEV_LOGIN_PHONE shares in-memory account with DEV_USER_TOKEN, devtoken, and simulated calls.
	memStore := auth.NewMemoryStore()
	devOwnerID, err := memStore.EnsureUserByPhone(phoneA)
	if err != nil {
		t.Fatal(err)
	}
	memAuth := auth.New(auth.Config{Phones: []string{phoneA, phoneB}, OTPCode: otp, JWTSecret: secret, Store: memStore})
	memSvc := calls.NewService(noRooms{}, time.Now)
	memHandler := New(Config{
		Calls:         memSvc,
		UserID:        devOwnerID,
		UserToken:     userToken,
		JWTSecret:     secret,
		Auth:          memAuth,
		LiveKitKey:    key,
		LiveKitSecret: secret,
		Log:           slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil)),
	})
	// Simulated call without metadata belongs to devOwnerID (phoneA).
	simCallBody := event("participant_joined", "call-sim-owner", "caller")
	if code, _ := do(memHandler, "POST", hook, sign(t, secret, simCallBody), simCallBody); code != 204 {
		t.Fatalf("sim webhook = %d", code)
	}
	_, chA := do(memHandler, "POST", "/v1/auth/otp", "", `{"phone":"`+phoneA+`"}`)
	_, tokRespA := do(memHandler, "POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+chA["challengeId"].(string)+`","code":"`+otp+`"}`)
	otpTokA := tokRespA["accessToken"].(string)
	devTok, err := devjwt.Issue(secret, time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	for name, tok := range map[string]string{"otp phoneA": otpTokA, "DEV_USER_TOKEN": userToken, "devtoken": devTok} {
		code, list := do(memHandler, "GET", "/v1/calls", "Bearer "+tok, "")
		if code != 200 || len(list["items"].([]any)) != 1 {
			t.Fatalf("%s did not see simulated call: code=%d list=%v", name, code, list)
		}
	}

	// TrustCloudflareProxy honors CF-Connecting-IP only from loopback, never from external peers.
	reqLoopback := httptest.NewRequest("POST", "/v1/auth/otp", nil)
	reqLoopback.RemoteAddr = "127.0.0.1:50000"
	reqLoopback.Header.Set("CF-Connecting-IP", "203.0.113.10")
	reqExternal := httptest.NewRequest("POST", "/v1/auth/otp", nil)
	reqExternal.RemoteAddr = "198.51.100.5:50000"
	reqExternal.Header.Set("CF-Connecting-IP", "203.0.113.10")
	a := &api{Config: Config{TrustCloudflareProxy: true}}
	if got := a.clientIP(reqLoopback); got != "203.0.113.10" {
		t.Fatalf("loopback CF-Connecting-IP = %q, want 203.0.113.10", got)
	}
	if got := a.clientIP(reqExternal); got != "198.51.100.5" {
		t.Fatalf("external CF-Connecting-IP spoofed = %q, want 198.51.100.5", got)
	}
}

type closeRecorder struct {
	noRooms
	closed *[]string
}

func (c closeRecorder) Close(_ context.Context, room string) error {
	*c.closed = append(*c.closed, room)
	return nil
}
