// Package risk decides what the user is told. The model only gives an opinion (docs/adr/0003).
package risk

type Level string

const (
	Unknown  Level = "unknown"
	Low      Level = "low"
	Medium   Level = "medium"
	High     Level = "high"
	Critical Level = "critical"
)

var rank = map[Level]int{Unknown: 0, Low: 1, Medium: 2, High: 3, Critical: 4}

func (l Level) Valid() bool { _, ok := rank[l]; return ok }

// Tactic is a behavior code. The app turns it into words, so nothing said in the call is needed.
type Tactic string

var tactics = map[Tactic]bool{"impersonate_authority": true, "impersonate_relative": true, "fear": true, "urgency": true,
	"secrecy": true, "isolation": true, "trust_building": true, "money_request": true, "credential_request": true,
	"remote_access": true, "investment_offer": true}

func (t Tactic) Valid() bool { return tactics[t] }

// Assessment is one opinion of the model. The worker numbers them from 1.
type Assessment struct {
	Sequence int
	Risk     Level
	Tactics  []Tactic
}

// State is the risk of one call. Current is the level to show, and Tactics are the reasons for it.
type State struct {
	Current, Max Level
	Tactics      []Tactic
	last         int
}

func New() State { return State{Current: Unknown, Max: Unknown} }

// Apply ignores a repeated or older assessment. From HIGH up the level never steps down during the call:
// a scammer who changes the subject has not become safe.
func (s *State) Apply(a Assessment) {
	if a.Sequence <= s.last {
		return
	}
	s.last = a.Sequence
	rising := rank[a.Risk] > rank[s.Max]
	if rising {
		s.Max = a.Risk
	}
	if s.held() && (a.Risk != s.Max || !rising && len(a.Tactics) == 0) {
		return
	}
	s.Current, s.Tactics = a.Risk, a.Tactics
}

// Silence records that nobody is analyzing any more. Only a warning outlives that.
func (s *State) Silence() {
	if !s.held() {
		s.Current, s.Tactics = Unknown, nil
	}
}

// Restart accepts the numbering of a new worker.
func (s *State) Restart() { s.last = 0 }

func (s *State) held() bool { return rank[s.Max] >= rank[High] }
