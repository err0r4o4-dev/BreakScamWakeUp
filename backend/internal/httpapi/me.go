package httpapi

import (
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	devauth "breakscamwakeup/backend/internal/auth"

	"github.com/google/uuid"
)

type userResponse struct {
	ID          uuid.UUID `json:"id"`
	DisplayName *string   `json:"displayName"`
	PhoneMasked string    `json:"phoneMasked"`
	CreatedAt   time.Time `json:"createdAt"`
}

func formatUser(u devauth.User) userResponse {
	return userResponse{
		ID:          u.ID,
		DisplayName: u.DisplayName,
		PhoneMasked: devauth.MaskPhone(u.Phone),
		CreatedAt:   u.CreatedAt.UTC(),
	}
}

func validDisplayName(s string) bool {
	n := utf8.RuneCountInString(s)
	return n >= 1 && n <= 80 && strings.TrimSpace(s) != ""
}

func (a *api) getMe(w http.ResponseWriter, r *http.Request) {
	u, err := a.Users.GetUser(r.Context(), userID(r))
	if err != nil {
		a.problem(w, r, err)
		return
	}
	write(w, http.StatusOK, formatUser(u))
}

func (a *api) updateMe(w http.ResponseWriter, r *http.Request) {
	var in struct {
		DisplayName *string `json:"displayName"`
	}
	if err := decode(w, r, &in); err != nil {
		a.problem(w, r, err)
		return
	}
	if in.DisplayName == nil || !validDisplayName(*in.DisplayName) {
		a.problem(w, r, errInvalid)
		return
	}
	u, err := a.Users.UpdateDisplayName(r.Context(), userID(r), *in.DisplayName)
	if err != nil {
		a.problem(w, r, err)
		return
	}
	write(w, http.StatusOK, formatUser(u))
}
