package httpapi

import (
	"bytes"
	"encoding/json"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"

	"github.com/google/uuid"
)

func TestMeEndpoints(t *testing.T) {
	secret := strings.Repeat("m", 32)
	phoneA, phoneB, otp := "+66812345678", "+66898765432", "654321"
	mem := auth.NewMemoryStore()
	devOwnerID, err := mem.EnsureUserByPhone(phoneA)
	if err != nil {
		t.Fatal(err)
	}
	authSvc := auth.New(auth.Config{
		Phones:    []string{phoneA, phoneB},
		OTPCode:   otp,
		JWTSecret: secret,
		Store:     mem,
	})
	logs := &bytes.Buffer{}
	h := New(Config{
		Calls:     calls.NewService(noRooms{}, time.Now),
		UserID:    devOwnerID,
		UserToken: userToken,
		JWTSecret: secret,
		Auth:      authSvc,
		Users:     mem,
		Log:       slog.New(slog.NewTextHandler(logs, nil)),
	})

	// Missing or invalid token -> 401.
	for _, method := range []string{"GET", "PATCH"} {
		body := ""
		if method == "PATCH" {
			body = `{"displayName":"สมชาย"}`
		}
		if code, _ := do(h, method, "/v1/me", "", body); code != 401 {
			t.Fatalf("%s /v1/me without token = %d, want 401", method, code)
		}
		if code, _ := do(h, method, "/v1/me", "Bearer invalid-token", body); code != 401 {
			t.Fatalf("%s /v1/me invalid token = %d, want 401", method, code)
		}
	}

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

	// GET /v1/me for User A (and DEV_USER_TOKEN): UUID v7, displayName is null, phoneMasked shows only last 4 digits.
	for name, tok := range map[string]string{"otpA": tokA, "DEV_USER_TOKEN": userToken} {
		code, body := do(h, "GET", "/v1/me", "Bearer "+tok, "")
		if code != 200 {
			t.Fatalf("GET /v1/me (%s) = %d %v", name, code, body)
		}
		id, err := uuid.Parse(body["id"].(string))
		if err != nil || id != devOwnerID || id.Version() != 7 {
			t.Fatalf("GET /v1/me (%s) id = %v (v%d), want %v (v7)", name, id, id.Version(), devOwnerID)
		}
		if val, exists := body["displayName"]; !exists || val != nil {
			t.Fatalf("GET /v1/me (%s) displayName = %#v (exists=%v), want nil", name, val, exists)
		}
		if body["phoneMasked"] != "••••5678" {
			t.Fatalf("GET /v1/me (%s) phoneMasked = %#v, want ••••5678", name, body["phoneMasked"])
		}
		if _, err := time.Parse(time.RFC3339, body["createdAt"].(string)); err != nil {
			t.Fatalf("GET /v1/me (%s) createdAt = %v: %v", name, body["createdAt"], err)
		}
		raw, _ := json.Marshal(body)
		if strings.Contains(string(raw), phoneA) {
			t.Fatalf("full phone leaked in response: %s", raw)
		}
		if len(body) != 4 {
			t.Fatalf("unexpected extra fields in /v1/me: %v", body)
		}
	}

	// PATCH /v1/me rejects empty, whitespace-only, >80 runes, null, missing, or unknown fields with 422.
	tooLongThai := strings.Repeat("ก", 81)
	for _, bad := range []string{
		`{}`,
		`{"displayName":null}`,
		`{"displayName":""}`,
		`{"displayName":"   \t\n"}`,
		`{"displayName":"` + tooLongThai + `"}`,
		`{"displayName":"สมชาย","extra":"bad"}`,
		`{"displayName":123}`,
	} {
		if code, _ := do(h, "PATCH", "/v1/me", "Bearer "+tokA, bad); code != 422 {
			t.Fatalf("PATCH /v1/me %s = %d, want 422", bad, code)
		}
	}

	// PATCH /v1/me accepts 80 Thai runes (240 UTF-8 bytes) and persists for User A only.
	maxThai := strings.Repeat("ก", 80)
	code, updated := do(h, "PATCH", "/v1/me", "Bearer "+tokA, `{"displayName":"`+maxThai+`"}`)
	if code != 200 || updated["displayName"] != maxThai || updated["phoneMasked"] != "••••5678" {
		t.Fatalf("PATCH /v1/me 80 Thai runes = %d %v", code, updated)
	}

	// User B is isolated: still has displayName null and its own phoneMasked.
	code, meB := do(h, "GET", "/v1/me", "Bearer "+tokB, "")
	if code != 200 || meB["displayName"] != nil || meB["phoneMasked"] != "••••5432" {
		t.Fatalf("GET /v1/me User B = %d %v", code, meB)
	}
	if meB["id"] == updated["id"] {
		t.Fatalf("User A and User B share the same id: %v", meB["id"])
	}

	// Concurrent GET and PATCH on /v1/me must be race-free.
	var wg sync.WaitGroup
	for i := range 10 {
		wg.Add(2)
		go func(i int) {
			defer wg.Done()
			name := fmt.Sprintf("ผู้ใช้-%d", i)
			if code, _ := do(h, "PATCH", "/v1/me", "Bearer "+tokA, `{"displayName":"`+name+`"}`); code != 200 {
				t.Errorf("concurrent PATCH %d = %d", i, code)
			}
		}(i)
		go func() {
			defer wg.Done()
			if code, _ := do(h, "GET", "/v1/me", "Bearer "+tokA, ""); code != 200 {
				t.Errorf("concurrent GET = %d", code)
			}
		}()
	}
	wg.Wait()

	// Logs must never contain display names or full phone numbers.
	logText := logs.String()
	for _, sensitive := range []string{phoneA, phoneB, maxThai, "ผู้ใช้-"} {
		if strings.Contains(logText, sensitive) {
			t.Fatalf("sensitive value %q leaked into logs: %s", sensitive, logText)
		}
	}
}
