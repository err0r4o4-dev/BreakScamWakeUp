package risk

import (
	"os"
	"regexp"
	"slices"
	"strings"
	"testing"
)

func TestPolicy(t *testing.T) {
	type step struct {
		risk    Level
		tactics []Tactic
		current Level
		max     Level
		shown   []Tactic
	}
	fear, money := []Tactic{"fear"}, []Tactic{"money_request"}
	for name, steps := range map[string][]step{
		"follows the model below high": {
			{Low, nil, Low, Low, nil}, {Medium, fear, Medium, Medium, fear}, {Low, nil, Low, Medium, nil},
		},
		"unknown is never low": {
			{Unknown, nil, Unknown, Unknown, nil}, {Low, nil, Low, Low, nil}, {Unknown, nil, Unknown, Low, nil},
		},
		"high does not step down": {
			{High, fear, High, High, fear}, {Low, nil, High, High, fear}, {Unknown, nil, High, High, fear},
			{Critical, money, Critical, Critical, money}, {High, fear, Critical, Critical, money},
		},
		"reasons follow the latest answer at the same level": {
			{High, fear, High, High, fear}, {High, money, High, High, money}, {High, nil, High, High, money},
		},
	} {
		t.Run(name, func(t *testing.T) {
			s := New()
			for i, want := range steps {
				s.Apply(Assessment{Sequence: i + 1, Risk: want.risk, Tactics: want.tactics})
				if s.Current != want.current || s.Max != want.max || !slices.Equal(s.Tactics, want.shown) {
					t.Fatalf("step %d: %+v, want %+v", i+1, s, want)
				}
			}
		})
	}
}

func TestOldResultsAreDropped(t *testing.T) {
	s := New()
	s.Apply(Assessment{Sequence: 2, Risk: Medium})
	s.Apply(Assessment{Sequence: 1, Risk: High})
	s.Apply(Assessment{Sequence: 2, Risk: High})
	if s.Current != Medium {
		t.Fatal(s)
	}
	s.Restart() // a new worker counts from 1 again
	s.Apply(Assessment{Sequence: 1, Risk: High})
	if s.Current != High {
		t.Fatal(s)
	}
}

func TestSilence(t *testing.T) {
	for last, want := range map[Level]Level{Low: Unknown, Medium: Unknown, High: High, Critical: Critical} {
		s := New()
		s.Apply(Assessment{Sequence: 1, Risk: last, Tactics: []Tactic{"fear"}})
		s.Silence()
		if s.Current != want || s.Max != last || (len(s.Tactics) == 0) != (want == Unknown) {
			t.Fatal(last, s)
		}
	}
}

func TestMatchesContract(t *testing.T) {
	spec, err := os.ReadFile("../../../docs/openapi.yaml")
	if err != nil {
		t.Fatal(err)
	}
	enum := func(name string) []string {
		block := regexp.MustCompile(`\n    ` + name + `:\r?\n      type: string\r?\n      enum:\r?\n((?:      - .*\r?\n)+)`).FindSubmatch(spec)
		if block == nil {
			t.Fatal("not in the contract:", name)
		}
		return strings.Fields(strings.ReplaceAll(string(block[1]), "- ", ""))
	}
	for _, l := range enum("RiskLevel") {
		if !Level(l).Valid() {
			t.Error("level", l)
		}
	}
	if got := enum("Tactic"); len(got) != len(tactics) {
		t.Error("tactics", got)
	} else {
		for _, v := range got {
			if !Tactic(v).Valid() {
				t.Error("tactic", v)
			}
		}
	}
	if len(enum("RiskLevel")) != len(rank) {
		t.Error("levels differ")
	}
}
