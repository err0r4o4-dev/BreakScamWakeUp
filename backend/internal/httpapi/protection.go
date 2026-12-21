package httpapi

import "net/http"

func (a *api) protection(w http.ResponseWriter, _ *http.Request) {
	issues := []string{"forwarding_unverified"}
	if len(a.Calls.Contacts()) == 0 {
		issues = append(issues, "no_trusted_contact")
	}
	write(w, http.StatusOK, map[string]any{
		"status":          "setup_incomplete",
		"issues":          issues,
		"mode":            "manual",
		"autoCallEnabled": false,
		"pausedUntil":     nil,
	})
}
