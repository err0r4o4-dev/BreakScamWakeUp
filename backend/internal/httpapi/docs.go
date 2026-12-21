package httpapi

import (
	"crypto/sha256"
	"encoding/base64"
	"net/http"
	"os"
)

// The requests go to the server that served this page, because the spec names localhost and the page may be
// open on 127.0.0.1.
const docsScript = `SwaggerUIBundle({
  url: "/dev/docs/openapi.yaml",
  dom_id: "#ui",
  validatorUrl: null,
  requestInterceptor: (r) => {
    const u = new URL(r.url, location.href);
    r.url = location.origin + u.pathname + u.search;
    return r;
  },
});`

// To change the version, also replace both integrity hashes.
const docsPage = `<!doctype html>
<html lang="th">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>BreakScamWakeUp API</title>
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.36.0/swagger-ui.css" integrity="sha384-z/AtSaOHGn5MJ5auAHXUypohywlIWLBZo1jeGmhdpVIbCnFhxAH92cwdV41oyINc" crossorigin="anonymous">
</head>
<body>
<div id="ui"></div>
<script src="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.36.0/swagger-ui-bundle.js" integrity="sha384-fUpRgC19yPykTqzdrUbdAg8NTiu16NEKf9U12J+IJWCg8/1mEI8f2+PEIz60Wyd+" crossorigin="anonymous"></script>
<script>` + docsScript + `</script>
</body>
</html>
`

// docsPolicy keeps a token typed into the page from being sent to another host.
var docsPolicy = func() string {
	sum := sha256.Sum256([]byte(docsScript))
	return "default-src 'none'; connect-src 'self'; img-src data:; style-src https://cdn.jsdelivr.net 'unsafe-inline'; " +
		"script-src https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.36.0/ 'sha256-" + base64.StdEncoding.EncodeToString(sum[:]) + "'; " +
		"base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
}()

func docs(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Content-Security-Policy", docsPolicy)
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write([]byte(docsPage))
}

// spec reads the file every time, so an edit shows after a page reload.
func (a *api) spec(w http.ResponseWriter, r *http.Request) {
	body, err := os.ReadFile(a.SpecPath)
	if err != nil {
		fail(w, r, http.StatusNotFound)
		return
	}
	w.Header().Set("Content-Type", "application/yaml")
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write(body)
}
