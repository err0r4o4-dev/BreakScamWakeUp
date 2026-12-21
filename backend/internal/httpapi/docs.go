package httpapi

import (
	"crypto/sha256"
	"encoding/base64"
	"net/http"
	"os"
)

// Requests go to the server that served this page, because the spec names localhost and the page may be open on
// 127.0.0.1. Features that contact Scalar's own servers are off. Colors are tokens from docs/DESIGN_SYSTEM.md.
const docsScript = `Scalar.createApiReference("#ui", {
  url: "/dev/docs/openapi.yaml",
  servers: [{ url: location.origin, description: "Local" }],
  darkMode: true,
  proxyUrl: "",
  telemetry: false,
  persistAuth: false,
  withDefaultFonts: false,
  showDeveloperTools: "never",
  hideClientButton: true,
  agent: { disabled: true },
  mcp: { disabled: true },
  customCss: ` + "`" + `
    :root { --scalar-font: Inter, "IBM Plex Sans Thai", system-ui, sans-serif; }
    .light-mode {
      --scalar-color-1: #172033; --scalar-color-2: #526176; --scalar-color-accent: #087E8B;
      --scalar-background-1: #FFFFFF; --scalar-background-2: #F7F9FC; --scalar-border-color: #DCE4ED;
    }
    .dark-mode {
      --scalar-color-1: #F4F7FD; --scalar-color-2: #B4C4D8; --scalar-color-accent: #5CD8DF;
      --scalar-background-1: #101827; --scalar-background-2: #1B273B; --scalar-border-color: #304056;
    }
  ` + "`" + `,
});`

// To change the version, also replace the integrity hash.
const docsPage = `<!doctype html>
<html lang="th" translate="no">
<head>
<meta charset="utf-8">
<meta name="google" content="notranslate">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>BreakScamWakeUp API</title>
</head>
<body>
<div id="ui"></div>
<script src="https://cdn.jsdelivr.net/npm/@scalar/api-reference@1.89.0/dist/browser/standalone.js" integrity="sha384-xe2T/vWpnA8/GyHv6E94/qAF/Ajwj9UzVI2Q5fRon0voFzu5RRIIc+3+XDsFp5zB" crossorigin="anonymous"></script>
<script>` + docsScript + `</script>
</body>
</html>
`

// docsPolicy keeps a token typed into the page from being sent to another host.
var docsPolicy = func() string {
	sum := sha256.Sum256([]byte(docsScript))
	return "default-src 'none'; connect-src 'self'; img-src data:; style-src 'unsafe-inline'; " +
		"script-src https://cdn.jsdelivr.net/npm/@scalar/api-reference@1.89.0/ 'sha256-" + base64.StdEncoding.EncodeToString(sum[:]) + "'; " +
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
