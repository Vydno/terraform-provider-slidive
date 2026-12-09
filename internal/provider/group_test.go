package provider

import (
	"strings"
	"testing"
)

func at(id string, x, y int64) Component {
	return Component{ID: id, Title: id, Kind: "service", X: &x, Y: &y}
}

// account > vpc > {public subnet (alb), private subnet (api)}, igw on the VPC edge.
func validGroupedLayout() Layout {
	public := Group{ID: "public", Title: "Public", Kind: "subnet", Exposure: "public", Components: []Component{at("alb", 2, 0)}}
	private := Group{ID: "private", Title: "Private", Kind: "subnet", Exposure: "private", Components: []Component{at("api", 3, 0)}}
	vpc := Group{ID: "vpc", Title: "VPC", Kind: "network", Groups: []Group{public, private}, Boundary: []Component{at("igw", 1, 0)}}
	account := Group{ID: "acct", Title: "Account", Kind: "account", Groups: []Group{vpc}}
	return Layout{ID: "l", Title: "L",
		Components: []Component{at("users", 0, 0)},
		Groups:     []Group{account},
		Relations: []Relation{
			{From: "users", To: "igw", Kind: "network"},
			{From: "users", To: "acct", Kind: "control"}, // relations may target groups
		}}
}

func TestGroupsValid(t *testing.T) {
	l := validGroupedLayout()
	if err := l.validate(); err != nil {
		t.Fatal(err)
	}
}

func TestGroupErrors(t *testing.T) {
	cases := map[string]struct {
		mutate func(*Layout)
		want   string
	}{
		"foreign component inside a group": {func(l *Layout) {
			l.Components = append(l.Components, at("intruder", 2, 0))
			l.Groups[0].Groups[0].Groups[0].Components[0] = at("alb", 2, 1)
			l.Groups[0].Groups[0].Groups[1].Components = append(l.Groups[0].Groups[0].Groups[1].Components, at("api2", 3, 1))
		}, `"intruder"`},
		"boundary inside interior": {func(l *Layout) {
			l.Groups[0].Groups[0].Boundary[0] = at("igw", 3, 1)
			l.Groups[0].Groups[0].Groups[1].Components = append(l.Groups[0].Groups[0].Groups[1].Components, at("api2", 3, 2))
		}, "boundary component"},
		"sibling overlap": {func(l *Layout) {
			l.Groups[0].Groups[0].Groups[0].Components = append(l.Groups[0].Groups[0].Groups[0].Components, at("nat", 4, 1))
		}, "overlap"},
		"missing coordinates": {func(l *Layout) {
			l.Components = append(l.Components, Component{ID: "floating", Title: "F", Kind: "service"})
		}, "floating"},
		"duplicate id across component and group": {func(l *Layout) {
			l.Components = append(l.Components, at("vpc", 9, 9))
		}, "used twice"},
		"same cell": {func(l *Layout) {
			l.Components = append(l.Components, at("dup", 0, 0))
		}, "both placed"},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			l := validGroupedLayout()
			tc.mutate(&l)
			err := l.validate()
			if err == nil || !strings.Contains(err.Error(), tc.want) {
				t.Fatalf("want error containing %q, got %v", tc.want, err)
			}
		})
	}
}

func TestEmptyGroupRejected(t *testing.T) {
	g := Group{ID: "g", Title: "G", Kind: "network", Boundary: []Component{at("igw", 0, 0)}}
	if err := g.validate(); err == nil {
		t.Fatal("group with only boundary members must be rejected")
	}
}
