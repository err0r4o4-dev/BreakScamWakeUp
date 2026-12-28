package store

import (
	"bytes"
	"context"
	"errors"
	"os"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"

	"github.com/google/uuid"
)

func testDBURL(t *testing.T) string {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		url = os.Getenv("DATABASE_URL")
	}
	if url == "" {
		t.Skip("TEST_DATABASE_URL / DATABASE_URL not set; skipping PostgreSQL test")
	}
	return url
}

func openTestStore(t *testing.T, url string) *PostgresStore {
	t.Helper()
	ctx := context.Background()
	if err := MigrateUp(ctx, url); err != nil {
		t.Fatalf("MigrateUp: %v", err)
	}
	encKey, _ := ParseHexKey("PHONE_ENC_KEY", strings.Repeat("a1", 32))
	hashKey, _ := ParseHexKey("PHONE_HASH_KEY", strings.Repeat("b2", 32))
	cipher, err := NewPhoneCipher(encKey, hashKey)
	if err != nil {
		t.Fatal(err)
	}
	s, err := Open(ctx, url, cipher)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	t.Cleanup(s.Close)
	return s
}

func resetTables(t *testing.T, s *PostgresStore) {
	t.Helper()
	ctx := context.Background()
	if _, err := s.pool.Exec(ctx, `TRUNCATE trusted_contacts, refresh_tokens, sessions, otp_challenges, users CASCADE`); err != nil {
		t.Fatalf("truncate: %v", err)
	}
}

func TestPostgresAuthContactsIsolationAndPersistence(t *testing.T) {
	url := testDBURL(t)
	s := openTestStore(t, url)
	resetTables(t, s)

	ctx := context.Background()
	now := time.Now().UTC().Truncate(time.Second)
	phoneA, phoneB := "+66811111111", "+66822222222"
	secret := strings.Repeat("s", 32)
	authSvc := auth.New(auth.Config{
		Phones:    []string{phoneA, phoneB},
		OTPCode:   "123456",
		JWTSecret: secret,
		Store:     s,
		Now:       func() time.Time { return now },
	})

	// Concurrent first-time OTP verify for phoneA must create exactly one user.
	chA1, err := authSvc.RequestOTP(ctx, phoneA)
	if err != nil {
		t.Fatal(err)
	}
	chA2, err := authSvc.RequestOTP(ctx, phoneA)
	if err != nil {
		t.Fatal(err)
	}
	start := make(chan struct{})
	var wg sync.WaitGroup
	toks := make([]auth.Tokens, 2)
	errs := make([]error, 2)
	for i, ch := range []auth.Challenge{chA1, chA2} {
		wg.Add(1)
		go func(i int, id uuid.UUID) {
			defer wg.Done()
			<-start
			toks[i], errs[i] = authSvc.VerifyOTP(ctx, id, "123456")
		}(i, ch.ID)
	}
	close(start)
	wg.Wait()
	if errs[0] != nil || errs[1] != nil {
		t.Fatalf("concurrent verify errs = %v", errs)
	}
	uidA1, ok1 := authSvc.VerifyAccess(ctx, toks[0].AccessToken)
	uidA2, ok2 := authSvc.VerifyAccess(ctx, toks[1].AccessToken)
	if !ok1 || !ok2 || uidA1 != uidA2 || uidA1.Version() != 7 {
		t.Fatalf("concurrent user ids = %v (%v), %v (%v)", uidA1, ok1, uidA2, ok2)
	}

	// Sign in User B.
	chB, err := authSvc.RequestOTP(ctx, phoneB)
	if err != nil {
		t.Fatal(err)
	}
	tokB, err := authSvc.VerifyOTP(ctx, chB.ID, "123456")
	if err != nil {
		t.Fatal(err)
	}
	uidB, okB := authSvc.VerifyAccess(ctx, tokB.AccessToken)
	if !okB || uidB == uidA1 || uidB.Version() != 7 {
		t.Fatalf("user B id = %v ok=%v", uidB, okB)
	}

	// Verify phones are encrypted in PostgreSQL (never stored plaintext).
	var rawEnc []byte
	if err := s.pool.QueryRow(ctx, `SELECT phone_enc FROM users WHERE id = $1`, uidA1).Scan(&rawEnc); err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(rawEnc, []byte(phoneA)) {
		t.Fatal("plaintext phone stored in users.phone_enc")
	}

	// Concurrent refresh of the same token: exactly one succeeds.
	start = make(chan struct{})
	refToks := make([]auth.Tokens, 2)
	refErrs := make([]error, 2)
	for i := range 2 {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			refToks[i], refErrs[i] = authSvc.Refresh(ctx, toks[0].RefreshToken)
		}(i)
	}
	close(start)
	wg.Wait()
	okCount := 0
	for _, e := range refErrs {
		if e == nil {
			okCount++
		} else if !errors.Is(e, auth.ErrUnauthorized) {
			t.Fatalf("unexpected concurrent refresh err: %v", e)
		}
	}
	if okCount != 1 {
		t.Fatalf("concurrent refresh okCount = %d, want 1 (errs=%v)", okCount, refErrs)
	}

	// User B refresh rotation + reuse detection revokes whole session.
	tokB2, err := authSvc.Refresh(ctx, tokB.RefreshToken)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := authSvc.Refresh(ctx, tokB.RefreshToken); !errors.Is(err, auth.ErrUnauthorized) {
		t.Fatalf("reused refresh = %v, want ErrUnauthorized", err)
	}
	if _, ok := authSvc.VerifyAccess(ctx, tokB2.AccessToken); ok {
		t.Fatal("User B access token still valid after refresh reuse")
	}

	// User A & User B contacts: isolated per user, same phone allowed for different users.
	cA1, p1, err := s.AddContact(ctx, uidA1, "ลูก", "ลูกสาว", "+66830000001")
	if err != nil || p1 != 1 || cA1.ID.Version() != 7 {
		t.Fatalf("AddContact A1 = %+v p=%d err=%v", cA1, p1, err)
	}
	cA2, p2, err := s.AddContact(ctx, uidA1, "พี่", "พี่ชาย", "+66830000002")
	if err != nil || p2 != 2 {
		t.Fatalf("AddContact A2 = %+v p=%d err=%v", cA2, p2, err)
	}
	if _, _, err := s.AddContact(ctx, uidA1, "ซ้ำ", "เพื่อน", "+66830000001"); !errors.Is(err, calls.ErrDuplicatePhone) {
		t.Fatalf("duplicate contact same user = %v, want ErrDuplicatePhone", err)
	}
	// User B can add the same phone number independently.
	cB1, _, err := s.AddContact(ctx, uidB, "ญาติของ B", "เพื่อน", "+66830000001")
	if err != nil {
		t.Fatalf("AddContact B1 = %v", err)
	}

	// Cross-user update and delete must return ErrNotFound.
	newName := "hacked"
	if _, _, err := s.UpdateContact(ctx, uidB, cA1.ID, &newName, nil, nil); !errors.Is(err, calls.ErrNotFound) {
		t.Fatalf("cross-user update = %v, want ErrNotFound", err)
	}
	if err := s.DeleteContact(ctx, uidB, cA1.ID); !errors.Is(err, calls.ErrNotFound) {
		t.Fatalf("cross-user delete = %v, want ErrNotFound", err)
	}
	if _, err := s.ReorderContacts(ctx, uidB, []uuid.UUID{cA1.ID}); !errors.Is(err, calls.ErrInvalidOrder) {
		t.Fatalf("cross-user reorder = %v, want ErrInvalidOrder", err)
	}

	// Reorder User A's contacts in a transaction.
	reordered, err := s.ReorderContacts(ctx, uidA1, []uuid.UUID{cA2.ID, cA1.ID})
	if err != nil || !slices.Equal([]uuid.UUID{reordered[0].ID, reordered[1].ID}, []uuid.UUID{cA2.ID, cA1.ID}) {
		t.Fatalf("ReorderContacts = %+v, err=%v", reordered, err)
	}

	// Sweep keeps active session's old refresh tokens, removes expired OTP (>24h) and expired sessions.
	tokAActive, err := authSvc.Refresh(ctx, toks[1].RefreshToken)
	if err != nil {
		t.Fatal(err)
	}
	if err := s.Sweep(ctx, now.Add(25*time.Hour)); err != nil {
		t.Fatal(err)
	}
	var otpCount int
	if err := s.pool.QueryRow(ctx, `SELECT count(*) FROM otp_challenges`).Scan(&otpCount); err != nil {
		t.Fatal(err)
	}
	if otpCount != 0 {
		t.Fatalf("expired OTP challenges not cleaned up: %d", otpCount)
	}
	// Old hash of active session MUST still exist so reuse is still detected after Sweep.
	if _, err := authSvc.Refresh(ctx, toks[1].RefreshToken); !errors.Is(err, auth.ErrUnauthorized) {
		t.Fatalf("reuse after sweep = %v, want ErrUnauthorized", err)
	}
	if _, ok := authSvc.VerifyAccess(ctx, tokAActive.AccessToken); ok {
		t.Fatal("active session survived reuse after sweep")
	}

	// Simulate restart: close store, reopen fresh store, verify User A & User B contacts persist.
	s.Close()
	s2 := openTestStore(t, url)
	listA, err := s2.ListContacts(ctx, uidA1)
	if err != nil || len(listA) != 2 || listA[0].ID != cA2.ID || listA[1].ID != cA1.ID || listA[0].Phone != "+66830000002" {
		t.Fatalf("after restart User A contacts = %+v, err=%v", listA, err)
	}
	listB, err := s2.ListContacts(ctx, uidB)
	if err != nil || len(listB) != 1 || listB[0].ID != cB1.ID {
		t.Fatalf("after restart User B contacts = %+v, err=%v", listB, err)
	}

	// Delete first contact of User A and confirm priority compaction.
	if err := s2.DeleteContact(ctx, uidA1, cA2.ID); err != nil {
		t.Fatal(err)
	}
	afterDel, err := s2.ListContacts(ctx, uidA1)
	if err != nil || len(afterDel) != 1 || afterDel[0].ID != cA1.ID {
		t.Fatalf("after delete = %+v, err=%v", afterDel, err)
	}
}
