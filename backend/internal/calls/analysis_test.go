package calls

import (
	"errors"
	"slices"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/risk"

	"github.com/google/uuid"
)

func wantAnalysis(t *testing.T, s *Service, user, id uuid.UUID, status AnalysisStatus, level risk.Level) {
	t.Helper()
	c, err := s.Get(user, id)
	if err != nil || c.Analysis != status || c.Risk.Current != level {
		t.Fatalf("analysis = %s %s, %v; want %s %s", c.Analysis, c.Risk.Current, err, status, level)
	}
}

// analyzing returns an answered call with a worker that reported in.
func analyzing(t *testing.T) (*Service, *fakeRooms, *time.Time, uuid.UUID, uuid.UUID) {
	t.Helper()
	s, rooms, now, user, id := setup(t)
	if _, err := s.Answer(user, id); err != nil {
		t.Fatal(err)
	}
	if c, err := s.StartAnalysis(ctx, user, id); err != nil || c.Analysis != AnalysisStarting {
		t.Fatal(c.Analysis, err)
	}
	if err := s.WorkerStatus(id, rooms.jobs[0].Token, true); err != nil {
		t.Fatal(err)
	}
	return s, rooms, now, user, id
}

func TestAnalysisNeedsTheUserAndAnActiveCall(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	if _, err := s.StartAnalysis(ctx, user, id); !errors.Is(err, ErrConflict) {
		t.Fatal("analyzed a ringing call", err)
	}
	_, _ = s.Answer(user, id)
	wantAnalysis(t, s, user, id, AnalysisOff, risk.Unknown)
	if _, err := s.StartAnalysis(ctx, uuid.New(), id); !errors.Is(err, ErrNotFound) {
		t.Fatal("someone else started analysis", err)
	}
	if _, err := s.StopAnalysis(ctx, uuid.New(), id); !errors.Is(err, ErrNotFound) {
		t.Fatal("someone else stopped analysis", err)
	}
	if len(rooms.jobs) != 0 {
		t.Fatal("a worker joined without the user asking")
	}
}

func TestAnalysisRuns(t *testing.T) {
	s, rooms, _, user, id := analyzing(t)
	if _, err := s.StartAnalysis(ctx, user, id); err != nil || len(rooms.jobs) != 1 {
		t.Fatal("a repeated start brought a second worker", err)
	}
	job := rooms.jobs[0]
	if job.CallID != id || job.UserID != user {
		t.Fatal(job)
	}
	if err := s.Assess(id, job.Token, risk.Assessment{Sequence: 1, Risk: risk.Medium}); err != nil {
		t.Fatal(err)
	}
	wantAnalysis(t, s, user, id, AnalysisActive, risk.Medium)
	if _, err := s.StopAnalysis(ctx, user, id); err != nil || !slices.Equal(rooms.stopped, []string{"worker-1"}) {
		t.Fatal(rooms.stopped, err)
	}
	wantAnalysis(t, s, user, id, AnalysisStopped, risk.Unknown)
	wantStatus(t, s, user, id, Active)

	// The stopped worker has no say, even after the user starts again.
	for range 2 {
		if err := s.Assess(id, job.Token, risk.Assessment{Sequence: 9, Risk: risk.High}); !errors.Is(err, ErrWorker) {
			t.Fatal(err)
		}
		if err := s.WorkerStatus(id, job.Token, true); !errors.Is(err, ErrWorker) {
			t.Fatal(err)
		}
		if _, err := s.StartAnalysis(ctx, user, id); err != nil {
			t.Fatal(err)
		}
	}
	if err := s.Assess(id, rooms.jobs[1].Token, risk.Assessment{Sequence: 1, Risk: risk.Low}); err != nil {
		t.Fatal(err)
	}
	wantAnalysis(t, s, user, id, AnalysisStarting, risk.Low)
}

func TestWorkerIsBoundToItsCall(t *testing.T) {
	s, rooms, _, user, id := analyzing(t)
	_ = s.CallerJoined(user, "call-2", conn(2), nil)
	var other uuid.UUID
	for _, c := range s.List(user) {
		if c.ID != id {
			other = c.ID
		}
	}
	_, _ = s.Answer(user, other)
	token := rooms.jobs[0].Token
	for target, token := range map[uuid.UUID]string{other: token, uuid.New(): token, id: ""} {
		if err := s.Assess(target, token, risk.Assessment{Sequence: 1, Risk: risk.High}); !errors.Is(err, ErrWorker) {
			t.Fatal(err)
		}
	}
	if err := s.WorkerStatus(other, "", true); !errors.Is(err, ErrWorker) {
		t.Fatal("an empty token matched a call without a worker", err)
	}
}

func TestSilentWorkerIsUnavailable(t *testing.T) {
	s, rooms, now, user, id := analyzing(t)
	token := rooms.jobs[0].Token
	_ = s.Assess(id, token, risk.Assessment{Sequence: 1, Risk: risk.Low})
	*now = now.Add(workerTimeout)
	wantAnalysis(t, s, user, id, AnalysisUnavailable, risk.Unknown)
	wantStatus(t, s, user, id, Active) // analysis failing never drops the call
	if len(rooms.closed) != 0 {
		t.Fatal("closed the room")
	}
	if err := s.WorkerStatus(id, token, true); err != nil {
		t.Fatal("the worker could not come back", err)
	}
	wantAnalysis(t, s, user, id, AnalysisActive, risk.Unknown)

	_ = s.WorkerStatus(id, token, false)
	wantAnalysis(t, s, user, id, AnalysisUnavailable, risk.Unknown)
	// Trying again replaces the worker instead of adding one.
	if _, err := s.StartAnalysis(ctx, user, id); err != nil || !slices.Equal(rooms.stopped, []string{"worker-1"}) {
		t.Fatal(rooms.stopped, err)
	}
	*now = now.Add(workerTimeout)
	wantAnalysis(t, s, user, id, AnalysisStarting, risk.Unknown)
	*now = now.Add(workerStartTimeout)
	if got := s.List(user)[0].Analysis; got != AnalysisUnavailable {
		t.Fatal("no worker ever came, but the list says", got)
	}
}

func TestWarningOutlivesTheWorker(t *testing.T) {
	s, rooms, now, user, id := analyzing(t)
	_ = s.Assess(id, rooms.jobs[0].Token, risk.Assessment{Sequence: 1, Risk: risk.High, Tactics: []risk.Tactic{"fear"}})
	*now = now.Add(workerTimeout)
	wantAnalysis(t, s, user, id, AnalysisUnavailable, risk.High)
}

func TestWorkerCannotBeStarted(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	_, _ = s.Answer(user, id)
	rooms.startErr = errors.New("provider down")
	if _, err := s.StartAnalysis(ctx, user, id); err == nil {
		t.Fatal("no error")
	}
	wantAnalysis(t, s, user, id, AnalysisUnavailable, risk.Unknown)
	wantStatus(t, s, user, id, Active)
	// The outcome is uncertain, so a worker that did arrive must be refused.
	if err := s.WorkerStatus(id, rooms.jobs[0].Token, true); !errors.Is(err, ErrWorker) {
		t.Fatal(err)
	}
}

func TestStopWhileStarting(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	_, _ = s.Answer(user, id)
	rooms.starting = func() { _, _ = s.StopAnalysis(ctx, user, id) }
	if c, err := s.StartAnalysis(ctx, user, id); err != nil || c.Analysis != AnalysisStopped {
		t.Fatal(c.Analysis, err)
	}
	if !slices.Equal(rooms.stopped, []string{"worker-1"}) {
		t.Fatal("the worker stayed in the call", rooms.stopped)
	}
}

func TestEndWhileStarting(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	_, _ = s.Answer(user, id)
	rooms.starting = func() { _ = s.End(ctx, user, id) }
	if _, err := s.StartAnalysis(ctx, user, id); err != nil {
		t.Fatal(err)
	}
	// Asking for a worker may have reopened the room.
	if len(rooms.closed) != 2 {
		t.Fatal(rooms.closed)
	}
	wantStatus(t, s, user, id, Ended)
}

func TestEndingTheCallEndsAnalysis(t *testing.T) {
	s, rooms, _, user, id := analyzing(t)
	if err := s.End(ctx, user, id); err != nil {
		t.Fatal(err)
	}
	wantAnalysis(t, s, user, id, AnalysisStopped, risk.Unknown)
	if err := s.Assess(id, rooms.jobs[0].Token, risk.Assessment{Sequence: 1, Risk: risk.High}); !errors.Is(err, ErrWorker) {
		t.Fatal(err)
	}
	if _, err := s.StartAnalysis(ctx, user, id); !errors.Is(err, ErrConflict) {
		t.Fatal("analyzed a finished call", err)
	}
}
