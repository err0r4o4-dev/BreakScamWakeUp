-- +goose Up
-- Accounts, OTP challenges, sessions, refresh tokens, and trusted contacts (docs/DATABASE.md, ADR-0006).
-- Call state and audio never enter the database (ADR-0004).

CREATE TABLE users (
    id uuid PRIMARY KEY DEFAULT uuidv7(),
    phone_enc bytea NOT NULL,
    phone_hash bytea NOT NULL UNIQUE,
    display_name text,
    status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'deleting')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE otp_challenges (
    id uuid PRIMARY KEY DEFAULT uuidv7(),
    phone_enc bytea NOT NULL,
    phone_hash bytea NOT NULL,
    matches_allowed boolean NOT NULL DEFAULT false,
    attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    expires_at timestamptz NOT NULL,
    used_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX otp_challenges_expires_at_idx ON otp_challenges (expires_at);

CREATE TABLE sessions (
    id uuid PRIMARY KEY DEFAULT uuidv7(),
    user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    device_id uuid,
    expires_at timestamptz NOT NULL,
    revoked_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX sessions_user_id_idx ON sessions (user_id);
CREATE INDEX sessions_expires_at_idx ON sessions (expires_at);

CREATE TABLE refresh_tokens (
    id uuid PRIMARY KEY DEFAULT uuidv7(),
    session_id uuid NOT NULL REFERENCES sessions (id) ON DELETE CASCADE,
    token_hash bytea NOT NULL UNIQUE,
    replaced_at timestamptz,
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX refresh_tokens_session_id_idx ON refresh_tokens (session_id);

CREATE TABLE trusted_contacts (
    id uuid PRIMARY KEY DEFAULT uuidv7(),
    user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    name text NOT NULL,
    relationship text NOT NULL,
    phone_enc bytea NOT NULL,
    phone_hash bytea NOT NULL,
    priority integer NOT NULL CHECK (priority >= 1),
    tested_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, phone_hash),
    UNIQUE (user_id, priority) DEFERRABLE INITIALLY DEFERRED
);

-- +goose Down
DROP TABLE IF EXISTS trusted_contacts;
DROP TABLE IF EXISTS refresh_tokens;
DROP TABLE IF EXISTS sessions;
DROP TABLE IF EXISTS otp_challenges;
DROP TABLE IF EXISTS users;
