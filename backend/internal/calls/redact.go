package calls

import "regexp"

var identifier = regexp.MustCompile(`(?i)(?:(?:call|help)-)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}`)

// LogSafe is the text of err for a log. Room names and ids from a provider's message are left out:
// a room name says which call is going on.
func LogSafe(err error) string {
	if err == nil {
		return ""
	}
	return identifier.ReplaceAllString(err.Error(), "<id>")
}
