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
