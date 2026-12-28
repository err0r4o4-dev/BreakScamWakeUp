package store

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"time"

	"breakscamwakeup/backend/internal/auth"

	"github.com/redis/go-redis/v9"
)

var _ auth.Limiter = (*RedisStore)(nil)

// slidingWindowScript atomically prunes expired hits, checks count < limit, inserts the hit, and refreshes TTL.
var slidingWindowScript = redis.NewScript(`
local key = KEYS[1]
local now_ms = tonumber(ARGV[1])
local window_ms = tonumber(ARGV[2])
local limit = tonumber(ARGV[3])
local member = ARGV[4]

redis.call("ZREMRANGEBYSCORE", key, "-inf", now_ms - window_ms)
local count = redis.call("ZCARD", key)
if count >= limit then
  return 0
end
redis.call("ZADD", key, now_ms, member)
redis.call("PEXPIRE", key, window_ms)
return 1
`)

// RedisStore implements sliding-window rate limiting and health checks backed by Redis.
// Keys are always hashed so phone numbers and client IPs are never stored in plaintext.
type RedisStore struct {
	client *redis.Client
	now    func() time.Time
}

// OpenRedis connects to Redis and verifies connectivity with PING.
// Errors name REDIS_URL and never include credentials or the URL value.
func OpenRedis(ctx context.Context, redisURL string) (*RedisStore, error) {
	if redisURL == "" {
		return nil, errors.New("REDIS_URL is not set")
	}
	opts, err := redis.ParseURL(redisURL)
	if err != nil {
		return nil, errors.New("invalid REDIS_URL")
	}
	opts.DialTimeout = 5 * time.Second
	opts.ReadTimeout = 3 * time.Second
	opts.WriteTimeout = 3 * time.Second

	client := redis.NewClient(opts)
	if err := client.Ping(ctx).Err(); err != nil {
		_ = client.Close()
		return nil, errors.New("connect to Redis (REDIS_URL)")
	}
	return &RedisStore{client: client, now: time.Now}, nil
}

func (r *RedisStore) Close() error {
	return r.client.Close()
}

func (r *RedisStore) Ready(ctx context.Context) error {
	return r.client.Ping(ctx).Err()
}

// Allow checks and records one hit in the sliding window for (bucket, key).
func (r *RedisStore) Allow(ctx context.Context, bucket, key string, limit int, window time.Duration) (bool, error) {
	if key == "" {
		return true, nil
	}
	sum := sha256.Sum256([]byte(key))
	redisKey := "rl:" + bucket + ":" + hex.EncodeToString(sum[:])

	var nonce [8]byte
	if _, err := rand.Read(nonce[:]); err != nil {
		return false, err
	}
	nowMs := r.now().UnixMilli()
	member := fmt.Sprintf("%d:%x", nowMs, nonce)

	res, err := slidingWindowScript.Run(ctx, r.client, []string{redisKey}, nowMs, window.Milliseconds(), limit, member).Int()
	if err != nil {
		return false, err
	}
	return res == 1, nil
}
