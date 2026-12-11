package provider

import (
	"encoding/json"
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
