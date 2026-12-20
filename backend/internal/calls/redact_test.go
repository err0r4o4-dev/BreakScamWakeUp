package calls

import (
	"errors"
	"fmt"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestLoggedErrorHasNoRoomNameOrID(t *testing.T) {
	call, help := "call-"+uuid.NewString(), HelpPrefix+uuid.NewString()
	err := fmt.Errorf("twirp error not_found: requested room does not exist: %s, %s", call, strings.ToUpper(help))
	got := LogSafe(errors.Join(err, errors.New("second")))
	for _, secret := range []string{call, help, strings.TrimPrefix(call, "call-"), strings.ToUpper(strings.TrimPrefix(help, "help-"))} {
		if strings.Contains(strings.ToLower(got), strings.ToLower(secret)) {
			t.Fatalf("%q leaks %q", got, secret)
		}
	}
	if !strings.Contains(got, "requested room does not exist") || !strings.Contains(got, "second") {
		t.Fatalf("the cause was lost: %q", got)
	}
	if LogSafe(nil) != "" {
		t.Fatal("nil must be empty")
	}
}

func TestLogSafeCases(t *testing.T) {
	first := uuid.NewString()
	second := strings.ToUpper(uuid.NewString())
	third := uuid.NewString()

	cases := []struct {
		name string
		err  error
		want string
	}{
		{
			name: "without uuid stays unchanged",
			err:  errors.New("twirp error unavailable: provider timeout"),
			want: "twirp error unavailable: provider timeout",
		},
		{
			name: "multiple uuids in one message",
			err:  fmt.Errorf("rooms call-%s and %s failed for %s", first, HelpPrefix+second, third),
			want: "rooms <id> and <id> failed for <id>",
		},
		{
			name: "bare uuid without prefix",
			err:  fmt.Errorf("participant %s disconnected", first),
			want: "participant <id> disconnected",
		},
		{
			name: "wrapped error redacts outer and inner ids",
			err:  fmt.Errorf("close failed for %s: %w", third, fmt.Errorf("room call-%s missing", first)),
			want: "close failed for <id>: room <id> missing",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := LogSafe(tc.err); got != tc.want {
				t.Fatalf("LogSafe() = %q; want %q", got, tc.want)
			}
		})
	}
}
