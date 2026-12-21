package httpapi

import (
	"bytes"
	"log/slog"
	"strings"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/calls"
	"breakscamwakeup/backend/internal/devjwt"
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
