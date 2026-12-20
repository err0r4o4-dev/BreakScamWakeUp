package calls

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
)

type fakeRooms struct {
	mu     sync.Mutex
	closed []string
	err    error
	// deadline reports whether the last Close was bounded.
	deadline bool

	jobs     []Job
	stopped  []string
	startErr error
	// starting runs while a worker is being asked for, before the provider answers.
	starting func()

	dials              []dialed
	removed            []string
	removedFirst       bool
	dialErr, removeErr error
	dialing, removing  func()
}

func (f *fakeRooms) StartWorker(ctx context.Context, _ string, job Job) (string, error) {
	f.mu.Lock()
	f.jobs = append(f.jobs, job)
	id, during := fmt.Sprintf("worker-%d", len(f.jobs)), f.starting
	f.mu.Unlock()
	if _, bounded := ctx.Deadline(); !bounded {
		return "", errors.New("not bounded")
	}
	if during != nil {
		during()
	}
	return id, f.startErr
}

func (f *fakeRooms) StopWorker(_ context.Context, _, id string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.stopped = append(f.stopped, id)
	return nil
}

func (f *fakeRooms) Access(room string, user uuid.UUID) (Access, error) {
	return Access{Token: room + user.String()}, nil
}

func (f *fakeRooms) Close(ctx context.Context, room string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	_, f.deadline = ctx.Deadline()
	if f.err != nil {
		return f.err
	}
	f.closed = append(f.closed, room)
	return nil
}

var ctx = context.Background()

// conn is the caller's nth connection, each one later than the one before.
func conn(n int) Connection {
	return Connection{SID: fmt.Sprintf("PA_%d", n), JoinedAt: time.Unix(int64(n), 0)}
}

func setup(t *testing.T) (*Service, *fakeRooms, *time.Time, uuid.UUID, uuid.UUID) {
	t.Helper()
	rooms, now, user := &fakeRooms{}, time.Unix(1000, 0), uuid.New()
	s := NewService(rooms, func() time.Time { return now })
	if err := s.CallerJoined(user, "call-1", conn(1), nil); err != nil {
		t.Fatal(err)
	}
	return s, rooms, &now, user, s.List(user)[0].ID
}

func wantStatus(t *testing.T, s *Service, user, id uuid.UUID, want Status) {
	t.Helper()
	c, err := s.Get(user, id)
	if err != nil || c.Status != want {
		t.Fatalf("status = %q, %v; want %q", c.Status, err, want)
	}
	if c.finished() != (c.EndedAt != nil) {
		t.Fatalf("EndedAt does not match status %q", c.Status)
	}
}

func TestAnswerThenEnd(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	if id.Version() != 7 {
		t.Fatalf("id version = %d, want 7", id.Version())
	}
	for range 2 { // answering again returns access for a reconnect
		if a, err := s.Answer(user, id); err != nil || a.Token == "" {
			t.Fatal(a, err)
		}
	}
	wantStatus(t, s, user, id, Active)
	for range 2 {
		if err := s.End(ctx, user, id); err != nil {
			t.Fatal(err)
		}
	}
	wantStatus(t, s, user, id, Ended)
	if len(rooms.closed) != 1 || len(s.List(user)) != 0 {
		t.Fatal("room must close once and the call must leave the active list", rooms.closed)
	}
	if _, err := s.Answer(user, id); !errors.Is(err, ErrConflict) {
		t.Fatal("answered a finished call", err)
	}
}

func TestDecline(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	for range 2 {
		if err := s.Decline(ctx, user, id); err != nil {
			t.Fatal(err)
		}
	}
	wantStatus(t, s, user, id, Declined)
	if len(rooms.closed) != 1 {
		t.Fatal(rooms.closed)
	}
	s, _, _, user, id = setup(t)
	_, _ = s.Answer(user, id)
	if err := s.Decline(ctx, user, id); !errors.Is(err, ErrConflict) {
		t.Fatal("declined an active call", err)
	}
}

func TestOtherUserSeesNothing(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	other := uuid.New()
	_, getErr := s.Get(other, id)
	_, answerErr := s.Answer(other, id)
	for _, err := range []error{getErr, answerErr, s.Decline(ctx, other, id), s.End(ctx, other, id)} {
		if !errors.Is(err, ErrNotFound) {
			t.Fatal("want ErrNotFound, got", err)
		}
	}
	if len(s.List(other)) != 0 || len(rooms.closed) != 0 {
		t.Fatal("another user's call leaked or changed")
	}
	wantStatus(t, s, user, id, Ringing)
}

func TestCallerLeaves(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	if err := s.CallerLeft(ctx, "call-1", "PA_1", false); err != nil {
		t.Fatal(err)
	}
	wantStatus(t, s, user, id, Missed)

	s, rooms, _, user, id = setup(t)
	_, _ = s.Answer(user, id)
	// The caller reconnects; the late "left" event for the old connection must not hang up.
	_ = s.CallerJoined(user, "call-1", conn(2), nil)
	_ = s.CallerLeft(ctx, "call-1", "PA_1", false)
	wantStatus(t, s, user, id, Active)
	_ = s.CallerLeft(ctx, "call-1", "PA_2", false)
	wantStatus(t, s, user, id, Ended)
	if len(rooms.closed) != 1 {
		t.Fatal("the user must not stay in the room alone")
	}
	_ = s.CallerJoined(user, "call-1", conn(3), nil)
	if len(s.List(user)) != 0 {
		t.Fatal("a late event revived a finished call")
	}
}

func TestFailedCloseIsRetried(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	rooms.err = errors.New("down")
	if err := s.End(ctx, user, id); err == nil {
		t.Fatal("failure to disconnect the caller must be reported")
	}
	wantStatus(t, s, user, id, Ended)
	rooms.err = nil
	if err := s.Sweep(ctx); err != nil || len(rooms.closed) != 1 {
		t.Fatal(err, rooms.closed)
	}
}

func TestSweep(t *testing.T) {
	s, rooms, now, user, id := setup(t)
	*now = now.Add(RingTimeout - time.Second)
	_ = s.Sweep(ctx)
	wantStatus(t, s, user, id, Ringing)
	*now = now.Add(time.Second)
	_ = s.Sweep(ctx)
	wantStatus(t, s, user, id, Missed)
	if len(rooms.closed) != 1 {
		t.Fatal("an unanswered caller must be disconnected")
	}
	*now = now.Add(Retention)
	_ = s.Sweep(ctx)
	if _, err := s.Get(user, id); !errors.Is(err, ErrNotFound) || len(s.byRoom) != 0 {
		t.Fatal("finished call kept past retention", err)
	}
	// An active call is never swept, however long it lasts.
	_ = s.CallerJoined(user, "call-2", conn(1), nil)
	id = s.List(user)[0].ID
	_, _ = s.Answer(user, id)
	*now = now.Add(24 * time.Hour)
	_ = s.Sweep(ctx)
	wantStatus(t, s, user, id, Active)
}

func TestConcurrentAnswerAndEnd(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	var wg sync.WaitGroup
	for range 20 {
		wg.Add(2)
		go func() { defer wg.Done(); _, _ = s.Answer(user, id) }()
		go func() { defer wg.Done(); _ = s.End(ctx, user, id) }()
	}
	wg.Wait()
	wantStatus(t, s, user, id, Ended)
	if len(rooms.closed) == 0 {
		t.Fatal("room left open")
	}
}

func TestLateJoinDoesNotReplaceNewerConnection(t *testing.T) {
	s, _, _, user, id := setup(t)
	_, _ = s.Answer(user, id)
	_ = s.CallerJoined(user, "call-1", conn(2), nil)
	_ = s.CallerJoined(user, "call-1", conn(1), nil) // repeated after the reconnect
	_ = s.CallerLeft(ctx, "call-1", "PA_2", false)
	wantStatus(t, s, user, id, Ended)
}

func TestJoinAfterLeaveDoesNotRing(t *testing.T) {
	s, _, now, user, _ := setup(t)
	_ = s.CallerLeft(ctx, "call-2", "PA_5", false)
	_ = s.CallerJoined(user, "call-2", conn(5), nil)
	s.RoomClosed("call-3")
	_ = s.CallerJoined(user, "call-3", conn(6), nil)
	if got := s.List(user); len(got) != 1 {
		t.Fatal("a caller who already left is ringing", got)
	}
	*now = now.Add(Retention)
	_ = s.Sweep(ctx)
	if len(s.gone) != 0 {
		t.Fatal("old events are remembered forever", s.gone)
	}
}

func TestCloseHasDeadline(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	if err := s.End(ctx, user, id); err != nil || !rooms.deadline {
		t.Fatal("a hung provider would stop the sweep", err)
	}
}

func TestCallerReconnects(t *testing.T) {
	// LiveKit reports the old connection first. Seen with v1.14.1.
	s, rooms, _, user, id := setup(t)
	_, _ = s.Answer(user, id)
	_ = s.CallerLeft(ctx, "call-1", "PA_1", true)
	wantStatus(t, s, user, id, Active)
	_ = s.CallerJoined(user, "call-1", conn(2), nil)
	_ = s.CallerLeft(ctx, "call-1", "PA_1", true) // repeated
	wantStatus(t, s, user, id, Active)
	_ = s.CallerLeft(ctx, "call-1", "PA_2", false)
	wantStatus(t, s, user, id, Ended)
	if len(rooms.closed) != 1 {
		t.Fatal(rooms.closed)
	}

	// The new connection leaves before its join is reported.
	s, _, _, user, id = setup(t)
	_, _ = s.Answer(user, id)
	_ = s.CallerLeft(ctx, "call-1", "PA_1", true)
	_ = s.CallerLeft(ctx, "call-1", "PA_2", false)
	wantStatus(t, s, user, id, Ended)
}
