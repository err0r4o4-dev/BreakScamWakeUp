// Package auth provides in-memory OTP sign-in and session management for local development only.
package auth

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
)

const (
	OTPTTL          = 5 * time.Minute
	MaxOTPAttempts  = 5
	AccessTokenTTL  = 15 * time.Minute
	RefreshTokenTTL = 30 * 24 * time.Hour

	authSubject  = "dev-user"
	authAudience = "breakscamwakeup-auth"
)

var (
	ErrInvalidOTP   = errors.New("invalid or expired otp")
	ErrUnauthorized = errors.New("invalid or expired session")
	ErrRateLimited  = errors.New("too many auth requests")
)

type Config struct {
	Phone     string
	OTPCode   string
	JWTSecret string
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

type challenge struct {
	phoneHash    string
	matchesPhone bool
	expiresAt    time.Time
	attempts     int
	used         bool
}

type session struct {
	id                 uuid.UUID
	currentRefreshHash [32]byte
	refreshExpiresAt   time.Time
	revoked            bool
}

// Service manages development OTP challenges and refresh-token sessions in memory.
type Service struct {
	mu            sync.Mutex
	phone         string
	otpCode       string
	jwtSecret     string
	now           func() time.Time
	challenges    map[uuid.UUID]*challenge
	sessions      map[uuid.UUID]*session
	byRefreshHash map[[32]byte]uuid.UUID
	otpPhoneLim   *rateLimiter
	otpIPLim      *rateLimiter
	verPhoneLim   *rateLimiter
	verIPLim      *rateLimiter
}

func New(cfg Config) *Service {
	now := cfg.Now
	if now == nil {
		now = time.Now
	}
	return &Service{
		phone:         cfg.Phone,
		otpCode:       cfg.OTPCode,
		jwtSecret:     cfg.JWTSecret,
		now:           now,
		challenges:    make(map[uuid.UUID]*challenge),
		sessions:      make(map[uuid.UUID]*session),
		byRefreshHash: make(map[[32]byte]uuid.UUID),
		otpPhoneLim:   newRateLimiter(RateLimitWindow, MaxOTPPerPhone, now),
		otpIPLim:      newRateLimiter(RateLimitWindow, MaxAuthPerIP, now),
		verPhoneLim:   newRateLimiter(RateLimitWindow, MaxVerifyPerPhone, now),
		verIPLim:      newRateLimiter(RateLimitWindow, MaxAuthPerIP, now),
	}
}

// RequestOTP creates a 5-minute OTP challenge. It responds identically for any phone number.
func (s *Service) RequestOTP(phone string, ip ...string) (Challenge, error) {
	clientIP := ""
	if len(ip) > 0 {
		clientIP = ip[0]
	}
	phoneHash := hashPhoneKey(phone)
	if !s.otpIPLim.allow(clientIP) || !s.otpPhoneLim.allow(phoneHash) {
		return Challenge{}, ErrRateLimited
	}

	id, err := uuid.NewV7()
	if err != nil {
		return Challenge{}, err
	}
	now := s.now()
	expiresAt := now.Add(OTPTTL)
	matches := s.phone != "" && subtle.ConstantTimeCompare([]byte(phone), []byte(s.phone)) == 1

	s.mu.Lock()
	defer s.mu.Unlock()
	for k, ch := range s.challenges {
		if !now.Before(ch.expiresAt) || ch.used {
			delete(s.challenges, k)
		}
	}
	s.challenges[id] = &challenge{
		phoneHash:    phoneHash,
		matchesPhone: matches,
		expiresAt:    expiresAt,
	}
	return Challenge{ID: id, ExpiresAt: expiresAt}, nil
}

// VerifyOTP validates a one-time challenge (max 5 attempts) and issues access and refresh tokens.
func (s *Service) VerifyOTP(challengeID uuid.UUID, code string, ip ...string) (Tokens, error) {
	clientIP := ""
	if len(ip) > 0 {
		clientIP = ip[0]
	}
	if !s.verIPLim.allow(clientIP) {
		return Tokens{}, ErrRateLimited
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	ch := s.challenges[challengeID]
	if ch != nil && !s.verPhoneLim.allow(ch.phoneHash) {
		return Tokens{}, ErrRateLimited
	}
	now := s.now()
	if ch == nil || ch.used || !now.Before(ch.expiresAt) || ch.attempts >= MaxOTPAttempts {
		return Tokens{}, ErrInvalidOTP
	}
	codeMatches := s.otpCode != "" && subtle.ConstantTimeCompare([]byte(code), []byte(s.otpCode)) == 1
	if !ch.matchesPhone || !codeMatches {
		ch.attempts++
		return Tokens{}, ErrInvalidOTP
	}
	ch.used = true
	return s.issueSessionLocked(now)
}

// Refresh rotates the refresh token. Reusing an old refresh token revokes the entire session.
func (s *Service) Refresh(refreshToken string) (Tokens, error) {
	hash := sha256.Sum256([]byte(refreshToken))

	s.mu.Lock()
	defer s.mu.Unlock()

	sid, ok := s.byRefreshHash[hash]
	if !ok {
		return Tokens{}, ErrUnauthorized
	}
	sess := s.sessions[sid]
	if sess == nil || sess.revoked {
		return Tokens{}, ErrUnauthorized
	}
	if hash != sess.currentRefreshHash {
		sess.revoked = true
		return Tokens{}, ErrUnauthorized
	}
	now := s.now()
	if !now.Before(sess.refreshExpiresAt) {
		sess.revoked = true
		return Tokens{}, ErrUnauthorized
	}
	return s.rotateSessionLocked(sess, now)
}

// VerifyAccess checks whether token is a valid, unrevoked session access JWT.
func (s *Service) VerifyAccess(token string) bool {
	sid, ok := s.parseAccess(token)
	if !ok {
		return false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	sess := s.sessions[sid]
	return sess != nil && !sess.revoked
}

// Logout revokes the session associated with the given access token, if any.
func (s *Service) Logout(token string) {
	sid, ok := s.parseAccess(token)
	if !ok {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if sess := s.sessions[sid]; sess != nil {
		sess.revoked = true
	}
}

func (s *Service) parseAccess(token string) (uuid.UUID, bool) {
	if s.jwtSecret == "" || token == "" {
		return uuid.Nil, false
	}
	var claims jwt.RegisteredClaims
	parsed, err := jwt.ParseWithClaims(token, &claims,
		func(*jwt.Token) (any, error) { return []byte(s.jwtSecret), nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithExpirationRequired(),
		jwt.WithAudience(authAudience),
		jwt.WithSubject(authSubject),
		jwt.WithTimeFunc(s.now),
	)
	if err != nil || !parsed.Valid {
		return uuid.Nil, false
	}
	sid, err := uuid.Parse(claims.ID)
	if err != nil {
		return uuid.Nil, false
	}
	return sid, true
}

func (s *Service) issueSessionLocked(now time.Time) (Tokens, error) {
	sid, err := uuid.NewV7()
	if err != nil {
		return Tokens{}, err
	}
	sess := &session{id: sid}
	tokens, err := s.rotateSessionLocked(sess, now)
	if err != nil {
		return Tokens{}, err
	}
	s.sessions[sid] = sess
	return tokens, nil
}

func (s *Service) rotateSessionLocked(sess *session, now time.Time) (Tokens, error) {
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return Tokens{}, err
	}
	refreshToken := base64.RawURLEncoding.EncodeToString(raw)
	hash := sha256.Sum256([]byte(refreshToken))

	accessExpiresAt := now.Add(AccessTokenTTL)
	claims := jwt.RegisteredClaims{
		ID:        sess.id.String(),
		Subject:   authSubject,
		Audience:  jwt.ClaimStrings{authAudience},
		IssuedAt:  jwt.NewNumericDate(now),
		ExpiresAt: jwt.NewNumericDate(accessExpiresAt),
	}
	accessToken, err := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString([]byte(s.jwtSecret))
	if err != nil {
		return Tokens{}, err
	}

	sess.currentRefreshHash = hash
	sess.refreshExpiresAt = now.Add(RefreshTokenTTL)
	s.byRefreshHash[hash] = sess.id
	return Tokens{
		AccessToken:  accessToken,
		RefreshToken: refreshToken,
		ExpiresAt:    accessExpiresAt,
	}, nil
}
