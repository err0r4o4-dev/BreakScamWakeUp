// Command devcall opens a room and prints access for a client that plays the caller. Development only.
package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"time"

	"breakscamwakeup/backend/internal/rooms"

	"github.com/google/uuid"
)

func main() {
	if os.Getenv("APP_ENV") != "development" {
		fmt.Fprintln(os.Stderr, "error: APP_ENV must be development")
		os.Exit(1)
	}
	server, public := os.Getenv("LIVEKIT_URL"), os.Getenv("LIVEKIT_PUBLIC_URL")
	if server == "" {
		server = "http://127.0.0.1:7880"
	}
	if public == "" {
		public = "ws://127.0.0.1:7880"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	lk := rooms.New(server, public, os.Getenv("LIVEKIT_API_KEY"), os.Getenv("LIVEKIT_API_SECRET"))
	access, err := lk.OpenAsCaller(ctx, rooms.CallPrefix+uuid.NewString())
	if err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		os.Exit(1)
	}
	_ = json.NewEncoder(os.Stdout).Encode(map[string]string{"url": access.URL, "token": access.Token})
}
