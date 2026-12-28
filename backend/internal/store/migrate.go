package store

import (
	"context"
	"database/sql"
	"embed"
	"errors"
	"fmt"
	"io/fs"

	_ "github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
)

//go:embed migrations/*.sql
var Migrations embed.FS

func migrationFS() (fs.FS, error) {
	return fs.Sub(Migrations, "migrations")
}

// MigrateUp applies all pending SQL migrations to the PostgreSQL database.
func MigrateUp(ctx context.Context, databaseURL string) error {
	db, err := openStdlib(ctx, databaseURL)
	if err != nil {
		return err
	}
	defer db.Close()

	fsys, err := migrationFS()
	if err != nil {
		return fmt.Errorf("load migrations: %w", err)
	}
	provider, err := goose.NewProvider(goose.DialectPostgres, db, fsys)
	if err != nil {
		return fmt.Errorf("create migration provider: %w", err)
	}
	if _, err := provider.Up(ctx); err != nil {
		return fmt.Errorf("apply migrations: %w", err)
	}
	return nil
}

// MigrateStatus checks the current migration state.
func MigrateStatus(ctx context.Context, databaseURL string) ([]*goose.MigrationStatus, error) {
	db, err := openStdlib(ctx, databaseURL)
	if err != nil {
		return nil, err
	}
	defer db.Close()

	fsys, err := migrationFS()
	if err != nil {
		return nil, fmt.Errorf("load migrations: %w", err)
	}
	provider, err := goose.NewProvider(goose.DialectPostgres, db, fsys)
	if err != nil {
		return nil, fmt.Errorf("create migration provider: %w", err)
	}
	return provider.Status(ctx)
}

func openStdlib(ctx context.Context, databaseURL string) (*sql.DB, error) {
	if databaseURL == "" {
		return nil, errors.New("DATABASE_URL is not set")
	}
	db, err := sql.Open("pgx", databaseURL)
	if err != nil {
		return nil, errors.New("open database connection")
	}
	if err := db.PingContext(ctx); err != nil {
		_ = db.Close()
		return nil, errors.New("connect to database")
	}
	return db, nil
}
