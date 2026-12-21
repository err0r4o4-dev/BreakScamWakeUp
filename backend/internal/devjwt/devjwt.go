// Package devjwt issues and checks the JWTs used to test the API during development. It is not a sign-in: there
// is no refresh token and no way to revoke one before it expires.
package devjwt

import (
	"errors"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

const (
	subject  = "dev-user"
	audience = "breakscamwakeup-dev"
)

func claims(ttl time.Duration) jwt.RegisteredClaims {
	now := time.Now()
	return jwt.RegisteredClaims{Subject: subject, Audience: jwt.ClaimStrings{audience},
		IssuedAt: jwt.NewNumericDate(now), ExpiresAt: jwt.NewNumericDate(now.Add(ttl))}
}

func Issue(secret string, ttl time.Duration) (string, error) {
	return jwt.NewWithClaims(jwt.SigningMethodHS256, claims(ttl)).SignedString([]byte(secret))
}

func Verify(secret, token string) error {
	if secret == "" {
		return errors.New("JWT is off")
	}
	_, err := jwt.ParseWithClaims(token, &jwt.RegisteredClaims{},
		func(*jwt.Token) (any, error) { return []byte(secret), nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}), jwt.WithExpirationRequired(),
		jwt.WithAudience(audience), jwt.WithSubject(subject))
	return err
}
