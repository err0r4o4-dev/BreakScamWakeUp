package httpapi

import (
	"slices"
	"testing"
)

func TestProtectionAPI(t *testing.T) {
	h, _ := setup(t)

	// Unauthenticated request returns 401.
	if code, _ := send(h, "GET", "/v1/protection", "", "", ""); code != 401 {
		t.Fatalf("GET /v1/protection without token = %d, want 401", code)
	}

	// With at least one trusted contact: setup_incomplete, forwarding_unverified only.
	code, body := send(h, "GET", "/v1/protection", userToken, "", "")
	if code != 200 {
		t.Fatalf("GET /v1/protection = %d %v", code, body)
	}
	got := body.(map[string]any)
	if got["status"] != "setup_incomplete" || got["mode"] != "manual" || got["autoCallEnabled"] != false || got["pausedUntil"] != nil {
		t.Fatalf("protection = %v", got)
	}
	issues := toStringSlice(t, got["issues"])
	if !slices.Equal(issues, []string{"forwarding_unverified"}) {
		t.Fatalf("issues with contact = %v, want [forwarding_unverified]", issues)
	}

	// Delete all contacts: issues must include no_trusted_contact, status still setup_incomplete.
	_, list := send(h, "GET", "/v1/contacts", userToken, "", "")
	for _, item := range list.([]any) {
		id := item.(map[string]any)["id"].(string)
		if code, _ := send(h, "DELETE", "/v1/contacts/"+id, userToken, "", ""); code != 204 {
			t.Fatalf("cleanup delete = %d", code)
		}
	}
	code, body = send(h, "GET", "/v1/protection", userToken, "", "")
	if code != 200 {
		t.Fatalf("GET /v1/protection empty contacts = %d %v", code, body)
	}
	got = body.(map[string]any)
	if got["status"] != "setup_incomplete" || got["status"] == "active" {
		t.Fatalf("status with empty contacts = %v, want setup_incomplete", got["status"])
	}
	issues = toStringSlice(t, got["issues"])
	if !slices.Equal(issues, []string{"forwarding_unverified", "no_trusted_contact"}) {
		t.Fatalf("issues without contact = %v, want [forwarding_unverified no_trusted_contact]", issues)
	}
}

func toStringSlice(t *testing.T, v any) []string {
	t.Helper()
	arr, ok := v.([]any)
	if !ok {
		t.Fatalf("issues = %T (%v), want []any", v, v)
	}
	out := make([]string, len(arr))
	for i, item := range arr {
		out[i] = item.(string)
	}
	return out
}
