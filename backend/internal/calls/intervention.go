package calls

import (
	"context"
	"errors"
	"slices"
	"time"

	"github.com/google/uuid"
)

// InterventionStatus follows docs/openapi.yaml. Its countdown is missing here: calling a contact automatically is off.
type InterventionStatus string

const (
	HelpIsolating InterventionStatus = "isolating"
	HelpCalling   InterventionStatus = "calling"
	HelpBriefing  InterventionStatus = "briefing"
	HelpConnected InterventionStatus = "connected"
	HelpCompleted InterventionStatus = "completed"
	HelpCancelled InterventionStatus = "cancelled"
	HelpFailed    InterventionStatus = "failed"
)

type AttemptStatus string

const (
	AttemptRinging  AttemptStatus = "ringing"
	AttemptAccepted AttemptStatus = "accepted"
	AttemptNoAnswer AttemptStatus = "no_answer"
	AttemptRejected AttemptStatus = "rejected"
	AttemptFailed   AttemptStatus = "failed"
)

const (
	// ContactTimeout is how long a contact may ring, and then how long they may take to accept.
	ContactTimeout = 30 * time.Second
	// helpRetryWindow is how long a call without anyone in it waits for the user to ask for help again.
	helpRetryWindow = 10 * time.Minute
	// maxInterventions limits how often one call can dial out.
	maxInterventions = 5
)

var (
	ErrUnknownContact = errors.New("not a trusted contact")
	ErrInvalidOrder   = errors.New("contact order does not match trusted contacts")
	ErrDuplicatePhone = errors.New("phone number already in contacts")
	ErrTooMany        = errors.New("too many requests for help")
	ErrKeyReused      = errors.New("idempotency key was used for another request")
)

// Contact is a person the user trusts.
type Contact struct {
	ID                        uuid.UUID
	Name, Relationship, Phone string
}

// Dialer brings a contact into a room of their own. What they do there is reported by ContactJoined,
// ContactAccepted and ContactLeft.
type Dialer interface {
	Dial(ctx context.Context, room string, contact Contact) error
}

type Attempt struct {
	ContactID uuid.UUID
	Status    AttemptStatus
	StartedAt time.Time
	EndedAt   *time.Time

	room    string
	contact Contact
	// since is when the contact started to ring, or to listen to the briefing.
	since time.Time
}

// Intervention takes the user away from a suspicious caller and to a trusted contact (docs/adr/0005).
type Intervention struct {
	ID, CallID uuid.UUID
	Status     InterventionStatus
	Attempts   []Attempt

	key     string
	chosen  *uuid.UUID // who the request named, kept to tell a repeat from another request under the same key
	queue   []Contact
	endedAt time.Time
}

func (h *Intervention) over() bool {
	return h.Status == HelpCompleted || h.Status == HelpCancelled || h.Status == HelpFailed
}

// current returns the contact being called now, or nil.
func (h *Intervention) current() *Attempt {
	if n := len(h.Attempts); n > 0 && h.Attempts[n-1].EndedAt == nil {
		return &h.Attempts[n-1]
	}
	return nil
}

func (h *Intervention) snapshot() Intervention {
	out := *h
	out.Attempts = slices.Clone(h.Attempts)
	return out
}

func (c *Call) help() *Intervention {
	if len(c.helps) == 0 {
		return nil
	}
	return c.helps[len(c.helps)-1]
}

// away says the user must not share a room with the caller.
func (c *Call) away() bool {
	return c.isolated || c.help() != nil && c.help().Status == HelpIsolating
}

// SetContacts sets who may be called, in order. Call it before serving requests.
func (s *Service) SetContacts(dialer Dialer, contacts []Contact) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.dialer, s.contacts = dialer, slices.Clone(contacts)
}

func (s *Service) Contacts() []Contact {
	s.mu.Lock()
	defer s.mu.Unlock()
	return slices.Clone(s.contacts)
}

// AddContact appends a trusted contact and returns it with its 1-based priority.
func (s *Service) AddContact(name, relationship, phone string) (Contact, int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if slices.ContainsFunc(s.contacts, func(c Contact) bool { return c.Phone == phone }) {
		return Contact{}, 0, ErrDuplicatePhone
	}
	id, err := uuid.NewV7()
	if err != nil {
		return Contact{}, 0, err
	}
	c := Contact{ID: id, Name: name, Relationship: relationship, Phone: phone}
	s.contacts = append(s.contacts, c)
	return c, len(s.contacts), nil
}

// UpdateContact edits the non-nil fields of an existing contact and returns it with its 1-based priority.
func (s *Service) UpdateContact(id uuid.UUID, name, relationship, phone *string) (Contact, int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	i := slices.IndexFunc(s.contacts, func(c Contact) bool { return c.ID == id })
	if i < 0 {
		return Contact{}, 0, ErrNotFound
	}
	if phone != nil && slices.ContainsFunc(s.contacts, func(c Contact) bool { return c.ID != id && c.Phone == *phone }) {
		return Contact{}, 0, ErrDuplicatePhone
	}
	if name != nil {
		s.contacts[i].Name = *name
	}
	if relationship != nil {
		s.contacts[i].Relationship = *relationship
	}
	if phone != nil {
		s.contacts[i].Phone = *phone
	}
	return s.contacts[i], i + 1, nil
}

// DeleteContact removes a contact. Remaining contacts keep contiguous 1-based priority.
func (s *Service) DeleteContact(id uuid.UUID) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	i := slices.IndexFunc(s.contacts, func(c Contact) bool { return c.ID == id })
	if i < 0 {
		return ErrNotFound
	}
	s.contacts = slices.Delete(s.contacts, i, i+1)
	return nil
}

// ReorderContacts replaces the contact order. ids must contain every existing contact ID exactly once.
func (s *Service) ReorderContacts(ids []uuid.UUID) ([]Contact, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(ids) == 0 || len(ids) != len(s.contacts) {
		return nil, ErrInvalidOrder
	}
	byID := make(map[uuid.UUID]Contact, len(s.contacts))
	for _, c := range s.contacts {
		byID[c.ID] = c
	}
	seen := make(map[uuid.UUID]bool, len(ids))
	reordered := make([]Contact, 0, len(ids))
	for _, id := range ids {
		c, ok := byID[id]
		if !ok || seen[id] {
			return nil, ErrInvalidOrder
		}
		seen[id] = true
		reordered = append(reordered, c)
	}
	s.contacts = reordered
	return slices.Clone(s.contacts), nil
}

// StartIntervention is the user asking for help. A repeated key returns the same intervention and dials nobody.
// It returns once the user is isolated, or with HelpFailed when that could not be confirmed.
func (s *Service) StartIntervention(ctx context.Context, user, id uuid.UUID, key string, contact *uuid.UUID) (Intervention, error) {
	s.mu.Lock()
	c, err := s.owned(user, id)
	if err != nil {
		s.mu.Unlock()
		return Intervention{}, err
	}
	for _, h := range c.helps {
		if h.key == key {
			defer s.mu.Unlock()
			if !sameContact(h.chosen, contact) {
				return Intervention{}, ErrKeyReused
			}
			return h.snapshot(), nil
		}
	}
	queue, err := s.queue(contact)
	switch {
	case s.dialer == nil || c.Status != Active || c.help() != nil && !c.help().over() || len(s.contacts) == 0:
		err = ErrConflict
	case err == nil && len(c.helps) >= maxInterventions:
		err = ErrTooMany
	}
	helpID, idErr := uuid.NewV7()
	if err = errors.Join(err, idErr); err != nil {
		s.mu.Unlock()
		return Intervention{}, err
	}
	h := &Intervention{ID: helpID, CallID: c.ID, Status: HelpIsolating, key: key, chosen: contact, queue: queue}
	c.helps, c.Help = append(c.helps, h), &h.ID
	worker := c.run
	if worker != nil { // what the user tells a contact is not analyzed
		c.run, c.Analysis = nil, AnalysisStopped
		c.Risk.Silence()
	}
	s.mu.Unlock()

	bounded, cancel := context.WithTimeout(context.WithoutCancel(ctx), closeTimeout)
	defer cancel()
	err = s.rooms.Remove(bounded, c.Room, user)

	s.mu.Lock()
	switch {
	case h.over(): // the user hung up meanwhile
	case err != nil:
		// Removing the user may have worked even though it was not confirmed, so the caller's room stays closed
		// to them. Only asking for help again, or hanging up, comes next.
		h.Status, h.endedAt, c.isolated = HelpFailed, s.now(), true
		if c.dropped { // the caller left meanwhile, so there is no call to go back to
			s.finish(c, Ended)
		}
	default:
		c.isolated, h.Status = true, HelpCalling
	}
	out := h.snapshot()
	var workerID string
	if worker != nil {
		workerID = worker.workerID // StartAnalysis sets it under this lock, and stops a worker it finds orphaned
	}
	s.mu.Unlock()
	s.background(func() {
		ctx := context.Background()
		if workerID != "" {
			_ = s.stopWorker(ctx, c.Room, workerID) // its token is void, so it leaves by itself if this fails
		}
		s.dialNext(ctx, c, h)
	})
	return out, nil
}

func sameContact(a, b *uuid.UUID) bool {
	return a == nil && b == nil || a != nil && b != nil && *a == *b
}

// queue is everyone in order, or only the contact the user chose: nobody else is called for them.
func (s *Service) queue(chosen *uuid.UUID) ([]Contact, error) {
	if chosen == nil {
		return slices.Clone(s.contacts), nil
	}
	i := slices.IndexFunc(s.contacts, func(c Contact) bool { return c.ID == *chosen })
	if i < 0 {
		return nil, ErrUnknownContact
	}
	return []Contact{s.contacts[i]}, nil
}

// dialNext calls contacts until one rings. A contact whose dialing failed is not dialed again: they may have been reached.
func (s *Service) dialNext(ctx context.Context, c *Call, h *Intervention) {
	for {
		s.mu.Lock()
		if h.over() || h.Status == HelpIsolating || h.current() != nil {
			s.mu.Unlock()
			break
		}
		if len(h.queue) == 0 {
			h.Status, h.endedAt = HelpFailed, s.now()
			s.mu.Unlock()
			break
		}
		contact, room, now := h.queue[0], HelpPrefix+uuid.NewString(), s.now()
		h.queue, h.Status = h.queue[1:], HelpCalling
		h.Attempts = append(h.Attempts, Attempt{ContactID: contact.ID, Status: AttemptRinging, StartedAt: now, room: room, contact: contact, since: now})
		n := len(h.Attempts) - 1
		s.byHelpRoom[room] = c
		s.mu.Unlock()

		bounded, cancel := context.WithTimeout(ctx, closeTimeout)
		err := s.dialer.Dial(bounded, room, contact)
		cancel()

		s.mu.Lock()
		ended := h.Attempts[n].EndedAt != nil
		if ended { // the room may have been opened after it was closed
			c.closing = append(c.closing, room)
		} else if err != nil {
			s.endAttempt(c, &h.Attempts[n], AttemptFailed)
		}
		s.mu.Unlock()
		if ended || err == nil {
			break
		}
	}
	_ = s.closeRooms(ctx, c) // Sweep repeats what failed
}

// Intervention returns help the user asked for, until the call is deleted.
func (s *Service) Intervention(user, id uuid.UUID) (Intervention, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, c := range s.byID {
		for _, h := range c.helps {
			if h.ID == id && c.UserID == user {
				return h.snapshot(), nil
			}
		}
	}
	return Intervention{}, ErrNotFound
}

// UserJoined takes the user out of the caller's room again when an old token brought them back.
func (s *Service) UserJoined(ctx context.Context, room string) error {
	s.mu.Lock()
	c := s.byRoom[room]
	// A call that is over still has its room open until closing succeeds, and a token may still open it.
	back := c != nil && c.away() && (!c.finished() || slices.Contains(c.closing, room))
	s.mu.Unlock()
	if !back {
		return nil
	}
	ctx, cancel := context.WithTimeout(ctx, closeTimeout)
	defer cancel()
	return s.rooms.Remove(ctx, room, c.UserID)
}

// ContactJoined says the contact answered and hears the briefing. It may be voicemail.
func (s *Service) ContactJoined(room string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, h, a := s.calling(room); a != nil && h.Status == HelpCalling {
		h.Status, a.since = HelpBriefing, s.now()
	}
}

// ContactAccepted lets the user join the contact, and ends the suspicious call.
func (s *Service) ContactAccepted(room string) error {
	s.mu.Lock()
	c, h, a := s.calling(room)
	if a == nil || h.Status != HelpBriefing {
		s.mu.Unlock()
		return ErrConflict
	}
	h.Status, a.Status = HelpConnected, AttemptAccepted
	s.drop(c)
	s.mu.Unlock()
	_ = s.closeRooms(context.Background(), c) // Sweep repeats what failed
	return nil
}

// ContactLeft goes on to the next contact, or ends the call when this one had accepted.
func (s *Service) ContactLeft(ctx context.Context, room string) error {
	s.mu.Lock()
	c, h, a := s.calling(room)
	if a == nil {
		s.mu.Unlock()
		return nil
	}
	if h.Status == HelpConnected {
		s.finish(c, Ended)
	} else {
		s.endAttempt(c, a, AttemptRejected)
		h.Status = HelpCalling
	}
	s.mu.Unlock()
	s.background(func() { s.dialNext(context.Background(), c, h) }) // does nothing once help is over
	return s.closeRooms(ctx, c)
}

// Ring is the contact being called now.
type Ring struct {
	Room    string
	Contact Contact
	Status  InterventionStatus
}

// Calling lets a development client play the contact. A real phone rings by itself.
func (s *Service) Calling(user uuid.UUID) (Ring, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, c := range s.byID {
		h := c.help()
		if c.UserID != user || h == nil {
			continue
		}
		if a := h.current(); a != nil {
			return Ring{Room: a.room, Contact: a.contact, Status: h.Status}, true
		}
	}
	return Ring{}, false
}

// calling finds the contact being called in this room now. Events about earlier ones return nil.
func (s *Service) calling(room string) (*Call, *Intervention, *Attempt) {
	c := s.byHelpRoom[room]
	if c == nil {
		return nil, nil, nil
	}
	h := c.help()
	if a := h.current(); a != nil && a.room == room {
		return c, h, a
	}
	return nil, nil, nil
}

func (s *Service) endAttempt(c *Call, a *Attempt, status AttemptStatus) {
	now := s.now()
	a.EndedAt = &now
	if a.Status != AttemptAccepted {
		a.Status = status
	}
	c.closing = append(c.closing, a.room)
}

// endHelp follows the end of the call.
func (s *Service) endHelp(c *Call) {
	h := c.help()
	if h == nil || h.over() {
		return
	}
	if a := h.current(); a != nil {
		s.endAttempt(c, a, AttemptFailed)
	}
	if h.Status == HelpConnected {
		h.Status = HelpCompleted
	} else {
		h.Status = HelpCancelled
	}
	h.endedAt = s.now()
}

// timeOut reports whether the next contact must be called. It also ends a call that nobody is in.
func (s *Service) timeOut(c *Call) bool {
	h := c.help()
	if h == nil || c.finished() {
		return false
	}
	if h.Status == HelpFailed && c.isolated && s.now().Sub(h.endedAt) >= helpRetryWindow {
		s.finish(c, Ended)
	}
	a := h.current()
	if a == nil || h.Status == HelpConnected || s.now().Sub(a.since) < ContactTimeout {
		return false
	}
	s.endAttempt(c, a, AttemptNoAnswer)
	h.Status = HelpCalling
	return true
}
