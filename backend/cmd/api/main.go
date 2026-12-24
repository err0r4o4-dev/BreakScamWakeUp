// Command api runs the backend for local development.
package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"
	"breakscamwakeup/backend/internal/httpapi"
	"breakscamwakeup/backend/internal/rooms"

	"github.com/google/uuid"
)

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	if err := run(log); err != nil {
		log.Error("stopped", "error", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger) error {
	// There is no real sign-in yet, so refuse to start anywhere else.
	if os.Getenv("APP_ENV") != "development" {
		return errors.New("APP_ENV must be development: real sign-in is not implemented")
	}
	env := map[string]string{}
	for _, name := range []string{"LIVEKIT_API_KEY", "LIVEKIT_API_SECRET", "DEV_USER_TOKEN"} {
		if env[name] = os.Getenv(name); env[name] == "" {
			return fmt.Errorf("%s is not set", name)
		}
	}
	if len(env["DEV_USER_TOKEN"]) < 32 || len(env["LIVEKIT_API_SECRET"]) < 32 {
		return errors.New("DEV_USER_TOKEN and LIVEKIT_API_SECRET need at least 32 characters")
	}
	contactToken := os.Getenv("DEV_CONTACT_TOKEN")
	if contactToken != "" && (len(contactToken) < 32 || contactToken == env["DEV_USER_TOKEN"]) {
		return errors.New("DEV_CONTACT_TOKEN needs at least 32 characters and must differ from DEV_USER_TOKEN")
	}
	jwtSecret := os.Getenv("JWT_SECRET")
	if jwtSecret != "" && (len(jwtSecret) < 32 || jwtSecret == env["LIVEKIT_API_SECRET"] ||
		jwtSecret == env["DEV_USER_TOKEN"] || jwtSecret == contactToken) {
		return errors.New("JWT_SECRET needs at least 32 characters and must differ from the other secrets and tokens")
	}
	var authService *auth.Service
	if loginPhone, otpCode := os.Getenv("DEV_LOGIN_PHONE"), os.Getenv("DEV_OTP_CODE"); loginPhone != "" && otpCode != "" && jwtSecret != "" {
		authService = auth.New(auth.Config{Phone: loginPhone, OTPCode: otpCode, JWTSecret: jwtSecret})
	}
	lk := rooms.New(or("LIVEKIT_URL", "http://127.0.0.1:7880"), or("LIVEKIT_PUBLIC_URL", "ws://127.0.0.1:7880"),
		env["LIVEKIT_API_KEY"], env["LIVEKIT_API_SECRET"])
	service := calls.NewService(lk, time.Now)
	if contactToken != "" { // simulated people: no real dialing yet
		service.SetContacts(lk, []calls.Contact{
			{ID: uuid.Must(uuid.NewV7()), Name: "ลูก (จำลอง)", Relationship: "ลูก", Phone: "+66000000001"},
			{ID: uuid.Must(uuid.NewV7()), Name: "พี่ (จำลอง)", Relationship: "พี่", Phone: "+66000000002"},
		})
	}
	server := &http.Server{
		Addr: or("HTTP_ADDR", "127.0.0.1:8080"),
		Handler: httpapi.New(httpapi.Config{Calls: service, UserID: uuid.New(), UserToken: env["DEV_USER_TOKEN"], JWTSecret: jwtSecret,
			Auth: authService, ContactToken: contactToken, ContactAccess: lk.ContactAccess,
			LiveKitKey: env["LIVEKIT_API_KEY"], LiveKitSecret: env["LIVEKIT_API_SECRET"], Ready: lk.Ready, Log: log,
			SpecPath: or("API_SPEC_PATH", "../docs/openapi.yaml")}),
		ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 15 * time.Second, IdleTimeout: time.Minute,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	go sweep(ctx, service, log)
	failed := make(chan error, 1)
	go func() { failed <- server.ListenAndServe() }()
	log.Info("listening", "addr", server.Addr)
	if host, _, err := net.SplitHostPort(server.Addr); err == nil && !net.ParseIP(host).IsLoopback() {
		log.Warn("reachable from other devices without encryption: use synthetic calls on a trusted network only")
	}
	select {
	case err := <-failed:
		return err
	case <-ctx.Done():
	}
	shutdown, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	return server.Shutdown(shutdown)
}

func sweep(ctx context.Context, service *calls.Service, log *slog.Logger) {
	tick := time.NewTicker(5 * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			if err := service.Sweep(ctx); err != nil {
				log.Error("sweep failed", "error", calls.LogSafe(err))
			}
		}
	}
}

func or(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}
