package calls

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/risk"

	"github.com/google/uuid"
)

const helpKey = "help-request-key-1"

var (
	first  = Contact{ID: uuid.New(), Name: "first"}
	second = Contact{ID: uuid.New(), Name: "second"}
)

type dialed struct {
	room    string
	contact uuid.UUID
}

// Dial shares the order of events with Remove, so a test sees what came first.
func (f *fakeRooms) Dial(ctx context.Context, room string, contact Contact) error {
	f.mu.Lock()
	f.dials = append(f.dials, dialed{room, contact.ID})
	err, during := f.dialErr, f.dialing
	f.mu.Unlock()
	if _, bounded := ctx.Deadline(); !bounded {
		return errors.New("not bounded")
	}
	if during != nil {
		during()
	}
	return err
}

func (f *fakeRooms) Remove(ctx context.Context, room string, user uuid.UUID) error {
	f.mu.Lock()
	if len(f.dials) == 0 {
		f.removedFirst = true
	}
	f.removed = append(f.removed, room+user.String())
	err, during := f.removeErr, f.removing
	f.mu.Unlock()
	if _, bounded := ctx.Deadline(); !bounded {
		return errors.New("not bounded")
	}
	if during != nil {
		during()
	}
	return err
}

// answered returns a call in progress, with two trusted contacts.
func answered(t *testing.T) (*Service, *fakeRooms, *time.Time, uuid.UUID, uuid.UUID) {
	t.Helper()
	s, rooms, now, user, id := setup(t)
	s.SetContacts(rooms, user, []Contact{first, second})
	s.background = func(f func()) { f() }
	if _, err := s.Answer(user, id); err != nil {
		t.Fatal(err)
	}
	return s, rooms, now, user, id
}

func help(t *testing.T, s *Service, user, id uuid.UUID) Intervention {
	t.Helper()
	h, err := s.StartIntervention(ctx, user, id, helpKey, nil)
	if err != nil {
		t.Fatal(err)
	}
	return h
}

func wantHelp(t *testing.T, s *Service, user, id uuid.UUID, want InterventionStatus, attempts ...AttemptStatus) Intervention {
	t.Helper()
	h, err := s.Intervention(user, id)
	if err != nil {
		t.Fatal(err)
	}
	got := []AttemptStatus{}
	for _, a := range h.Attempts {
		got = append(got, a.Status)
		if (a.Status == AttemptRinging || a.Status == AttemptAccepted) != (a.EndedAt == nil) && want != HelpCompleted {
			t.Fatalf("EndedAt does not match attempt %s", a.Status)
		}
	}
	if h.Status != want || !slices.Equal(got, attempts) {
		t.Fatalf("help = %s %v, want %s %v", h.Status, got, want, attempts)
	}
	return h
}

func TestHelpConnectsTheContactOnlyAfterIsolationAndAcceptance(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	h := help(t, s, user, id)
	if !rooms.removedFirst || !slices.Equal(rooms.removed, []string{"call-1" + user.String()}) {
		t.Fatal("the contact was called before the user was out of the caller's room", rooms.removed)
	}
	wantHelp(t, s, user, h.ID, HelpCalling, AttemptRinging)
	room := rooms.dials[0].room
	if rooms.dials[0].contact != first.ID || room == "call-1" {
		t.Fatal(rooms.dials)
	}
	noAccess := func() {
		t.Helper()
		if a, err := s.Answer(user, id); !errors.Is(err, ErrConflict) {
			t.Fatal("the user got into a room too early", a, err)
		}
	}
	noAccess()
	if err := s.ContactAccepted(room); !errors.Is(err, ErrConflict) {
		t.Fatal("accepted without answering", err)
	}
	s.ContactJoined(room)
	wantHelp(t, s, user, h.ID, HelpBriefing, AttemptRinging)
	noAccess()
	if len(rooms.closed) != 0 {
		t.Fatal("ended the suspicious call before anyone could help", rooms.closed)
	}
	if err := s.ContactAccepted(room); err != nil {
		t.Fatal(err)
	}
	wantHelp(t, s, user, h.ID, HelpConnected, AttemptAccepted)
	if a, err := s.Answer(user, id); err != nil || a.Token != room+user.String() {
		t.Fatal("the user must join the contact", a, err)
	}
	if !slices.Equal(rooms.closed, []string{"call-1"}) {
		t.Fatal("the suspicious call must end once the contact is there", rooms.closed)
	}
	s.RoomClosed("call-1")
	wantStatus(t, s, user, id, Active)

	if err := s.ContactLeft(ctx, room); err != nil {
		t.Fatal(err)
	}
	wantHelp(t, s, user, h.ID, HelpCompleted, AttemptAccepted)
	wantStatus(t, s, user, id, Ended)
	if !slices.Equal(rooms.closed, []string{"call-1", room}) {
		t.Fatal(rooms.closed)
	}
}

func TestHelpNeverCallsAnyoneWhenIsolationFails(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	rooms.removeErr = errors.New("down")
	h := help(t, s, user, id)
	wantHelp(t, s, user, h.ID, HelpFailed)
	if len(rooms.dials) != 0 {
		t.Fatal("pulled a contact in without isolation")
	}
	// Whether the user really left is unknown, so no one gets a token for the caller's room again.
	if a, err := s.Answer(user, id); !errors.Is(err, ErrConflict) {
		t.Fatal("a failed isolation sent the user back to the caller", a, err)
	}
	rooms.removeErr = nil // the user tries again
	again, err := s.StartIntervention(ctx, user, id, "help-request-key-2", nil)
	if err != nil {
		t.Fatal(err)
	}
	wantHelp(t, s, user, again.ID, HelpCalling, AttemptRinging)
}

func TestHelpIsStartedOnce(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	h := help(t, s, user, id)
	if again := help(t, s, user, id); again.ID != h.ID {
		t.Fatal("a repeated request started more help")
	}
	if _, err := s.StartIntervention(ctx, user, id, "help-request-key-2", nil); !errors.Is(err, ErrConflict) {
		t.Fatal("two at a time", err)
	}
	if len(rooms.dials) != 1 {
		t.Fatal(rooms.dials)
	}
	_ = s.End(ctx, user, id)
	if again := help(t, s, user, id); again.ID != h.ID || len(rooms.dials) != 1 {
		t.Fatal("a late repeat called again")
	}
}

func TestKeyReusedForAnotherContactIsRefused(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	h, err := s.StartIntervention(ctx, user, id, helpKey, &first.ID)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.StartIntervention(ctx, user, id, helpKey, &second.ID); !errors.Is(err, ErrKeyReused) {
		t.Fatal("a key meant for one contact answered a request for another", err)
	}
	if _, err := s.StartIntervention(ctx, user, id, helpKey, nil); !errors.Is(err, ErrKeyReused) {
		t.Fatal("a request for everyone got the answer for one", err)
	}
	if again, err := s.StartIntervention(ctx, user, id, helpKey, &first.ID); err != nil || again.ID != h.ID {
		t.Fatal("the same request must return the same help", err)
	}
	if len(rooms.dials) != 1 {
		t.Fatal(rooms.dials)
	}
}

func TestHelpTriesContactsInOrder(t *testing.T) {
	s, rooms, now, user, id := answered(t)
	h := help(t, s, user, id)
	*now = now.Add(ContactTimeout)
	_ = s.Sweep(ctx) // nobody picked up
	wantHelp(t, s, user, h.ID, HelpCalling, AttemptNoAnswer, AttemptRinging)
	one, two := rooms.dials[0].room, rooms.dials[1].room
	if rooms.dials[1].contact != second.ID || one == two {
		t.Fatal("each contact needs a room of their own", rooms.dials)
	}
	// The first contact wakes up late and must not disturb the second.
	s.ContactJoined(one)
	if err := s.ContactAccepted(one); !errors.Is(err, ErrConflict) {
		t.Fatal(err)
	}
	_ = s.ContactLeft(ctx, one)
	wantHelp(t, s, user, h.ID, HelpCalling, AttemptNoAnswer, AttemptRinging)

	s.ContactJoined(two) // voicemail answers but never presses 1
	*now = now.Add(ContactTimeout)
	_ = s.Sweep(ctx)
	wantHelp(t, s, user, h.ID, HelpFailed, AttemptNoAnswer, AttemptNoAnswer)
	if !slices.Equal(rooms.closed, []string{one, two}) {
		t.Fatal(rooms.closed)
	}
	// Out of contacts: the user stays away from the caller and can ask again.
	if _, err := s.Answer(user, id); !errors.Is(err, ErrConflict) {
		t.Fatal("sent the user back to the caller", err)
	}
	wantStatus(t, s, user, id, Active)
	again, err := s.StartIntervention(ctx, user, id, "help-request-key-2", &second.ID)
	if err != nil || rooms.dials[2].contact != second.ID {
		t.Fatal("the chosen contact is called", err, rooms.dials)
	}
	// The user picked this person. Nobody else is called for them, however it ends.
	_ = s.ContactLeft(ctx, rooms.dials[2].room)
	wantHelp(t, s, user, again.ID, HelpFailed, AttemptRejected)
	if len(rooms.dials) != 3 {
		t.Fatal("called someone the user did not choose", rooms.dials)
	}
}

func TestChosenContactIsTheOnlyOneCalledEvenWhenNobodyAnswers(t *testing.T) {
	s, rooms, now, user, id := answered(t)
	h, err := s.StartIntervention(ctx, user, id, helpKey, &first.ID)
	if err != nil {
		t.Fatal(err)
	}
	*now = now.Add(ContactTimeout)
	_ = s.Sweep(ctx)
	wantHelp(t, s, user, h.ID, HelpFailed, AttemptNoAnswer)
	if len(rooms.dials) != 1 {
		t.Fatal("called someone the user did not choose", rooms.dials)
	}

	s, rooms, _, user, id = answered(t)
	rooms.dialErr = errors.New("down")
	h, _ = s.StartIntervention(ctx, user, id, helpKey, &second.ID)
	wantHelp(t, s, user, h.ID, HelpFailed, AttemptFailed)
	if len(rooms.dials) != 1 {
		t.Fatal("went on to someone the user did not choose", rooms.dials)
	}
}

func TestHelpGoesOnWhenDialingFails(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	rooms.dialErr = errors.New("down")
	h := help(t, s, user, id)
	wantHelp(t, s, user, h.ID, HelpFailed, AttemptFailed, AttemptFailed)
	if len(rooms.closed) != 2 {
		t.Fatal("a contact who may have been reached is left waiting", rooms.closed)
	}
}

func TestCallerHangingUpDoesNotEndHelp(t *testing.T) {
	s, rooms, now, user, id := answered(t)
	h := help(t, s, user, id)
	if err := s.CallerLeft(ctx, "call-1", "PA_1", false); err != nil {
		t.Fatal(err)
	}
	wantStatus(t, s, user, id, Active)
	wantHelp(t, s, user, h.ID, HelpCalling, AttemptRinging)
	if !slices.Equal(rooms.closed, []string{"call-1"}) {
		t.Fatal(rooms.closed)
	}
	for range 2 {
		*now = now.Add(ContactTimeout)
		_ = s.Sweep(ctx)
	}
	wantHelp(t, s, user, h.ID, HelpFailed, AttemptNoAnswer, AttemptNoAnswer)
	*now = now.Add(helpRetryWindow)
	_ = s.Sweep(ctx)
	wantStatus(t, s, user, id, Ended) // nobody is left, so it must not last forever
}

func TestHangingUpStopsHelp(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	h := help(t, s, user, id)
	if err := s.End(ctx, user, id); err != nil {
		t.Fatal(err)
	}
	wantHelp(t, s, user, h.ID, HelpCancelled, AttemptFailed)
	room := rooms.dials[0].room
	if !slices.Equal(rooms.closed, []string{"call-1", room}) {
		t.Fatal("a contact keeps ringing", rooms.closed)
	}
	_ = s.ContactLeft(ctx, room)
	if len(rooms.dials) != 1 {
		t.Fatal("called the next contact after the user hung up")
	}

	// The same while isolating, and while the provider is being asked to dial.
	s, rooms, _, user, id = answered(t)
	rooms.removing = func() { _ = s.End(ctx, user, id) }
	_, _ = s.StartIntervention(ctx, user, id, helpKey, nil)
	if len(rooms.dials) != 0 {
		t.Fatal("dialed after the user hung up")
	}
	s, rooms, _, user, id = answered(t)
	rooms.dialing = func() { _ = s.End(ctx, user, id) }
	help(t, s, user, id)
	if len(rooms.dials) != 1 || !slices.Contains(rooms.closed[2:], rooms.dials[0].room) {
		t.Fatal("the room the provider opened late stays open", rooms.closed)
	}
}

func TestUserIsTakenOutOfTheCallersRoomAgain(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	if err := s.UserJoined(ctx, "call-1"); err != nil || len(rooms.removed) != 0 {
		t.Fatal("an ordinary call was cut", err)
	}
	help(t, s, user, id)
	if err := s.UserJoined(ctx, "call-1"); err != nil || len(rooms.removed) != 2 {
		t.Fatal("an old token brought the user back to the caller", err, rooms.removed)
	}
}

func TestUserIsRemovedWhileTheCallersRoomIsStillOpen(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	help(t, s, user, id)
	rooms.err = errors.New("down") // the caller's room cannot be closed yet
	_ = s.End(ctx, user, id)
	wantStatus(t, s, user, id, Ended)
	before := len(rooms.removed)
	if err := s.UserJoined(ctx, "call-1"); err != nil || len(rooms.removed) != before+1 {
		t.Fatal("an old token reached the caller of a call that is over but whose room is still open", err)
	}
	rooms.err = nil
	_ = s.Sweep(ctx)
	before = len(rooms.removed)
	_ = s.UserJoined(ctx, "call-1")
	if len(rooms.removed) != before {
		t.Fatal("kept removing the user from a room that is closed")
	}
}

func TestHelpStopsAnalysis(t *testing.T) {
	s, rooms, _, user, id := analyzing(t)
	s.SetContacts(rooms, user, []Contact{first})
	s.background = func(f func()) { f() }
	token := rooms.jobs[0].Token
	_ = s.Assess(id, token, risk.Assessment{Sequence: 1, Risk: risk.Critical})
	help(t, s, user, id)
	wantAnalysis(t, s, user, id, AnalysisStopped, risk.Critical)
	if err := s.Assess(id, token, risk.Assessment{Sequence: 2, Risk: risk.Low}); !errors.Is(err, ErrWorker) {
		t.Fatal(err)
	}
	if !slices.Equal(rooms.stopped, []string{"worker-1"}) {
		t.Fatal(rooms.stopped)
	}
	if _, err := s.StartAnalysis(ctx, user, id); !errors.Is(err, ErrConflict) {
		t.Fatal("a worker could listen during help", err)
	}
}

func TestHelpWhileStartingAnalysis(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	var (
		h       Intervention
		helpErr error
	)
	rooms.starting = func() {
		h, helpErr = s.StartIntervention(ctx, user, id, helpKey, nil)
	}
	c, err := s.StartAnalysis(ctx, user, id)
	if err != nil || c.Analysis != AnalysisStopped {
		t.Fatalf("analysis = %s, %v; want %s, nil", c.Analysis, err, AnalysisStopped)
	}
	if helpErr != nil {
		t.Fatal(helpErr)
	}
	wantHelp(t, s, user, h.ID, HelpCalling, AttemptRinging)
	wantAnalysis(t, s, user, id, AnalysisStopped, risk.Unknown)
	if !slices.Equal(rooms.stopped, []string{"worker-1"}) {
		t.Fatalf("the worker stayed in the call: stopped = %v", rooms.stopped)
	}
	if err := s.Assess(id, rooms.jobs[0].Token, risk.Assessment{Sequence: 1, Risk: risk.High}); !errors.Is(err, ErrWorker) {
		t.Fatalf("late worker assessment = %v; want ErrWorker", err)
	}
}

func TestOnlyTheUserStartsHelp(t *testing.T) {
	s, rooms, now, user, id := analyzing(t)
	s.SetContacts(rooms, user, []Contact{first})
	s.background = func(f func()) { f() }
	for i := range 5 { // calling a contact automatically is off: no level may do it
		_ = s.Assess(id, rooms.jobs[0].Token, risk.Assessment{Sequence: i + 1, Risk: risk.Critical})
		*now = now.Add(10 * time.Second)
		_ = s.Sweep(ctx)
	}
	if len(rooms.dials) != 0 || len(rooms.removed) != 0 {
		t.Fatal("called a contact without the user asking")
	}
}

func TestHelpIsRefused(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	s.background = func(f func()) { f() }
	if _, err := s.StartIntervention(ctx, user, id, helpKey, nil); !errors.Is(err, ErrConflict) {
		t.Fatal("helped with a ringing call", err)
	}
	_, _ = s.Answer(user, id)
	if _, err := s.StartIntervention(ctx, user, id, helpKey, nil); !errors.Is(err, ErrConflict) {
		t.Fatal("left the call with nobody to talk to", err)
	}
	s.SetContacts(rooms, user, []Contact{first})
	if _, err := s.StartIntervention(ctx, uuid.New(), id, helpKey, nil); !errors.Is(err, ErrNotFound) {
		t.Fatal(err)
	}
	stranger := uuid.New()
	if _, err := s.StartIntervention(ctx, user, id, helpKey, &stranger); !errors.Is(err, ErrUnknownContact) {
		t.Fatal("dialed someone who is not a trusted contact", err)
	}
	if len(rooms.removed) != 0 {
		t.Fatal("a refused request cut the call")
	}
	keys := []string{helpKey, "b", "c", "d", "e"}
	for i := range maxInterventions {
		if _, err := s.StartIntervention(ctx, user, id, keys[i], nil); err != nil {
			t.Fatal(err)
		}
		_ = s.ContactLeft(ctx, rooms.dials[i].room)
	}
	if _, err := s.StartIntervention(ctx, user, id, "f", nil); !errors.Is(err, ErrTooMany) {
		t.Fatal("dialing is unlimited", err)
	}
	h := help(t, s, user, id) // a repeat of a known request is not a new one
	if _, err := s.Intervention(uuid.New(), h.ID); !errors.Is(err, ErrNotFound) {
		t.Fatal("another user's help leaked", err)
	}
}

func TestFailedCloseDuringHelpIsRetried(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	help(t, s, user, id)
	room := rooms.dials[0].room
	s.ContactJoined(room)
	rooms.err = errors.New("down")
	if err := s.ContactAccepted(room); err != nil {
		t.Fatal("the contact is here, whatever happens to the old call", err)
	}
	rooms.err = nil
	if err := s.Sweep(ctx); err != nil || !slices.Equal(rooms.closed, []string{"call-1"}) {
		t.Fatal("the caller is left waiting", err, rooms.closed)
	}
	wantStatus(t, s, user, id, Active)
}

func TestHelpWithoutDialerReturnsConflictAndKeepsCallAlive(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	s.background = func(f func()) { f() }
	if _, err := s.Answer(user, id); err != nil {
		t.Fatal(err)
	}
	if _, _, err := s.AddContact(ctx, user, "ลูก", "ลูกสาว", "+66810000001"); err != nil {
		t.Fatal(err)
	}
	if _, err := s.StartIntervention(ctx, user, id, helpKey, nil); !errors.Is(err, ErrConflict) {
		t.Fatalf("StartIntervention without dialer = %v, want ErrConflict", err)
	}
	if len(rooms.removed) != 0 {
		t.Fatalf("removed user from call without dialer: %v", rooms.removed)
	}
	wantStatus(t, s, user, id, Active)
	if a, err := s.Answer(user, id); err != nil || a.Token == "" {
		t.Fatalf("call did not remain active: access=%+v, err=%v", a, err)
	}
}
