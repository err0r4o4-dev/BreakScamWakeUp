// Package rooms connects the call service to LiveKit.
package rooms

import (
	"context"
	"encoding/json"
	"errors"
	"slices"
	"time"

	"breakscamwakeup/backend/internal/calls"

	"github.com/google/uuid"
	"github.com/livekit/protocol/auth"
	"github.com/livekit/protocol/livekit"
	lksdk "github.com/livekit/server-sdk-go/v2"
	"github.com/twitchtv/twirp"
)

const (
	// CallerIdentity is the identity of the person calling in.
	CallerIdentity = "caller"
	// ContactIdentity is the identity of a trusted contact in a room of their own.
	ContactIdentity = "contact"
	// CallPrefix starts the name of every room that holds a call.
	CallPrefix = "call-"
	// WorkerName must match AGENT_NAME in ai-worker/worker/main.py.
	WorkerName = "scam-analysis"
	// tokenTTL only limits joining. LiveKit renews the token while a participant stays connected.
	tokenTTL = 5 * time.Minute
	// userTokenTTL is how long the user's token for a call may be used to join. The app joins at once, and asks
	// again to rejoin. A longer one would still open the caller's room for a while after the user moved to a contact.
	userTokenTTL = time.Minute
)

type LiveKit struct {
	client                 *lksdk.RoomServiceClient
	workers                *lksdk.AgentDispatchClient
	publicURL, key, secret string
}

// New takes the URL this server uses and the URL apps use, which differ when apps run on other devices.
func New(serverURL, publicURL, key, secret string) *LiveKit {
	return &LiveKit{lksdk.NewRoomServiceClient(serverURL, key, secret),
		lksdk.NewAgentDispatchServiceClient(serverURL, key, secret), publicURL, key, secret}
}

func (l *LiveKit) Access(room string, user uuid.UUID) (calls.Access, error) {
	return l.access(room, user.String(), userTokenTTL)
}

// OpenAsCaller creates a room and lets a development client act as the caller.
// When an owner user ID is provided, it is stored in room metadata for the LiveKit webhook.
func (l *LiveKit) OpenAsCaller(ctx context.Context, room string, owner ...uuid.UUID) (calls.Access, error) {
	req := &livekit.CreateRoomRequest{Name: room, MaxParticipants: 4, EmptyTimeout: uint32(tokenTTL.Seconds())}
	if len(owner) > 0 && owner[0] != uuid.Nil {
		meta, err := json.Marshal(map[string]string{"userId": owner[0].String()})
		if err != nil {
			return calls.Access{}, err
		}
		req.Metadata = string(meta)
	}
	_, err := l.client.CreateRoom(ctx, req)
	if err != nil {
		return calls.Access{}, err
	}
	return l.access(room, CallerIdentity, tokenTTL)
}

// Dial opens a room where a simulated contact can answer. No phone number is called.
func (l *LiveKit) Dial(ctx context.Context, room string, _ calls.Contact) error {
	_, err := l.client.CreateRoom(ctx, &livekit.CreateRoomRequest{Name: room, MaxParticipants: 2,
		EmptyTimeout: uint32(tokenTTL.Seconds())})
	return err
}

// ContactAccess lets a development client act as the contact who was dialed.
func (l *LiveKit) ContactAccess(room string) (calls.Access, error) {
	return l.access(room, ContactIdentity, tokenTTL)
}

func (l *LiveKit) access(room, identity string, ttl time.Duration) (calls.Access, error) {
	yes, no := true, false
	grant := &auth.VideoGrant{RoomJoin: true, Room: room, CanSubscribe: &yes, CanPublishData: &no}
	grant.SetCanPublishSources([]livekit.TrackSource{livekit.TrackSource_MICROPHONE})
	token, err := auth.NewAccessToken(l.key, l.secret).
		SetIdentity(identity).SetValidFor(ttl).SetVideoGrant(grant).ToJWT()
	return calls.Access{URL: l.publicURL, Token: token, ExpiresAt: time.Now().Add(ttl)}, err
}

func (l *LiveKit) Close(ctx context.Context, room string) error {
	_, err := l.client.DeleteRoom(ctx, &livekit.DeleteRoomRequest{Room: room})
	return ignoreGone(err)
}

// Remove returns only after the room no longer lists the user.
func (l *LiveKit) Remove(ctx context.Context, room string, user uuid.UUID) error {
	for {
		_, err := l.client.RemoveParticipant(ctx, &livekit.RoomParticipantIdentity{Room: room, Identity: user.String()})
		if ignoreGone(err) != nil {
			return err
		}
		list, err := l.client.ListParticipants(ctx, &livekit.ListParticipantsRequest{Room: room})
		if ignoreGone(err) != nil {
			return err
		}
		if !slices.ContainsFunc(list.GetParticipants(), func(p *livekit.ParticipantInfo) bool { return p.Identity == user.String() }) {
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(100 * time.Millisecond):
		}
	}
}

// StartWorker passes the job as metadata, which only the worker that takes it can read.
func (l *LiveKit) StartWorker(ctx context.Context, room string, job calls.Job) (string, error) {
	metadata, err := json.Marshal(map[string]string{"callId": job.CallID.String(), "user": job.UserID.String(), "token": job.Token})
	if err != nil {
		return "", err
	}
	d, err := l.workers.CreateDispatch(ctx, &livekit.CreateAgentDispatchRequest{AgentName: WorkerName, Room: room, Metadata: string(metadata)})
	return d.GetId(), err
}

func (l *LiveKit) StopWorker(ctx context.Context, room, id string) error {
	_, err := l.workers.DeleteDispatch(ctx, &livekit.DeleteAgentDispatchRequest{DispatchId: id, Room: room})
	return ignoreGone(err)
}

func ignoreGone(err error) error {
	var e twirp.Error
	if errors.As(err, &e) && e.Code() == twirp.NotFound {
		return nil
	}
	return err
}

func (l *LiveKit) Ready(ctx context.Context) error {
	_, err := l.client.ListRooms(ctx, &livekit.ListRoomsRequest{Names: []string{"readiness"}})
	return err
}
