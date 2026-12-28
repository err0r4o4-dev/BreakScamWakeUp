package calls

import (
	"context"
	"slices"
	"sync"

	"github.com/google/uuid"
)

// ContactStore persists trusted contacts per user.
type ContactStore interface {
	ListContacts(ctx context.Context, user uuid.UUID) ([]Contact, error)
	AddContact(ctx context.Context, user uuid.UUID, name, relationship, phone string) (Contact, int, error)
	UpdateContact(ctx context.Context, user, id uuid.UUID, name, relationship, phone *string) (Contact, int, error)
	DeleteContact(ctx context.Context, user, id uuid.UUID) error
	ReorderContacts(ctx context.Context, user uuid.UUID, ids []uuid.UUID) ([]Contact, error)
}

type memoryContactStore struct {
	mu     sync.Mutex
	byUser map[uuid.UUID][]Contact
}

func newMemoryContactStore() *memoryContactStore {
	return &memoryContactStore{byUser: make(map[uuid.UUID][]Contact)}
}

func (m *memoryContactStore) set(user uuid.UUID, contacts []Contact) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.byUser[user] = slices.Clone(contacts)
}

func (m *memoryContactStore) ListContacts(_ context.Context, user uuid.UUID) ([]Contact, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return slices.Clone(m.byUser[user]), nil
}

func (m *memoryContactStore) AddContact(_ context.Context, user uuid.UUID, name, relationship, phone string) (Contact, int, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	list := m.byUser[user]
	if slices.ContainsFunc(list, func(c Contact) bool { return c.Phone == phone }) {
		return Contact{}, 0, ErrDuplicatePhone
	}
	id, err := uuid.NewV7()
	if err != nil {
		return Contact{}, 0, err
	}
	c := Contact{ID: id, Name: name, Relationship: relationship, Phone: phone}
	list = append(list, c)
	m.byUser[user] = list
	return c, len(list), nil
}

func (m *memoryContactStore) UpdateContact(_ context.Context, user, id uuid.UUID, name, relationship, phone *string) (Contact, int, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	list := m.byUser[user]
	i := slices.IndexFunc(list, func(c Contact) bool { return c.ID == id })
	if i < 0 {
		return Contact{}, 0, ErrNotFound
	}
	if phone != nil && slices.ContainsFunc(list, func(c Contact) bool { return c.ID != id && c.Phone == *phone }) {
		return Contact{}, 0, ErrDuplicatePhone
	}
	if name != nil {
		list[i].Name = *name
	}
	if relationship != nil {
		list[i].Relationship = *relationship
	}
	if phone != nil {
		list[i].Phone = *phone
	}
	m.byUser[user] = list
	return list[i], i + 1, nil
}

func (m *memoryContactStore) DeleteContact(_ context.Context, user, id uuid.UUID) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	list := m.byUser[user]
	i := slices.IndexFunc(list, func(c Contact) bool { return c.ID == id })
	if i < 0 {
		return ErrNotFound
	}
	m.byUser[user] = slices.Delete(list, i, i+1)
	return nil
}

func (m *memoryContactStore) ReorderContacts(_ context.Context, user uuid.UUID, ids []uuid.UUID) ([]Contact, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	list := m.byUser[user]
	if len(ids) == 0 || len(ids) != len(list) {
		return nil, ErrInvalidOrder
	}
	byID := make(map[uuid.UUID]Contact, len(list))
	for _, c := range list {
		byID[c.ID] = c
	}
	seen := make(map[uuid.UUID]bool, len(ids))
	reordered := make([]Contact, 0, len(ids))
	for _, id := range ids {
		c, ok := byID[id]
		if !ok || seen[id] {
			return nil, ErrInvalidOrder
		}
		seen[id] = true
		reordered = append(reordered, c)
	}
	m.byUser[user] = reordered
	return slices.Clone(reordered), nil
}
