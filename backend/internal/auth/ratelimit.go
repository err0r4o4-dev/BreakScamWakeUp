package auth

import (
	"context"
	"crypto/sha256"
	"sync"
	"time"
)

const (
	RateLimitWindow   = 15 * time.Minute
	MaxOTPPerPhone    = 3
	MaxVerifyPerPhone = 10
	MaxAuthPerIP      = 10
)

// Limiter enforces sliding-window rate limits per bucket and key (in-memory or Redis).
type Limiter interface {
	Allow(ctx context.Context, bucket, key string, limit int, window time.Duration) (bool, error)
}

type rateLimiter struct {
	mu      sync.Mutex
	window  time.Duration
	maxHits int
	now     func() time.Time
	hits    map[string][]time.Time
}

func newRateLimiter(window time.Duration, maxHits int, now func() time.Time) *rateLimiter {
	return &rateLimiter{
		window:  window,
		maxHits: maxHits,
		now:     now,
		hits:    make(map[string][]time.Time),
	}
}

func (l *rateLimiter) allow(key string) bool {
	if key == "" {
		return true
	}
	l.mu.Lock()
	defer l.mu.Unlock()

	now := l.now()
	cutoff := now.Add(-l.window)

	// Prune expired entries across all keys so memory cannot grow unboundedly.
	for k, ts := range l.hits {
		kept := pruneBefore(ts, cutoff)
		if len(kept) == 0 {
			delete(l.hits, k)
		} else {
			l.hits[k] = kept
		}
	}

	ts := l.hits[key]
	if len(ts) >= l.maxHits {
		return false
	}
	l.hits[key] = append(ts, now)
	return true
}

func (l *rateLimiter) len() int {
	l.mu.Lock()
	defer l.mu.Unlock()
	return len(l.hits)
}

func pruneBefore(ts []time.Time, cutoff time.Time) []time.Time {
	i := 0
	for i < len(ts) && !ts[i].After(cutoff) {
		i++
	}
	if i == 0 {
		return ts
	}
	if i == len(ts) {
		return nil
	}
	return append([]time.Time(nil), ts[i:]...)
}

func hashPhoneKey(phone string) string {
	sum := sha256.Sum256([]byte(phone))
	return string(sum[:])
}
