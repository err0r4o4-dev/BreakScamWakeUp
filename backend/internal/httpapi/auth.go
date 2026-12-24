package httpapi

import (
	"net"
	"net/http"
	"regexp"
	"strings"

	"github.com/google/uuid"
)

var otpCodePattern = regexp.MustCompile(`^[0-9]{6}$`)

func (a *api) requestOTP(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Phone string `json:"phone"`
	}
	if err := decode(w, r, &in); err != nil {
		a.problem(w, r, err)
		return
	}
	if !e164.MatchString(in.Phone) {
		a.problem(w, r, errInvalid)
		return
	}
	ch, err := a.Auth.RequestOTP(in.Phone, clientIP(r))
	if err != nil {
		a.problem(w, r, err)
		return
	}
	write(w, http.StatusAccepted, map[string]any{
		"challengeId": ch.ID,
		"expiresAt":   ch.ExpiresAt.UTC(),
	})
}

func (a *api) verifyOTP(w http.ResponseWriter, r *http.Request) {
	var in struct {
		ChallengeID uuid.UUID `json:"challengeId"`
		Code        string    `json:"code"`
	}
	if err := decode(w, r, &in); err != nil {
		a.problem(w, r, err)
		return
	}
	if in.ChallengeID == uuid.Nil || !otpCodePattern.MatchString(in.Code) {
		a.problem(w, r, errInvalid)
		return
	}
	tokens, err := a.Auth.VerifyOTP(in.ChallengeID, in.Code, clientIP(r))
	if err != nil {
		a.problem(w, r, err)
		return
	}
	write(w, http.StatusOK, map[string]any{
		"accessToken":  tokens.AccessToken,
		"refreshToken": tokens.RefreshToken,
		"expiresAt":    tokens.ExpiresAt.UTC(),
	})
}

func (a *api) refreshSession(w http.ResponseWriter, r *http.Request) {
	var in struct {
		RefreshToken string `json:"refreshToken"`
	}
	if err := decode(w, r, &in); err != nil {
		a.problem(w, r, err)
		return
	}
	if strings.TrimSpace(in.RefreshToken) == "" {
		a.problem(w, r, errInvalid)
		return
	}
	tokens, err := a.Auth.Refresh(in.RefreshToken)
	if err != nil {
		a.problem(w, r, err)
		return
	}
	write(w, http.StatusOK, map[string]any{
		"accessToken":  tokens.AccessToken,
		"refreshToken": tokens.RefreshToken,
		"expiresAt":    tokens.ExpiresAt.UTC(),
	})
}

func (a *api) logout(w http.ResponseWriter, r *http.Request) {
	if token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer "); ok {
		a.Auth.Logout(token)
	}
	w.WriteHeader(http.StatusNoContent)
}

// clientIP returns the peer IP from the TCP connection, never trusting X-Forwarded-For.
func clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}
