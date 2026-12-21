package httpapi

import (
	"bytes"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func getDocs(specPath, path string) *httptest.ResponseRecorder {
	h := New(Config{SpecPath: specPath, Log: slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil))})
	w := httptest.NewRecorder()
	h.ServeHTTP(w, httptest.NewRequest("GET", path, nil))
	return w
}

func TestDocsPage(t *testing.T) {
	w := getDocs("../../../docs/openapi.yaml", "/dev/docs")
	if w.Code != http.StatusOK || !strings.HasPrefix(w.Header().Get("Content-Type"), "text/html") {
		t.Fatal(w.Code, w.Header())
	}
	// People paste a token into this page, so its scripts must be pinned and must not send data elsewhere.
	page := w.Body.String()
	if !strings.Contains(page, "Scalar.createApiReference(") {
		t.Fatal("not a Scalar page")
	}
	if n := strings.Count(page, "https://"); n != 1 || strings.Count(page, `integrity="sha384-`) != n {
		t.Fatal("assets without a pinned hash", n)
	}
	// Browser translation sends the page, including API responses, to another company. The policy cannot stop it.
	if !strings.Contains(page, `translate="no"`) || !strings.Contains(page, `<meta name="google" content="notranslate">`) {
		t.Fatal("the browser may translate the page")
	}
	csp := w.Header().Get("Content-Security-Policy")
	for _, want := range []string{"default-src 'none'", "connect-src 'self'", "frame-ancestors 'none'"} {
		if !strings.Contains(csp, want) {
			t.Fatal("missing", want, "in", csp)
		}
	}
}

func TestDocsServeTheCurrentSpec(t *testing.T) {
	path := filepath.Join(t.TempDir(), "openapi.yaml")
	for _, spec := range []string{"openapi: 3.1.0\n", "openapi: 3.1.0 # edited\n"} {
		if err := os.WriteFile(path, []byte(spec), 0o600); err != nil {
			t.Fatal(err)
		}
		if w := getDocs(path, "/dev/docs/openapi.yaml"); w.Code != http.StatusOK || w.Body.String() != spec {
			t.Fatal(w.Code, w.Body)
		}
	}
}

func TestDocsWithoutSpec(t *testing.T) {
	for _, path := range []string{"/dev/docs", "/dev/docs/openapi.yaml"} {
		if w := getDocs("", path); w.Code != http.StatusNotFound {
			t.Fatal("docs exist without a spec path", path, w.Code)
		}
	}
	if w := getDocs(filepath.Join(t.TempDir(), "missing.yaml"), "/dev/docs/openapi.yaml"); w.Code != http.StatusNotFound {
		t.Fatal("missing file", w.Code)
	}
}
