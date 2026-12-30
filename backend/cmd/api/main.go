// Command api runs the backend for local development and team staging.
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
	"regexp"
	"strings"
	"syscall"
	"time"

	"breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"
	"breakscamwakeup/backend/internal/httpapi"
	"breakscamwakeup/backend/internal/rooms"
	"breakscamwakeup/backend/internal/store"

	"github.com/google/uuid"
)

const defaultDevOwnerPhone = "+66000000000"

var (
	e164Pattern    = regexp.MustCompile(`^\+[1-9][0-9]{7,14}$`)
	otpCodePattern = regexp.MustCompile(`^[0-9]{6}$`)
)

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	if err := run(log); err != nil {
		log.Error("stopped", "error", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger) error {
	// There is no real SMS sign-in yet, so refuse to start anywhere else.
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

	loginPhones, otpCode, err := parseDevAuthEnv(os.Getenv("DEV_LOGIN_PHONE"), os.Getenv("DEV_OTP_CODE"))
	if err != nil {
		return err
	}
	if (len(loginPhones) > 0 || otpCode != "") && (len(loginPhones) == 0 || otpCode == "" || jwtSecret == "") {
		var missing []string
		if len(loginPhones) == 0 {
			missing = append(missing, "DEV_LOGIN_PHONE")
		}
		if otpCode == "" {
			missing = append(missing, "DEV_OTP_CODE")
		}
		if jwtSecret == "" {
			missing = append(missing, "JWT_SECRET")
		}
		log.Warn("dev auth disabled: missing required variables", "missing", strings.Join(missing, ", "))
	}

	trustCF, err := parseOptionalBool("TRUST_CLOUDFLARE_PROXY", os.Getenv("TRUST_CLOUDFLARE_PROXY"))
	if err != nil {
		return err
	}

	databaseURL := os.Getenv("DATABASE_URL")
	phoneEncRaw := os.Getenv("PHONE_ENC_KEY")
	phoneHashRaw := os.Getenv("PHONE_HASH_KEY")
	redisURL := os.Getenv("REDIS_URL")

	var (
		pgStore          *store.PostgresStore
		redisStore       *store.RedisStore
		authStore        auth.Store
		userStore        auth.UserStore
		authLimiter      auth.Limiter
		devUserID        uuid.UUID
		requireCallOwner bool
	)

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	if databaseURL != "" {
		encKey, err := store.ParseHexKey("PHONE_ENC_KEY", phoneEncRaw)
		if err != nil {
			return err
		}
		hashKey, err := store.ParseHexKey("PHONE_HASH_KEY", phoneHashRaw)
		if err != nil {
			return err
		}
		cipher, err := store.NewPhoneCipher(encKey, hashKey)
		if err != nil {
			return errors.New("PHONE_ENC_KEY and PHONE_HASH_KEY must be distinct 32-byte keys")
		}
		connectCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
		pgStore, err = store.Open(connectCtx, databaseURL, cipher)
		cancel()
		if err != nil {
			return err
		}
		defer pgStore.Close()

		devOwnerPhone := defaultDevOwnerPhone
		if len(loginPhones) > 0 {
			devOwnerPhone = loginPhones[0]
		}
		userCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
		devUserID, err = pgStore.EnsureUserByPhone(userCtx, devOwnerPhone)
		cancel()
		if err != nil {
			return errors.New("ensure development user in database (run migrate up first)")
		}
		authStore = pgStore
		userStore = pgStore
		requireCallOwner = true
	} else {
		if phoneEncRaw != "" || phoneHashRaw != "" {
			return errors.New("DATABASE_URL is not set while PHONE_ENC_KEY or PHONE_HASH_KEY is configured")
		}
		memStore := auth.NewMemoryStore()
		devOwnerPhone := defaultDevOwnerPhone
		if len(loginPhones) > 0 {
			devOwnerPhone = loginPhones[0]
		}
		devUserID, err = memStore.EnsureUserByPhone(devOwnerPhone)
		if err != nil {
			return err
		}
		authStore = memStore
		userStore = memStore
		log.Warn("using in-memory store: DATABASE_URL is not set; data will be lost on restart")
	}

	if redisURL != "" {
		redisCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
		redisStore, err = store.OpenRedis(redisCtx, redisURL)
		cancel()
		if err != nil {
			return err
		}
		defer redisStore.Close()
		authLimiter = redisStore
	}

	var authService *auth.Service
	if len(loginPhones) > 0 && otpCode != "" && jwtSecret != "" {
		authService = auth.New(auth.Config{
			Phones:    loginPhones,
			OTPCode:   otpCode,
			JWTSecret: jwtSecret,
			Store:     authStore,
			Limiter:   authLimiter,
		})
	}

	lk := rooms.New(or("LIVEKIT_URL", "http://127.0.0.1:7880"), or("LIVEKIT_PUBLIC_URL", "ws://127.0.0.1:7880"),
		env["LIVEKIT_API_KEY"], env["LIVEKIT_API_SECRET"])
	service := calls.NewService(lk, time.Now)
	if pgStore != nil {
		service.SetContactStore(pgStore)
		if contactToken != "" {
			service.SetDialer(lk)
		}
	} else if contactToken != "" { // simulated people: no real dialing yet
		service.SetContacts(lk, devUserID, []calls.Contact{
			{ID: uuid.Must(uuid.NewV7()), Name: "ลูก (จำลอง)", Relationship: "ลูก", Phone: "+66000000001"},
			{ID: uuid.Must(uuid.NewV7()), Name: "พี่ (จำลอง)", Relationship: "พี่", Phone: "+66000000002"},
		})
	}

	ready := func(ctx context.Context) error {
		if pgStore != nil {
			if err := pgStore.Ready(ctx); err != nil {
				return err
			}
		}
		if redisStore != nil {
			if err := redisStore.Ready(ctx); err != nil {
				return err
			}
		}
		return lk.Ready(ctx)
	}

	server := &http.Server{
		Addr: or("HTTP_ADDR", "127.0.0.1:8080"),
		Handler: httpapi.New(httpapi.Config{
			Calls:                service,
			UserID:               devUserID,
			UserToken:            env["DEV_USER_TOKEN"],
			JWTSecret:            jwtSecret,
			Auth:                 authService,
			Users:                userStore,
			ContactToken:         contactToken,
			ContactAccess:        lk.ContactAccess,
			LiveKitKey:           env["LIVEKIT_API_KEY"],
			LiveKitSecret:        env["LIVEKIT_API_SECRET"],
			RequireCallOwner:     requireCallOwner,
			TrustCloudflareProxy: trustCF,
			Ready:                ready,
			Log:                  log,
			SpecPath:             or("API_SPEC_PATH", "../docs/openapi.yaml"),
		}),
		ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 15 * time.Second, IdleTimeout: time.Minute,
	}

	go sweep(ctx, service, pgStore, authService, log)
	failed := make(chan error, 1)
	go func() { failed <- server.ListenAndServe() }()
	log.Info("listening", "addr", server.Addr, "storage", storageName(pgStore), "cache", cacheName(redisStore))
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

func parseDevAuthEnv(rawPhones, otpCode string) ([]string, string, error) {
	var phones []string
	if rawPhones != "" {
		parts := strings.Split(rawPhones, ",")
		for _, part := range parts {
			p := strings.TrimSpace(part)
			if !e164Pattern.MatchString(p) {
				return nil, "", errors.New("DEV_LOGIN_PHONE must contain comma-separated E.164 phone numbers")
			}
			phones = append(phones, p)
		}
	}
	if otpCode != "" && !otpCodePattern.MatchString(otpCode) {
		return nil, "", errors.New("DEV_OTP_CODE must be a 6-digit number")
	}
	return phones, otpCode, nil
}

func parseOptionalBool(name, raw string) (bool, error) {
	switch raw {
	case "", "false":
		return false, nil
	case "true":
		return true, nil
	default:
		return false, fmt.Errorf("%s must be true or false", name)
	}
}

func storageName(pg *store.PostgresStore) string {
	if pg != nil {
		return "postgres"
	}
	return "memory"
}

func cacheName(r *store.RedisStore) string {
	if r != nil {
		return "redis"
	}
	return "memory"
}

func sweep(ctx context.Context, service *calls.Service, pgStore *store.PostgresStore, authService *auth.Service, log *slog.Logger) {
	tick := time.NewTicker(5 * time.Second)
	authTick := time.NewTicker(time.Minute)
	defer tick.Stop()
	defer authTick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			if err := service.Sweep(ctx); err != nil {
				log.Error("sweep failed", "error", calls.LogSafe(err))
			}
		case <-authTick.C:
			sweepCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
			var err error
			if pgStore != nil {
				err = pgStore.Sweep(sweepCtx, time.Now())
			} else if authService != nil {
				err = authService.Sweep(sweepCtx)
			}
			cancel()
			if err != nil {
				log.Error("auth sweep failed", "error", calls.LogSafe(err))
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
