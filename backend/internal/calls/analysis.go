package calls

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"errors"
	"time"

	"breakscamwakeup/backend/internal/risk"

	"github.com/google/uuid"
)

type AnalysisStatus string

const (
	AnalysisOff         AnalysisStatus = "off"
	AnalysisStarting    AnalysisStatus = "starting"
	AnalysisActive      AnalysisStatus = "active"
	AnalysisStopped     AnalysisStatus = "stopped"
	AnalysisUnavailable AnalysisStatus = "unavailable"
)

const (
	// workerStartTimeout is how long a worker may take to join and reach the speech provider.
	workerStartTimeout = 30 * time.Second
	// workerTimeout is how long a silent worker still counts as listening. It reports every 5 seconds.
	workerTimeout = 15 * time.Second
)

// ErrWorker means the sender is not the worker analyzing this call now.
var ErrWorker = errors.New("not the worker of this call")

// Job tells one worker what to listen to. Token is valid for this call until analysis stops.
type Job struct {
	CallID, UserID uuid.UUID
	Token          string
}

// run is one worker listening to one call.
type run struct {
	token    string
	workerID string
	seenAt   time.Time
}

// StartAnalysis is the user asking for it. Repeating it while a worker is on the call changes nothing.
func (s *Service) StartAnalysis(ctx context.Context, user, id uuid.UUID) (Call, error) {
	s.mu.Lock()
	c, err := s.owned(user, id)
	if err == nil && (c.Status != Active || c.away()) {
		err = ErrConflict
	}
	if err != nil {
		s.mu.Unlock()
		return Call{}, err
	}
	if c.Analysis == AnalysisStarting || c.Analysis == AnalysisActive {
		defer s.mu.Unlock()
		return *c, nil
	}
	old, mine := c.run, &run{token: rand.Text(), seenAt: s.now()}
	c.run, c.Analysis = mine, AnalysisStarting
	c.Risk.Restart()
	s.mu.Unlock()

	// A worker that stopped responding may still be in the room. Its token is already void.
	if old != nil && old.workerID != "" {
		_ = s.stopWorker(ctx, c.Room, old.workerID)
	}
	bounded, cancel := context.WithTimeout(ctx, closeTimeout)
	defer cancel()
	workerID, err := s.rooms.StartWorker(bounded, c.Room, Job{CallID: c.ID, UserID: c.UserID, Token: mine.token})

	s.mu.Lock()
	current, finished := c.run == mine, c.finished()
	switch {
	case current && err != nil:
		c.run, c.Analysis = nil, AnalysisUnavailable
		c.Risk.Silence()
	case current:
		mine.workerID = workerID
	}
	out := *c
	s.mu.Unlock()
	if err != nil {
		return Call{}, err
	}
	if !current { // the user stopped, or the call ended, while the worker was being asked
		if finished {
			bounded, cancel := context.WithTimeout(context.WithoutCancel(ctx), closeTimeout)
			defer cancel()
			return out, s.rooms.Close(bounded, c.Room)
		}
		return out, s.stopWorker(ctx, c.Room, workerID)
	}
	return out, nil
}

// StopAnalysis refuses the worker's results at once, then takes the worker out of the room.
func (s *Service) StopAnalysis(ctx context.Context, user, id uuid.UUID) (Call, error) {
	s.mu.Lock()
	c, err := s.owned(user, id)
	if err != nil {
		s.mu.Unlock()
		return Call{}, err
	}
	old := c.run
	if c.Status == Active && c.Analysis != AnalysisOff {
		c.run, c.Analysis = nil, AnalysisStopped
		c.Risk.Silence()
	}
	out := *c
	s.mu.Unlock()
	if old != nil && old.workerID != "" {
		return out, s.stopWorker(ctx, c.Room, old.workerID)
	}
	return out, nil
}

// WorkerStatus is the worker's regular report. Its absence counts as unavailable.
func (s *Service) WorkerStatus(id uuid.UUID, token string, available bool) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	c, err := s.assigned(id, token)
	if err != nil {
		return err
	}
	c.run.seenAt = s.now()
	if available {
		c.Analysis = AnalysisActive
	} else {
		c.Analysis = AnalysisUnavailable
		c.Risk.Silence()
	}
	return nil
}

func (s *Service) Assess(id uuid.UUID, token string, a risk.Assessment) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	c, err := s.assigned(id, token)
	if err == nil {
		c.Risk.Apply(a)
	}
	return err
}

func (s *Service) assigned(id uuid.UUID, token string) (*Call, error) {
	c := s.byID[id]
	if c == nil || c.run == nil || subtle.ConstantTimeCompare([]byte(token), []byte(c.run.token)) != 1 {
		return nil, ErrWorker
	}
	return c, nil
}

// checkWorker keeps a worker that died from looking like one that listens.
func (s *Service) checkWorker(c *Call) {
	limit := workerTimeout
	if c.Analysis == AnalysisStarting {
		limit = workerStartTimeout
	}
	if c.run != nil && c.Analysis != AnalysisUnavailable && s.now().Sub(c.run.seenAt) >= limit {
		c.Analysis = AnalysisUnavailable
		c.Risk.Silence()
	}
}

func (s *Service) stopWorker(ctx context.Context, room, id string) error {
	// The user is done with it, even if their request is cancelled.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), closeTimeout)
	defer cancel()
	return s.rooms.StopWorker(ctx, room, id)
}
