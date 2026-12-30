package store

import (
	"context"
	"errors"
	"time"

	"breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

const otpRetention = 24 * time.Hour

var (
	_ auth.Store         = (*PostgresStore)(nil)
	_ auth.UserStore     = (*PostgresStore)(nil)
	_ calls.ContactStore = (*PostgresStore)(nil)
)

// PostgresStore implements auth.Store and calls.ContactStore backed by PostgreSQL 18.
type PostgresStore struct {
	pool   *pgxpool.Pool
	cipher *PhoneCipher
}

// Open connects to PostgreSQL using pgxpool and verifies the connection with a ping.
// Errors never include the database URL or credentials.
func Open(ctx context.Context, databaseURL string, cipher *PhoneCipher) (*PostgresStore, error) {
	if databaseURL == "" {
		return nil, errors.New("DATABASE_URL is not set")
	}
	if cipher == nil {
		return nil, errors.New("phone cipher is required")
	}
	cfg, err := pgxpool.ParseConfig(databaseURL)
	if err != nil {
		return nil, errors.New("invalid DATABASE_URL")
	}
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return nil, errors.New("create database pool")
	}
	if err := pool.Ping(ctx); err != nil {
		pool.Close()
		return nil, errors.New("connect to database")
	}
	return &PostgresStore{pool: pool, cipher: cipher}, nil
}

func (s *PostgresStore) Close() {
	s.pool.Close()
}

func (s *PostgresStore) Ready(ctx context.Context) error {
	return s.pool.Ping(ctx)
}

// EnsureUserByPhone atomically creates or fetches the user for phone.
func (s *PostgresStore) EnsureUserByPhone(ctx context.Context, phone string) (uuid.UUID, error) {
	enc, err := s.cipher.Encrypt(phone)
	if err != nil {
		return uuid.Nil, err
	}
	hash := s.cipher.Hash(phone)
	var id uuid.UUID
	err = s.pool.QueryRow(ctx, `
		WITH inserted AS (
			INSERT INTO users (phone_enc, phone_hash)
			VALUES ($1, $2)
			ON CONFLICT (phone_hash) DO NOTHING
			RETURNING id
		)
		SELECT id FROM inserted
		UNION ALL
		SELECT id FROM users WHERE phone_hash = $2
		LIMIT 1
	`, enc, hash).Scan(&id)
	return id, err
}

// GetUser fetches the account profile for id.
func (s *PostgresStore) GetUser(ctx context.Context, id uuid.UUID) (auth.User, error) {
	var (
		phoneEnc    []byte
		displayName *string
		createdAt   time.Time
	)
	err := s.pool.QueryRow(ctx, `
		SELECT phone_enc, display_name, created_at
		FROM users
		WHERE id = $1
	`, id).Scan(&phoneEnc, &displayName, &createdAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return auth.User{}, auth.ErrUnauthorized
	}
	if err != nil {
		return auth.User{}, err
	}
	phone, err := s.cipher.Decrypt(phoneEnc)
	if err != nil {
		return auth.User{}, err
	}
	return auth.User{
		ID:          id,
		DisplayName: displayName,
		Phone:       phone,
		CreatedAt:   createdAt.UTC(),
	}, nil
}

// UpdateDisplayName updates display_name for id and returns the updated profile.
func (s *PostgresStore) UpdateDisplayName(ctx context.Context, id uuid.UUID, displayName string) (auth.User, error) {
	var (
		phoneEnc  []byte
		savedName *string
		createdAt time.Time
	)
	err := s.pool.QueryRow(ctx, `
		UPDATE users
		SET display_name = $2, updated_at = now()
		WHERE id = $1
		RETURNING phone_enc, display_name, created_at
	`, id, displayName).Scan(&phoneEnc, &savedName, &createdAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return auth.User{}, auth.ErrUnauthorized
	}
	if err != nil {
		return auth.User{}, err
	}
	phone, err := s.cipher.Decrypt(phoneEnc)
	if err != nil {
		return auth.User{}, err
	}
	return auth.User{
		ID:          id,
		DisplayName: savedName,
		Phone:       phone,
		CreatedAt:   createdAt.UTC(),
	}, nil
}

// --- auth.Store ---

func (s *PostgresStore) CreateOTPChallenge(ctx context.Context, phone string, matchesAllowed bool, expiresAt time.Time) (uuid.UUID, error) {
	enc, err := s.cipher.Encrypt(phone)
	if err != nil {
		return uuid.Nil, err
	}
	hash := s.cipher.Hash(phone)
	var id uuid.UUID
	err = s.pool.QueryRow(ctx, `
		INSERT INTO otp_challenges (phone_enc, phone_hash, matches_allowed, expires_at)
		VALUES ($1, $2, $3, $4)
		RETURNING id
	`, enc, hash, matchesAllowed, expiresAt.UTC()).Scan(&id)
	return id, err
}

func (s *PostgresStore) ChallengePhoneHash(ctx context.Context, challengeID uuid.UUID) (string, bool, error) {
	var hash []byte
	err := s.pool.QueryRow(ctx, `SELECT phone_hash FROM otp_challenges WHERE id = $1`, challengeID).Scan(&hash)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", false, nil
	}
	if err != nil {
		return "", false, err
	}
	return string(hash), true, nil
}

func (s *PostgresStore) VerifyOTPChallenge(ctx context.Context, challengeID uuid.UUID, now time.Time, maxAttempts int, codeMatches bool) (uuid.UUID, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return uuid.Nil, err
	}
	defer tx.Rollback(ctx)

	var (
		phoneEnc       []byte
		phoneHash      []byte
		matchesAllowed bool
		attempts       int
		expiresAt      time.Time
		usedAt         *time.Time
	)
	err = tx.QueryRow(ctx, `
		SELECT phone_enc, phone_hash, matches_allowed, attempts, expires_at, used_at
		FROM otp_challenges
		WHERE id = $1
		FOR UPDATE
	`, challengeID).Scan(&phoneEnc, &phoneHash, &matchesAllowed, &attempts, &expiresAt, &usedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, auth.ErrInvalidOTP
	}
	if err != nil {
		return uuid.Nil, err
	}
	if usedAt != nil || !now.Before(expiresAt) || attempts >= maxAttempts {
		return uuid.Nil, auth.ErrInvalidOTP
	}
	if !matchesAllowed || !codeMatches {
		if _, err := tx.Exec(ctx, `UPDATE otp_challenges SET attempts = attempts + 1 WHERE id = $1`, challengeID); err != nil {
			return uuid.Nil, err
		}
		if err := tx.Commit(ctx); err != nil {
			return uuid.Nil, err
		}
		return uuid.Nil, auth.ErrInvalidOTP
	}

	if _, err := tx.Exec(ctx, `UPDATE otp_challenges SET used_at = $2 WHERE id = $1`, challengeID, now.UTC()); err != nil {
		return uuid.Nil, err
	}
	var userID uuid.UUID
	err = tx.QueryRow(ctx, `
		WITH inserted AS (
			INSERT INTO users (phone_enc, phone_hash)
			VALUES ($1, $2)
			ON CONFLICT (phone_hash) DO NOTHING
			RETURNING id
		)
		SELECT id FROM inserted
		UNION ALL
		SELECT id FROM users WHERE phone_hash = $2
		LIMIT 1
	`, phoneEnc, phoneHash).Scan(&userID)
	if err != nil {
		return uuid.Nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return uuid.Nil, err
	}
	return userID, nil
}

func (s *PostgresStore) CreateSession(ctx context.Context, userID uuid.UUID, refreshHash [32]byte, refreshExpiresAt time.Time) (uuid.UUID, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return uuid.Nil, err
	}
	defer tx.Rollback(ctx)

	var sid uuid.UUID
	if err := tx.QueryRow(ctx, `
		INSERT INTO sessions (user_id, expires_at)
		VALUES ($1, $2)
		RETURNING id
	`, userID, refreshExpiresAt.UTC()).Scan(&sid); err != nil {
		return uuid.Nil, err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO refresh_tokens (session_id, token_hash, expires_at)
		VALUES ($1, $2, $3)
	`, sid, refreshHash[:], refreshExpiresAt.UTC()); err != nil {
		return uuid.Nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return uuid.Nil, err
	}
	return sid, nil
}

func (s *PostgresStore) RotateRefreshToken(ctx context.Context, oldHash, newHash [32]byte, now, newExpiresAt time.Time) (uuid.UUID, uuid.UUID, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return uuid.Nil, uuid.Nil, err
	}
	defer tx.Rollback(ctx)

	var (
		rtID      uuid.UUID
		sessionID uuid.UUID
	)
	err = tx.QueryRow(ctx, `
		SELECT id, session_id
		FROM refresh_tokens
		WHERE token_hash = $1
	`, oldHash[:]).Scan(&rtID, &sessionID)
	if errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, uuid.Nil, auth.ErrUnauthorized
	}
	if err != nil {
		return uuid.Nil, uuid.Nil, err
	}

	// Lock the session first so concurrent refreshes of the same session serialize cleanly.
	var (
		userID        uuid.UUID
		sessExpiresAt time.Time
		revokedAt     *time.Time
	)
	err = tx.QueryRow(ctx, `
		SELECT user_id, expires_at, revoked_at
		FROM sessions
		WHERE id = $1
		FOR UPDATE
	`, sessionID).Scan(&userID, &sessExpiresAt, &revokedAt)
	if errors.Is(err, pgx.ErrNoRows) || revokedAt != nil {
		return uuid.Nil, uuid.Nil, auth.ErrUnauthorized
	}
	if err != nil {
		return uuid.Nil, uuid.Nil, err
	}

	// Re-read token state after acquiring the session lock.
	var (
		replacedAt  *time.Time
		rtExpiresAt time.Time
	)
	err = tx.QueryRow(ctx, `
		SELECT replaced_at, expires_at
		FROM refresh_tokens
		WHERE id = $1
	`, rtID).Scan(&replacedAt, &rtExpiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, uuid.Nil, auth.ErrUnauthorized
	}
	if err != nil {
		return uuid.Nil, uuid.Nil, err
	}

	// Reusing an old refresh token or presenting an expired one revokes and removes the whole session.
	if replacedAt != nil || !now.Before(rtExpiresAt) || !now.Before(sessExpiresAt) {
		if _, err := tx.Exec(ctx, `DELETE FROM sessions WHERE id = $1`, sessionID); err != nil {
			return uuid.Nil, uuid.Nil, err
		}
		if err := tx.Commit(ctx); err != nil {
			return uuid.Nil, uuid.Nil, err
		}
		return uuid.Nil, uuid.Nil, auth.ErrUnauthorized
	}

	if _, err := tx.Exec(ctx, `UPDATE refresh_tokens SET replaced_at = $2 WHERE id = $1`, rtID, now.UTC()); err != nil {
		return uuid.Nil, uuid.Nil, err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO refresh_tokens (session_id, token_hash, expires_at)
		VALUES ($1, $2, $3)
	`, sessionID, newHash[:], newExpiresAt.UTC()); err != nil {
		return uuid.Nil, uuid.Nil, err
	}
	if _, err := tx.Exec(ctx, `UPDATE sessions SET expires_at = $2 WHERE id = $1`, sessionID, newExpiresAt.UTC()); err != nil {
		return uuid.Nil, uuid.Nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return uuid.Nil, uuid.Nil, err
	}
	return sessionID, userID, nil
}

func (s *PostgresStore) SessionActive(ctx context.Context, sessionID, userID uuid.UUID, now time.Time) (bool, error) {
	var active bool
	err := s.pool.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1 FROM sessions
			WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL AND expires_at > $3
		)
	`, sessionID, userID, now.UTC()).Scan(&active)
	return active, err
}

func (s *PostgresStore) RevokeSession(ctx context.Context, sessionID, userID uuid.UUID) error {
	_, err := s.pool.Exec(ctx, `DELETE FROM sessions WHERE id = $1 AND user_id = $2`, sessionID, userID)
	return err
}

func (s *PostgresStore) Sweep(ctx context.Context, now time.Time) error {
	otpCutoff := now.UTC().Add(-otpRetention)
	if _, err := s.pool.Exec(ctx, `DELETE FROM otp_challenges WHERE expires_at <= $1`, otpCutoff); err != nil {
		return err
	}
	// Cascade removes refresh_tokens of deleted sessions, while active sessions keep all their refresh_tokens.
	if _, err := s.pool.Exec(ctx, `DELETE FROM sessions WHERE revoked_at IS NOT NULL OR expires_at <= $1`, now.UTC()); err != nil {
		return err
	}
	return nil
}

// --- calls.ContactStore ---

func (s *PostgresStore) ListContacts(ctx context.Context, user uuid.UUID) ([]calls.Contact, error) {
	rows, err := s.pool.Query(ctx, `
		SELECT id, name, relationship, phone_enc
		FROM trusted_contacts
		WHERE user_id = $1
		ORDER BY priority ASC
	`, user)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	out := []calls.Contact{}
	for rows.Next() {
		var (
			c        calls.Contact
			phoneEnc []byte
		)
		if err := rows.Scan(&c.ID, &c.Name, &c.Relationship, &phoneEnc); err != nil {
			return nil, err
		}
		phone, err := s.cipher.Decrypt(phoneEnc)
		if err != nil {
			return nil, err
		}
		c.Phone = phone
		out = append(out, c)
	}
	return out, rows.Err()
}

func (s *PostgresStore) AddContact(ctx context.Context, user uuid.UUID, name, relationship, phone string) (calls.Contact, int, error) {
	enc, err := s.cipher.Encrypt(phone)
	if err != nil {
		return calls.Contact{}, 0, err
	}
	hash := s.cipher.Hash(phone)

	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return calls.Contact{}, 0, err
	}
	defer tx.Rollback(ctx)

	if err := lockUser(ctx, tx, user); err != nil {
		return calls.Contact{}, 0, err
	}

	var priority int
	if err := tx.QueryRow(ctx, `
		SELECT COALESCE(MAX(priority), 0) + 1
		FROM trusted_contacts
		WHERE user_id = $1
	`, user).Scan(&priority); err != nil {
		return calls.Contact{}, 0, err
	}

	var id uuid.UUID
	err = tx.QueryRow(ctx, `
		INSERT INTO trusted_contacts (user_id, name, relationship, phone_enc, phone_hash, priority)
		VALUES ($1, $2, $3, $4, $5, $6)
		RETURNING id
	`, user, name, relationship, enc, hash, priority).Scan(&id)
	if isUniqueViolation(err) {
		return calls.Contact{}, 0, calls.ErrDuplicatePhone
	}
	if err != nil {
		return calls.Contact{}, 0, err
	}
	if err := tx.Commit(ctx); err != nil {
		return calls.Contact{}, 0, err
	}
	return calls.Contact{ID: id, Name: name, Relationship: relationship, Phone: phone}, priority, nil
}

func (s *PostgresStore) UpdateContact(ctx context.Context, user, id uuid.UUID, name, relationship, phone *string) (calls.Contact, int, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return calls.Contact{}, 0, err
	}
	defer tx.Rollback(ctx)

	if err := lockUser(ctx, tx, user); err != nil {
		return calls.Contact{}, 0, err
	}

	var (
		curName, curRel string
		curEnc, curHash []byte
		priority        int
	)
	err = tx.QueryRow(ctx, `
		SELECT name, relationship, phone_enc, phone_hash, priority
		FROM trusted_contacts
		WHERE user_id = $1 AND id = $2
		FOR UPDATE
	`, user, id).Scan(&curName, &curRel, &curEnc, &curHash, &priority)
	if errors.Is(err, pgx.ErrNoRows) {
		return calls.Contact{}, 0, calls.ErrNotFound
	}
	if err != nil {
		return calls.Contact{}, 0, err
	}

	curPhone, err := s.cipher.Decrypt(curEnc)
	if err != nil {
		return calls.Contact{}, 0, err
	}
	if name != nil {
		curName = *name
	}
	if relationship != nil {
		curRel = *relationship
	}
	if phone != nil {
		curPhone = *phone
		curEnc, err = s.cipher.Encrypt(*phone)
		if err != nil {
			return calls.Contact{}, 0, err
		}
		curHash = s.cipher.Hash(*phone)
	}

	_, err = tx.Exec(ctx, `
		UPDATE trusted_contacts
		SET name = $3, relationship = $4, phone_enc = $5, phone_hash = $6
		WHERE user_id = $1 AND id = $2
	`, user, id, curName, curRel, curEnc, curHash)
	if isUniqueViolation(err) {
		return calls.Contact{}, 0, calls.ErrDuplicatePhone
	}
	if err != nil {
		return calls.Contact{}, 0, err
	}
	if err := tx.Commit(ctx); err != nil {
		return calls.Contact{}, 0, err
	}
	return calls.Contact{ID: id, Name: curName, Relationship: curRel, Phone: curPhone}, priority, nil
}

func (s *PostgresStore) DeleteContact(ctx context.Context, user, id uuid.UUID) error {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)

	if err := lockUser(ctx, tx, user); err != nil {
		return err
	}

	var deletedPriority int
	err = tx.QueryRow(ctx, `
		DELETE FROM trusted_contacts
		WHERE user_id = $1 AND id = $2
		RETURNING priority
	`, user, id).Scan(&deletedPriority)
	if errors.Is(err, pgx.ErrNoRows) {
		return calls.ErrNotFound
	}
	if err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		UPDATE trusted_contacts
		SET priority = priority - 1
		WHERE user_id = $1 AND priority > $2
	`, user, deletedPriority); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

func (s *PostgresStore) ReorderContacts(ctx context.Context, user uuid.UUID, ids []uuid.UUID) ([]calls.Contact, error) {
	if len(ids) == 0 {
		return nil, calls.ErrInvalidOrder
	}
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)

	if err := lockUser(ctx, tx, user); err != nil {
		return nil, err
	}

	rows, err := tx.Query(ctx, `
		SELECT id, name, relationship, phone_enc
		FROM trusted_contacts
		WHERE user_id = $1
		FOR UPDATE
	`, user)
	if err != nil {
		return nil, err
	}
	byID := map[uuid.UUID]calls.Contact{}
	for rows.Next() {
		var (
			c        calls.Contact
			phoneEnc []byte
		)
		if err := rows.Scan(&c.ID, &c.Name, &c.Relationship, &phoneEnc); err != nil {
			rows.Close()
			return nil, err
		}
		phone, err := s.cipher.Decrypt(phoneEnc)
		if err != nil {
			rows.Close()
			return nil, err
		}
		c.Phone = phone
		byID[c.ID] = c
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return nil, err
	}
	rows.Close()

	if len(ids) != len(byID) {
		return nil, calls.ErrInvalidOrder
	}
	seen := make(map[uuid.UUID]bool, len(ids))
	ordered := make([]calls.Contact, 0, len(ids))
	for i, cid := range ids {
		c, ok := byID[cid]
		if !ok || seen[cid] {
			return nil, calls.ErrInvalidOrder
		}
		seen[cid] = true
		if _, err := tx.Exec(ctx, `
			UPDATE trusted_contacts
			SET priority = $1
			WHERE user_id = $2 AND id = $3
		`, i+1, user, cid); err != nil {
			return nil, err
		}
		ordered = append(ordered, c)
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	return ordered, nil
}

func lockUser(ctx context.Context, tx pgx.Tx, user uuid.UUID) error {
	var id uuid.UUID
	err := tx.QueryRow(ctx, `SELECT id FROM users WHERE id = $1 FOR UPDATE`, user).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return calls.ErrNotFound
	}
	return err
}

func isUniqueViolation(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == "23505"
}
