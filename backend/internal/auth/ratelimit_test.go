package auth

import (
	"context"
	"errors"
	"fmt"
	"testing"
)

func TestOTPRateLimitByPhoneAndExpiryAndParity(t *testing.T) {
	ctx := context.Background()
	s, now := newTestService(t)

	// Both configured phone and unknown phone get identical rate limit behavior.
	for _, phone := range []string{"+66812345678", "+66899999999"} {
		for i := range MaxOTPPerPhone {
			if _, err := s.RequestOTP(ctx, phone, fmt.Sprintf("10.0.0.%d", i+1)); err != nil {
				t.Fatalf("phone %s request %d = %v", phone, i+1, err)
			}
		}
		if _, err := s.RequestOTP(ctx, phone, "10.0.0.99"); !errors.Is(err, ErrRateLimited) {
			t.Fatalf("phone %s request 4 = %v, want ErrRateLimited", phone, err)
		}
	}

	// After 15 minutes, both work again and old entries are pruned.
	*now = now.Add(RateLimitWindow)
	for _, phone := range []string{"+66812345678", "+66899999999"} {
		if _, err := s.RequestOTP(ctx, phone, "10.0.1.1"); err != nil {
			t.Fatalf("phone %s after window = %v", phone, err)
		}
	}
	if got := s.otpPhoneLim.len(); got != 2 {
		t.Fatalf("otpPhoneLim.len() = %d, want 2 (expired entries not pruned)", got)
	}
	if got := s.otpIPLim.len(); got != 1 {
		t.Fatalf("otpIPLim.len() = %d, want 1 (expired IP entries not pruned)", got)
	}
}

func TestOTPRateLimitByIP(t *testing.T) {
	ctx := context.Background()
	s, now := newTestService(t)
	ip := "192.0.2.10"

	for i := range MaxAuthPerIP {
		phone := fmt.Sprintf("+668100000%02d", i)
		if _, err := s.RequestOTP(ctx, phone, ip); err != nil {
			t.Fatalf("ip request %d = %v", i+1, err)
		}
	}
	if _, err := s.RequestOTP(ctx, "+66819999999", ip); !errors.Is(err, ErrRateLimited) {
		t.Fatalf("11th request from same IP = %v, want ErrRateLimited", err)
	}

	// Another IP is unaffected.
	if _, err := s.RequestOTP(ctx, "+66819999999", "192.0.2.11"); err != nil {
		t.Fatalf("other IP = %v", err)
	}

	// After 15 minutes, the first IP works again.
	*now = now.Add(RateLimitWindow)
	if _, err := s.RequestOTP(ctx, "+66819999999", ip); err != nil {
		t.Fatalf("ip after window = %v", err)
	}
}

func TestVerifyRateLimitByPhoneAndIP(t *testing.T) {
	ctx := context.Background()
	s, _ := newTestService(t)

	// Per-phone verify limit applies equally to configured and unknown phone.
	for _, phone := range []string{"+66812345678", "+66899999999"} {
		ch, err := s.RequestOTP(ctx, phone, "10.1.0.1")
		if err != nil {
			t.Fatal(err)
		}
		for i := range MaxVerifyPerPhone {
			if _, err := s.VerifyOTP(ctx, ch.ID, "000000", fmt.Sprintf("10.1.1.%d", i+1)); !errors.Is(err, ErrInvalidOTP) {
				t.Fatalf("verify %d = %v, want ErrInvalidOTP", i+1, err)
			}
		}
		if _, err := s.VerifyOTP(ctx, ch.ID, "123456", "10.1.1.99"); !errors.Is(err, ErrRateLimited) {
			t.Fatalf("verify 6 for %s = %v, want ErrRateLimited", phone, err)
		}
	}

	// Per-IP verify limit (using different phones so phone limit is not hit).
	s2, _ := newTestService(t)
	ip := "192.0.2.50"
	for i := range MaxAuthPerIP {
		ch, err := s2.RequestOTP(ctx, fmt.Sprintf("+668300000%02d", i), fmt.Sprintf("10.2.0.%d", i+1))
		if err != nil {
			t.Fatal(err)
		}
		if _, err := s2.VerifyOTP(ctx, ch.ID, "000000", ip); !errors.Is(err, ErrInvalidOTP) {
			t.Fatalf("ip verify %d = %v, want ErrInvalidOTP", i+1, err)
		}
	}
	chLast, err := s2.RequestOTP(ctx, "+66839999999", "10.2.0.99")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s2.VerifyOTP(ctx, chLast.ID, "000000", ip); !errors.Is(err, ErrRateLimited) {
		t.Fatalf("11th verify from same IP = %v, want ErrRateLimited", err)
	}
}
