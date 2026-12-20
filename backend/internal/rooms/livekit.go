// Package rooms connects the call service to LiveKit.
package rooms

import (
	"context"
	"encoding/json"
	"errors"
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
	// CallPrefix starts the name of every room that holds a call.
	CallPrefix = "call-"
	// WorkerName must match AGENT_NAME in ai-worker/worker/main.py.
	WorkerName = "scam-analysis"
	// tokenTTL only limits joining. LiveKit renews the token while a participant stays connected.
	tokenTTL = 5 * time.Minute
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
	return l.access(room, user.String())
}

// OpenAsCaller creates a room and lets a development client act as the caller.
func (l *LiveKit) OpenAsCaller(ctx context.Context, room string) (calls.Access, error) {
	_, err := l.client.CreateRoom(ctx, &livekit.CreateRoomRequest{Name: room, MaxParticipants: 4,
		EmptyTimeout: uint32(tokenTTL.Seconds())})
	if err != nil {
		return calls.Access{}, err
	}
	return l.access(room, CallerIdentity)
}

func (l *LiveKit) access(room, identity string) (calls.Access, error) {
	yes, no := true, false
	grant := &auth.VideoGrant{RoomJoin: true, Room: room, CanSubscribe: &yes, CanPublishData: &no}
	grant.SetCanPublishSources([]livekit.TrackSource{livekit.TrackSource_MICROPHONE})
	token, err := auth.NewAccessToken(l.key, l.secret).
		SetIdentity(identity).SetValidFor(tokenTTL).SetVideoGrant(grant).ToJWT()
	return calls.Access{URL: l.publicURL, Token: token, ExpiresAt: time.Now().Add(tokenTTL)}, err
}

func (l *LiveKit) Close(ctx context.Context, room string) error {
	_, err := l.client.DeleteRoom(ctx, &livekit.DeleteRoomRequest{Room: room})
	return ignoreGone(err)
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
