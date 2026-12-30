// Package auth provides OTP sign-in and session management.
package auth

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
)

const (
	OTPTTL          = 5 * time.Minute
	MaxOTPAttempts  = 5
	AccessTokenTTL  = 15 * time.Minute
	RefreshTokenTTL = 30 * 24 * time.Hour

	authAudience = "breakscamwakeup-auth"
)

var (
	ErrInvalidOTP   = errors.New("invalid or expired otp")
	ErrUnauthorized = errors.New("invalid or expired session")
	ErrRateLimited  = errors.New("too many auth requests")
)

type Config struct {
	// Phone is a single allowed dev phone (kept for compatibility with tests).
	Phone string
	// Phones lists allowed dev phones. If non-empty, takes precedence over Phone.
	Phones    []string
	OTPCode   string
	JWTSecret string
	Store     Store
	Limiter   Limiter
	Now       func() time.Time
}

type Challenge struct {
	ID        uuid.UUID
	ExpiresAt time.Time
}

type Tokens struct {
	AccessToken  string
	RefreshToken string
	ExpiresAt    time.Time
}

// Service manages OTP challenges and refresh-token sessions backed by a Store.
type Service struct {
	phones      []string
	otpCode     string
	jwtSecret   string
	now         func() time.Time
	store       Store
	mem         *MemoryStore
	limiter     Limiter
	otpPhoneLim *rateLimiter
	otpIPLim    *rateLimiter
	verPhoneLim *rateLimiter
	verIPLim    *rateLimiter
}

func New(cfg Config) *Service {
	now := cfg.Now
	if now == nil {
		now = time.Now
	}
	phones := append([]string(nil), cfg.Phones...)
	if len(phones) == 0 && cfg.Phone != "" {
		phones = []string{cfg.Phone}
	}
	st := cfg.Store
	var mem *MemoryStore
	if st == nil {
		mem = NewMemoryStore()
		st = mem
	} else if m, ok := st.(*MemoryStore); ok {
		mem = m
	}
	return &Service{
		phones:      phones,
		otpCode:     cfg.OTPCode,
		jwtSecret:   cfg.JWTSecret,
		now:         now,
		store:       st,
		mem:         mem,
		limiter:     cfg.Limiter,
		otpPhoneLim: newRateLimiter(RateLimitWindow, MaxOTPPerPhone, now),
		otpIPLim:    newRateLimiter(RateLimitWindow, MaxAuthPerIP, now),
		verPhoneLim: newRateLimiter(RateLimitWindow, MaxVerifyPerPhone, now),
		verIPLim:    newRateLimiter(RateLimitWindow, MaxAuthPerIP, now),
	}
}

func (s *Service) allowLimit(ctx context.Context, bucket, key string, limit int, local *rateLimiter) (bool, error) {
	if key == "" {
		return true, nil
	}
	if s.limiter != nil {
		return s.limiter.Allow(ctx, bucket, key, limit, RateLimitWindow)
	}
	return local.allow(key), nil
}

// RequestOTP creates a 5-minute OTP challenge. It responds identically for any phone number.
func (s *Service) RequestOTP(ctx context.Context, phone string, ip ...string) (Challenge, error) {
	clientIP := ""
	if len(ip) > 0 {
		clientIP = ip[0]
	}
	phoneHash := hashPhoneKey(phone)
	ipOK, err := s.allowLimit(ctx, "otp_ip", clientIP, MaxAuthPerIP, s.otpIPLim)
	if err != nil {
		return Challenge{}, err
	}
	if !ipOK {
		return Challenge{}, ErrRateLimited
	}
	phoneOK, err := s.allowLimit(ctx, "otp_phone", phoneHash, MaxOTPPerPhone, s.otpPhoneLim)
	if err != nil {
		return Challenge{}, err
	}
	if !phoneOK {
		return Challenge{}, ErrRateLimited
	}

	now := s.now()
	expiresAt := now.Add(OTPTTL)
	matches := s.matchesAllowedPhone(phone)

	if s.mem != nil {
		_ = s.mem.Sweep(ctx, now)
	}
	id, err := s.store.CreateOTPChallenge(ctx, phone, matches, expiresAt)
	if err != nil {
		return Challenge{}, err
	}
	return Challenge{ID: id, ExpiresAt: expiresAt}, nil
}

// VerifyOTP validates a one-time challenge (max 5 attempts) and issues access and refresh tokens.
func (s *Service) VerifyOTP(ctx context.Context, challengeID uuid.UUID, code string, ip ...string) (Tokens, error) {
	clientIP := ""
	if len(ip) > 0 {
		clientIP = ip[0]
	}
	ipOK, err := s.allowLimit(ctx, "verify_ip", clientIP, MaxAuthPerIP, s.verIPLim)
	if err != nil {
		return Tokens{}, err
	}
	if !ipOK {
		return Tokens{}, ErrRateLimited
	}

	phoneHash, ok, err := s.store.ChallengePhoneHash(ctx, challengeID)
	if err != nil {
		return Tokens{}, err
	}
	if ok {
		phoneOK, err := s.allowLimit(ctx, "verify_phone", phoneHash, MaxVerifyPerPhone, s.verPhoneLim)
		if err != nil {
			return Tokens{}, err
		}
		if !phoneOK {
			return Tokens{}, ErrRateLimited
		}
	}

	now := s.now()
	codeMatches := s.otpCode != "" && subtle.ConstantTimeCompare([]byte(code), []byte(s.otpCode)) == 1
	userID, err := s.store.VerifyOTPChallenge(ctx, challengeID, now, MaxOTPAttempts, codeMatches)
	if err != nil {
		return Tokens{}, err
	}

	refreshToken, hash, err := newRefreshToken()
	if err != nil {
		return Tokens{}, err
	}
	sid, err := s.store.CreateSession(ctx, userID, hash, now.Add(RefreshTokenTTL))
	if err != nil {
		return Tokens{}, err
	}
	return s.signTokens(sid, userID, refreshToken, now)
}

// Refresh rotates the refresh token. Reusing an old refresh token revokes the entire session.
func (s *Service) Refresh(ctx context.Context, refreshToken string) (Tokens, error) {
	oldHash := sha256.Sum256([]byte(refreshToken))
	newRefresh, newHash, err := newRefreshToken()
	if err != nil {
		return Tokens{}, err
	}
	now := s.now()
	sid, userID, err := s.store.RotateRefreshToken(ctx, oldHash, newHash, now, now.Add(RefreshTokenTTL))
	if err != nil {
		return Tokens{}, err
	}
	return s.signTokens(sid, userID, newRefresh, now)
}

// VerifyAccess checks whether token is a valid, unrevoked session access JWT and returns its user ID.
func (s *Service) VerifyAccess(ctx context.Context, token string) (uuid.UUID, bool) {
	sid, userID, ok := s.parseAccess(token)
	if !ok {
		return uuid.Nil, false
	}
	active, err := s.store.SessionActive(ctx, sid, userID, s.now())
	if err != nil || !active {
		return uuid.Nil, false
	}
	return userID, true
}

// Logout revokes and removes the session associated with the given access token, if any.
func (s *Service) Logout(ctx context.Context, token string) error {
	sid, userID, ok := s.parseAccess(token)
	if !ok {
		return nil
	}
	return s.store.RevokeSession(ctx, sid, userID)
}

// Sweep removes expired OTP challenges and expired/revoked sessions.
func (s *Service) Sweep(ctx context.Context) error {
	return s.store.Sweep(ctx, s.now())
}

// UserStore returns the backing store as a UserStore if supported.
func (s *Service) UserStore() UserStore {
	us, _ := s.store.(UserStore)
	return us
}

func (s *Service) matchesAllowedPhone(phone string) bool {
	matched := 0
	for _, allowed := range s.phones {
		if allowed != "" && subtle.ConstantTimeCompare([]byte(phone), []byte(allowed)) == 1 {
			matched = 1
		}
	}
	return matched == 1
}

func (s *Service) parseAccess(token string) (uuid.UUID, uuid.UUID, bool) {
	if s.jwtSecret == "" || token == "" {
		return uuid.Nil, uuid.Nil, false
	}
	var claims jwt.RegisteredClaims
	parsed, err := jwt.ParseWithClaims(token, &claims,
		func(*jwt.Token) (any, error) { return []byte(s.jwtSecret), nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithExpirationRequired(),
		jwt.WithAudience(authAudience),
		jwt.WithTimeFunc(s.now),
	)
	if err != nil || !parsed.Valid {
		return uuid.Nil, uuid.Nil, false
	}
	sid, err := uuid.Parse(claims.ID)
	if err != nil {
		return uuid.Nil, uuid.Nil, false
	}
	userID, err := uuid.Parse(claims.Subject)
	if err != nil {
		return uuid.Nil, uuid.Nil, false
	}
	return sid, userID, true
}

func (s *Service) signTokens(sid, userID uuid.UUID, refreshToken string, now time.Time) (Tokens, error) {
	accessExpiresAt := now.Add(AccessTokenTTL)
	claims := jwt.RegisteredClaims{
		ID:        sid.String(),
		Subject:   userID.String(),
		Audience:  jwt.ClaimStrings{authAudience},
		IssuedAt:  jwt.NewNumericDate(now),
		ExpiresAt: jwt.NewNumericDate(accessExpiresAt),
	}
	accessToken, err := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString([]byte(s.jwtSecret))
	if err != nil {
		return Tokens{}, err
	}
	return Tokens{
		AccessToken:  accessToken,
		RefreshToken: refreshToken,
		ExpiresAt:    accessExpiresAt,
	}, nil
}

func newRefreshToken() (string, [32]byte, error) {
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return "", [32]byte{}, err
	}
	token := base64.RawURLEncoding.EncodeToString(raw)
	return token, sha256.Sum256([]byte(token)), nil
}
