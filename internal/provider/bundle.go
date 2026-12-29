package provider

import (
	"encoding/json"
	"fmt"
	"html"
	"sort"
	"strings"

	"github.com/Vydno/terraform-provider-slidive/viewer"
)

const maxDepth = 32

type siteDoc struct {
	Version   int      `json:"version"`
	Title     string   `json:"title"`
	Generator string   `json:"generator"`
	Tilt      *float64 `json:"tilt,omitempty"` // default for layouts without their own tilt
	Root      *Layout  `json:"root"`
}

// BuildSite returns the static site: the embedded viewer (versioned together
// with the provider) plus the diagram spec. spec.js is what the viewer loads
// (works from file://); spec.json is the same data for other tools.
func BuildSite(title string, tilt *float64, root *Layout) (map[string]string, error) {
	if err := validTilt(tilt); err != nil {
		return nil, err
	}
	if err := walk(root, 0); err != nil {
		return nil, err
	}
	if err := checkLinks(root); err != nil {
		return nil, err
	}
	if title == "" {
		title = root.Title
	}
	doc := siteDoc{Version: 1, Title: title, Generator: "terraform-provider-slidive", Tilt: tilt, Root: root}

	compact, err := json.Marshal(doc)
	if err != nil {
		return nil, err
	}
	pretty, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return nil, err
	}

	files := map[string]string{
		"spec.js":   specJS(compact),
		"spec.json": string(pretty) + "\n",
	}
	for _, name := range []string{"index.html", "viewer.js", "viewer.css"} {
		b, err := viewer.Assets.ReadFile(name)
		if err != nil {
			return nil, err
		}
		files[name] = string(b)
	}
	files["index.html"] = strings.ReplaceAll(files["index.html"], "{{TITLE}}", html.EscapeString(title))
	return files, nil
}

// specJS wraps the output of json.Marshal in the script the viewer loads: an
// object literal, which JSON text is. json.Marshal already writes control
// characters, U+2028, U+2029, <, > and & as \uXXXX, so the text has no line
// terminator and cannot close a <script> it is inlined into.
//
// One key needs care: in a literal "__proto__": sets the prototype instead of
// adding a key, and meta keys are free text, so that key is written as a
// computed one, which is an ordinary key. (JSON.parse on a string would do the
// same for every key, but Chromium 143 returns wrong keys for some inputs.)
func specJS(compact []byte) string {
	return "window.SLIDIVE_SPEC = " + protoKey.Replace(string(compact)) + ";\n"
}

// A quote inside a JSON string is always preceded by a backslash, so these
// patterns match keys only, never the content of a string.
var protoKey = strings.NewReplacer(
	`{"__proto__":`, `{["__proto__"]:`,
	`,"__proto__":`, `,["__proto__"]:`,
)

func walk(l *Layout, depth int) error {
	if depth > maxDepth {
		return fmt.Errorf("diagram is nested deeper than %d levels", maxDepth)
	}
	if err := l.validate(); err != nil {
		return err
	}
	for _, c := range allComponents(l) {
		if c.Detail != nil {
			if err := walk(c.Detail, depth+1); err != nil {
				return err
			}
		}
	}
	return nil
}

// checkLinks makes sure every link lands somewhere: its layout is part of
// this diagram, and its component, when set, is a block of that layout.
func checkLinks(root *Layout) error {
	layouts := map[string]*Layout{}
	ambiguous := map[string]bool{}
	var links []struct {
		from   *Component
		layout string
	}
	var index func(l *Layout)
	index = func(l *Layout) {
		if prev, ok := layouts[l.ID]; !ok {
			layouts[l.ID] = l
		} else if prev != l && !sameJSON(prev, l) {
			ambiguous[l.ID] = true
		}
		for _, c := range allComponents(l) {
			if c.Link != nil {
				links = append(links, struct {
					from   *Component
					layout string
				}{c, l.ID})
			}
			if c.Detail != nil {
				index(c.Detail)
			}
		}
	}
	index(root)
	for _, k := range links {
		to := k.from.Link
		l, ok := layouts[to.Layout]
		if !ok {
			return fmt.Errorf("component %q in layout %q links to layout %q, which is not part of this diagram (layouts: %s)",
				k.from.ID, k.layout, to.Layout, strings.Join(sortedKeys(layouts), ", "))
		}
		if ambiguous[to.Layout] {
			return fmt.Errorf("component %q in layout %q links to layout %q, but two different layouts use that id",
				k.from.ID, k.layout, to.Layout)
		}
		if to.Component == "" {
			continue
		}
		var ids []string
		found := false
		for _, c := range allComponents(l) {
			ids = append(ids, c.ID)
			found = found || c.ID == to.Component
		}
		if !found {
			return fmt.Errorf("component %q in layout %q links to %q in layout %q, which has no such block (blocks: %s)",
				k.from.ID, k.layout, to.Component, to.Layout, strings.Join(ids, ", "))
		}
	}
	return nil
}

func sameJSON(a, b *Layout) bool {
	x, err1 := json.Marshal(a)
	y, err2 := json.Marshal(b)
	return err1 == nil && err2 == nil && string(x) == string(y)
}

func sortedKeys(m map[string]*Layout) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// allComponents flattens a layout: top-level components plus every
// component (members and boundary) of every nested group.
func allComponents(l *Layout) []*Component {
	var out []*Component
	for i := range l.Components {
		out = append(out, &l.Components[i])
	}
	var walkGroups func(gs []Group)
	walkGroups = func(gs []Group) {
		for i := range gs {
			for j := range gs[i].Components {
				out = append(out, &gs[i].Components[j])
			}
			for j := range gs[i].Boundary {
				out = append(out, &gs[i].Boundary[j])
			}
			walkGroups(gs[i].Groups)
		}
	}
	walkGroups(l.Groups)
	return out
}
