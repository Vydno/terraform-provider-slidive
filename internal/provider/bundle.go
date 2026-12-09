package provider

import (
	"encoding/json"
	"fmt"
	"html"
	"strings"

	"github.com/example/terraform-provider-diagram/viewer"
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
	if title == "" {
		title = root.Title
	}
	doc := siteDoc{Version: 1, Title: title, Generator: "terraform-provider-diagram", Tilt: tilt, Root: root}

	compact, err := json.Marshal(doc) // escapes <, >, & — safe inside a script
	if err != nil {
		return nil, err
	}
	pretty, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return nil, err
	}

	files := map[string]string{
		"spec.js":   "window.DIAGRAM_SPEC = " + string(compact) + ";\n",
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
