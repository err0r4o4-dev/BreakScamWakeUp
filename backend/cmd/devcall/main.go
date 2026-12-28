// Command devcall opens a room and prints access for a client that plays the caller. Development only.
package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"time"

	"breakscamwakeup/backend/internal/rooms"

	"github.com/google/uuid"
)

func main() {
	userFlag := flag.String("user", "", "owner user UUID stored in LiveKit room metadata")
	flag.Parse()

	if os.Getenv("APP_ENV") != "development" {
		fmt.Fprintln(os.Stderr, "error: APP_ENV must be development")
		os.Exit(1)
	}
	var owner uuid.UUID
	if *userFlag != "" {
		id, err := uuid.Parse(*userFlag)
		if err != nil {
			fmt.Fprintln(os.Stderr, "error: -user must be a valid UUID")
			os.Exit(1)
		}
		owner = id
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
	access, err := lk.OpenAsCaller(ctx, rooms.CallPrefix+uuid.NewString(), owner)
	if err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		os.Exit(1)
	}
	_ = json.NewEncoder(os.Stdout).Encode(map[string]string{"url": access.URL, "token": access.Token})
}
