// Command devtoken prints a JWT for testing the user routes. Development only.
package main

import (
	"flag"
	"fmt"
	"os"
	"time"

	"breakscamwakeup/backend/internal/devjwt"
)

const maxTTL = 24 * time.Hour

func main() {
	ttl := flag.Duration("ttl", 15*time.Minute, "how long the token works, at most 24h")
	flag.Parse()
	secret := os.Getenv("JWT_SECRET")
	if os.Getenv("APP_ENV") != "development" || len(secret) < 32 || *ttl <= 0 || *ttl > maxTTL {
		fmt.Fprintln(os.Stderr, "error: needs APP_ENV=development, JWT_SECRET of at least 32 characters, and -ttl up to 24h")
		os.Exit(1)
	}
	token, err := devjwt.Issue(secret, *ttl)
	if err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		os.Exit(1)
	}
	fmt.Println(token)
}
