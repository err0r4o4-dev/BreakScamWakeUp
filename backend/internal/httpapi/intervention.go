package httpapi

import (
	"net/http"
	"time"

	"breakscamwakeup/backend/internal/calls"

	"github.com/google/uuid"
)

func (a *api) contacts(w http.ResponseWriter, _ *http.Request) {
	items := []map[string]any{}
	for i, c := range a.Calls.Contacts() {
		items = append(items, map[string]any{"id": c.ID, "name": c.Name, "relationship": c.Relationship, "phone": c.Phone,
			"priority": i + 1, "testedAt": nil})
	}
	write(w, http.StatusOK, items)
}

func (a *api) startIntervention(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	var in struct {
		ContactID *uuid.UUID `json:"contactId"`
	}
	key := r.Header.Get("Idempotency-Key")
	if err := decode(w, r, &in); err != nil || len(key) < 16 || len(key) > 128 {
		return errInvalid
	}
	h, err := a.Calls.StartIntervention(r.Context(), a.UserID, id, key, in.ContactID)
	if err == nil {
		write(w, http.StatusAccepted, describe(h))
	}
	return err
}

func (a *api) intervention(w http.ResponseWriter, _ *http.Request, id uuid.UUID) error {
	h, err := a.Calls.Intervention(a.UserID, id)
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
