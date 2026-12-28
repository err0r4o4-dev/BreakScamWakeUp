package store

import (
	"context"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func testRedisURL(t *testing.T) string {
	t.Helper()
	url := os.Getenv("TEST_REDIS_URL")
	if url == "" {
		url = os.Getenv("REDIS_URL")
	}
	if url == "" {
		t.Skip("TEST_REDIS_URL / REDIS_URL not set; skipping Redis test")
	}
	return url
}

func TestOpenRedisRejectsBadURLWithoutLeaking(t *testing.T) {
	bad := "not-a-redis-url://user:supersecretpass@host"
	_, err := OpenRedis(context.Background(), bad)
	if err == nil || !strings.Contains(err.Error(), "REDIS_URL") || strings.Contains(err.Error(), "supersecretpass") {
		t.Fatalf("OpenRedis bad err = %v", err)
	}
}

func TestRedisRateLimiterSlidingWindowConcurrencyAndPrivacy(t *testing.T) {
	url := testRedisURL(t)
	ctx := context.Background()
	rs, err := OpenRedis(ctx, url)
	if err != nil {
		t.Fatalf("OpenRedis: %v", err)
	}
	t.Cleanup(func() { _ = rs.Close() })

	if err := rs.Ready(ctx); err != nil {
		t.Fatalf("Ready: %v", err)
	}

	// Clean any prior test keys.
	if err := rs.client.FlushDB(ctx).Err(); err != nil {
		t.Fatalf("FlushDB: %v", err)
	}

	now := time.Now().UTC()
	rs.now = func() time.Time { return now }

	window := 10 * time.Second
	phone := "+66899998888"

	// Exact limit enforcement: 3 allowed, 4th blocked.
	for i := range 3 {
		ok, err := rs.Allow(ctx, "otp_phone", phone, 3, window)
		if err != nil || !ok {
			t.Fatalf("hit %d = %v, %v; want true, nil", i+1, ok, err)
		}
	}
	if ok, err := rs.Allow(ctx, "otp_phone", phone, 3, window); err != nil || ok {
		t.Fatalf("4th hit = %v, %v; want false, nil", ok, err)
	}

	// Keys stored in Redis must never contain plaintext phone.
	keys, err := rs.client.Keys(ctx, "*").Result()
	if err != nil {
		t.Fatal(err)
	}
	for _, k := range keys {
		if strings.Contains(k, phone) {
			t.Fatalf("plaintext phone leaked in Redis key: %q", k)
		}
	}

	// Sliding window expires cleanly.
	now = now.Add(window + time.Millisecond)
	if ok, err := rs.Allow(ctx, "otp_phone", phone, 3, window); err != nil || !ok {
		t.Fatalf("after window = %v, %v; want true, nil", ok, err)
	}

	// Concurrency: 20 goroutines racing for limit=5 -> exactly 5 allowed.
	const limit = 5
	start := make(chan struct{})
	var allowed atomic.Int32
	var wg sync.WaitGroup
	for range 20 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			ok, err := rs.Allow(ctx, "otp_ip", "203.0.113.42", limit, window)
			if err != nil {
				t.Errorf("concurrent Allow error: %v", err)
				return
			}
			if ok {
				allowed.Add(1)
			}
		}()
	}
	close(start)
	wg.Wait()
	if got := allowed.Load(); got != limit {
		t.Fatalf("concurrent allowed = %d, want %d", got, limit)
	}
}
