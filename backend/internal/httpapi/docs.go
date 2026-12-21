package httpapi

import (
	"crypto/sha256"
	"encoding/base64"
	"net/http"
	"os"
	"strings"

	"go.yaml.in/yaml/v3"
)

// Requests go to the server that served this page, because the spec names localhost and the page may be open on
// 127.0.0.1. Features that contact Scalar's own servers are off. Colors are tokens from docs/DESIGN_SYSTEM.md.
const docsScript = `const button = document.getElementById("lang");
let lang = localStorage.getItem("docs-lang") === "en" ? "en" : "th";
const label = () => {
  document.documentElement.lang = lang;
  button.setAttribute("aria-pressed", lang === "en");
  button.querySelector(".knob").textContent = lang === "en" ? "EN" : "TH";
};
const config = () => ({
  url: "/dev/docs/openapi.yaml" + (lang === "en" ? "?lang=en" : ""),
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
});
label();
const reference = Scalar.createApiReference("#ui", config());
button.addEventListener("click", () => {
  lang = lang === "en" ? "th" : "en";
  localStorage.setItem("docs-lang", lang);
  label();
  reference.updateConfiguration(config());
});
// Sit beside Scalar's theme switch. When the sidebar is not shown, stay in the corner of the page.
const place = () => {
  const theme = document.querySelector('#ui button[class~="group/toggle"]');
  if (theme && theme.getClientRects().length) {
    if (theme.previousElementSibling !== button) theme.before(button);
  } else if (button.parentElement !== document.body) {
    document.body.append(button);
  }
};
new MutationObserver(place).observe(document.getElementById("ui"), { childList: true, subtree: true });
addEventListener("resize", place);`

// To change the version, also replace the integrity hash.
const docsPage = `<!doctype html>
<html lang="th" translate="no">
<head>
<meta charset="utf-8">
<meta name="google" content="notranslate">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>BreakScamWakeUp API</title>
<style>
/* The same size and motion as Scalar's theme switch. */
#lang {
  position: relative; flex: none; width: 38px; height: 24px; margin: 0 10px 0 0; padding: 0;
  border: 0; background: none; cursor: pointer;
}
body > #lang { position: fixed; right: 16px; bottom: 16px; z-index: 5; }
#lang .track { display: block; height: 12px; margin: 0 1px; border-radius: 12px; background: var(--scalar-border-color); }
#lang .knob {
  position: absolute; top: 0; left: 0; display: flex; align-items: center; justify-content: center;
  box-sizing: border-box; width: 23px; height: 23px; border-radius: 50%; border: 1px solid var(--scalar-border-color);
  font: 600 9px Inter, "IBM Plex Sans Thai", system-ui, sans-serif;
  color: var(--scalar-color-1); background: var(--scalar-background-1); transition: transform .3s ease-in-out;
}
#lang[aria-pressed="true"] .knob { transform: translateX(14px); }
#lang:focus-visible .knob, #lang:focus-visible .track { outline: 1px solid var(--scalar-color-accent); }
@media (prefers-reduced-motion: reduce) { #lang .knob { transition: none; } }
</style>
</head>
<body>
<div id="ui"></div>
<button id="lang" type="button" aria-label="English" aria-pressed="false"><span class="track"></span><span class="knob">TH</span></button>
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
	if r.URL.Query().Get("lang") == "en" {
		if body, err = a.english(body); err != nil {
			fail(w, r, http.StatusNotFound)
			return
		}
	}
	w.Header().Set("Content-Type", "application/yaml")
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write(body)
}

// english replaces each line of text that has an entry in openapi.en.yaml, next to the spec.
func (a *api) english(spec []byte) ([]byte, error) {
	file, err := os.ReadFile(strings.TrimSuffix(a.SpecPath, ".yaml") + ".en.yaml")
	if err != nil {
		return nil, err
	}
	var lines map[string]string
	if err := yaml.Unmarshal(file, &lines); err != nil {
		return nil, err
	}
	var root yaml.Node
	if err := yaml.Unmarshal(spec, &root); err != nil {
		return nil, err
	}
	translate(&root, lines)
	return yaml.Marshal(&root)
}

func translate(n *yaml.Node, lines map[string]string) {
	if n.Kind == yaml.ScalarNode {
		text := strings.Split(n.Value, "\n")
		for i, line := range text {
			if to, ok := lines[line]; ok {
				text[i] = to
			}
		}
		n.Value = strings.Join(text, "\n")
	}
	for _, child := range n.Content {
		translate(child, lines)
	}
}
