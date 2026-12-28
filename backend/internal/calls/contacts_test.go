package calls

import (
	"errors"
	"fmt"
	"slices"
	"sync"
	"testing"

	"github.com/google/uuid"
)

func TestContactsCRUDAndOrder(t *testing.T) {
	s, _, _, user, _ := setup(t)

	if got, err := s.Contacts(ctx, user); err != nil || len(got) != 0 {
		t.Fatalf("initial contacts = %v, err=%v; want empty", got, err)
	}

	c1, p1, err := s.AddContact(ctx, user, "ลูก", "ลูกสาว", "+66810000001")
	if err != nil || p1 != 1 || c1.ID.Version() != 7 {
		t.Fatalf("AddContact(1) = %+v, priority=%d, err=%v", c1, p1, err)
	}
	c2, p2, err := s.AddContact(ctx, user, "พี่", "พี่ชาย", "+66810000002")
	if err != nil || p2 != 2 || c2.ID.Version() != 7 {
		t.Fatalf("AddContact(2) = %+v, priority=%d, err=%v", c2, p2, err)
	}
	c3, p3, err := s.AddContact(ctx, user, "แม่", "มารดา", "+66810000003")
	if err != nil || p3 != 3 || c3.ID.Version() != 7 {
		t.Fatalf("AddContact(3) = %+v, priority=%d, err=%v", c3, p3, err)
	}

	// Duplicate phone refused on add.
	if _, _, err := s.AddContact(ctx, user, "ซ้ำ", "เพื่อน", "+66810000001"); !errors.Is(err, ErrDuplicatePhone) {
		t.Fatalf("duplicate add err = %v, want ErrDuplicatePhone", err)
	}

	// Update name and keep own phone number.
	newName, ownPhone := "ลูกคนโต", "+66810000001"
	u1, up1, err := s.UpdateContact(ctx, user, c1.ID, &newName, nil, &ownPhone)
	if err != nil || up1 != 1 || u1.Name != newName || u1.Relationship != "ลูกสาว" || u1.Phone != ownPhone {
		t.Fatalf("UpdateContact own phone = %+v, p=%d, err=%v", u1, up1, err)
	}

	// Update to another contact's phone refused.
	dupPhone := "+66810000002"
	if _, _, err := s.UpdateContact(ctx, user, c1.ID, nil, nil, &dupPhone); !errors.Is(err, ErrDuplicatePhone) {
		t.Fatalf("duplicate update err = %v, want ErrDuplicatePhone", err)
	}

	// Unknown ID or another user returns ErrNotFound.
	otherUser := uuid.New()
	if _, _, err := s.UpdateContact(ctx, user, uuid.New(), &newName, nil, nil); !errors.Is(err, ErrNotFound) {
		t.Fatalf("update missing err = %v, want ErrNotFound", err)
	}
	if _, _, err := s.UpdateContact(ctx, otherUser, c1.ID, &newName, nil, nil); !errors.Is(err, ErrNotFound) {
		t.Fatalf("update other user err = %v, want ErrNotFound", err)
	}
	if err := s.DeleteContact(ctx, user, uuid.New()); !errors.Is(err, ErrNotFound) {
		t.Fatalf("delete missing err = %v, want ErrNotFound", err)
	}
	if err := s.DeleteContact(ctx, otherUser, c1.ID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("delete other user err = %v, want ErrNotFound", err)
	}

	// Reorder validation.
	for name, ids := range map[string][]uuid.UUID{
		"empty":     {},
		"missing":   {c1.ID, c2.ID},
		"extra":     {c1.ID, c2.ID, c3.ID, uuid.New()},
		"duplicate": {c1.ID, c1.ID, c2.ID},
		"unknown":   {c1.ID, c2.ID, uuid.New()},
	} {
		if _, err := s.ReorderContacts(ctx, user, ids); !errors.Is(err, ErrInvalidOrder) {
			t.Fatalf("reorder %s err = %v, want ErrInvalidOrder", name, err)
		}
	}

	// Reorder valid.
	ordered, err := s.ReorderContacts(ctx, user, []uuid.UUID{c3.ID, c1.ID, c2.ID})
	if err != nil {
		t.Fatalf("ReorderContacts err = %v", err)
	}
	gotIDs := []uuid.UUID{ordered[0].ID, ordered[1].ID, ordered[2].ID}
	if !slices.Equal(gotIDs, []uuid.UUID{c3.ID, c1.ID, c2.ID}) {
		t.Fatalf("ordered = %v", gotIDs)
	}

	// Delete first shifts remaining.
	if err := s.DeleteContact(ctx, user, c3.ID); err != nil {
		t.Fatalf("DeleteContact err = %v", err)
	}
	after, err := s.Contacts(ctx, user)
	if err != nil || len(after) != 2 || after[0].ID != c1.ID || after[1].ID != c2.ID {
		t.Fatalf("after delete = %+v, err=%v", after, err)
	}
}

func TestContactsDeleteDoesNotCallDeletedOrPanicDuringRing(t *testing.T) {
	s, rooms, _, user, id := answered(t)
	h := help(t, s, user, id)
	room := rooms.dials[0].room

	// Deleting the currently ringing contact must not panic in Calling().
	if err := s.DeleteContact(ctx, user, first.ID); err != nil {
		t.Fatalf("DeleteContact(first) = %v", err)
	}
	ring, ok := s.Calling(user)
	if !ok || ring.Room != room || ring.Contact.ID != first.ID {
		t.Fatalf("Calling after delete = %+v, ok=%v", ring, ok)
	}
	// Finish this intervention, then a new intervention must only dial second.
	_ = s.ContactLeft(ctx, room)
	wantHelp(t, s, user, h.ID, HelpCalling, AttemptRejected, AttemptRinging)
	_ = s.ContactLeft(ctx, rooms.dials[1].room)
	wantHelp(t, s, user, h.ID, HelpFailed, AttemptRejected, AttemptRejected)

	h2, err := s.StartIntervention(ctx, user, id, "help-request-key-after-delete", nil)
	if err != nil {
		t.Fatalf("second StartIntervention = %v", err)
	}
	if rooms.dials[2].contact != second.ID {
		t.Fatalf("dialed %v, want %v", rooms.dials[2].contact, second.ID)
	}
	_ = s.ContactLeft(ctx, rooms.dials[2].room)
	wantHelp(t, s, user, h2.ID, HelpFailed, AttemptRejected)
}

func TestContactsConcurrentAccess(t *testing.T) {
	s, _, _, user, _ := setup(t)
	var wg sync.WaitGroup
	for i := range 20 {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			phone := "+668200000" + string(rune('0'+i/10)) + string(rune('0'+i%10))
			c, _, err := s.AddContact(ctx, user, "ญาติ", "เพื่อน", phone)
			if err != nil {
				return
			}
			_, _ = s.Contacts(ctx, user)
			name := "แก้ไขแล้ว"
			_, _, _ = s.UpdateContact(ctx, user, c.ID, &name, nil, nil)
			_ = s.DeleteContact(ctx, user, c.ID)
		}(i)
	}
	wg.Wait()
}

func TestContactsAndInterventionConcurrentAccess(t *testing.T) {
	s, rooms, _, user, id := setup(t)
	s.SetContacts(rooms, user, []Contact{first, second})
	if _, err := s.Answer(user, id); err != nil {
		t.Fatal(err)
	}

	var bg sync.WaitGroup
	origBg := s.background
	s.background = func(f func()) {
		bg.Add(1)
		origBg(func() {
			defer bg.Done()
			f()
		})
	}

	var wg sync.WaitGroup
	for i := range 10 {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			for j := range 10 {
				phone := fmt.Sprintf("+6683%02d%05d", i, j)
				c, _, err := s.AddContact(ctx, user, "ญาติ", "เพื่อน", phone)
				if err == nil {
					name := "แก้ไข"
					_, _, _ = s.UpdateContact(ctx, user, c.ID, &name, nil, nil)
					_ = s.DeleteContact(ctx, user, c.ID)
				}
				cur, _ := s.Contacts(ctx, user)
				if len(cur) > 1 {
					ids := make([]uuid.UUID, len(cur))
					for k, item := range cur {
						ids[len(cur)-1-k] = item.ID
					}
					_, _ = s.ReorderContacts(ctx, user, ids)
				}
			}
		}(i)
	}

	for i := range 10 {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			for j := range 10 {
				_, _ = s.StartIntervention(ctx, user, id, fmt.Sprintf("race-key-%d-%d", i, j), nil)
				if ring, ok := s.Calling(user); ok {
					_ = s.ContactLeft(ctx, ring.Room)
				}
			}
		}(i)
	}

	wg.Wait()
	bg.Wait()
}
