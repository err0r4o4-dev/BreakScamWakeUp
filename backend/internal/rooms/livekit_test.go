package rooms

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"slices"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/livekit/protocol/auth"
	"github.com/livekit/protocol/livekit"
	"google.golang.org/protobuf/proto"
)

const testSecret = "test-secret-that-is-long-enough-000"

func verifyToken(t *testing.T, token string) (*auth.ClaimGrants, time.Duration) {
	t.Helper()
	v, err := auth.ParseAPIToken(token)
	if err != nil {
		t.Fatal(err)
	}
	claims, grants, err := v.Verify(testSecret)
	if err != nil {
		t.Fatal(err)
	}
	return grants, claims.ExpiresAt.Time.Sub(claims.NotBefore.Time)
}

func lifetime(t *testing.T, token string) time.Duration {
	t.Helper()
	_, d := verifyToken(t, token)
	return d
}

func writeProto(t *testing.T, w http.ResponseWriter, msg proto.Message) {
	t.Helper()
	raw, err := proto.Marshal(msg)
	if err != nil {
		t.Fatal(err)
	}
	w.Header().Set("Content-Type", "application/protobuf")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(raw)
}

func writeTwirpError(w http.ResponseWriter, status int, code, msg string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]string{"code": code, "msg": msg})
}

func readProto(t *testing.T, r *http.Request, dst proto.Message) {
	t.Helper()
	body, err := io.ReadAll(r.Body)
	if err != nil {
		t.Fatal(err)
	}
	if err := proto.Unmarshal(body, dst); err != nil {
		t.Fatal(err)
	}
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

func TestRemoveRetriesUntilUserIsGone(t *testing.T) {
	userID := uuid.New()
	var removeCalls, listCalls atomic.Int32

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/twirp/livekit.RoomService/RemoveParticipant":
			var req livekit.RoomParticipantIdentity
			readProto(t, r, &req)
			if req.Room != "call-1" || req.Identity != userID.String() {
				t.Errorf("RemoveParticipant req = (%q, %q), want (call-1, %s)", req.Room, req.Identity, userID)
			}
			removeCalls.Add(1)
			writeProto(t, w, &livekit.RemoveParticipantResponse{})
		case "/twirp/livekit.RoomService/ListParticipants":
			var req livekit.ListParticipantsRequest
			readProto(t, r, &req)
			if req.Room != "call-1" {
				t.Errorf("ListParticipants room = %q, want call-1", req.Room)
			}
			n := listCalls.Add(1)
			participants := []*livekit.ParticipantInfo{{Identity: CallerIdentity}}
			if n < 3 {
				participants = append(participants, &livekit.ParticipantInfo{Identity: userID.String()})
			}
			writeProto(t, w, &livekit.ListParticipantsResponse{Participants: participants})
		default:
			t.Errorf("unexpected path %s", r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	lk := New(srv.URL, "ws://public.test", "key", testSecret)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()

	if err := lk.Remove(ctx, "call-1", userID); err != nil {
		t.Fatalf("Remove returned error: %v", err)
	}
	if removeCalls.Load() != 3 || listCalls.Load() != 3 {
		t.Fatalf("calls = (remove=%d, list=%d), want (3, 3)", removeCalls.Load(), listCalls.Load())
	}
}

func TestRemoveFailsOnTimeoutOrNonNotFoundError(t *testing.T) {
	userID := uuid.New()

	t.Run("timeout while user stays in room", func(t *testing.T) {
		var listCalls atomic.Int32
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			switch r.URL.Path {
			case "/twirp/livekit.RoomService/RemoveParticipant":
				writeProto(t, w, &livekit.RemoveParticipantResponse{})
			case "/twirp/livekit.RoomService/ListParticipants":
				listCalls.Add(1)
				writeProto(t, w, &livekit.ListParticipantsResponse{
					Participants: []*livekit.ParticipantInfo{{Identity: userID.String()}},
				})
			default:
				w.WriteHeader(http.StatusNotFound)
			}
		}))
		defer srv.Close()

		lk := New(srv.URL, "ws://public.test", "key", testSecret)
		ctx, cancel := context.WithTimeout(context.Background(), 250*time.Millisecond)
		defer cancel()

		err := lk.Remove(ctx, "call-stuck", userID)
		if !errors.Is(err, context.DeadlineExceeded) {
			t.Fatalf("Remove timeout err = %v, want DeadlineExceeded", err)
		}
		if listCalls.Load() < 2 {
			t.Fatalf("expected retries before timeout, got %d list calls", listCalls.Load())
		}
	})

	t.Run("non-not_found error from RemoveParticipant", func(t *testing.T) {
		var listCalls atomic.Int32
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			switch r.URL.Path {
			case "/twirp/livekit.RoomService/RemoveParticipant":
				writeTwirpError(w, http.StatusInternalServerError, "internal", "livekit error")
			case "/twirp/livekit.RoomService/ListParticipants":
				listCalls.Add(1)
				writeProto(t, w, &livekit.ListParticipantsResponse{})
			default:
				w.WriteHeader(http.StatusNotFound)
			}
		}))
		defer srv.Close()

		lk := New(srv.URL, "ws://public.test", "key", testSecret)
		if err := lk.Remove(context.Background(), "call-err", userID); err == nil {
			t.Fatal("Remove succeeded on internal error, want error")
		}
		if listCalls.Load() != 0 {
			t.Fatalf("ListParticipants called %d times after RemoveParticipant error", listCalls.Load())
		}
	})

	t.Run("non-not_found error from ListParticipants", func(t *testing.T) {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			switch r.URL.Path {
			case "/twirp/livekit.RoomService/RemoveParticipant":
				writeProto(t, w, &livekit.RemoveParticipantResponse{})
			case "/twirp/livekit.RoomService/ListParticipants":
				writeTwirpError(w, http.StatusServiceUnavailable, "unavailable", "livekit down")
			default:
				w.WriteHeader(http.StatusNotFound)
			}
		}))
		defer srv.Close()

		lk := New(srv.URL, "ws://public.test", "key", testSecret)
		if err := lk.Remove(context.Background(), "call-err", userID); err == nil {
			t.Fatal("Remove succeeded on ListParticipants error, want error")
		}
	})
}

func TestCloseRemoveAndStopWorkerSucceedWhenNotFound(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		writeTwirpError(w, http.StatusNotFound, "not_found", "already gone")
	}))
	defer srv.Close()

	lk := New(srv.URL, "ws://public.test", "key", testSecret)
	ctx := context.Background()

	if err := lk.Close(ctx, "call-gone"); err != nil {
		t.Fatalf("Close not_found = %v, want nil", err)
	}
	if err := lk.Remove(ctx, "call-gone", uuid.New()); err != nil {
		t.Fatalf("Remove not_found = %v, want nil", err)
	}
	if err := lk.StopWorker(ctx, "call-gone", "dispatch-gone"); err != nil {
		t.Fatalf("StopWorker not_found = %v, want nil", err)
	}

	errSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		writeTwirpError(w, http.StatusInternalServerError, "internal", "boom")
	}))
	defer errSrv.Close()

	lkErr := New(errSrv.URL, "ws://public.test", "key", testSecret)
	if err := lkErr.Close(ctx, "call-err"); err == nil {
		t.Fatal("Close internal error = nil, want error")
	}
	if err := lkErr.StopWorker(ctx, "call-err", "dispatch-err"); err == nil {
		t.Fatal("StopWorker internal error = nil, want error")
	}
}

func TestTokensScopeRoomMicOnlyAndNoData(t *testing.T) {
	ownerID := uuid.New()
	var gotMetadata string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/twirp/livekit.RoomService/CreateRoom" {
			t.Errorf("unexpected path %s", r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
			return
		}
		var req livekit.CreateRoomRequest
		readProto(t, r, &req)
		gotMetadata = req.Metadata
		writeProto(t, w, &livekit.Room{Name: req.Name})
	}))
	defer srv.Close()

	lk := New(srv.URL, "ws://public.test", "key", testSecret)
	userID := uuid.New()

	userAccess, err := lk.Access("call-user-room", userID)
	if err != nil {
		t.Fatal(err)
	}
	callerAccess, err := lk.OpenAsCaller(context.Background(), "call-caller-room", ownerID)
	if err != nil {
		t.Fatal(err)
	}
	contactAccess, err := lk.ContactAccess("help-contact-room")
	if err != nil {
		t.Fatal(err)
	}

	if gotMetadata != `{"userId":"`+ownerID.String()+`"}` {
		t.Fatalf("CreateRoom metadata = %q", gotMetadata)
	}

	cases := []struct {
		name     string
		token    string
		room     string
		identity string
	}{
		{"user", userAccess.Token, "call-user-room", userID.String()},
		{"caller", callerAccess.Token, "call-caller-room", CallerIdentity},
		{"contact", contactAccess.Token, "help-contact-room", ContactIdentity},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			grants, _ := verifyToken(t, tc.token)
			if grants.Identity != tc.identity {
				t.Fatalf("identity = %q, want %q", grants.Identity, tc.identity)
			}
			v := grants.Video
			if v == nil || !v.RoomJoin || v.Room != tc.room {
				t.Fatalf("video grant room = %+v, want RoomJoin=true Room=%q", v, tc.room)
			}
			if v.CanSubscribe == nil || !*v.CanSubscribe {
				t.Fatalf("CanSubscribe = %v, want true", v.CanSubscribe)
			}
			if v.CanPublishData == nil || *v.CanPublishData {
				t.Fatalf("CanPublishData = %v, want false", v.CanPublishData)
			}
			wantSources := []string{"microphone"}
			if !slices.Equal(v.CanPublishSources, wantSources) {
				t.Fatalf("CanPublishSources = %v, want %v", v.CanPublishSources, wantSources)
			}
		})
	}
}
