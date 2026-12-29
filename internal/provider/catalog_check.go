package provider

import (
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"sort"
	"strings"
	"unicode"
)

// catalogFields are the fields of a CatalogEntry, in the order the docs use.
var catalogFields = []string{"match", "cloud", "service", "kind", "group_kind"}

// parseCatalog decodes a catalog and reports every mistake in it at once, each
// with the number of its entry. src names the catalog in the messages.
//
// Only what the catalog cannot use is refused. Left alone, because it works:
// field names in another case, null and "" (what jsonencode makes of an unset
// value), an entry that sets nothing, a key used by several entries (their
// fields are merged, the first one wins), any cloud and any service.
func parseCatalog(src string, data []byte) ([]CatalogEntry, error) {
	var raw []json.RawMessage
	if err := json.Unmarshal(data, &raw); err != nil {
		want := fmt.Sprintf("%s must be a JSON array of {%s} objects", src, strings.Join(catalogFields, ", "))
		var wrong *json.UnmarshalTypeError
		if errors.As(err, &wrong) {
			return nil, fmt.Errorf("%s, not a single %s", want, wrong.Value)
		}
		return nil, fmt.Errorf("%s: %w", want, err)
	}
	var (
		entries  = make([]CatalogEntry, len(raw))
		problems []error
	)
	for i := range raw {
		for _, err := range parseEntry(raw[i], &entries[i]) {
			problems = append(problems, fmt.Errorf("%s entry %d: %w", src, i, err))
		}
	}
	return entries, errors.Join(problems...)
}

func parseEntry(raw json.RawMessage, e *CatalogEntry) []error {
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(raw, &fields); err != nil {
		return []error{fmt.Errorf("must be an object with the fields %s", strings.Join(catalogFields, ", "))}
	}
	// A value of the wrong type does not stop the decoder: it skips the value
	// and returns the first such error, which is worded better below.
	decodeErr := json.Unmarshal(raw, e)

	names := make([]string, 0, len(fields))
	for name := range fields {
		names = append(names, name)
	}
	sort.Strings(names)

	var problems []error
	wrongType, matchUsable := false, true
	for _, name := range names {
		// The decoder ignores the case of field names, so this does too.
		known := slices.IndexFunc(catalogFields, func(f string) bool { return strings.EqualFold(f, name) })
		if known < 0 {
			problems = append(problems, unknownField(name))
			continue
		}
		if field := catalogFields[known]; field == "match" {
			var keys []string
			if json.Unmarshal(fields[name], &keys) != nil {
				problems = append(problems, errors.New(`match must be a list of strings, e.g. ["type:acme_worker"]`))
				wrongType, matchUsable = true, false
			}
		} else {
			var value string
			if json.Unmarshal(fields[name], &value) != nil {
				problems = append(problems, fmt.Errorf("%s must be a string", field))
				wrongType = true
			}
		}
	}
	if decodeErr != nil && !wrongType { // a field given twice, the first time with a wrong type
		problems = append(problems, decodeErr)
	}

	if matchUsable {
		if len(e.Match) == 0 {
			problems = append(problems, errors.New("match must list at least one key"))
		}
		for i, m := range e.Match {
			e.Match[i] = strings.ToLower(strings.TrimSpace(m))
			if why := deadKey(e.Match[i]); why != "" {
				problems = append(problems, fmt.Errorf("match %q can never apply: %s. A key must look like type:<resource type>, "+
					"aws:<service>[:<resource type>], azure:<namespace>/<type>[/<child type>] or gcp:[<api>:]<collection>", m, why))
			}
		}
	}
	if e.Kind != "" {
		if err := oneOf("kind", e.Kind, componentKind); err != nil {
			problems = append(problems, err)
		}
	}
	if e.GroupKind != "" {
		if err := oneOf("group_kind", e.GroupKind, groupKind); err != nil {
			problems = append(problems, err)
		}
	}
	return problems
}

// deadKey says why no `type` and no `ref` can ever give a key that the
// normalized pattern m matches, or returns "" if one can. It judges the form
// only (see Resolve and ParseRef for the keys that exist): whether a cloud has
// such a service is not known here.
func deadKey(m string) string {
	prefix, rest, _ := strings.Cut(m, ":")
	if !slices.Contains([]string{"type", "aws", "azure", "gcp"}, prefix) || prefix == m {
		return "it does not start with type:, aws:, azure: or gcp:"
	}
	body, wildcard := strings.CutSuffix(rest, "*")
	if strings.Contains(body, "*") {
		return "* works only as the last character"
	}
	if body == "" {
		if wildcard {
			return ""
		}
		return "nothing follows " + prefix + ":"
	}
	if prefix == "type" { // free text: a type of the author's own may hold anything
		if strings.TrimLeftFunc(body, unicode.IsSpace) != body {
			return "there is a space after type:"
		}
		return ""
	}
	if strings.ContainsFunc(body, unicode.IsSpace) {
		return "there is a space in it"
	}

	sep, other := ":", "/"
	if prefix == "azure" {
		sep, other = "/", ":"
	}
	if strings.Contains(body, other) {
		return fmt.Sprintf("the parts after %s: are separated by %q, not %q", prefix, sep, other)
	}
	parts := strings.Split(body, sep)
	for i, p := range parts {
		if p == "" && !(wildcard && i == len(parts)-1) {
			return "a part of it is empty"
		}
	}
	last := parts[len(parts)-1]
	switch {
	case prefix != "azure" && len(parts) > 2:
		return fmt.Sprintf("at most two parts can follow %s:", prefix)
	case wildcard:
		return ""
	case prefix == "azure" && len(parts) == 1 && body != "subscriptions" && body != "resourcegroups":
		return "without a type only azure:subscriptions and azure:resourcegroups exist"
	case prefix == "gcp" && slices.Contains([]string{"regions", "zones", "locations", "namespaces", "global"}, last):
		return fmt.Sprintf("%q in a GCP id says where a resource is, not what it is", last)
	}
	return ""
}

func unknownField(name string) error {
	hint := ""
	for _, f := range catalogFields {
		// At most two typing mistakes, and fewer than half of the field's letters.
		if d := editDistance(strings.ToLower(name), f); d <= 2 && 2*d < len(f) {
			hint = fmt.Sprintf(", did you mean %q?", f)
			break
		}
	}
	if hint == "" {
		hint = "."
	}
	return fmt.Errorf("unknown field %q%s The fields of an entry are %s", name, hint, strings.Join(catalogFields, ", "))
}

// editDistance is the Levenshtein distance between a and b.
func editDistance(a, b string) int {
	row := make([]int, len(b)+1)
	for j := range row {
		row[j] = j
	}
	for i := range len(a) {
		diagonal := row[0]
		row[0] = i + 1
		for j := range len(b) {
			cost := diagonal
			if a[i] != b[j] {
				cost++
			}
			diagonal = row[j+1]
			row[j+1] = min(cost, row[j]+1, row[j+1]+1)
		}
	}
	return row[len(b)]
}
