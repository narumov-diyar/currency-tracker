package storage

import (
	"context"
	"testing"
)

func TestUsersCreateAndFindByEmail(t *testing.T) {
	ctx := context.Background()
	pool := testPool(t)
	if _, err := Migrate(ctx, pool); err != nil {
		t.Fatalf("migrate: %v", err)
	}

	users := NewUsers(pool)
	id, err := users.Create(ctx, "user@example.com", "hash-1")
	if err != nil {
		t.Fatalf("create: %v", err)
	}
	if _, err := users.Create(ctx, "user@example.com", "hash-2"); err != ErrEmailTaken {
		t.Errorf("second registration: err = %v, want ErrEmailTaken", err)
	}

	user, err := users.ByEmail(ctx, "user@example.com")
	if err != nil {
		t.Fatalf("by email: %v", err)
	}
	if user.ID != id || user.Email != "user@example.com" || user.PasswordHash != "hash-1" {
		t.Errorf("user = %+v, want id %d with the first hash", user, id)
	}

	if _, err := users.ByEmail(ctx, "missing@example.com"); err != ErrUserNotFound {
		t.Errorf("unknown email: err = %v, want ErrUserNotFound", err)
	}
}
