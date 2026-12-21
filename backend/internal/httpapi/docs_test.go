package httpapi

import (
	"bytes"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"go.yaml.in/yaml/v3"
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

var (
	thai      = regexp.MustCompile(`\p{Thai}`)
	technical = regexp.MustCompile(`[A-Za-z0-9_/{}-]{2,}`)
)

// texts lists every scalar of a spec in order.
func texts(t *testing.T, body []byte) []string {
	t.Helper()
	var root yaml.Node
	if err := yaml.Unmarshal(body, &root); err != nil {
		t.Fatal(err)
	}
	var out []string
	var walk func(*yaml.Node)
	walk = func(n *yaml.Node) {
		if n.Kind == yaml.ScalarNode {
			out = append(out, n.Value)
		}
		for _, child := range n.Content {
			walk(child)
		}
	}
	walk(&root)
	return out
}

func TestDocsHaveALanguageButton(t *testing.T) {
	if page := getDocs("../../../docs/openapi.yaml", "/dev/docs").Body.String(); !strings.Contains(page, `<button id="lang" type="button" aria-label="English" aria-pressed="false">`) {
		t.Fatal("no language button")
	}
}

func TestEnglishSpecOnlyChangesThaiText(t *testing.T) {
	source := getDocs("../../../docs/openapi.yaml", "/dev/docs/openapi.yaml")
	english := getDocs("../../../docs/openapi.yaml", "/dev/docs/openapi.yaml?lang=en")
	if english.Code != http.StatusOK {
		t.Fatal(english.Code)
	}
	before, after := texts(t, source.Body.Bytes()), texts(t, english.Body.Bytes())
	if len(before) != len(after) {
		t.Fatal("the structure changed", len(before), len(after))
	}
	for i := range before {
		if thai.MatchString(after[i]) {
			t.Errorf("add to docs/openapi.en.yaml: %q", after[i])
		}
		if !thai.MatchString(before[i]) && before[i] != after[i] {
			t.Errorf("changed %q to %q", before[i], after[i])
		}
	}
}

func TestTranslationsKeepTechnicalTerms(t *testing.T) {
	body, err := os.ReadFile("../../../docs/openapi.en.yaml")
	if err != nil {
		t.Fatal(err)
	}
	var english map[string]string
	if err := yaml.Unmarshal(body, &english); err != nil {
		t.Fatal(err)
	}
	used := map[string]bool{}
	for _, text := range texts(t, getDocs("../../../docs/openapi.yaml", "/dev/docs/openapi.yaml").Body.Bytes()) {
		for line := range strings.SplitSeq(text, "\n") {
			used[line] = true
		}
	}
	for from, to := range english {
		if !used[from] {
			t.Errorf("no longer in openapi.yaml: %q", from)
		}
		for _, term := range technical.FindAllString(from, -1) {
			if !strings.Contains(to, term) {
				t.Errorf("%q lost %q", to, term)
			}
		}
	}
}

func TestEnglishSpecWithoutTranslations(t *testing.T) {
	path := filepath.Join(t.TempDir(), "openapi.yaml")
	if err := os.WriteFile(path, []byte("openapi: 3.1.0\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if w := getDocs(path, "/dev/docs/openapi.yaml?lang=en"); w.Code != http.StatusNotFound {
		t.Fatal(w.Code)
	}
}
