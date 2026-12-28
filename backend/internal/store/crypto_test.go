package store

import (
	"bytes"
	"errors"
	"strings"
	"testing"
)

func TestPhoneCipher(t *testing.T) {
	encHex := strings.Repeat("a1", 32)
	hashHex := strings.Repeat("b2", 32)

	encKey, err := ParseHexKey("PHONE_ENC_KEY", encHex)
	if err != nil {
		t.Fatal(err)
	}
	hashKey, err := ParseHexKey("PHONE_HASH_KEY", hashHex)
	if err != nil {
		t.Fatal(err)
	}

	c, err := NewPhoneCipher(encKey, hashKey)
	if err != nil {
		t.Fatal(err)
	}

	phone := "+66812345678"
	ct1, err := c.Encrypt(phone)
	if err != nil {
		t.Fatal(err)
	}
	ct2, err := c.Encrypt(phone)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Equal(ct1, ct2) {
		t.Fatal("same plaintext produced identical ciphertext (nonce reuse)")
	}
	if bytes.Contains(ct1, []byte(phone)) {
		t.Fatal("ciphertext contains plaintext")
	}

	got, err := c.Decrypt(ct1)
	if err != nil || got != phone {
		t.Fatalf("Decrypt = %q, %v; want %q", got, err, phone)
	}

	// Tampered ciphertext must fail.
	tampered := bytes.Clone(ct1)
	tampered[len(tampered)-1] ^= 0xff
	if _, err := c.Decrypt(tampered); !errors.Is(err, ErrInvalidCiphertext) {
		t.Fatalf("tampered decrypt err = %v, want ErrInvalidCiphertext", err)
	}

	// Deterministic HMAC-SHA-256 lookup hash.
	h1 := c.Hash(phone)
	h2 := c.Hash(phone)
	hOther := c.Hash("+66899999999")
	if len(h1) != 32 || !bytes.Equal(h1, h2) || bytes.Equal(h1, hOther) {
		t.Fatal("unexpected hash result")
	}
}

func TestPhoneCipherRejectsBadKeysWithoutLeaking(t *testing.T) {
	badVal := "not-a-valid-secret-key-value-12345"
	if _, err := ParseHexKey("PHONE_ENC_KEY", badVal); err == nil || !strings.Contains(err.Error(), "PHONE_ENC_KEY") || strings.Contains(err.Error(), badVal) {
		t.Fatalf("ParseHexKey bad err = %v", err)
	}
	if _, err := ParseHexKey("PHONE_ENC_KEY", ""); err == nil || !strings.Contains(err.Error(), "PHONE_ENC_KEY") {
		t.Fatalf("ParseHexKey empty err = %v", err)
	}
	same := bytes.Repeat([]byte{0x42}, KeyBytes)
	if _, err := NewPhoneCipher(same, same); !errors.Is(err, ErrSameKeys) {
		t.Fatalf("same keys err = %v, want ErrSameKeys", err)
	}
	if _, err := NewPhoneCipher(same[:16], same); !errors.Is(err, ErrInvalidKey) {
		t.Fatalf("short key err = %v, want ErrInvalidKey", err)
	}
}
