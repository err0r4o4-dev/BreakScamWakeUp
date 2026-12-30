package auth

import (
	"context"
	"sync"
	"time"

	"github.com/google/uuid"
)

// Store persists users, OTP challenges, sessions, and refresh token hashes.
type Store interface {
	CreateOTPChallenge(ctx context.Context, phone string, matchesAllowed bool, expiresAt time.Time) (uuid.UUID, error)
	ChallengePhoneHash(ctx context.Context, challengeID uuid.UUID) (string, bool, error)
	// VerifyOTPChallenge atomically validates the challenge, increments attempts on failure, or marks it used
	// and creates/loads the user account by phone on success.
	VerifyOTPChallenge(ctx context.Context, challengeID uuid.UUID, now time.Time, maxAttempts int, codeMatches bool) (uuid.UUID, error)
	CreateSession(ctx context.Context, userID uuid.UUID, refreshHash [32]byte, refreshExpiresAt time.Time) (uuid.UUID, error)
	// RotateRefreshToken atomically verifies oldHash belongs to an active session, deletes/revokes the session
	// on reuse or expiry, or stores newHash while keeping oldHash for reuse detection.
	RotateRefreshToken(ctx context.Context, oldHash, newHash [32]byte, now, newExpiresAt time.Time) (sessionID, userID uuid.UUID, err error)
	SessionActive(ctx context.Context, sessionID, userID uuid.UUID, now time.Time) (bool, error)
	RevokeSession(ctx context.Context, sessionID, userID uuid.UUID) error
	Sweep(ctx context.Context, now time.Time) error
}

type memChallenge struct {
	phoneHash    string
	matchesPhone bool
	expiresAt    time.Time
	attempts     int
	used         bool
}

type memSession struct {
	id                 uuid.UUID
	userID             uuid.UUID
	currentRefreshHash [32]byte
	refreshHashes      [][32]byte
	refreshExpiresAt   time.Time
}

// MemoryStore is an in-memory implementation of Store for local development and tests.
type MemoryStore struct {
	mu            sync.Mutex
	usersByPhone  map[string]uuid.UUID
	challenges    map[uuid.UUID]*memChallenge
	sessions      map[uuid.UUID]*memSession
	byRefreshHash map[[32]byte]uuid.UUID
}

// NewMemoryStore creates an empty in-memory auth store.
func NewMemoryStore() *MemoryStore {
	return &MemoryStore{
		usersByPhone:  make(map[string]uuid.UUID),
		challenges:    make(map[uuid.UUID]*memChallenge),
		sessions:      make(map[uuid.UUID]*memSession),
		byRefreshHash: make(map[[32]byte]uuid.UUID),
	}
}

func (m *MemoryStore) EnsureUserByPhone(phone string) (uuid.UUID, error) {
	key := hashPhoneKey(phone)
	m.mu.Lock()
	defer m.mu.Unlock()
	if id, ok := m.usersByPhone[key]; ok {
		return id, nil
	}
	id, err := uuid.NewV7()
	if err != nil {
		return uuid.Nil, err
	}
	m.usersByPhone[key] = id
	return id, nil
}

func (m *MemoryStore) CreateOTPChallenge(_ context.Context, phone string, matchesAllowed bool, expiresAt time.Time) (uuid.UUID, error) {
	id, err := uuid.NewV7()
	if err != nil {
		return uuid.Nil, err
	}
	phoneHash := hashPhoneKey(phone)
	m.mu.Lock()
	defer m.mu.Unlock()
	m.challenges[id] = &memChallenge{
		phoneHash:    phoneHash,
		matchesPhone: matchesAllowed,
		expiresAt:    expiresAt,
	}
	return id, nil
}

func (m *MemoryStore) ChallengePhoneHash(_ context.Context, challengeID uuid.UUID) (string, bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	ch := m.challenges[challengeID]
	if ch == nil {
		return "", false, nil
	}
	return ch.phoneHash, true, nil
}

func (m *MemoryStore) VerifyOTPChallenge(_ context.Context, challengeID uuid.UUID, now time.Time, maxAttempts int, codeMatches bool) (uuid.UUID, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	ch := m.challenges[challengeID]
	if ch == nil || ch.used || !now.Before(ch.expiresAt) || ch.attempts >= maxAttempts {
		return uuid.Nil, ErrInvalidOTP
	}
	if !ch.matchesPhone || !codeMatches {
		ch.attempts++
		return uuid.Nil, ErrInvalidOTP
	}
	ch.used = true
	if id, ok := m.usersByPhone[ch.phoneHash]; ok {
		return id, nil
	}
	id, err := uuid.NewV7()
	if err != nil {
		return uuid.Nil, err
	}
	m.usersByPhone[ch.phoneHash] = id
	return id, nil
}

func (m *MemoryStore) CreateSession(_ context.Context, userID uuid.UUID, refreshHash [32]byte, refreshExpiresAt time.Time) (uuid.UUID, error) {
	sid, err := uuid.NewV7()
	if err != nil {
		return uuid.Nil, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.sessions[sid] = &memSession{
		id:                 sid,
		userID:             userID,
		currentRefreshHash: refreshHash,
		refreshHashes:      [][32]byte{refreshHash},
		refreshExpiresAt:   refreshExpiresAt,
	}
	m.byRefreshHash[refreshHash] = sid
	return sid, nil
}

func (m *MemoryStore) RotateRefreshToken(_ context.Context, oldHash, newHash [32]byte, now, newExpiresAt time.Time) (uuid.UUID, uuid.UUID, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	sid, ok := m.byRefreshHash[oldHash]
	if !ok {
		return uuid.Nil, uuid.Nil, ErrUnauthorized
	}
	sess := m.sessions[sid]
	if sess == nil {
		delete(m.byRefreshHash, oldHash)
		return uuid.Nil, uuid.Nil, ErrUnauthorized
	}
	if oldHash != sess.currentRefreshHash || !now.Before(sess.refreshExpiresAt) {
		m.deleteSessionLocked(sess)
		return uuid.Nil, uuid.Nil, ErrUnauthorized
	}
	sess.currentRefreshHash = newHash
	sess.refreshHashes = append(sess.refreshHashes, newHash)
	sess.refreshExpiresAt = newExpiresAt
	m.byRefreshHash[newHash] = sid
	return sid, sess.userID, nil
}

func (m *MemoryStore) SessionActive(_ context.Context, sessionID, userID uuid.UUID, now time.Time) (bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	sess := m.sessions[sessionID]
	if sess == nil || sess.userID != userID {
		return false, nil
	}
	if !now.Before(sess.refreshExpiresAt) {
		m.deleteSessionLocked(sess)
		return false, nil
	}
	return true, nil
}

func (m *MemoryStore) RevokeSession(_ context.Context, sessionID, userID uuid.UUID) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if sess := m.sessions[sessionID]; sess != nil && sess.userID == userID {
		m.deleteSessionLocked(sess)
	}
	return nil
}

func (m *MemoryStore) Sweep(_ context.Context, now time.Time) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	for k, ch := range m.challenges {
		if !now.Before(ch.expiresAt) || ch.used {
			delete(m.challenges, k)
		}
	}
	for _, sess := range m.sessions {
		if !now.Before(sess.refreshExpiresAt) {
			m.deleteSessionLocked(sess)
		}
	}
	return nil
}

func (m *MemoryStore) deleteSessionLocked(sess *memSession) {
	for _, h := range sess.refreshHashes {
		delete(m.byRefreshHash, h)
	}
	delete(m.sessions, sess.id)
}
