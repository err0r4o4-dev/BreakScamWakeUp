//go:build integration

// Package integration checks a whole call against the LiveKit server in infra/compose.yaml.
package integration

import (
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"strings"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/calls"
	"breakscamwakeup/backend/internal/httpapi"
	"breakscamwakeup/backend/internal/rooms"

	"github.com/google/uuid"
	"github.com/livekit/protocol/livekit"
	lksdk "github.com/livekit/server-sdk-go/v2"
	"github.com/pion/webrtc/v4"
	"github.com/pion/webrtc/v4/pkg/media"
)

const userToken, contactToken = "integration-user-token", "integration-contact-token"

// peer sends its own frame repeatedly and reports frames from the other side.
type peer struct {
	room *lksdk.Room
	got  chan string
	gone chan struct{}
}

func join(t *testing.T, url, token, frame string) *peer {
	t.Helper()
	p := &peer{got: make(chan string, 1000), gone: make(chan struct{})}
	cb := lksdk.NewRoomCallback()
	cb.OnDisconnected = func() { close(p.gone) }
	cb.OnTrackSubscribed = func(track *webrtc.TrackRemote, _ *lksdk.RemoteTrackPublication, _ *lksdk.RemoteParticipant) {
		for {
			packet, _, err := track.ReadRTP()
			if err != nil {
				return
			}
			select {
			case p.got <- string(packet.Payload):
			default:
			}
		}
	}
	var err error
	if p.room, err = lksdk.ConnectToRoomWithToken(url, token, cb); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(p.room.Disconnect)
	track, err := lksdk.NewLocalSampleTrack(webrtc.RTPCodecCapability{MimeType: webrtc.MimeTypeOpus, ClockRate: 48000, Channels: 2})
	if err != nil {
		t.Fatal(err)
	}
	if _, err = p.room.LocalParticipant.PublishTrack(track, &lksdk.TrackPublicationOptions{Source: livekit.TrackSource_MICROPHONE}); err != nil {
		t.Fatal(err)
	}
	go func() {
		tick := time.NewTicker(20 * time.Millisecond)
		defer tick.Stop()
		for {
			select {
			case <-p.gone:
				return
			case <-tick.C:
				_ = track.WriteSample(media.Sample{Data: []byte(frame), Duration: 20 * time.Millisecond}, nil)
			}
		}
	}()
	return p
}

func (p *peer) hears(t *testing.T, frame string) {
	t.Helper()
	deadline := time.After(10 * time.Second)
	for count := 0; count < 20; {
		select {
		case got := <-p.got:
			if got == frame {
				count++
			}
		case <-deadline:
			t.Fatalf("heard %d frames from the other side, want 20", count)
		}
	}
}

func (p *peer) disconnected(t *testing.T) {
	t.Helper()
	select {
	case <-p.gone:
	case <-time.After(10 * time.Second):
		t.Fatal("still connected")
	}
}

func request(t *testing.T, method, path string) (int, map[string]any) {
	t.Helper()
	return requestAs(t, userToken, method, path)
}

func requestAs(t *testing.T, token, method, path string) (int, map[string]any) {
	t.Helper()
	var body io.Reader
	if method == "POST" { // the body of a request for help is required, even when empty
		body = strings.NewReader("{}")
	}
	r, _ := http.NewRequest(method, "http://127.0.0.1:8080"+path, body)
	r.Header.Set("Authorization", "Bearer "+token)
	r.Header.Set("Idempotency-Key", uuid.NewString())
	res, err := http.DefaultClient.Do(r)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	var out map[string]any
	_ = json.NewDecoder(res.Body).Decode(&out)
	return res.StatusCode, out
}

func waitRinging(t *testing.T) string {
	t.Helper()
	for end := time.Now().Add(10 * time.Second); time.Now().Before(end); time.Sleep(50 * time.Millisecond) {
		if _, out := request(t, "GET", "/v1/calls"); len(out["items"].([]any)) == 1 {
			return "/v1/calls/" + out["items"].([]any)[0].(map[string]any)["id"].(string)
		}
	}
	t.Fatal("no call arrived: the LiveKit webhook did not reach the backend")
	return ""
}

func waitStatus(t *testing.T, path, want string) {
	t.Helper()
	var got any
	for end := time.Now().Add(10 * time.Second); time.Now().Before(end); time.Sleep(50 * time.Millisecond) {
		_, out := request(t, "GET", path)
		if got = out["call"].(map[string]any)["status"]; got == want {
			return
		}
	}
	t.Fatalf("status = %v, want %s", got, want)
}

func TestCall(t *testing.T) {
	key, secret := os.Getenv("LIVEKIT_API_KEY"), os.Getenv("LIVEKIT_API_SECRET")
	if key == "" || secret == "" {
		t.Fatal("LIVEKIT_API_KEY and LIVEKIT_API_SECRET are not set")
	}
	lk := rooms.New("http://127.0.0.1:7880", "ws://127.0.0.1:7880", key, secret)
	userID := uuid.Must(uuid.NewV7())
	service := calls.NewService(lk, time.Now)
	service.SetContacts(lk, userID, []calls.Contact{{ID: uuid.New(), Name: "first"}, {ID: uuid.New(), Name: "second"}})
	go func() {
		for range time.Tick(time.Second) {
			_ = service.Sweep(context.Background())
		}
	}()
	server := &http.Server{Handler: httpapi.New(httpapi.Config{Calls: service, UserID: userID,
		UserToken: userToken, ContactToken: contactToken, ContactAccess: lk.ContactAccess, LiveKitKey: key, LiveKitSecret: secret, RequireCallOwner: true, Ready: lk.Ready, Log: slog.New(slog.DiscardHandler)})}
	listener, err := net.Listen("tcp", "127.0.0.1:8080")
	if err != nil {
		t.Fatal(err)
	}
	go server.Serve(listener)
	t.Cleanup(func() { _ = server.Close() })
	if code, _ := request(t, "GET", "/readyz"); code != 200 {
		t.Fatal("LiveKit is not ready", code)
	}
	call := func(t *testing.T) *peer {
		access, err := lk.OpenAsCaller(context.Background(), rooms.CallPrefix+uuid.NewString(), userID)
		if err != nil {
			t.Fatal(err)
		}
		return join(t, access.URL, access.Token, "caller-audio")
	}

	t.Run("talk both ways then user ends", func(t *testing.T) {
		caller := call(t)
		path := waitRinging(t)
		code, access := request(t, "POST", path+"/answer")
		if code != 200 {
			t.Fatal(code, access)
		}
		url, token := access["url"].(string), access["token"].(string)
		user := join(t, url, token, "user-audio")
		user.hears(t, "caller-audio")
		caller.hears(t, "user-audio")
		if code, _ := request(t, "POST", path+"/end"); code != 204 {
			t.Fatal(code)
		}
		caller.disconnected(t)
		user.disconnected(t)
		if room, err := lksdk.ConnectToRoomWithToken(url, token, lksdk.NewRoomCallback()); err == nil {
			room.Disconnect()
			t.Fatal("an old token reopened a finished call")
		}
	})
	t.Run("decline disconnects the caller", func(t *testing.T) {
		caller := call(t)
		path := waitRinging(t)
		if code, _ := request(t, "POST", path+"/decline"); code != 204 {
			t.Fatal(code)
		}
		caller.disconnected(t)
		waitStatus(t, path, "declined")
	})
	t.Run("caller reconnects", func(t *testing.T) {
		access, err := lk.OpenAsCaller(context.Background(), rooms.CallPrefix+uuid.NewString(), userID)
		if err != nil {
			t.Fatal(err)
		}
		old := join(t, access.URL, access.Token, "caller-audio")
		path := waitRinging(t)
		_, a := request(t, "POST", path+"/answer")
		user := join(t, a["url"].(string), a["token"].(string), "user-audio")
		caller := join(t, access.URL, access.Token, "caller-again")
		old.disconnected(t)
		user.hears(t, "caller-again")
		time.Sleep(time.Second) // let late events arrive
		waitStatus(t, path, "active")
		caller.room.Disconnect()
		waitStatus(t, path, "ended")
		user.disconnected(t)
	})
	t.Run("caller hangs up", func(t *testing.T) {
		caller := call(t)
		path := waitRinging(t)
		_, access := request(t, "POST", path+"/answer")
		user := join(t, access["url"].(string), access["token"].(string), "user-audio")
		user.hears(t, "caller-audio")
		caller.room.Disconnect()
		waitStatus(t, path, "ended")
		user.disconnected(t)
	})
	t.Run("help isolates the user from the caller", func(t *testing.T) {
		caller := call(t)
		path := waitRinging(t)
		_, access := request(t, "POST", path+"/answer")
		user := join(t, access["url"].(string), access["token"].(string), "user-audio")
		user.hears(t, "caller-audio")
		caller.hears(t, "user-audio")

		code, help := request(t, "POST", path+"/interventions")
		if code != 202 {
			t.Fatal(code, help)
		}
		user.disconnected(t)
		caller.gone = make(chan struct{}) // the caller must stay, hearing nothing
		for end := time.Now().Add(10 * time.Second); ; time.Sleep(50 * time.Millisecond) {
			if code, ring := requestAs(t, contactToken, "GET", "/dev/v1/contact-call"); code == 200 && ring["status"] == "calling" {
				break
			} else if time.Now().After(end) {
				t.Fatal("the contact is never called", code, ring)
			}
		}
		if code, _ := request(t, "POST", path+"/answer"); code != 409 {
			t.Fatal("the user can go back to the caller", code)
		}
		// An old token still opens the caller's room. The server must throw the user out again.
		gone := make(chan struct{})
		cb := lksdk.NewRoomCallback()
		cb.OnDisconnected = func() { close(gone) }
		if back, err := lksdk.ConnectToRoomWithToken(access["url"].(string), access["token"].(string), cb); err == nil {
			t.Cleanup(back.Disconnect)
			select {
			case <-gone:
			case <-time.After(10 * time.Second):
				t.Fatal("the user stayed in the caller's room")
			}
		}
		drain(caller)

		_, mine := requestAs(t, contactToken, "POST", "/dev/v1/contact-call/answer")
		contact := join(t, mine["url"].(string), mine["token"].(string), "contact-audio")
		for end := time.Now().Add(10 * time.Second); ; time.Sleep(50 * time.Millisecond) {
			if _, h := request(t, "GET", path); h["activeInterventionId"] != nil {
				_, h = request(t, "GET", "/v1/interventions/"+h["activeInterventionId"].(string))
				if h["status"] == "briefing" {
					break
				}
			}
			if time.Now().After(end) {
				t.Fatal("the contact is not briefed")
			}
		}
		if code, _ := requestAs(t, contactToken, "POST", "/dev/v1/contact-call/accept"); code != 204 {
			t.Fatal(code)
		}
		code, access = request(t, "POST", path+"/answer")
		if code != 200 {
			t.Fatal(code)
		}
		user = join(t, access["url"].(string), access["token"].(string), "user-audio")
		contact.hears(t, "user-audio")
		user.hears(t, "contact-audio")
		caller.disconnected(t) // the suspicious call is over
		for _, frame := range []string{"user-audio", "contact-audio"} {
			if n, _ := late(caller, frame, 0); n != 0 {
				t.Fatal("the caller heard", frame)
			}
		}
		contact.room.Disconnect()
		waitStatus(t, path, "ended")
		user.disconnected(t)
	})
}

// late counts frames of one kind that arrive in d.
func late(p *peer, frame string, d time.Duration) (n int, last time.Duration) {
	start, end := time.Now(), time.After(d)
	for {
		select {
		case f := <-p.got:
			if f == frame {
				n, last = n+1, time.Since(start)
			}
		case <-end:
			return
		}
	}
}

func drain(p *peer) {
	for len(p.got) > 0 {
		<-p.got
	}
}
