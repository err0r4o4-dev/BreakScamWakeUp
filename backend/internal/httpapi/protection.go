package httpapi

import "net/http"

func (a *api) protection(w http.ResponseWriter, r *http.Request) {
	contacts, err := a.Calls.Contacts(r.Context(), userID(r))
	if err != nil {
		a.problem(w, r, err)
		return
	}
	issues := []string{"forwarding_unverified"}
	if len(contacts) == 0 {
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
