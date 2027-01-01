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
	slides, err := collectSlides(root)
	if err != nil {
		return nil, err
	}
	if err := checkLinks(slides); err != nil {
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

// slide is one distinct layout of the diagram and the first place it is used.
type slide struct {
	layout *Layout
	place  string // for error messages
}

// collectSlides lists every distinct layout of the diagram, root first, and
// refuses two different layouts with one id: links name a layout by its id,
// and the viewer keeps its slides and search index by it, so the second one
// could be neither linked to nor searched. Specs carry no Terraform address, so
// layouts are the same when their whole content is, nested layouts included;
// the same layout may be the detail of any number of components.
func collectSlides(root *Layout) ([]slide, error) {
	var slides []slide
	byID := map[string]slide{}
	var visit func(l *Layout, place string) error
	visit = func(l *Layout, place string) error {
		if prev, ok := byID[l.ID]; ok {
			if sameJSON(prev.layout, l) {
				return nil // everything below it has been visited too
			}
			return fmt.Errorf("two different layouts use the id %q: %s, and %s; layout ids are unique within a diagram, "+
				"so give one of them another id (only a layout with the same content can be used in several places)",
				l.ID, prev.place, place)
		}
		s := slide{l, place}
		byID[l.ID] = s
		slides = append(slides, s)
		for _, c := range allComponents(l) {
			if c.Detail == nil {
				continue
			}
			if err := visit(c.Detail, fmt.Sprintf("the detail of component %q in layout %q", c.ID, l.ID)); err != nil {
				return err
			}
		}
		return nil
	}
	if err := visit(root, "the root layout"); err != nil {
		return nil, err
	}
	return slides, nil
}

// checkLinks makes sure every link lands somewhere: its layout is part of
// this diagram, and its component, when set, is a block of that layout.
func checkLinks(slides []slide) error {
	layouts := map[string]*Layout{}
	var links []struct {
		from   *Component
		layout string
	}
	for _, s := range slides {
		layouts[s.layout.ID] = s.layout
		for _, c := range allComponents(s.layout) {
			if c.Link != nil {
				links = append(links, struct {
					from   *Component
					layout string
				}{c, s.layout.ID})
			}
		}
	}
	for _, k := range links {
		to := k.from.Link
		l, ok := layouts[to.Layout]
		if !ok {
			return fmt.Errorf("component %q in layout %q links to layout %q, which is not part of this diagram (layouts: %s)",
				k.from.ID, k.layout, to.Layout, strings.Join(sortedKeys(layouts), ", "))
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
