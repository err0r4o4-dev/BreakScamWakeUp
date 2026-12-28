// Command migrate applies PostgreSQL schema migrations using Goose.
package main

import (
	"context"
	"fmt"
	"os"
	"time"

	"breakscamwakeup/backend/internal/store"
)

func main() {
	cmd := "up"
	if len(os.Args) > 1 {
		cmd = os.Args[1]
	}
	databaseURL := os.Getenv("DATABASE_URL")
	if databaseURL == "" {
		fmt.Fprintln(os.Stderr, "error: DATABASE_URL is not set")
		os.Exit(1)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	switch cmd {
	case "up":
		if err := store.MigrateUp(ctx, databaseURL); err != nil {
			fmt.Fprintln(os.Stderr, "error:", err)
			os.Exit(1)
		}
		fmt.Println("migrations up to date")
	case "status":
		statuses, err := store.MigrateStatus(ctx, databaseURL)
		if err != nil {
			fmt.Fprintln(os.Stderr, "error:", err)
			os.Exit(1)
		}
		for _, s := range statuses {
			fmt.Printf("%d %s %s\n", s.Source.Version, s.State, s.Source.Path)
		}
	default:
		fmt.Fprintf(os.Stderr, "usage: migrate [up|status]\n")
		os.Exit(2)
	}
}
