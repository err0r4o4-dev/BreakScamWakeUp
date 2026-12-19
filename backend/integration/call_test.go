//go:build integration

// Package integration checks a whole call against the LiveKit server in infra/compose.yaml.
package integration

import (
	"context"
	"encoding/json"
	"log/slog"
	"net"
	"net/http"
	"os"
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

const userToken = "integration-user-token"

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
	r, _ := http.NewRequest(method, "http://127.0.0.1:8080"+path, nil)
	r.Header.Set("Authorization", "Bearer "+userToken)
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
	server := &http.Server{Handler: httpapi.New(httpapi.Config{Calls: calls.NewService(lk, time.Now), UserID: uuid.New(),
		UserToken: userToken, LiveKitKey: key, LiveKitSecret: secret, Ready: lk.Ready, Log: slog.New(slog.DiscardHandler)})}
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
		access, err := lk.OpenAsCaller(context.Background(), rooms.CallPrefix+uuid.NewString())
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
		access, err := lk.OpenAsCaller(context.Background(), rooms.CallPrefix+uuid.NewString())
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
}
