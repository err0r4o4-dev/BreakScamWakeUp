package rooms

import (
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/livekit/protocol/auth"
)

const testSecret = "test-secret-that-is-long-enough-000"

func lifetime(t *testing.T, token string) time.Duration {
	t.Helper()
	v, err := auth.ParseAPIToken(token)
	if err != nil {
		t.Fatal(err)
	}
	claims, _, err := v.Verify(testSecret)
	if err != nil {
		t.Fatal(err)
	}
	return claims.ExpiresAt.Time.Sub(claims.NotBefore.Time)
}

// A token for the caller's room only has to last until the app joins. A longer one stays usable for a while
// after the user was moved to a contact, and lets them back in until the server notices.
func TestUserTokenForACallLastsOnlyUntilTheAppJoins(t *testing.T) {
	lk := New("http://127.0.0.1:1", "ws://public.test", "key", testSecret)
	access, err := lk.Access("call-1", uuid.New())
	if err != nil {
		t.Fatal(err)
	}
	if got := lifetime(t, access.Token); got > time.Minute {
		t.Fatalf("a user token lasts %v", got)
	}
	if d := time.Until(access.ExpiresAt); d > time.Minute {
		t.Fatalf("it is announced to last %v", d)
	}
}
