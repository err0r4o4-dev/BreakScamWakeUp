// Package store persists accounts, sessions, and trusted contacts in PostgreSQL 18.
// Call state and audio never enter this package (docs/adr/0004 and docs/adr/0006).
package store

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
)

const KeyBytes = 32

var (
	ErrInvalidKey        = errors.New("invalid encryption key")
	ErrSameKeys          = errors.New("encryption key and hash key must differ")
	ErrInvalidCiphertext = errors.New("invalid ciphertext")
)

// PhoneCipher encrypts phone numbers with AES-256-GCM and derives lookup hashes with HMAC-SHA-256.
type PhoneCipher struct {
	aead    cipher.AEAD
	hashKey []byte
}

// ParseHexKey parses a 32-byte key encoded as 64 hex characters.
// Errors name the variable and never include its value.
func ParseHexKey(name, raw string) ([]byte, error) {
	if raw == "" {
		return nil, fmt.Errorf("%s is not set", name)
	}
	b, err := hex.DecodeString(raw)
	if err != nil || len(b) != KeyBytes {
		return nil, fmt.Errorf("%s must be 64 hex characters (32 bytes)", name)
	}
	return b, nil
}

// NewPhoneCipher validates that both keys are 32 bytes and distinct.
func NewPhoneCipher(encKey, hashKey []byte) (*PhoneCipher, error) {
	if len(encKey) != KeyBytes || len(hashKey) != KeyBytes {
		return nil, ErrInvalidKey
	}
	if bytes.Equal(encKey, hashKey) {
		return nil, ErrSameKeys
	}
	block, err := aes.NewCipher(encKey)
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	hk := make([]byte, len(hashKey))
	copy(hk, hashKey)
	return &PhoneCipher{aead: aead, hashKey: hk}, nil
}

// Encrypt encrypts plaintext using AES-256-GCM with a random nonce prepended.
func (c *PhoneCipher) Encrypt(plaintext string) ([]byte, error) {
	nonce := make([]byte, c.aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	return c.aead.Seal(nonce, nonce, []byte(plaintext), nil), nil
}

// Decrypt decrypts a blob produced by Encrypt.
func (c *PhoneCipher) Decrypt(blob []byte) (string, error) {
	ns := c.aead.NonceSize()
	if len(blob) < ns+c.aead.Overhead() {
		return "", ErrInvalidCiphertext
	}
	plain, err := c.aead.Open(nil, blob[:ns], blob[ns:], nil)
	if err != nil {
		return "", ErrInvalidCiphertext
	}
	return string(plain), nil
}

// Hash returns the 32-byte HMAC-SHA-256 of phone for indexed lookup.
func (c *PhoneCipher) Hash(phone string) []byte {
	mac := hmac.New(sha256.New, c.hashKey)
	mac.Write([]byte(phone))
	return mac.Sum(nil)
}
