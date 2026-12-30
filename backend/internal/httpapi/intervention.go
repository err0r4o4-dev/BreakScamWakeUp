package httpapi

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"net/http"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	devauth "breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"

	"github.com/google/uuid"
)

var e164 = regexp.MustCompile(`^\+[1-9][0-9]{7,14}$`)

func validContactText(s string) bool {
	n := utf8.RuneCountInString(s)
	return n >= 1 && n <= 80 && strings.TrimSpace(s) != ""
}

func contactResponse(c calls.Contact, priority int) map[string]any {
	return map[string]any{
		"id":           c.ID,
		"name":         c.Name,
		"relationship": c.Relationship,
		"phone":        c.Phone,
		"priority":     priority,
		"testedAt":     nil,
	}
}

func contactListResponse(contacts []calls.Contact) []map[string]any {
	items := []map[string]any{}
	for i, c := range contacts {
		items = append(items, contactResponse(c, i+1))
	}
	return items
}

func (a *api) contacts(w http.ResponseWriter, r *http.Request) {
	contacts, err := a.Calls.Contacts(r.Context(), userID(r))
	if err != nil {
		a.problem(w, r, err)
		return
	}
	write(w, http.StatusOK, contactListResponse(contacts))
}

func (a *api) isOwnPhone(ctx context.Context, uid uuid.UUID, phone string) (bool, error) {
	if a.Users == nil {
		return false, nil
	}
	u, err := a.Users.GetUser(ctx, uid)
	if err != nil {
		if errors.Is(err, devauth.ErrUnauthorized) {
			return false, nil
		}
		return false, err
	}
	return u.Phone != "" && subtle.ConstantTimeCompare([]byte(u.Phone), []byte(phone)) == 1, nil
}

func (a *api) createContact(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Name         string `json:"name"`
		Relationship string `json:"relationship"`
		Phone        string `json:"phone"`
	}
	if err := decode(w, r, &in); err != nil {
		a.problem(w, r, err)
		return
	}
	if !validContactText(in.Name) || !validContactText(in.Relationship) || !e164.MatchString(in.Phone) {
		a.problem(w, r, errInvalid)
		return
	}
	if own, err := a.isOwnPhone(r.Context(), userID(r), in.Phone); err != nil {
		a.problem(w, r, err)
		return
	} else if own {
		a.problem(w, r, errOwnPhone)
		return
	}
	c, priority, err := a.Calls.AddContact(r.Context(), userID(r), in.Name, in.Relationship, in.Phone)
	if err != nil {
		a.problem(w, r, err)
		return
	}
	write(w, http.StatusCreated, contactResponse(c, priority))
}

func (a *api) updateContact(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	var raw struct {
		Name         json.RawMessage `json:"name"`
		Relationship json.RawMessage `json:"relationship"`
		Phone        json.RawMessage `json:"phone"`
	}
	if err := decode(w, r, &raw); err != nil {
		return err
	}
	if len(raw.Name) == 0 && len(raw.Relationship) == 0 && len(raw.Phone) == 0 {
		return errInvalid
	}
	parseText := func(data json.RawMessage) (*string, error) {
		if len(data) == 0 {
			return nil, nil
		}
		var s string
		if json.Unmarshal(data, &s) != nil || !validContactText(s) {
			return nil, errInvalid
		}
		return &s, nil
	}
	name, err := parseText(raw.Name)
	if err != nil {
		return err
	}
	relationship, err := parseText(raw.Relationship)
	if err != nil {
		return err
	}
	var phone *string
	if len(raw.Phone) > 0 {
		var s string
		if json.Unmarshal(raw.Phone, &s) != nil || !e164.MatchString(s) {
			return errInvalid
		}
		if own, err := a.isOwnPhone(r.Context(), userID(r), s); err != nil {
			return err
		} else if own {
			return errOwnPhone
		}
		phone = &s
	}
	c, priority, err := a.Calls.UpdateContact(r.Context(), userID(r), id, name, relationship, phone)
	if err == nil {
		write(w, http.StatusOK, contactResponse(c, priority))
	}
	return err
}

func (a *api) deleteContact(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	return noContent(w, a.Calls.DeleteContact(r.Context(), userID(r), id))
}

func (a *api) reorderContacts(w http.ResponseWriter, r *http.Request) {
	var in struct {
		ContactIDs []*uuid.UUID `json:"contactIds"`
	}
	if err := decode(w, r, &in); err != nil || len(in.ContactIDs) == 0 {
		a.problem(w, r, errInvalid)
		return
	}
	ids := make([]uuid.UUID, 0, len(in.ContactIDs))
	for _, id := range in.ContactIDs {
		if id == nil {
			a.problem(w, r, errInvalid)
			return
		}
		ids = append(ids, *id)
	}
	contacts, err := a.Calls.ReorderContacts(r.Context(), userID(r), ids)
	if err != nil {
		a.problem(w, r, err)
		return
	}
	write(w, http.StatusOK, contactListResponse(contacts))
}

func (a *api) startIntervention(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	var in struct {
		ContactID *uuid.UUID `json:"contactId"`
	}
	key := r.Header.Get("Idempotency-Key")
	if err := decode(w, r, &in); err != nil || len(key) < 16 || len(key) > 128 {
		return errInvalid
	}
	h, err := a.Calls.StartIntervention(r.Context(), userID(r), id, key, in.ContactID)
	if err == nil {
		write(w, http.StatusAccepted, describe(h))
	}
	return err
}

func (a *api) intervention(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	h, err := a.Calls.Intervention(userID(r), id)
	if err == nil {
		write(w, http.StatusOK, describe(h))
	}
	return err
}

type attempt struct {
	ContactID uuid.UUID           `json:"contactId"`
	Status    calls.AttemptStatus `json:"status"`
	StartedAt time.Time           `json:"startedAt"`
	EndedAt   *time.Time          `json:"endedAt"`
}

func describe(h calls.Intervention) map[string]any {
	attempts := []attempt{}
	var current *uuid.UUID
	for _, t := range h.Attempts {
		attempts = append(attempts, attempt{t.ContactID, t.Status, t.StartedAt.UTC(), utc(t.EndedAt)})
		if t.EndedAt == nil {
			current = &t.ContactID
		}
	}
	// Only the user starts help today, so nothing ever counts down.
	return map[string]any{"id": h.ID, "callId": h.CallID, "trigger": "user", "status": h.Status,
		"countdownEndsAt": nil, "currentContactId": current, "attempts": attempts}
}

// The operations below stand in for the phone of a trusted contact during development.

func (a *api) contactCall(w http.ResponseWriter, _ *http.Request) {
	ring, ok := a.Calls.Calling(a.UserID)
	if !ok {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	write(w, http.StatusOK, map[string]any{"name": ring.Contact.Name, "status": ring.Status})
}

func (a *api) contactAnswer(w http.ResponseWriter, r *http.Request) {
	ring, ok := a.Calls.Calling(a.UserID)
	if !ok {
		fail(w, r, http.StatusConflict)
		return
	}
	access, err := a.ContactAccess(ring.Room)
	if err != nil {
		a.unexpected(w, r, err)
		return
	}
	writeAccess(w, access)
}

// contactDoes runs a command on the room of the contact being called now.
func (a *api) contactDoes(command func(r *http.Request, room string) error) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		ring, ok := a.Calls.Calling(a.UserID)
		err := error(calls.ErrConflict)
		if ok {
			err = noContent(w, command(r, ring.Room))
		}
		a.problem(w, r, err)
	}
}
