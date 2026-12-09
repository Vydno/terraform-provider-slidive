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
