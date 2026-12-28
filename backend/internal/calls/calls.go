// Package calls owns the state of calls in progress. It keeps no history (docs/adr/0004).
package calls

import (
	"context"
	"errors"
	"slices"
	"sort"
	"sync"
	"time"

	"breakscamwakeup/backend/internal/risk"

	"github.com/google/uuid"
)

type Status string

const (
	Ringing  Status = "ringing"
	Active   Status = "active"
	Ended    Status = "ended"
	Missed   Status = "missed"
	Declined Status = "declined"
)

const (
	// RingTimeout is how long a call may ring before it counts as missed.
	RingTimeout = 45 * time.Second
	// Retention is how long a finished call may stay in memory (docs/adr/0004).
	Retention = time.Hour
	// HelpPrefix starts the name of every room that holds a trusted contact.
	HelpPrefix = "help-"
	// closeTimeout keeps a hung media provider from blocking everything else.
	closeTimeout = 5 * time.Second
)

var (
	ErrNotFound = errors.New("call not found")
	ErrConflict = errors.New("call state does not allow this")
)

type Call struct {
	ID          uuid.UUID
	UserID      uuid.UUID
	Room        string
	CallerPhone *string
	Status      Status
	StartedAt   time.Time
	AnsweredAt  *time.Time
	EndedAt     *time.Time

	Analysis AnalysisStatus
	Risk     risk.State

	// Help is the latest intervention, for as long as it keeps the user away from the caller.
	Help *uuid.UUID

	caller Connection
	run    *run
	helps  []*Intervention
	// isolated stays true after help failed: only the user's own choice may lead back to a suspicious caller.
	isolated bool
	// dropped says the caller's room is closed or must be. closing lists rooms that are still to be closed.
	dropped bool
	closing []string
}

func (c *Call) finished() bool { return c.Status != Ringing && c.Status != Active }

// Connection is one time the caller joined the room. A caller who reconnects gets a new one.
type Connection struct {
	SID      string
	JoinedAt time.Time
}

// Access lets one participant join one room.
type Access struct {
	URL       string
	Token     string
	ExpiresAt time.Time
}

// Rooms is the media provider. Close and StopWorker must succeed when their target is already gone.
type Rooms interface {
	Access(room string, user uuid.UUID) (Access, error)
	Close(ctx context.Context, room string) error
	// StartWorker asks a worker to listen to the room. StopWorker takes the returned id.
	StartWorker(ctx context.Context, room string, job Job) (string, error)
	StopWorker(ctx context.Context, room, id string) error
	// Remove takes the user out of the room. It must fail unless the user is known to be gone.
	Remove(ctx context.Context, room string, user uuid.UUID) error
}

type Service struct {
	rooms Rooms
	now   func() time.Time
	// background runs work that a request does not wait for.
	background func(func())

	dialer   Dialer
	contacts ContactStore
	memStore *memoryContactStore

	mu         sync.Mutex
	byID       map[uuid.UUID]*Call
	byRoom     map[string]*Call
	byHelpRoom map[string]*Call
	// gone holds closed rooms and connections that left, because events may arrive late or twice.
	gone map[string]time.Time
}

func NewService(rooms Rooms, now func() time.Time) *Service {
	mem := newMemoryContactStore()
	return &Service{rooms: rooms, now: now, background: func(f func()) { go f() }, contacts: mem, memStore: mem,
		byID: map[uuid.UUID]*Call{}, byRoom: map[string]*Call{}, byHelpRoom: map[string]*Call{}, gone: map[string]time.Time{}}
}

// CallerJoined starts ringing. Repeated events for one room never create a second call.
func (s *Service) CallerJoined(owner uuid.UUID, room string, caller Connection, phone *string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	_, left := s.gone[caller.SID]
	_, closed := s.gone[room]
	if left || closed {
		return nil
	}
	if c := s.byRoom[room]; c != nil {
		if !c.finished() && !caller.JoinedAt.Before(c.caller.JoinedAt) {
			c.caller = caller // the caller reconnected
		}
		return nil
	}
	id, err := uuid.NewV7()
	if err != nil {
		return err
	}
	c := &Call{ID: id, UserID: owner, Room: room, CallerPhone: phone, Status: Ringing,
		StartedAt: s.now(), Analysis: AnalysisOff, Risk: risk.New(), caller: caller}
	s.byID[id], s.byRoom[room] = c, c
	return nil
}

// CallerLeft finishes the call, unless the caller has a newer connection. replaced says the caller reconnected:
// LiveKit reports that before it reports the new connection.
func (s *Service) CallerLeft(ctx context.Context, room, callerSID string, replaced bool) error {
	s.mu.Lock()
	s.gone[callerSID] = s.now()
	c := s.byRoom[room]
	if c != nil && replaced && c.caller.SID == callerSID {
		c.caller.SID = "" // the new connection is not known yet, so whichever leaves next ends the call
	}
	if c == nil || replaced || (c.caller.SID != "" && c.caller.SID != callerSID) {
		s.mu.Unlock()
		return nil
	}
	s.callerGone(c)
	s.mu.Unlock()
	return s.closeRooms(ctx, c)
}

// RoomClosed records that the provider ended the room itself.
func (s *Service) RoomClosed(room string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.gone[room] = s.now()
	if c := s.byRoom[room]; c != nil {
		s.callerGone(c)
		c.closing = slices.DeleteFunc(c.closing, func(r string) bool { return r == room })
	}
}

// CloseRoom closes an unowned room directly without starting a call.
func (s *Service) CloseRoom(ctx context.Context, room string) error {
	bounded, cancel := context.WithTimeout(ctx, closeTimeout)
	defer cancel()
	return s.rooms.Close(bounded, room)
}

func (s *Service) List(user uuid.UUID) []Call {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := []Call{}
	for _, c := range s.byID {
		if c.UserID == user && !c.finished() {
			s.checkWorker(c)
			out = append(out, *c)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ID.String() < out[j].ID.String() })
	return out
}

func (s *Service) Get(user, id uuid.UUID) (Call, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	c, err := s.owned(user, id)
	if err != nil {
		return Call{}, err
	}
	return *c, nil
}

// Answer may be repeated while the call is active, so an app can rejoin after losing its connection.
func (s *Service) Answer(user, id uuid.UUID) (Access, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	c, err := s.owned(user, id)
	if err != nil {
		return Access{}, err
	}
	if c.finished() {
		return Access{}, ErrConflict
	}
	room := c.Room
	if c.away() {
		// Only a contact who accepted may hear the user, and the caller never again.
		a := c.help().current()
		if a == nil || a.Status != AttemptAccepted {
			return Access{}, ErrConflict
		}
		room = a.room
	}
	access, err := s.rooms.Access(room, user)
	if err != nil {
		return Access{}, err
	}
	if c.Status == Ringing {
		now := s.now()
		c.Status, c.AnsweredAt = Active, &now
	}
	return access, nil
}

func (s *Service) Decline(ctx context.Context, user, id uuid.UUID) error {
	s.mu.Lock()
	c, err := s.owned(user, id)
	if err == nil && c.Status != Ringing && c.Status != Declined {
		err = ErrConflict
	}
	if err != nil {
		s.mu.Unlock()
		return err
	}
	s.finish(c, Declined)
	s.mu.Unlock()
	return s.closeRooms(ctx, c)
}

func (s *Service) End(ctx context.Context, user, id uuid.UUID) error {
	s.mu.Lock()
	c, err := s.owned(user, id)
	if err != nil {
		s.mu.Unlock()
		return err
	}
	s.finish(c, Ended)
	s.mu.Unlock()
	return s.closeRooms(ctx, c)
}

// Sweep times out unanswered calls, retries rooms that failed to close, and deletes old calls.
func (s *Service) Sweep(ctx context.Context) error {
	now := s.now()
	var open []*Call
	var next []func()
	s.mu.Lock()
	for id, c := range s.byID {
		if c.Status == Ringing && now.Sub(c.StartedAt) >= RingTimeout {
			s.finish(c, Missed)
		}
		if s.timeOut(c) {
			h := c.help()
			next = append(next, func() { s.dialNext(context.Background(), c, h) })
		}
		if len(c.closing) > 0 {
			open = append(open, c)
		}
		if c.finished() && now.Sub(*c.EndedAt) >= Retention {
			delete(s.byID, id)
			delete(s.byRoom, c.Room)
			for _, h := range c.helps {
				for _, a := range h.Attempts {
					delete(s.byHelpRoom, a.room)
				}
			}
		}
	}
	for key, at := range s.gone {
		if now.Sub(at) >= Retention {
			delete(s.gone, key)
		}
	}
	s.mu.Unlock()
	for _, dial := range next {
		s.background(dial)
	}
	var errs []error
	for _, c := range open {
		errs = append(errs, s.closeRooms(ctx, c))
	}
	return errors.Join(errs...)
}

func (s *Service) owned(user, id uuid.UUID) (*Call, error) {
	if c := s.byID[id]; c != nil && c.UserID == user {
		s.checkWorker(c)
		return c, nil
	}
	return nil, ErrNotFound
}

// callerGone ends the call, unless the user is getting help without the caller.
func (s *Service) callerGone(c *Call) {
	switch {
	case c.away():
	case c.Status == Ringing:
		s.finish(c, Missed)
	default:
		s.finish(c, Ended)
	}
	s.drop(c)
}

// drop has the caller's room closed, once.
func (s *Service) drop(c *Call) {
	if !c.dropped {
		c.dropped, c.closing = true, append(c.closing, c.Room)
	}
}

// finish keeps the first final state, so late or repeated events cannot rewrite it.
func (s *Service) finish(c *Call, status Status) {
	if !c.finished() {
		now := s.now()
		c.Status, c.EndedAt = status, &now
		if c.run != nil { // the worker leaves with the room
			c.run, c.Analysis = nil, AnalysisStopped
			c.Risk.Silence()
		}
		s.drop(c)
		s.endHelp(c)
	}
}

// closeRooms disconnects everyone in rooms that are no longer needed. What fails stays listed, so a repeat or Sweep
// tries again.
func (s *Service) closeRooms(ctx context.Context, c *Call) error {
	s.mu.Lock()
	closing := slices.Clone(c.closing)
	s.mu.Unlock()
	var errs []error
	for _, room := range closing {
		bounded, cancel := context.WithTimeout(ctx, closeTimeout)
		err := s.rooms.Close(bounded, room)
		cancel()
		if err != nil {
			errs = append(errs, err)
			continue
		}
		s.mu.Lock()
		if i := slices.Index(c.closing, room); i >= 0 {
			c.closing = slices.Delete(c.closing, i, i+1)
		}
		s.mu.Unlock()
	}
	return errors.Join(errs...)
}
