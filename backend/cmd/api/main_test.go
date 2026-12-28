package main

import (
	"bytes"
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
			t.Setenv("DATABASE_URL", "")
			t.Setenv("PHONE_ENC_KEY", "")
			t.Setenv("PHONE_HASH_KEY", "")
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
			t.Setenv("DATABASE_URL", "")
			t.Setenv("PHONE_ENC_KEY", "")
			t.Setenv("PHONE_HASH_KEY", "")
			t.Setenv("HTTP_ADDR", "invalid")
			err := run(slog.New(slog.NewTextHandler(io.Discard, nil)))
			if err == nil || strings.Contains(err.Error(), "listen") {
				t.Fatal("started", err)
			}
		})
	}
}

func TestValidatesDevAuthAndDatabaseEnvWithoutLeaking(t *testing.T) {
	long, other, jwtSec := strings.Repeat("x", 32), strings.Repeat("y", 32), strings.Repeat("z", 32)
	hexA, hexB := strings.Repeat("a1", 32), strings.Repeat("b2", 32)

	cases := []struct {
		name      string
		env       map[string]string
		wantInErr string
		noLeak    []string
	}{
		{
			name:      "bad DEV_LOGIN_PHONE",
			env:       map[string]string{"DEV_LOGIN_PHONE": "0812345678", "DEV_OTP_CODE": "123456", "JWT_SECRET": jwtSec},
			wantInErr: "DEV_LOGIN_PHONE",
			noLeak:    []string{"0812345678", "123456"},
		},
		{
			name:      "trailing comma in DEV_LOGIN_PHONE",
			env:       map[string]string{"DEV_LOGIN_PHONE": "+66812345678,", "DEV_OTP_CODE": "123456", "JWT_SECRET": jwtSec},
			wantInErr: "DEV_LOGIN_PHONE",
			noLeak:    []string{"+66812345678"},
		},
		{
			name:      "bad DEV_OTP_CODE",
			env:       map[string]string{"DEV_LOGIN_PHONE": "+66812345678", "DEV_OTP_CODE": "1234", "JWT_SECRET": jwtSec},
			wantInErr: "DEV_OTP_CODE",
			noLeak:    []string{"1234", "+66812345678"},
		},
		{
			name:      "missing PHONE_ENC_KEY with DATABASE_URL",
			env:       map[string]string{"DATABASE_URL": "postgres://user:secretpass@127.0.0.1:5432/db", "PHONE_HASH_KEY": hexB},
			wantInErr: "PHONE_ENC_KEY",
			noLeak:    []string{"secretpass", hexB},
		},
		{
			name:      "bad PHONE_HASH_KEY with DATABASE_URL",
			env:       map[string]string{"DATABASE_URL": "postgres://user:secretpass@127.0.0.1:5432/db", "PHONE_ENC_KEY": hexA, "PHONE_HASH_KEY": "not-hex-secret"},
			wantInErr: "PHONE_HASH_KEY",
			noLeak:    []string{"secretpass", hexA, "not-hex-secret"},
		},
		{
			name:      "same PHONE_ENC_KEY and PHONE_HASH_KEY",
			env:       map[string]string{"DATABASE_URL": "postgres://user:secretpass@127.0.0.1:5432/db", "PHONE_ENC_KEY": hexA, "PHONE_HASH_KEY": hexA},
			wantInErr: "PHONE_ENC_KEY",
			noLeak:    []string{"secretpass", hexA},
		},
		{
			name:      "PHONE_ENC_KEY without DATABASE_URL",
			env:       map[string]string{"PHONE_ENC_KEY": hexA},
			wantInErr: "DATABASE_URL",
			noLeak:    []string{hexA},
		},
		{
			name:      "bad TRUST_CLOUDFLARE_PROXY",
			env:       map[string]string{"TRUST_CLOUDFLARE_PROXY": "yes"},
			wantInErr: "TRUST_CLOUDFLARE_PROXY",
			noLeak:    []string{"yes"},
		},
		{
			name:      "bad REDIS_URL",
			env:       map[string]string{"REDIS_URL": "badscheme://:supersecretredispass@localhost:6379"},
			wantInErr: "REDIS_URL",
			noLeak:    []string{"supersecretredispass"},
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Setenv("APP_ENV", "development")
			t.Setenv("LIVEKIT_API_KEY", "key")
			t.Setenv("LIVEKIT_API_SECRET", long)
			t.Setenv("DEV_USER_TOKEN", other)
			t.Setenv("DEV_CONTACT_TOKEN", "")
			t.Setenv("JWT_SECRET", "")
			t.Setenv("DEV_LOGIN_PHONE", "")
			t.Setenv("DEV_OTP_CODE", "")
			t.Setenv("DATABASE_URL", "")
			t.Setenv("PHONE_ENC_KEY", "")
			t.Setenv("PHONE_HASH_KEY", "")
			t.Setenv("REDIS_URL", "")
			t.Setenv("TRUST_CLOUDFLARE_PROXY", "")
			t.Setenv("HTTP_ADDR", "invalid")
			for k, v := range tc.env {
				t.Setenv(k, v)
			}
			logs := &bytes.Buffer{}
			err := run(slog.New(slog.NewTextHandler(logs, nil)))
			if err == nil || !strings.Contains(err.Error(), tc.wantInErr) {
				t.Fatalf("err = %v, want mentioning %s", err, tc.wantInErr)
			}
			combined := err.Error() + "\n" + logs.String()
			for _, secret := range tc.noLeak {
				if strings.Contains(combined, secret) {
					t.Fatalf("leaked %q in output: %s", secret, combined)
				}
			}
		})
	}
}

func TestPartialDevAuthLogsMissingVariableNamesOnly(t *testing.T) {
	long, other := strings.Repeat("x", 32), strings.Repeat("y", 32)
	phone, otp := "+66812345678", "654321"
	t.Setenv("APP_ENV", "development")
	t.Setenv("LIVEKIT_API_KEY", "key")
	t.Setenv("LIVEKIT_API_SECRET", long)
	t.Setenv("DEV_USER_TOKEN", other)
	t.Setenv("DEV_CONTACT_TOKEN", "")
	t.Setenv("JWT_SECRET", "")
	t.Setenv("DEV_LOGIN_PHONE", phone)
	t.Setenv("DEV_OTP_CODE", otp)
	t.Setenv("DATABASE_URL", "")
	t.Setenv("PHONE_ENC_KEY", "")
	t.Setenv("PHONE_HASH_KEY", "")
	t.Setenv("TRUST_CLOUDFLARE_PROXY", "")
	t.Setenv("HTTP_ADDR", "invalid")

	logs := &bytes.Buffer{}
	_ = run(slog.New(slog.NewTextHandler(logs, nil)))
	out := logs.String()
	if !strings.Contains(out, "JWT_SECRET") {
		t.Fatalf("expected warning naming JWT_SECRET, got: %s", out)
	}
	for _, secret := range []string{phone, otp} {
		if strings.Contains(out, secret) {
			t.Fatalf("leaked %q in warning log: %s", secret, out)
		}
	}
}
