package httpapi

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"breakscamwakeup/backend/internal/auth"
	"breakscamwakeup/backend/internal/calls"

	"github.com/go-chi/chi/v5"
	"go.yaml.in/yaml/v3"
)

type openAPISpec struct {
	Paths      map[string]map[string]openAPIOperation `yaml:"paths"`
	Components struct {
		Schemas map[string]openAPISchema `yaml:"schemas"`
	} `yaml:"components"`
}

type openAPIOperation struct {
	Responses map[string]openAPIResponse `yaml:"responses"`
}

type openAPIResponse struct {
	Content map[string]struct {
		Schema openAPISchema `yaml:"schema"`
	} `yaml:"content"`
}

type openAPISchema struct {
	Ref        string                   `yaml:"$ref"`
	Type       any                      `yaml:"type"`
	Properties map[string]openAPISchema `yaml:"properties"`
	Required   []string                 `yaml:"required"`
	Items      *openAPISchema           `yaml:"items"`
}

func loadOpenAPISpec(t *testing.T) openAPISpec {
	t.Helper()
	raw, err := os.ReadFile("../../../docs/openapi.yaml")
	if err != nil {
		t.Fatal(err)
	}
	var spec openAPISpec
	if err := yaml.Unmarshal(raw, &spec); err != nil {
		t.Fatal(err)
	}
	return spec
}

func (s openAPISpec) resolve(schema openAPISchema) openAPISchema {
	if name, ok := strings.CutPrefix(schema.Ref, "#/components/schemas/"); ok {
		return s.Components.Schemas[name]
	}
	return schema
}

// unimplementedSpecRoutes lists endpoints defined in docs/openapi.yaml that the backend does not serve yet.
// Remove an entry as soon as its route is implemented.
var unimplementedSpecRoutes = map[string]bool{
	"DELETE /v1/me":                                    true,
	"POST /v1/devices":                                 true,
	"DELETE /v1/devices/{deviceId}":                    true,
	"GET /v1/consents":                                 true,
	"POST /v1/consents":                                true,
	"POST /v1/consents/{consentId}/withdraw":           true,
	"GET /v1/line":                                     true,
	"PUT /v1/line":                                     true,
	"POST /v1/line/tests":                              true,
	"GET /v1/line/tests/{testId}":                      true,
	"POST /v1/line/disable":                            true,
	"PATCH /v1/protection":                             true,
	"POST /v1/protection/pause":                        true,
	"POST /v1/protection/resume":                       true,
	"POST /v1/contacts/{contactId}/test":               true,
	"GET /v1/bypass-numbers":                           true,
	"POST /v1/bypass-numbers":                          true,
	"DELETE /v1/bypass-numbers/{bypassId}":             true,
	"POST /v1/calls/{callId}/alert-response":           true,
	"PUT /v1/calls/{callId}/feedback":                  true,
	"POST /v1/interventions/{interventionId}/call-now": true,
	"POST /v1/interventions/{interventionId}/cancel":   true,
	"GET /v1/events":                                   true,
}

func TestRoutesMatchOpenAPISpec(t *testing.T) {
	spec := loadOpenAPISpec(t)

	specRoutes := map[string]bool{}
	for path, methods := range spec.Paths {
		for method := range methods {
			m := strings.ToUpper(method)
			switch m {
			case "GET", "POST", "PUT", "PATCH", "DELETE":
				specRoutes[m+" "+path] = true
			}
		}
	}

	mem := auth.NewMemoryStore()
	ownerID, err := mem.EnsureUserByPhone("+66812345678")
	if err != nil {
		t.Fatal(err)
	}
	authSvc := auth.New(auth.Config{
		Phone:     "+66812345678",
		OTPCode:   "123456",
		JWTSecret: strings.Repeat("s", 32),
		Store:     mem,
	})
	h := New(Config{
		Calls:        calls.NewService(noRooms{}, time.Now),
		UserID:       ownerID,
		UserToken:    userToken,
		JWTSecret:    strings.Repeat("s", 32),
		Auth:         authSvc,
		Users:        mem,
		ContactToken: contactToken,
		SpecPath:     "../../../docs/openapi.yaml",
		Log:          slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil)),
	})

	routes, ok := h.(chi.Routes)
	if !ok {
		t.Fatalf("handler %T does not implement chi.Routes", h)
	}

	docsAllowed := map[string]bool{
		"GET /dev/docs":              true,
		"GET /dev/docs/openapi.yaml": true,
	}

	backendRoutes := map[string]bool{}
	err = chi.Walk(routes, func(method, route string, _ http.Handler, _ ...func(http.Handler) http.Handler) error {
		if route != "/" {
			route = strings.TrimRight(route, "/")
		}
		key := strings.ToUpper(method) + " " + route
		backendRoutes[key] = true
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}

	for route := range backendRoutes {
		if docsAllowed[route] {
			continue
		}
		if !specRoutes[route] {
			t.Errorf("backend exposes route not in docs/openapi.yaml: %s", route)
		}
	}

	for route := range specRoutes {
		if backendRoutes[route] {
			if unimplementedSpecRoutes[route] {
				t.Errorf("route %s is implemented; remove it from unimplementedSpecRoutes", route)
			}
			continue
		}
		if !unimplementedSpecRoutes[route] {
			t.Errorf("spec route %s is not implemented and not listed in unimplementedSpecRoutes", route)
		}
	}

	for route := range unimplementedSpecRoutes {
		if !specRoutes[route] {
			t.Errorf("stale entry in unimplementedSpecRoutes (not in docs/openapi.yaml): %s", route)
		}
	}
}

func assertObjectMatchesSchema(t *testing.T, spec openAPISpec, ctx string, obj map[string]any, schema openAPISchema) {
	t.Helper()
	schema = spec.resolve(schema)
	for _, req := range schema.Required {
		if _, ok := obj[req]; !ok {
			t.Errorf("%s: missing required field %q (got keys: %v)", ctx, req, mapKeys(obj))
		}
	}
	for k, v := range obj {
		prop, ok := schema.Properties[k]
		if !ok {
			t.Errorf("%s: unexpected field %q not in schema", ctx, k)
			continue
		}
		prop = spec.resolve(prop)
		if subObj, isMap := v.(map[string]any); isMap && len(prop.Properties) > 0 {
			assertObjectMatchesSchema(t, spec, ctx+"."+k, subObj, prop)
		}
		if subArr, isArr := v.([]any); isArr && prop.Items != nil {
			itemSchema := spec.resolve(*prop.Items)
			if len(itemSchema.Properties) > 0 {
				for i, elem := range subArr {
					m, ok := elem.(map[string]any)
					if !ok {
						t.Errorf("%s.%s[%d]: expected object, got %T", ctx, k, i, elem)
						continue
					}
					assertObjectMatchesSchema(t, spec, ctx+"."+k, m, itemSchema)
				}
			}
		}
	}
}

func assertResponseMatchesSchema(t *testing.T, spec openAPISpec, method, specPath, statusCode string, raw []byte) {
	t.Helper()
	op, ok := spec.Paths[specPath][strings.ToLower(method)]
	if !ok {
		t.Fatalf("spec missing %s %s", method, specPath)
	}
	resp, ok := op.Responses[statusCode]
	if !ok {
		t.Fatalf("spec missing %s %s response %s", method, specPath, statusCode)
	}
	media, ok := resp.Content["application/json"]
	if !ok {
		if len(bytes.TrimSpace(raw)) != 0 {
			t.Fatalf("%s %s %s: expected empty body, got %s", method, specPath, statusCode, raw)
		}
		return
	}
	schema := spec.resolve(media.Schema)
	ctx := method + " " + specPath + " (" + statusCode + ")"
	if schema.Type == "array" {
		var items []any
		if err := json.Unmarshal(raw, &items); err != nil {
			t.Fatalf("%s: decode array: %v (body=%s)", ctx, err, raw)
		}
		if schema.Items != nil {
			itemSchema := spec.resolve(*schema.Items)
			for i, elem := range items {
				m, ok := elem.(map[string]any)
				if !ok {
					t.Errorf("%s[%d]: expected object, got %T", ctx, i, elem)
					continue
				}
				assertObjectMatchesSchema(t, spec, ctx, m, itemSchema)
			}
		}
		return
	}
	var obj map[string]any
	if err := json.Unmarshal(raw, &obj); err != nil {
		t.Fatalf("%s: decode object: %v (body=%s)", ctx, err, raw)
	}
	assertObjectMatchesSchema(t, spec, ctx, obj, schema)
}

func mapKeys(m map[string]any) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	slices.Sort(keys)
	return keys
}

func TestResponsesMatchOpenAPISpec(t *testing.T) {
	spec := loadOpenAPISpec(t)

	secret := strings.Repeat("o", 32)
	phone, otp := "+66812345678", "654321"
	mem := auth.NewMemoryStore()
	ownerID, err := mem.EnsureUserByPhone(phone)
	if err != nil {
		t.Fatal(err)
	}
	authSvc := auth.New(auth.Config{
		Phone:     phone,
		OTPCode:   otp,
		JWTSecret: secret,
		Store:     mem,
	})
	h := New(Config{
		Calls:     calls.NewService(noRooms{}, time.Now),
		UserID:    ownerID,
		UserToken: userToken,
		JWTSecret: secret,
		Auth:      authSvc,
		Users:     mem,
		Log:       slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil)),
	})

	call := func(method, path, token, body string) (int, []byte) {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		if body != "" {
			req.Header.Set("Content-Type", "application/json")
		}
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, req)
		return w.Code, w.Body.Bytes()
	}

	// Auth: POST /v1/auth/otp -> 202
	code, raw := call("POST", "/v1/auth/otp", "", `{"phone":"`+phone+`"}`)
	if code != 202 {
		t.Fatalf("POST /v1/auth/otp = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "POST", "/v1/auth/otp", "202", raw)
	var ch struct {
		ChallengeID string `json:"challengeId"`
	}
	_ = json.Unmarshal(raw, &ch)

	// Auth: POST /v1/auth/otp/verify -> 200
	code, raw = call("POST", "/v1/auth/otp/verify", "", `{"challengeId":"`+ch.ChallengeID+`","code":"`+otp+`"}`)
	if code != 200 {
		t.Fatalf("POST /v1/auth/otp/verify = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "POST", "/v1/auth/otp/verify", "200", raw)
	var tok struct {
		AccessToken  string `json:"accessToken"`
		RefreshToken string `json:"refreshToken"`
	}
	_ = json.Unmarshal(raw, &tok)

	// Auth: POST /v1/auth/refresh -> 200
	code, raw = call("POST", "/v1/auth/refresh", "", `{"refreshToken":"`+tok.RefreshToken+`"}`)
	if code != 200 {
		t.Fatalf("POST /v1/auth/refresh = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "POST", "/v1/auth/refresh", "200", raw)
	_ = json.Unmarshal(raw, &tok)

	// /v1/me: GET -> 200 (displayName: null) & PATCH -> 200 & GET -> 200
	code, raw = call("GET", "/v1/me", tok.AccessToken, "")
	if code != 200 {
		t.Fatalf("GET /v1/me = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "GET", "/v1/me", "200", raw)

	code, raw = call("PATCH", "/v1/me", tok.AccessToken, `{"displayName":"สมชาย"}`)
	if code != 200 {
		t.Fatalf("PATCH /v1/me = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "PATCH", "/v1/me", "200", raw)

	// Protection: GET /v1/protection -> 200
	code, raw = call("GET", "/v1/protection", tok.AccessToken, "")
	if code != 200 {
		t.Fatalf("GET /v1/protection = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "GET", "/v1/protection", "200", raw)

	// Contacts: POST -> 201, GET -> 200, PATCH -> 200, PUT /order -> 200, DELETE -> 204
	code, raw = call("POST", "/v1/contacts", tok.AccessToken, `{"name":"ลูก","relationship":"ลูก","phone":"+66891112222"}`)
	if code != 201 {
		t.Fatalf("POST /v1/contacts = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "POST", "/v1/contacts", "201", raw)
	var c1 struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(raw, &c1)

	code, raw = call("GET", "/v1/contacts", tok.AccessToken, "")
	if code != 200 {
		t.Fatalf("GET /v1/contacts = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "GET", "/v1/contacts", "200", raw)

	code, raw = call("PATCH", "/v1/contacts/"+c1.ID, tok.AccessToken, `{"name":"ลูกคนโต"}`)
	if code != 200 {
		t.Fatalf("PATCH /v1/contacts/{contactId} = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "PATCH", "/v1/contacts/{contactId}", "200", raw)

	code, raw = call("PUT", "/v1/contacts/order", tok.AccessToken, `{"contactIds":["`+c1.ID+`"]}`)
	if code != 200 {
		t.Fatalf("PUT /v1/contacts/order = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "PUT", "/v1/contacts/order", "200", raw)

	code, raw = call("DELETE", "/v1/contacts/"+c1.ID, tok.AccessToken, "")
	if code != 204 {
		t.Fatalf("DELETE /v1/contacts/{contactId} = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "DELETE", "/v1/contacts/{contactId}", "204", raw)

	// Auth: POST /v1/auth/logout -> 204
	code, raw = call("POST", "/v1/auth/logout", tok.AccessToken, "")
	if code != 204 {
		t.Fatalf("POST /v1/auth/logout = %d %s", code, raw)
	}
	assertResponseMatchesSchema(t, spec, "POST", "/v1/auth/logout", "204", raw)
}
