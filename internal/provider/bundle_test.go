package provider

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestBuildSite(t *testing.T) {
	child := &Layout{ID: "inner", Title: "Inner",
		Components: []Component{{ID: "a", Title: "A", Kind: "service"}, {ID: "b", Title: "B", Kind: "database"}},
		Relations:  []Relation{{From: "a", To: "b", Kind: "sync"}}}
	root := &Layout{ID: "root", Title: "Root <script>",
		Components: []Component{{ID: "api", Title: "API", Kind: "service", Detail: child}}, Relations: []Relation{}}

	flat := 0.0
	files, err := BuildSite("", &flat, root)
	if err != nil {
		t.Fatal(err)
	}
	for _, f := range []string{"index.html", "viewer.js", "viewer.css", "spec.js", "spec.json"} {
		if files[f] == "" {
			t.Fatalf("missing %s", f)
		}
	}
	if !strings.Contains(files["index.html"], "<title>Root &lt;script&gt;</title>") {
		t.Fatal("title not escaped into index.html")
	}
	if strings.Contains(files["spec.js"], "<script>") {
		t.Fatal("spec.js must escape '<'")
	}
	var doc siteDoc
	if err := json.Unmarshal([]byte(files["spec.json"]), &doc); err != nil {
		t.Fatal(err)
	}
	if doc.Root.Components[0].Detail.Components[1].Kind != "database" {
		t.Fatal("nested detail lost")
	}
}

// hostileSite is a site whose free text is chosen to break spec.js: keys that
// mean something to a JavaScript object, and text that could end the string
// literal, the line or a surrounding <script>.
func hostileSite(t *testing.T) (files map[string]string, meta map[string]string) {
	t.Helper()
	text := "`code` ${x} 'single' \"double\" \\ \\\\ \\' \\\" \\n \\u0041 \n\r\t\x00\x7f \u2028\u2029" +
		" </script><!-- <script> --> ]]> & Привіт é 🚀 {\"__proto__\":1,\"__proto__\":2} [\"__proto__\"]: \\"
	meta = map[string]string{"__proto__": "kept", "constructor": "c", "toString": "s", "hasOwnProperty": "h",
		"": "empty", "10": "ten", "9": "nine", "a": "lower", "A": "upper", text: text}
	// In meta other keys sort before __proto__, so it follows a comma; here it
	// is the first key of its object and follows the opening brace.
	first := map[string]string{"__proto__": "first", "other": "kept"}
	inner := &Layout{ID: "inner", Title: text, Description: text,
		Components: []Component{{ID: "deep", Title: text, Kind: "service", Description: text, Meta: meta}}}
	root := &Layout{ID: "root", Title: text, Groups: []Group{{ID: "g", Title: text, Kind: "account", Meta: meta,
		Components: []Component{{ID: "a", Title: "A", Kind: "service", Meta: first, Detail: inner, X: ptr(0), Y: ptr(0),
			Style: &Style{Name: "s", CSS: text}, Sources: []Source{{Kind: "doc", Ref: text, Note: text}}}}}}}
	files, err := BuildSite(text, nil, root)
	if err != nil {
		t.Fatal(err)
	}
	return files, meta
}

// Checks the text of spec.js without running it: an object literal that is
// the JSON of the diagram, except that every key "__proto__" is computed.
func TestSpecJSText(t *testing.T) {
	files, meta := hostileSite(t)
	js := files["spec.js"]
	lit, ok := strings.CutPrefix(js, "window.SLIDIVE_SPEC = ")
	lit, ok2 := strings.CutSuffix(lit, ";\n")
	if !ok || !ok2 {
		t.Fatalf("unexpected form of spec.js: %.60q", js)
	}
	if i := strings.IndexFunc(lit, func(r rune) bool { return r < ' ' || strings.ContainsRune("\u2028\u2029<>&", r) }); i >= 0 {
		t.Fatalf("spec.js contains an unescaped %.10q", lit[i:])
	}
	// The key is in the meta of three elements, and nowhere as a plain key.
	const computed, plain = `["__proto__"]:`, `"__proto__":`
	if n := strings.Count(lit, computed); n != 3 {
		t.Fatalf("%d computed __proto__ keys, want 3", n)
	}
	asJSON := strings.ReplaceAll(lit, computed, plain)
	if strings.Count(asJSON, plain) != 3 {
		t.Fatal("a __proto__ key is left as a plain key of the literal")
	}

	var fromJS, fromJSON siteDoc
	if err := json.Unmarshal([]byte(asJSON), &fromJS); err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal([]byte(files["spec.json"]), &fromJSON); err != nil {
		t.Fatal(err)
	}
	if !sameJSON(fromJS.Root, fromJSON.Root) || fromJS.Title != fromJSON.Title {
		t.Fatal("spec.js and spec.json differ")
	}
	for k, v := range meta {
		if got := fromJS.Root.Groups[0].Meta[k]; got != v {
			t.Errorf("meta[%q] = %q, want %q", k, got, v)
		}
	}
}

// Runs spec.js as the browser does and compares the value with spec.json.
// JSON.stringify lists own keys only, in order, so equal output means the
// same keys (including __proto__), values and order at every depth.
func TestSpecJSEvaluatesToSpecJSON(t *testing.T) {
	node, err := exec.LookPath("node")
	if err != nil {
		t.Skip("node is not installed; TestSpecJSText still checks the text of spec.js")
	}
	files, _ := hostileSite(t)
	dir := t.TempDir()
	for _, f := range []string{"spec.js", "spec.json"} {
		if err := os.WriteFile(filepath.Join(dir, f), []byte(files[f]), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	cmd := exec.Command(node, "-e", `
		const fs = require('fs');
		globalThis.window = {};
		require('vm').runInThisContext(fs.readFileSync('spec.js', 'utf8'));
		const got = JSON.stringify(window.SLIDIVE_SPEC);
		const want = JSON.stringify(JSON.parse(fs.readFileSync('spec.json', 'utf8')));
		if (got !== want) { console.error('spec.js:   ' + got + '\nspec.json: ' + want); process.exit(1); }
		if (!Object.keys(window.SLIDIVE_SPEC.root.groups[0].meta).includes('__proto__')) {
			console.error('__proto__ is not an own key'); process.exit(1);
		}`)
	cmd.Dir = dir
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
}

func TestLayoutValidation(t *testing.T) {
	l := Layout{ID: "x", Title: "X", Components: []Component{{ID: "a", Title: "A", Kind: "service"}},
		Relations: []Relation{{From: "a", To: "missing"}}}
	if err := l.validate(); err == nil || !strings.Contains(err.Error(), `"missing"`) {
		t.Fatalf("expected unknown endpoint error, got %v", err)
	}
	l.Relations = nil
	l.Components = append(l.Components, Component{ID: "a", Title: "A2", Kind: "service"})
	if err := l.validate(); err == nil {
		t.Fatal("expected duplicate id error")
	}
}

func TestEnvelopeTypeCheck(t *testing.T) {
	s, _ := encode("component", Component{ID: "a", Title: "A", Kind: "service"})
	var l Layout
	if err := decode("layout", s, &l); err == nil || !strings.Contains(err.Error(), "slidive_component") {
		t.Fatalf("expected type mismatch, got %v", err)
	}
}

func TestTiltValidation(t *testing.T) {
	steep, flat := 80.0, 0.0
	root := &Layout{ID: "r", Title: "R", Components: []Component{{ID: "a", Title: "A", Kind: "service"}}, Tilt: &steep}
	if _, err := BuildSite("", nil, root); err == nil || !strings.Contains(err.Error(), "tilt") {
		t.Fatalf("layout tilt 80 must be rejected, got %v", err)
	}
	root.Tilt = &flat
	files, err := BuildSite("", nil, root)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(files["spec.json"], `"tilt": 0`) {
		t.Fatal("explicit tilt 0 must be kept in the spec (not dropped as empty)")
	}
	if _, err := BuildSite("", &steep, root); err == nil {
		t.Fatal("bundle tilt 80 must be rejected")
	}
}

func TestLinks(t *testing.T) {
	build := func(link *Link, detailToo bool) error {
		inner := &Layout{ID: "inner", Title: "Inner", Components: []Component{{ID: "topic", Title: "Topic", Kind: "queue"}}}
		stand := Component{ID: "stand-in", Title: "Stand-in", Kind: "service", Link: link}
		if detailToo {
			stand.Detail = inner
		}
		other := &Layout{ID: "other", Title: "Other", Components: []Component{stand}}
		root := &Layout{ID: "root", Title: "Root", Components: []Component{
			{ID: "a", Title: "A", Kind: "service", Detail: inner, X: ptr(0), Y: ptr(0)},
			{ID: "b", Title: "B", Kind: "service", Detail: other, X: ptr(1), Y: ptr(0)}}}
		if err := stand.validate(); err != nil {
			return err
		}
		_, err := BuildSite("", nil, root)
		return err
	}
	if err := build(&Link{Layout: "inner", Component: "topic"}, false); err != nil {
		t.Fatalf("link to a block: %v", err)
	}
	if err := build(&Link{Layout: "root"}, false); err != nil {
		t.Fatalf("link to the root slide: %v", err)
	}
	if err := build(&Link{Layout: "nope"}, false); err == nil || !strings.Contains(err.Error(), `layout "nope"`) {
		t.Fatalf("expected unknown layout error, got %v", err)
	}
	if err := build(&Link{Layout: "inner", Component: "nope"}, false); err == nil || !strings.Contains(err.Error(), "no such block") {
		t.Fatalf("expected unknown block error, got %v", err)
	}
	if err := build(&Link{Layout: "inner"}, true); err == nil || !strings.Contains(err.Error(), "both detail and link") {
		t.Fatalf("expected detail+link error, got %v", err)
	}
}

func TestLayoutIDsUnique(t *testing.T) {
	block := func(id string, detail *Layout) Component {
		return Component{ID: id, Title: id, Kind: "service", Detail: detail}
	}
	layout := func(id string, blocks ...Component) *Layout {
		return &Layout{ID: id, Title: id, Components: blocks}
	}
	alpha := func() *Layout { return layout("internals", block("alpha", nil)) }
	beta := layout("internals", block("beta", nil))
	grouped := layout("root", block("orders", alpha()))
	grouped.Components[0].X, grouped.Components[0].Y = ptr(0), ptr(0)
	igw := at("igw", 1, 0)
	igw.Detail = beta
	grouped.Groups = []Group{{ID: "vpc", Title: "VPC", Kind: "network",
		Components: []Component{at("api", 2, 0)}, Boundary: []Component{igw}}}
	shared := alpha()

	cases := map[string]struct {
		root *Layout
		want []string // parts of the error; none: the diagram builds
	}{
		"different layouts": {
			layout("root", block("orders", alpha()), block("billing", beta)),
			[]string{`the id "internals"`, `component "orders" in layout "root"`, `component "billing" in layout "root"`}},
		"different layouts on different levels": {
			layout("root", block("orders", layout("deep", block("inner", alpha()))), block("billing", beta)),
			[]string{`the id "internals"`, `component "inner" in layout "deep"`, `component "billing" in layout "root"`}},
		"on a group boundary": {
			grouped,
			[]string{`the id "internals"`, `component "orders" in layout "root"`, `component "igw" in layout "root"`}},
		"nested layout with the id of the root": {
			layout("root", block("orders", layout("root", block("alpha", nil)))),
			[]string{`the id "root"`, "the root layout", `component "orders" in layout "root"`}},
		"same blocks, different layouts below": {
			layout("root", block("orders", layout("mid", block("x", alpha()))), block("billing", layout("mid", block("x", beta)))),
			[]string{`the id "mid"`}},
		"one layout on two paths": {
			layout("root", block("orders", shared), block("billing", shared)), nil},
		"one layout on two levels": {
			layout("root", block("orders", shared), block("billing", layout("deep", block("inner", shared)))), nil},
		"separate layouts with equal content": {
			layout("root", block("orders", alpha()), block("billing", alpha())), nil},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			// through the serialized form, as slidive_bundle gets it
			spec, err := encode("layout", tc.root)
			if err != nil {
				t.Fatal(err)
			}
			var root Layout
			if err := decode("layout", spec, &root); err != nil {
				t.Fatal(err)
			}
			_, err = BuildSite("", nil, &root)
			if len(tc.want) == 0 {
				if err != nil {
					t.Fatalf("must build, got %v", err)
				}
				return
			}
			if err == nil {
				t.Fatal("two different layouts with one id must be refused")
			}
			for _, w := range tc.want {
				if !strings.Contains(err.Error(), w) {
					t.Errorf("error must contain %q, got %v", w, err)
				}
			}
		})
	}
}

func ptr(v int64) *int64 { return &v }

func TestSources(t *testing.T) {
	ok := []Source{{Kind: "live", Ref: "aws lambda GetFunction FunctionName=x", Note: "memory"}, {Kind: "doc", Ref: "https://example.com"}}
	c := Component{ID: "a", Title: "A", Kind: "service", Sources: ok}
	if err := c.validate(); err != nil {
		t.Fatalf("valid sources rejected: %v", err)
	}
	c.Sources = []Source{{Kind: "wiki", Ref: "x"}}
	if err := c.validate(); err == nil || !strings.Contains(err.Error(), "sources[0].kind") {
		t.Fatalf("unknown source kind must be rejected, got %v", err)
	}
	r := Relation{From: "a", To: "b", Kind: "sync", Sources: []Source{{Kind: "code", Ref: " "}}}
	if err := r.validate(); err == nil || !strings.Contains(err.Error(), "sources[0].ref") {
		t.Fatalf("empty source ref must be rejected, got %v", err)
	}
	g := Group{ID: "g", Title: "G", Kind: "account", Components: []Component{{ID: "a", Title: "A", Kind: "service"}},
		Sources: []Source{{Kind: "iac"}}}
	if err := g.validate(); err == nil {
		t.Fatal("group source without ref must be rejected")
	}
	l := Layout{ID: "x", Title: "X", Components: []Component{{ID: "a", Title: "A", Kind: "service", Sources: ok}},
		Sources: []Source{{Kind: "deploy", Ref: "repo:chart/values.yaml:12"}}}
	files, err := BuildSite("", nil, &l)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(files["spec.json"], `"sources"`) || !strings.Contains(files["spec.json"], "repo:chart/values.yaml:12") {
		t.Fatal("sources must reach spec.json")
	}
	l.Sources[0].Kind = "nope"
	if _, err := BuildSite("", nil, &l); err == nil {
		t.Fatal("layout source kind must be validated")
	}
}
