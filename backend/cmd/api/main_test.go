package main

import (
	"io"
	"log/slog"
	"strings"
	"testing"
)

func TestRefusesUnsafeStart(t *testing.T) {
	long := strings.Repeat("x", 32)
	for name, env := range map[string][5]string{
		"not development":      {"production", "key", long, long, ""},
		"no environment":       {"", "key", long, long, ""},
		"short secret":         {"development", "key", "short", long, ""},
		"short token":          {"development", "key", long, "short", ""},
		"short contact token":  {"development", "key", long, long, "short"},
		"shared contact token": {"development", "key", long, long, long},
		"missing key":          {"development", "", long, long, ""},
	} {
		t.Run(name, func(t *testing.T) {
			t.Setenv("APP_ENV", env[0])
			t.Setenv("LIVEKIT_API_KEY", env[1])
			t.Setenv("LIVEKIT_API_SECRET", env[2])
			t.Setenv("DEV_USER_TOKEN", env[3])
			t.Setenv("DEV_CONTACT_TOKEN", env[4])
			t.Setenv("HTTP_ADDR", "invalid") // fails fast if a guard lets it through
			err := run(slog.New(slog.NewTextHandler(io.Discard, nil)))
			if err == nil || strings.Contains(err.Error(), "listen") {
				t.Fatal("started", err)
			}
		})
	}
}

func TestRefusesUnsafeJWTSecret(t *testing.T) {
	long, other := strings.Repeat("x", 32), strings.Repeat("y", 32)
	for name, secret := range map[string]string{"short": "short", "same as LiveKit": long, "same as user token": other} {
		t.Run(name, func(t *testing.T) {
			t.Setenv("APP_ENV", "development")
			t.Setenv("LIVEKIT_API_KEY", "key")
			t.Setenv("LIVEKIT_API_SECRET", long)
			t.Setenv("DEV_USER_TOKEN", other)
			t.Setenv("DEV_CONTACT_TOKEN", "")
			t.Setenv("JWT_SECRET", secret)
			t.Setenv("HTTP_ADDR", "invalid")
			err := run(slog.New(slog.NewTextHandler(io.Discard, nil)))
			if err == nil || strings.Contains(err.Error(), "listen") {
				t.Fatal("started", err)
			}
		})
	}
}
