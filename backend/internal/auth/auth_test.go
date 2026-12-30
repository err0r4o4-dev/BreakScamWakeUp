package auth

import (
	"context"
	"crypto/sha256"
	"errors"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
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
	ctx := context.Background()
	s, now := newTestService(t)

	// Unknown phone still gets a challenge, but cannot verify.
	other, err := s.RequestOTP(ctx, "+66899999999")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.VerifyOTP(ctx, other.ID, "123456"); !errors.Is(err, ErrInvalidOTP) {
		t.Fatalf("unknown phone verify = %v, want ErrInvalidOTP", err)
	}

	// Expired OTP fails after 5 minutes.
	exp, err := s.RequestOTP(ctx, "+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	*now = now.Add(OTPTTL)
	if _, err := s.VerifyOTP(ctx, exp.ID, "123456"); !errors.Is(err, ErrInvalidOTP) {
		t.Fatalf("expired verify = %v, want ErrInvalidOTP", err)
	}

	// Max 5 wrong attempts locks out the challenge even with the right code on the 6th try.
	s2, _ := newTestService(t)
	locked, err := s2.RequestOTP(ctx, "+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	for i := range MaxOTPAttempts {
		if _, err := s2.VerifyOTP(ctx, locked.ID, "000000"); !errors.Is(err, ErrInvalidOTP) {
			t.Fatalf("wrong attempt %d = %v, want ErrInvalidOTP", i+1, err)
		}
	}
	if _, err := s2.VerifyOTP(ctx, locked.ID, "123456"); !errors.Is(err, ErrInvalidOTP) {
		t.Fatalf("verify after 5 failures = %v, want ErrInvalidOTP", err)
	}

	// Valid OTP works once and is rejected on reuse.
	ch, err := s.RequestOTP(ctx, "+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	tokens, err := s.VerifyOTP(ctx, ch.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}
	if uid, ok := s.VerifyAccess(ctx, tokens.AccessToken); !ok || uid.Version() != 7 {
		t.Fatalf("issued access token rejected or non-v7 uid=%v ok=%v", uid, ok)
	}
	if _, err := s.VerifyOTP(ctx, ch.ID, "123456"); !errors.Is(err, ErrInvalidOTP) {
		t.Fatalf("reused OTP = %v, want ErrInvalidOTP", err)
	}
}

func TestTokenTTLsAndHashedRefreshStorage(t *testing.T) {
	ctx := context.Background()
	s, now := newTestService(t)
	ch, err := s.RequestOTP(ctx, "+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	tokens, err := s.VerifyOTP(ctx, ch.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}

	// Refresh token is stored only as SHA-256 hash.
	wantHash := sha256.Sum256([]byte(tokens.RefreshToken))
	if _, ok := s.mem.byRefreshHash[wantHash]; !ok {
		t.Fatal("refresh token hash not indexed")
	}

	// Access token expires after 15 minutes.
	*now = now.Add(AccessTokenTTL - time.Second)
	if _, ok := s.VerifyAccess(ctx, tokens.AccessToken); !ok {
		t.Fatal("access token expired early")
	}
	*now = now.Add(time.Second)
	if _, ok := s.VerifyAccess(ctx, tokens.AccessToken); ok {
		t.Fatal("access token still valid after 15m")
	}

	// Refresh token expires after 30 days and deletes the session + hashes (B16).
	*now = now.Add(RefreshTokenTTL - AccessTokenTTL)
	if _, err := s.Refresh(ctx, tokens.RefreshToken); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("expired refresh = %v, want ErrUnauthorized", err)
	}
	if len(s.mem.sessions) != 0 || len(s.mem.byRefreshHash) != 0 {
		t.Fatalf("expired session leaked: sessions=%d hashes=%d", len(s.mem.sessions), len(s.mem.byRefreshHash))
	}
}

func TestRefreshRotationReuseAndConcurrentRefresh(t *testing.T) {
	ctx := context.Background()
	s, _ := newTestService(t)
	ch, err := s.RequestOTP(ctx, "+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	t1, err := s.VerifyOTP(ctx, ch.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}

	t2, err := s.Refresh(ctx, t1.RefreshToken)
	if err != nil {
		t.Fatal(err)
	}
	if t2.RefreshToken == t1.RefreshToken {
		t.Fatal("refresh token was not rotated")
	}
	// Active session keeps old hashes for reuse detection.
	if len(s.mem.byRefreshHash) != 2 {
		t.Fatalf("active session hashes = %d, want 2", len(s.mem.byRefreshHash))
	}

	// Reusing old refresh token returns ErrUnauthorized and revokes/deletes the entire session.
	if _, err := s.Refresh(ctx, t1.RefreshToken); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("reused refresh = %v, want ErrUnauthorized", err)
	}
	if _, err := s.Refresh(ctx, t2.RefreshToken); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("new refresh still valid after reuse = %v, want ErrUnauthorized", err)
	}
	if _, ok := s.VerifyAccess(ctx, t2.AccessToken); ok {
		t.Fatal("access token still valid after refresh reuse revocation")
	}
	if len(s.mem.sessions) != 0 || len(s.mem.byRefreshHash) != 0 {
		t.Fatalf("revoked session leaked: sessions=%d hashes=%d", len(s.mem.sessions), len(s.mem.byRefreshHash))
	}

	// Concurrent refresh: two requests with the same token -> exactly one succeeds.
	ch2, err := s.RequestOTP(ctx, "+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	t3, err := s.VerifyOTP(ctx, ch2.ID, "123456")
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
			_, errs[i] = s.Refresh(ctx, t3.RefreshToken)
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

func TestLogoutRevokesAndDeletesSessionImmediately(t *testing.T) {
	ctx := context.Background()
	now := time.Unix(1700000000, 0).UTC()
	s := New(Config{
		Phones:    []string{"+66812345678", "+66891234567"},
		OTPCode:   "123456",
		JWTSecret: strings.Repeat("s", 32),
		Now:       func() time.Time { return now },
	})

	// Keep one active session on user 2 while user 1 logs in, refreshes, and logs out multiple times.
	chKeep, err := s.RequestOTP(ctx, "+66891234567")
	if err != nil {
		t.Fatal(err)
	}
	kept1, err := s.VerifyOTP(ctx, chKeep.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}
	kept2, err := s.Refresh(ctx, kept1.RefreshToken)
	if err != nil {
		t.Fatal(err)
	}

	for range 3 {
		ch, err := s.RequestOTP(ctx, "+66812345678")
		if err != nil {
			t.Fatal(err)
		}
		tok1, err := s.VerifyOTP(ctx, ch.ID, "123456")
		if err != nil {
			t.Fatal(err)
		}
		tok2, err := s.Refresh(ctx, tok1.RefreshToken)
		if err != nil {
			t.Fatal(err)
		}
		if err := s.Logout(ctx, tok2.AccessToken); err != nil {
			t.Fatal(err)
		}
		if _, ok := s.VerifyAccess(ctx, tok2.AccessToken); ok {
			t.Fatal("access token still valid after logout")
		}
		if _, err := s.Refresh(ctx, tok2.RefreshToken); !errors.Is(err, ErrUnauthorized) {
			t.Fatalf("refresh after logout = %v, want ErrUnauthorized", err)
		}
	}

	// Only user 2's active session (and its 2 refresh hashes) should remain.
	if len(s.mem.sessions) != 1 || len(s.mem.byRefreshHash) != 2 {
		t.Fatalf("after repeated logout: sessions=%d hashes=%d, want 1 and 2", len(s.mem.sessions), len(s.mem.byRefreshHash))
	}
	// User 2's active session is untouched and still catches reuse of kept1.
	if _, ok := s.VerifyAccess(ctx, kept2.AccessToken); !ok {
		t.Fatal("active session was deleted")
	}
	if _, err := s.Refresh(ctx, kept1.RefreshToken); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("reuse on kept session = %v, want ErrUnauthorized", err)
	}
	if _, ok := s.VerifyAccess(ctx, kept2.AccessToken); ok {
		t.Fatal("kept session stayed active after reuse")
	}
	if len(s.mem.sessions) != 0 || len(s.mem.byRefreshHash) != 0 {
		t.Fatalf("all sessions should be cleaned up: sessions=%d hashes=%d", len(s.mem.sessions), len(s.mem.byRefreshHash))
	}
}

func TestMultiAccountCreationReuseAndConcurrency(t *testing.T) {
	ctx := context.Background()
	mem := NewMemoryStore()
	phoneA, phoneB := "+66810000001", "+66810000002"
	// Pre-register phoneA as the dev owner (matches cmd/api in-memory mode).
	ownerID, err := mem.EnsureUserByPhone(phoneA)
	if err != nil {
		t.Fatal(err)
	}
	if ownerID.Version() != 7 {
		t.Fatalf("ownerID version = %d, want 7", ownerID.Version())
	}

	s := New(Config{
		Phones:    []string{phoneA, phoneB},
		OTPCode:   "123456",
		JWTSecret: strings.Repeat("s", 32),
		Store:     mem,
	})

	// First and second OTP login for phoneA both yield ownerID (UUID v7).
	for i := range 2 {
		ch, err := s.RequestOTP(ctx, phoneA)
		if err != nil {
			t.Fatal(err)
		}
		tok, err := s.VerifyOTP(ctx, ch.ID, "123456")
		if err != nil {
			t.Fatal(err)
		}
		uid, ok := s.VerifyAccess(ctx, tok.AccessToken)
		if !ok || uid != ownerID {
			t.Fatalf("login %d for phoneA = (%v, %v), want (%v, true)", i+1, uid, ok, ownerID)
		}
	}

	// Two concurrent OTP verifications for a brand-new phoneB must create a single UUID v7 account.
	ch1, err := s.RequestOTP(ctx, phoneB)
	if err != nil {
		t.Fatal(err)
	}
	ch2, err := s.RequestOTP(ctx, phoneB)
	if err != nil {
		t.Fatal(err)
	}

	start := make(chan struct{})
	var wg sync.WaitGroup
	ids := make([]uuid.UUID, 2)
	errs := make([]error, 2)
	challenges := []uuid.UUID{ch1.ID, ch2.ID}
	for i := range 2 {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			tok, err := s.VerifyOTP(ctx, challenges[i], "123456")
			if err != nil {
				errs[i] = err
				return
			}
			uid, ok := s.VerifyAccess(ctx, tok.AccessToken)
			if !ok {
				errs[i] = ErrUnauthorized
				return
			}
			ids[i] = uid
		}(i)
	}
	close(start)
	wg.Wait()

	for i, err := range errs {
		if err != nil {
			t.Fatalf("concurrent verify %d failed: %v", i, err)
		}
	}
	if ids[0] != ids[1] || ids[0].Version() != 7 || ids[0] == ownerID {
		t.Fatalf("concurrent phoneB accounts = %v, owner=%v", ids, ownerID)
	}
}
