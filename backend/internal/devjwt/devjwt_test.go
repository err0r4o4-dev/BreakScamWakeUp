package devjwt

import (
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

var secret = strings.Repeat("s", 32)

func TestIssuedTokenVerifies(t *testing.T) {
	token, err := Issue(secret, time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	if err := Verify(secret, token); err != nil {
		t.Fatal(err)
	}
}

func TestRejects(t *testing.T) {
	sign := func(method jwt.SigningMethod, key any, change func(*jwt.RegisteredClaims)) string {
		c := claims(time.Minute)
		change(&c)
		token, err := jwt.NewWithClaims(method, c).SignedString(key)
		if err != nil {
			t.Fatal(err)
		}
		return token
	}
	same := func(*jwt.RegisteredClaims) {}
	good := sign(jwt.SigningMethodHS256, []byte(secret), same)
	for name, token := range map[string]string{
		"empty":        "",
		"not a jwt":    secret,
		"other secret": sign(jwt.SigningMethodHS256, []byte(strings.Repeat("o", 32)), same),
		"unsigned":     sign(jwt.SigningMethodNone, jwt.UnsafeAllowNoneSignatureType, same),
		"other method": sign(jwt.SigningMethodHS512, []byte(secret), same),
		"expired": sign(jwt.SigningMethodHS256, []byte(secret), func(c *jwt.RegisteredClaims) {
			c.ExpiresAt = jwt.NewNumericDate(time.Now().Add(-time.Second))
		}),
		"never expires": sign(jwt.SigningMethodHS256, []byte(secret), func(c *jwt.RegisteredClaims) { c.ExpiresAt = nil }),
		"other audience": sign(jwt.SigningMethodHS256, []byte(secret), func(c *jwt.RegisteredClaims) {
			c.Audience = jwt.ClaimStrings{"other"}
		}),
		"other subject": sign(jwt.SigningMethodHS256, []byte(secret), func(c *jwt.RegisteredClaims) { c.Subject = "other" }),
	} {
		if Verify(secret, token) == nil {
			t.Error("accepted", name)
		}
	}
	if Verify("", good) == nil {
		t.Error("accepted without a secret")
	}
}
