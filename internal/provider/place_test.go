package provider

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"github.com/hashicorp/terraform-plugin-framework/attr"
	"github.com/hashicorp/terraform-plugin-framework/datasource"
	"github.com/hashicorp/terraform-plugin-framework/tfsdk"
	"github.com/hashicorp/terraform-plugin-framework/types"
)

func block(id string, x, y *int64) Component {
	return Component{ID: id, Title: id, Kind: "service", X: x, Y: y}
}

// cellsOf prints the cell of every block, "-" for a coordinate that is not set.
func cellsOf(l *Layout) string {
	show := func(v *int64) string {
		if v == nil {
			return "-"
		}
		return fmt.Sprint(*v)
	}
	var out []string
	for _, c := range allComponents(l) {
		out = append(out, fmt.Sprintf("%s:%s,%s", c.ID, show(c.X), show(c.Y)))
	}
	return strings.Join(out, " ")
}

func TestPlace(t *testing.T) {
	cases := map[string]struct {
		blocks []Component
		want   string
	}{
		"pinned first": {[]Component{at("a", 1, 0), block("b", nil, nil)}, "a:1,0 b:0,0"},
		"pinned last":  {[]Component{block("a", nil, nil), block("b", nil, nil), block("c", nil, nil), at("d", 0, 0)}, "a:1,0 b:0,1 c:1,1 d:0,0"},
		"pinned away from the grid": {[]Component{at("a", -1, 7), block("b", nil, nil), block("c", nil, nil)},
			"a:-1,7 b:0,0 c:1,0"},
		"only x": {[]Component{block("a", ptr(1), nil), block("b", nil, nil), block("c", ptr(1), nil), at("d", 1, 0)},
			"a:1,1 b:0,0 c:1,2 d:1,0"},
		"only y": {[]Component{block("a", nil, nil), block("b", nil, ptr(0)), at("c", 0, 0)},
			"a:0,1 b:1,0 c:0,0"},
		"all pinned": {[]Component{at("a", 3, 0), at("b", 0, 2)}, "a:3,0 b:0,2"},
		// Left to the viewer, so the spec of such a layout stays as it was.
		"none pinned": {[]Component{block("a", nil, nil), block("b", nil, nil)}, "a:-,- b:-,-"},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			l := Layout{ID: "l", Title: "L", Components: tc.blocks}
			if err := l.validate(); err != nil {
				t.Fatal(err)
			}
			l.place()
			if got := cellsOf(&l); got != tc.want {
				t.Fatalf("got %s, want %s", got, tc.want)
			}
			if err := l.validate(); err != nil {
				t.Fatalf("placed layout is not valid: %v", err)
			}
		})
	}
}

// With groups nothing is placed automatically: every block without both
// coordinates is refused by name, wherever it stands.
func TestMixedPlacementWithGroups(t *testing.T) {
	loose := validGroupedLayout()
	loose.Components = append(loose.Components, block("loose", nil, nil), block("half", ptr(9), nil))
	member := validGroupedLayout()
	member.Groups[0].Components = []Component{block("member", nil, nil)}
	edge := validGroupedLayout()
	edge.Groups[0].Boundary = []Component{block("edge", nil, ptr(9))}
	for want, l := range map[string]Layout{"loose, half": loose, "member": member, "edge": edge} {
		err := l.validate()
		if err == nil || !strings.HasSuffix(err.Error(), "every component needs x and y; missing on: "+want) {
			t.Errorf("want %s refused, got %v", want, err)
		}
	}
}

func TestSameCellRefused(t *testing.T) {
	inGroup := func(id string, c Component) Group {
		return Group{ID: id, Title: id, Kind: "network", Components: []Component{c}}
	}
	framed := inGroup("g", at("m", 2, 0))
	framed.Boundary = []Component{at("a", 1, 0)}
	cases := map[string]Layout{
		"no groups, one block not pinned": {Components: []Component{at("a", 1, 0), block("free", nil, nil), at("b", 1, 0)}},
		"different groups":                {Groups: []Group{inGroup("g", at("a", 1, 0)), inGroup("h", at("b", 1, 0))}},
		"boundary and another group":      {Groups: []Group{framed, inGroup("h", at("b", 1, 0))}},
		"loose block and a group member":  {Components: []Component{at("a", 1, 0)}, Groups: []Group{inGroup("g", at("b", 1, 0))}},
	}
	for name, l := range cases {
		t.Run(name, func(t *testing.T) {
			l.ID, l.Title = "l", "L"
			want := `components "a" and "b" are both placed at x=1, y=0 in layout "l"`
			if err := l.validate(); err == nil || err.Error() != want {
				t.Fatalf("got %v, want %s", err, want)
			}
		})
	}
}

// The data source itself must write the resolved cells into its spec.
func TestLayoutSpecHasResolvedCells(t *testing.T) {
	ctx := context.Background()
	var sch datasource.SchemaResponse
	d := NewLayoutDataSource()
	d.Schema(ctx, datasource.SchemaRequest{}, &sch)

	var specs []attr.Value
	for _, c := range []Component{at("a", 1, 0), block("b", nil, nil)} {
		s, err := encode("component", c)
		if err != nil {
			t.Fatal(err)
		}
		specs = append(specs, types.StringValue(s))
	}
	in := tfsdk.State{Schema: sch.Schema}
	if diags := in.Set(ctx, layoutModel{ID: types.StringValue("l"), Title: types.StringValue("L"),
		Components: types.ListValueMust(types.StringType, specs),
		Groups:     types.ListNull(types.StringType),
		Relations:  types.ListNull(types.StringType)}); diags.HasError() {
		t.Fatal(diags)
	}

	resp := datasource.ReadResponse{State: tfsdk.State{Schema: sch.Schema}}
	d.Read(ctx, datasource.ReadRequest{Config: tfsdk.Config{Schema: sch.Schema, Raw: in.Raw}}, &resp)
	if resp.Diagnostics.HasError() {
		t.Fatal(resp.Diagnostics)
	}
	var m layoutModel
	if diags := resp.State.Get(ctx, &m); diags.HasError() {
		t.Fatal(diags)
	}
	var l Layout
	if err := decode("layout", m.Spec.ValueString(), &l); err != nil {
		t.Fatal(err)
	}
	if got, want := cellsOf(&l), "a:1,0 b:0,0"; got != want {
		t.Fatalf("got %s, want %s", got, want)
	}
}
