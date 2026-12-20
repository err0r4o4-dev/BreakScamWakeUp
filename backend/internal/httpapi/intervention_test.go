package httpapi

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/calls"

	"github.com/google/uuid"
)

const contactToken = "test-contact-token"

// send is do with an idempotency key, and returns a body of any shape.
func send(h http.Handler, method, path, token, key, body string) (int, any) {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	r.Header.Set("Authorization", "Bearer "+token)
	if key != "" {
		r.Header.Set("Idempotency-Key", key)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	var out any
	_ = json.Unmarshal(w.Body.Bytes(), &out)
	return w.Code, out
}

func TestIntervention(t *testing.T) {
	h, logs := setup(t)
	post := func(body string) {
		t.Helper()
		if code, _ := do(h, "POST", hook, sign(t, secret, body), body); code != 204 {
			t.Fatal(code)
		}
	}
	post(event("participant_joined", "call-a", "caller"))
	_, out := do(h, "GET", "/v1/calls", "Bearer "+userToken, "")
	path := "/v1/calls/" + out["items"].([]any)[0].(map[string]any)["id"].(string)
	_, _ = send(h, "POST", path+"/answer", userToken, "", "")

	_, contacts := send(h, "GET", "/v1/contacts", userToken, "", "")
	contact := contacts.([]any)[0].(map[string]any)
	if contact["name"] != "ลูก" || contact["priority"] != 1.0 || contact["testedAt"] != nil {
		t.Fatal(contact)
	}

	const key = "0123456789abcdef"
	start := path + "/interventions"
	for body, key := range map[string]string{`{}`: "short", `{"contactId":"x"}`: key, `{"phone":"+66000000000"}`: key,
		`{"contactId":"` + uuid.NewString() + `"}`: key, ``: key} {
		if code, _ := send(h, "POST", start, userToken, key, body); code != 422 {
			t.Fatal(body, key, code)
		}
	}
	if code, _ := send(h, "POST", start, "wrong", key, `{}`); code != 401 {
		t.Fatal(code)
	}
	code, started := send(h, "POST", start, userToken, key, `{}`)
	if code != 202 || started.(map[string]any)["trigger"] != "user" || started.(map[string]any)["countdownEndsAt"] != nil {
		t.Fatal(code, started)
	}
	id := started.(map[string]any)["id"].(string)
	if code, _ := send(h, "POST", start, userToken, key+"-2", `{}`); code != 409 {
		t.Fatal(code)
	}
	if code, _ := send(h, "POST", start, userToken, key, `{"contactId":"`+contact["id"].(string)+`"}`); code != 422 {
		t.Fatal("a key answered a different request", code)
	}
	if code, _ := send(h, "GET", "/v1/interventions/"+uuid.NewString(), userToken, "", ""); code != 404 {
		t.Fatal(code)
	}
	wait := func(want string) map[string]any {
		t.Helper()
		var got map[string]any
		for range 100 {
			_, body := send(h, "GET", "/v1/interventions/"+id, userToken, "", "")
			if got = body.(map[string]any); got["status"] == want && len(got["attempts"].([]any)) > 0 {
				return got
			}
			time.Sleep(10 * time.Millisecond)
		}
		t.Fatal("want", want, "got", got)
		return nil
	}
	got := wait("calling")
	if got["currentContactId"] != contact["id"] || got["attempts"].([]any)[0].(map[string]any)["status"] != "ringing" {
		t.Fatal(got)
	}
	_, detail := send(h, "GET", path, userToken, "", "")
	if detail.(map[string]any)["activeInterventionId"] != id {
		t.Fatal(detail)
	}

	const dev = "/dev/v1/contact-call"
	for _, wrong := range []string{userToken, ""} { // the two tokens never stand in for each other
		if code, _ := send(h, "GET", dev, wrong, "", ""); code != 401 {
			t.Fatal(code)
		}
	}
	if code, _ := send(h, "GET", "/v1/calls", contactToken, "", ""); code != 401 {
		t.Fatal("a contact can see calls", code)
	}
	if code, ring := send(h, "GET", dev, contactToken, "", ""); code != 200 || ring.(map[string]any)["name"] != "ลูก" || len(ring.(map[string]any)) != 2 {
		t.Fatal(code, ring)
	}
	code, access := send(h, "POST", dev+"/answer", contactToken, "", "")
	if code != 200 || access.(map[string]any)["token"] == "" {
		t.Fatal(code, access)
	}
	if code, _ := send(h, "POST", dev+"/accept", contactToken, "", ""); code != 409 {
		t.Fatal("accepted before joining", code)
	}
	room := grantRoom(t, access.(map[string]any)["token"].(string))
	if !strings.HasPrefix(room, calls.HelpPrefix) {
		t.Fatal(room)
	}
	post(event("participant_joined", room, "contact"))
	wait("briefing")
	if code, _ := send(h, "POST", path+"/answer", userToken, "", ""); code != 409 {
		t.Fatal(code)
	}
	if code, _ := send(h, "POST", dev+"/accept", contactToken, "", ""); code != 204 {
		t.Fatal(code)
	}
	wait("connected")
	if _, mine := send(h, "POST", path+"/answer", userToken, "", ""); grantRoom(t, mine.(map[string]any)["token"].(string)) != room {
		t.Fatal("the user joins another room")
	}
	post(event("participant_left", room, "contact"))
	wait("completed")
	if code, _ := send(h, "GET", dev, contactToken, "", ""); code != 204 {
		t.Fatal(code)
	}
	for _, private := range []string{"ลูก", contactToken, room, "+66"} {
		if strings.Contains(logs.String(), private) {
			t.Fatal("log holds", private)
		}
	}
}

func TestUserBroughtBackByAnOldTokenIsRemoved(t *testing.T) {
	var removed int
	h, user := setupHelp(t, func(context.Context, string, uuid.UUID) error { removed++; return nil })
	body := event("participant_joined", "call-a", "caller")
	_, _ = do(h, "POST", hook, sign(t, secret, body), body)
	_, out := do(h, "GET", "/v1/calls", "Bearer "+userToken, "")
	path := "/v1/calls/" + out["items"].([]any)[0].(map[string]any)["id"].(string)
	_, _ = send(h, "POST", path+"/answer", userToken, "", "")
	if code, _ := send(h, "POST", path+"/interventions", userToken, "0123456789abcdef", `{}`); code != 202 || removed != 1 {
		t.Fatal(code, removed)
	}
	body = event("participant_joined", "call-a", user.String())
	if code, _ := do(h, "POST", hook, sign(t, secret, body), body); code != 204 || removed != 2 {
		t.Fatal(code, removed)
	}
}

func TestDevContactIsOffWithoutItsToken(t *testing.T) {
	h := New(Config{UserToken: userToken, Log: slog.New(slog.DiscardHandler)})
	if code, _ := send(h, "GET", "/dev/v1/contact-call", "", "", ""); code != 404 {
		t.Fatal(code)
	}
}
