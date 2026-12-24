package auth

import (
	"crypto/sha256"
	"errors"
	"strings"
	"sync"
	"testing"
	"time"
)

func newTestService(t *testing.T) (*Service, *time.Time) {
	t.Helper()
	now := time.Unix(1700000000, 0).UTC()
	s := New(Config{
		Phone:     "+66812345678",
		OTPCode:   "123456",
		JWTSecret: strings.Repeat("s", 32),
		Now:       func() time.Time { return now },
	})
	return s, &now
}

func TestOTPExpiryOneTimeAndAttempts(t *testing.T) {
	s, now := newTestService(t)

	// Unknown phone still gets a challenge, but cannot verify.
	other, err := s.RequestOTP("+66899999999")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.VerifyOTP(other.ID, "123456"); !errors.Is(err, ErrInvalidOTP) {
		t.Fatalf("unknown phone verify = %v, want ErrInvalidOTP", err)
	}

	// Expired OTP fails after 5 minutes.
	exp, err := s.RequestOTP("+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	*now = now.Add(OTPTTL)
	if _, err := s.VerifyOTP(exp.ID, "123456"); !errors.Is(err, ErrInvalidOTP) {
		t.Fatalf("expired verify = %v, want ErrInvalidOTP", err)
	}

	// Max 5 wrong attempts locks out the challenge even with the right code on the 6th try.
	s2, _ := newTestService(t)
	locked, err := s2.RequestOTP("+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	for i := range MaxOTPAttempts {
		if _, err := s2.VerifyOTP(locked.ID, "000000"); !errors.Is(err, ErrInvalidOTP) {
			t.Fatalf("wrong attempt %d = %v, want ErrInvalidOTP", i+1, err)
		}
	}
	if _, err := s2.VerifyOTP(locked.ID, "123456"); !errors.Is(err, ErrInvalidOTP) {
		t.Fatalf("verify after 5 failures = %v, want ErrInvalidOTP", err)
	}

	// Valid OTP works once and is rejected on reuse.
	ch, err := s.RequestOTP("+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	tokens, err := s.VerifyOTP(ch.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}
	if !s.VerifyAccess(tokens.AccessToken) {
		t.Fatal("issued access token rejected")
	}
	if _, err := s.VerifyOTP(ch.ID, "123456"); !errors.Is(err, ErrInvalidOTP) {
		t.Fatalf("reused OTP = %v, want ErrInvalidOTP", err)
	}
}

func TestTokenTTLsAndHashedRefreshStorage(t *testing.T) {
	s, now := newTestService(t)
	ch, err := s.RequestOTP("+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	tokens, err := s.VerifyOTP(ch.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}

	// Refresh token is stored only as SHA-256 hash.
	wantHash := sha256.Sum256([]byte(tokens.RefreshToken))
	if _, ok := s.byRefreshHash[wantHash]; !ok {
		t.Fatal("refresh token hash not indexed")
	}

	// Access token expires after 15 minutes.
	*now = now.Add(AccessTokenTTL - time.Second)
	if !s.VerifyAccess(tokens.AccessToken) {
		t.Fatal("access token expired early")
	}
	*now = now.Add(time.Second)
	if s.VerifyAccess(tokens.AccessToken) {
		t.Fatal("access token still valid after 15m")
	}

	// Refresh token expires after 30 days.
	*now = now.Add(RefreshTokenTTL - AccessTokenTTL)
	if _, err := s.Refresh(tokens.RefreshToken); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("expired refresh = %v, want ErrUnauthorized", err)
	}
}

func TestRefreshRotationReuseAndConcurrentRefresh(t *testing.T) {
	s, _ := newTestService(t)
	ch, err := s.RequestOTP("+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	t1, err := s.VerifyOTP(ch.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}

	t2, err := s.Refresh(t1.RefreshToken)
	if err != nil {
		t.Fatal(err)
	}
	if t2.RefreshToken == t1.RefreshToken {
		t.Fatal("refresh token was not rotated")
	}

	// Reusing old refresh token returns ErrUnauthorized and revokes the entire session.
	if _, err := s.Refresh(t1.RefreshToken); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("reused refresh = %v, want ErrUnauthorized", err)
	}
	if _, err := s.Refresh(t2.RefreshToken); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("new refresh still valid after reuse = %v, want ErrUnauthorized", err)
	}
	if s.VerifyAccess(t2.AccessToken) {
		t.Fatal("access token still valid after refresh reuse revocation")
	}

	// Concurrent refresh: two requests with the same token -> exactly one succeeds.
	ch2, err := s.RequestOTP("+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	t3, err := s.VerifyOTP(ch2.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}

	start := make(chan struct{})
	var wg sync.WaitGroup
	errs := make([]error, 2)
	for i := range 2 {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			_, errs[i] = s.Refresh(t3.RefreshToken)
		}(i)
	}
	close(start)
	wg.Wait()

	successes := 0
	for _, e := range errs {
		if e == nil {
			successes++
		} else if !errors.Is(e, ErrUnauthorized) {
			t.Fatalf("unexpected concurrent refresh error: %v", e)
		}
	}
	if successes != 1 {
		t.Fatalf("concurrent refresh successes = %d, want 1 (errs=%v)", successes, errs)
	}
}

func TestLogoutRevokesAccessAndRefreshImmediately(t *testing.T) {
	s, _ := newTestService(t)
	ch, err := s.RequestOTP("+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	tokens, err := s.VerifyOTP(ch.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}

	s.Logout(tokens.AccessToken)
	if s.VerifyAccess(tokens.AccessToken) {
		t.Fatal("access token still valid after logout")
	}
	if _, err := s.Refresh(tokens.RefreshToken); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("refresh after logout = %v, want ErrUnauthorized", err)
	}
}
