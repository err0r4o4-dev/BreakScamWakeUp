package httpapi

import (
	"bytes"
	"log/slog"
	"strings"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"

	"github.com/google/uuid"
)

func TestContactsAPI(t *testing.T) {
	h, logs := setup(t)

	// Unauthenticated requests return 401 on all endpoints.
	for _, req := range [][3]string{
		{"GET", "/v1/contacts", ""},
		{"POST", "/v1/contacts", `{"name":"ก","relationship":"ข","phone":"+66810000001"}`},
		{"PATCH", "/v1/contacts/" + uuid.NewString(), `{"name":"ก"}`},
		{"DELETE", "/v1/contacts/" + uuid.NewString(), ""},
		{"PUT", "/v1/contacts/order", `{"contactIds":["` + uuid.NewString() + `"]}`},
	} {
		if code, _ := send(h, req[0], req[1], "", "", req[2]); code != 401 {
			t.Fatalf("%s %s without token = %d, want 401", req[0], req[1], code)
		}
	}

	// Initially setup(t) has 1 contact from build(). Delete it so we test from empty.
	_, list := send(h, "GET", "/v1/contacts", userToken, "", "")
	for _, item := range list.([]any) {
		id := item.(map[string]any)["id"].(string)
		if code, _ := send(h, "DELETE", "/v1/contacts/"+id, userToken, "", ""); code != 204 {
			t.Fatalf("cleanup delete = %d", code)
		}
	}

	// Create 3 contacts (including 80 Thai runes to verify rune counting, not bytes).
	longThai := strings.Repeat("ก", 80)
	code, c1Body := send(h, "POST", "/v1/contacts", userToken, "", `{"name":"`+longThai+`","relationship":"ลูก","phone":"+66810000001"}`)
	if code != 201 {
		t.Fatalf("POST 1 = %d %v", code, c1Body)
	}
	c1 := c1Body.(map[string]any)
	c1ID := c1["id"].(string)
	if c1["priority"] != 1.0 || c1["testedAt"] != nil || c1["name"] != longThai {
		t.Fatalf("c1 = %v", c1)
	}

	code, c2Body := send(h, "POST", "/v1/contacts", userToken, "", `{"name":"พี่","relationship":"พี่ชาย","phone":"+66810000002"}`)
	if code != 201 {
		t.Fatalf("POST 2 = %d %v", code, c2Body)
	}
	c2ID := c2Body.(map[string]any)["id"].(string)

	code, c3Body := send(h, "POST", "/v1/contacts", userToken, "", `{"name":"แม่","relationship":"มารดา","phone":"+66810000003"}`)
	if code != 201 {
		t.Fatalf("POST 3 = %d %v", code, c3Body)
	}
	c3ID := c3Body.(map[string]any)["id"].(string)

	// Invalid POST payloads -> 422.
	tooLongThai := strings.Repeat("ก", 81)
	for _, body := range []string{
		`{}`,
		`{"name":"","relationship":"ลูก","phone":"+66810000009"}`,
		`{"name":"` + tooLongThai + `","relationship":"ลูก","phone":"+66810000009"}`,
		`{"name":"ก","relationship":"","phone":"+66810000009"}`,
		`{"name":"ก","relationship":"` + tooLongThai + `","phone":"+66810000009"}`,
		`{"name":"ก","relationship":"ลูก","phone":"0810000009"}`,
		`{"name":"ก","relationship":"ลูก","phone":"+0810000009"}`,
		`{"name":"ก","relationship":"ลูก","phone":"+6681"}`,
		`{"name":"ก","relationship":"ลูก","phone":"+66810000009","extra":1}`,
		`{"name":"ก","relationship":"ลูก","phone":"+66810000009","priority":1}`,
	} {
		if code, _ := send(h, "POST", "/v1/contacts", userToken, "", body); code != 422 {
			t.Fatalf("POST %s = %d, want 422", body, code)
		}
	}

	// Duplicate phone on POST -> 409.
	if code, body := send(h, "POST", "/v1/contacts", userToken, "", `{"name":"ซ้ำ","relationship":"เพื่อน","phone":"+66810000001"}`); code != 409 {
		t.Fatalf("duplicate POST = %d, want 409", code)
	} else if errBody := body.(map[string]any); errBody["code"] != "conflict" || errBody["message"] != "มีเบอร์นี้ในรายชื่อแล้ว" {
		t.Fatalf("duplicate POST body = %v, want conflict / มีเบอร์นี้ในรายชื่อแล้ว", errBody)
	}

	// Invalid PATCH payloads -> 422.
	for _, body := range []string{
		`{}`,
		`{"name":null}`,
		`{"name":""}`,
		`{"name":"` + tooLongThai + `"}`,
		`{"relationship":null}`,
		`{"phone":null}`,
		`{"phone":"0810000009"}`,
		`{"unknown":"x"}`,
	} {
		if code, _ := send(h, "PATCH", "/v1/contacts/"+c1ID, userToken, "", body); code != 422 {
			t.Fatalf("PATCH %s = %d, want 422", body, code)
		}
	}

	// Duplicate phone on PATCH -> 409.
	if code, body := send(h, "PATCH", "/v1/contacts/"+c1ID, userToken, "", `{"phone":"+66810000002"}`); code != 409 {
		t.Fatalf("duplicate PATCH = %d, want 409", code)
	} else if errBody := body.(map[string]any); errBody["code"] != "conflict" || errBody["message"] != "มีเบอร์นี้ในรายชื่อแล้ว" {
		t.Fatalf("duplicate PATCH body = %v, want conflict / มีเบอร์นี้ในรายชื่อแล้ว", errBody)
	}

	// Valid PATCH -> 200.
	code, patched := send(h, "PATCH", "/v1/contacts/"+c1ID, userToken, "", `{"name":"ลูกคนโต"}`)
	if code != 200 || patched.(map[string]any)["name"] != "ลูกคนโต" || patched.(map[string]any)["priority"] != 1.0 {
		t.Fatalf("PATCH valid = %d %v", code, patched)
	}

	// Not found -> 404.
	if code, _ := send(h, "PATCH", "/v1/contacts/"+uuid.NewString(), userToken, "", `{"name":"x"}`); code != 404 {
		t.Fatalf("PATCH missing = %d, want 404", code)
	}
	if code, _ := send(h, "DELETE", "/v1/contacts/"+uuid.NewString(), userToken, "", ""); code != 404 {
		t.Fatalf("DELETE missing = %d, want 404", code)
	}
	if code, _ := send(h, "PATCH", "/v1/contacts/not-a-uuid", userToken, "", `{"name":"x"}`); code != 404 {
		t.Fatalf("PATCH bad uuid = %d, want 404", code)
	}

	// Invalid order -> 422.
	for _, body := range []string{
		`{}`,
		`{"contactIds":[]}`,
		`{"contactIds":["` + c1ID + `","` + c2ID + `"]}`,
		`{"contactIds":["` + c1ID + `","` + c1ID + `","` + c2ID + `"]}`,
		`{"contactIds":["` + c1ID + `","` + c2ID + `","` + uuid.NewString() + `"]}`,
		`{"contactIds":["` + c1ID + `","` + c2ID + `","` + c3ID + `","` + uuid.NewString() + `"]}`,
		`{"contactIds":["` + c1ID + `",null,"` + c3ID + `"]}`,
	} {
		if code, _ := send(h, "PUT", "/v1/contacts/order", userToken, "", body); code != 422 {
			t.Fatalf("PUT order %s = %d, want 422", body, code)
		}
	}

	// Valid order -> 200.
	code, ordered := send(h, "PUT", "/v1/contacts/order", userToken, "", `{"contactIds":["`+c3ID+`","`+c1ID+`","`+c2ID+`"]}`)
	if code != 200 {
		t.Fatalf("PUT order = %d %v", code, ordered)
	}
	items := ordered.([]any)
	if items[0].(map[string]any)["id"] != c3ID || items[0].(map[string]any)["priority"] != 1.0 ||
		items[1].(map[string]any)["id"] != c1ID || items[1].(map[string]any)["priority"] != 2.0 ||
		items[2].(map[string]any)["id"] != c2ID || items[2].(map[string]any)["priority"] != 3.0 {
		t.Fatalf("ordered = %v", items)
	}

	// Delete first -> 204 and remaining shift to priority 1, 2.
	if code, _ := send(h, "DELETE", "/v1/contacts/"+c3ID, userToken, "", ""); code != 204 {
		t.Fatalf("DELETE = %d, want 204", code)
	}
	code, finalList := send(h, "GET", "/v1/contacts", userToken, "", "")
	if code != 200 {
		t.Fatalf("GET final = %d", code)
	}
	fin := finalList.([]any)
	if len(fin) != 2 ||
		fin[0].(map[string]any)["id"] != c1ID || fin[0].(map[string]any)["priority"] != 1.0 ||
		fin[1].(map[string]any)["id"] != c2ID || fin[1].(map[string]any)["priority"] != 2.0 {
		t.Fatalf("final = %v", fin)
	}

	// Privacy check: logs must not hold names or phone numbers.
	for _, secret := range []string{"ลูกคนโต", "พี่ชาย", "+66810000001", "+66810000002", "+66810000003"} {
		if strings.Contains(logs.String(), secret) {
			t.Fatalf("log leaked %q", secret)
		}
	}
}

func TestCannotAddOrUpdateOwnPhoneAsContact(t *testing.T) {
	secret := strings.Repeat("c", 32)
	phoneA, phoneB, otp := "+66812345678", "+66898765432", "654321"
	mem := auth.NewMemoryStore()
	devOwnerID, err := mem.EnsureUserByPhone(phoneA)
	if err != nil {
		t.Fatal(err)
	}
	authSvc := auth.New(auth.Config{
		Phones:    []string{phoneA, phoneB},
		OTPCode:   otp,
		JWTSecret: secret,
		Store:     mem,
	})
	h := New(Config{
		Calls:     calls.NewService(noRooms{}, time.Now),
		UserID:    devOwnerID,
		UserToken: userToken,
		JWTSecret: secret,
		Auth:      authSvc,
		Users:     mem,
		Log:       slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil)),
	})

	login := func(phone string) string {
		t.Helper()
		_, ch := do(h, "POST", "/v1/auth/otp", "", `{"phone":"`+phone+`"}`)
		_, tok := do(h, "POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+ch["challengeId"].(string)+`","code":"`+otp+`"}`)
		return tok["accessToken"].(string)
	}
	tokA := login(phoneA)
	tokB := login(phoneB)

	const wantMsg = "ใช้เบอร์ของตัวเองเป็นคนที่ไว้ใจไม่ได้"

	// POST with own phone -> 422 invalid + Thai message; list stays empty.
	code, body := send(h, "POST", "/v1/contacts", tokA, "", `{"name":"ตัวเอง","relationship":"ฉัน","phone":"`+phoneA+`"}`)
	if code != 422 {
		t.Fatalf("POST own phone = %d %v, want 422", code, body)
	}
	errBody := body.(map[string]any)
	if errBody["code"] != "invalid" || errBody["message"] != wantMsg {
		t.Fatalf("POST own phone body = %v, want code=invalid message=%q", errBody, wantMsg)
	}
	_, list := send(h, "GET", "/v1/contacts", tokA, "", "")
	if len(list.([]any)) != 0 {
		t.Fatalf("contacts modified after rejected POST: %v", list)
	}

	// POST with another phone succeeds.
	code, created := send(h, "POST", "/v1/contacts", tokA, "", `{"name":"ลูก","relationship":"ลูก","phone":"+66891112222"}`)
	if code != 201 {
		t.Fatalf("POST other phone = %d %v, want 201", code, created)
	}
	contactID := created.(map[string]any)["id"].(string)

	// PATCH to own phone -> 422 invalid + Thai message; existing contact stays unchanged.
	code, body = send(h, "PATCH", "/v1/contacts/"+contactID, tokA, "", `{"name":"เปลี่ยนชื่อ","phone":"`+phoneA+`"}`)
	if code != 422 {
		t.Fatalf("PATCH own phone = %d %v, want 422", code, body)
	}
	errBody = body.(map[string]any)
	if errBody["code"] != "invalid" || errBody["message"] != wantMsg {
		t.Fatalf("PATCH own phone body = %v, want code=invalid message=%q", errBody, wantMsg)
	}
	_, list = send(h, "GET", "/v1/contacts", tokA, "", "")
	items := list.([]any)
	if len(items) != 1 || items[0].(map[string]any)["phone"] != "+66891112222" || items[0].(map[string]any)["name"] != "ลูก" {
		t.Fatalf("contacts changed after rejected PATCH: %v", items)
	}

	// PATCH to another valid phone still works.
	code, patched := send(h, "PATCH", "/v1/contacts/"+contactID, tokA, "", `{"phone":"+66893334444"}`)
	if code != 200 || patched.(map[string]any)["phone"] != "+66893334444" {
		t.Fatalf("PATCH other phone = %d %v, want 200", code, patched)
	}

	// User B can add User A's phone, but cannot add User B's own phone.
	if code, _ := send(h, "POST", "/v1/contacts", tokB, "", `{"name":"เพื่อนA","relationship":"เพื่อน","phone":"`+phoneA+`"}`); code != 201 {
		t.Fatalf("User B POST phoneA = %d, want 201", code)
	}
	if code, body := send(h, "POST", "/v1/contacts", tokB, "", `{"name":"ตัวเอง","relationship":"ฉัน","phone":"`+phoneB+`"}`); code != 422 {
		t.Fatalf("User B POST own phone = %d %v, want 422", code, body)
	} else if m := body.(map[string]any); m["code"] != "invalid" || m["message"] != wantMsg {
		t.Fatalf("User B POST own phone body = %v", m)
	}
}
