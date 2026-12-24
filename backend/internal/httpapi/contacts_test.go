package httpapi

import (
	"strings"
	"testing"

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
