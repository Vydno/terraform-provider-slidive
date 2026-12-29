package provider

import (
	"encoding/json"
	"fmt"
	"math"
	"regexp"
	"sort"
	"strings"
)

// The spec is the contract between the provider and the viewer. Every data
// source emits its piece as a JSON string ("spec") wrapped in a typed envelope,
// so a layout spec can't be passed where a component spec is expected.

type Style struct {
	Name string `json:"name"`
	CSS  string `json:"css"`
}

// Source says where a fact on the diagram comes from, so whoever updates the
// diagram (a person or an agent) knows where to check it: the running resource,
// the application code, the deployment or infrastructure code, or a document.
type Source struct {
	Kind string `json:"kind"`
	Ref  string `json:"ref"`
	Note string `json:"note,omitempty"`
}

type Component struct {
	ID          string            `json:"id"`
	Title       string            `json:"title"`
	Kind        string            `json:"kind"`
	Cloud       string            `json:"cloud,omitempty"`
	Service     string            `json:"service,omitempty"`
	Description string            `json:"description,omitempty"`
	Meta        map[string]string `json:"meta,omitempty"`
	X           *int64            `json:"x,omitempty"`
	Y           *int64            `json:"y,omitempty"`
	Style       *Style            `json:"style,omitempty"`
	Detail      *Layout           `json:"detail,omitempty"`
	Link        *Link             `json:"link,omitempty"`
	Sources     []Source          `json:"sources,omitempty"`
}

// Link points a block at a slide elsewhere in the diagram, or at one block on
// that slide: for boxes that stand for something drawn on a neighbouring slide.
// The layout is named by id (a string, not a reference: slides that link to
// each other would make a dependency cycle); BuildSite checks that it exists.
type Link struct {
	Layout    string `json:"layout"`
	Component string `json:"component,omitempty"`
}

// Group is a container that owns components (e.g. account > VPC > subnet).
// Boundary components sit on the group's frame (NAT/Internet gateway, LB...).
type Group struct {
	ID          string            `json:"id"`
	Title       string            `json:"title"`
	Kind        string            `json:"kind"`
	Cloud       string            `json:"cloud,omitempty"`
	Service     string            `json:"service,omitempty"`
	Exposure    string            `json:"exposure,omitempty"`
	Description string            `json:"description,omitempty"`
	Meta        map[string]string `json:"meta,omitempty"`
	Style       *Style            `json:"style,omitempty"`
	Components  []Component       `json:"components"`
	Boundary    []Component       `json:"boundary"`
	Groups      []Group           `json:"groups"`
	Sources     []Source          `json:"sources,omitempty"`
}

type Relation struct {
	From          string   `json:"from"`
	To            string   `json:"to"`
	Label         string   `json:"label,omitempty"`
	Kind          string   `json:"kind"`
	Bidirectional bool     `json:"bidirectional,omitempty"`
	Style         *Style   `json:"style,omitempty"`
	Sources       []Source `json:"sources,omitempty"`
}

type Layout struct {
	ID          string      `json:"id"`
	Title       string      `json:"title"`
	Description string      `json:"description,omitempty"`
	Components  []Component `json:"components"`
	Groups      []Group     `json:"groups"`
	Relations   []Relation  `json:"relations"`
	Style       *Style      `json:"style,omitempty"`
	Tilt        *float64    `json:"tilt,omitempty"` // degrees; 0 = straight top-down view
	Sources     []Source    `json:"sources,omitempty"`
}

const maxTilt = 75

func validTilt(t *float64) error {
	if t != nil && (*t < 0 || *t > maxTilt) {
		return fmt.Errorf("tilt %v must be between 0 (top-down) and %d degrees", *t, maxTilt)
	}
	return nil
}

var (
	slugRe = regexp.MustCompile(`^[a-z0-9][a-z0-9_-]{0,63}$`)
	// Provider-neutral vocabulary. Cloud-specific names live in `service`
	// (e.g. kind=database, service="RDS" / "Azure SQL" / "Cloud SQL").
	componentKind = []string{"service", "function", "database", "cache", "queue", "storage", "gateway",
		"loadbalancer", "cdn", "dns", "security", "user", "external", "generic"}
	groupKind = []string{"account", "region", "zone", "network", "subnet", "resource_group", "cluster",
		"boundary", "external", "generic"}
	exposures    = []string{"public", "private"}
	relationKind = []string{"sync", "async", "data", "stream", "network", "dependency", "control"}
	// Where a fact can be checked: the running resource, application code,
	// deployment config (Helm, manifests, CI), infrastructure code, a document.
	sourceKind = []string{"live", "code", "deploy", "iac", "doc"}
)

func validSources(ss []Source) error {
	for i, s := range ss {
		if err := oneOf(fmt.Sprintf("sources[%d].kind", i), s.Kind, sourceKind); err != nil {
			return err
		}
		if strings.TrimSpace(s.Ref) == "" {
			return fmt.Errorf("sources[%d].ref must not be empty", i)
		}
	}
	return nil
}

type envelope struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data"`
}

func encode(kind string, v any) (string, error) {
	data, err := json.Marshal(v)
	if err != nil {
		return "", err
	}
	out, err := json.Marshal(envelope{Type: kind, Data: data})
	return string(out), err
}

func decode(kind, s string, v any) error {
	var env envelope
	if err := json.Unmarshal([]byte(s), &env); err != nil || env.Type == "" {
		return fmt.Errorf("value is not a slidive spec; pass the .spec attribute of a slidive_%s data source", kind)
	}
	if env.Type != kind {
		return fmt.Errorf("expected the .spec of a slidive_%s, got the .spec of a slidive_%s", kind, env.Type)
	}
	return json.Unmarshal(env.Data, v)
}

func validSlug(field, v string) error {
	if !slugRe.MatchString(v) {
		return fmt.Errorf("%s %q must match %s (lowercase letters, digits, '-' and '_')", field, v, slugRe)
	}
	return nil
}

func oneOf(field, v string, allowed []string) error {
	for _, a := range allowed {
		if v == a {
			return nil
		}
	}
	return fmt.Errorf("%s %q must be one of: %s", field, v, strings.Join(allowed, ", "))
}

func (c *Component) validate() error {
	if err := validSlug("id", c.ID); err != nil {
		return err
	}
	if strings.TrimSpace(c.Title) == "" {
		return fmt.Errorf("title must not be empty")
	}
	if c.Link != nil {
		if c.Detail != nil {
			return fmt.Errorf("component %q has both detail and link; a click can only open one of them", c.ID)
		}
		if err := validSlug("link.layout", c.Link.Layout); err != nil {
			return err
		}
		if c.Link.Component != "" {
			if err := validSlug("link.component", c.Link.Component); err != nil {
				return err
			}
		}
	}
	if err := validSources(c.Sources); err != nil {
		return err
	}
	return oneOf("kind", c.Kind, componentKind)
}

func (g *Group) validate() error {
	if err := validSlug("id", g.ID); err != nil {
		return err
	}
	if strings.TrimSpace(g.Title) == "" {
		return fmt.Errorf("title must not be empty")
	}
	if err := oneOf("kind", g.Kind, groupKind); err != nil {
		return err
	}
	if g.Exposure != "" {
		if err := oneOf("exposure", g.Exposure, exposures); err != nil {
			return err
		}
	}
	if len(g.Components) == 0 && len(g.Groups) == 0 {
		return fmt.Errorf("group %q must contain at least one component or nested group (boundary alone is not enough)", g.ID)
	}
	return validSources(g.Sources)
}

func (r *Relation) validate() error {
	if err := validSources(r.Sources); err != nil {
		return err
	}
	return oneOf("kind", r.Kind, relationKind)
}

// ------------------------------------------------------------ layout checks

type cell struct{ x, y int64 }

type box struct {
	x0, y0, x1, y1 int64
	ok             bool
}

func (b *box) add(c cell) {
	if !b.ok {
		*b = box{c.x, c.y, c.x, c.y, true}
		return
	}
	b.x0, b.y0 = min(b.x0, c.x), min(b.y0, c.y)
	b.x1, b.y1 = max(b.x1, c.x), max(b.y1, c.y)
}
func (b *box) union(o box) {
	if o.ok {
		b.add(cell{o.x0, o.y0})
		b.add(cell{o.x1, o.y1})
	}
}
func (b box) has(c cell) bool {
	return b.ok && c.x >= b.x0 && c.x <= b.x1 && c.y >= b.y0 && c.y <= b.y1
}
func (b box) overlaps(o box) bool {
	return b.ok && o.ok && b.x0 <= o.x1 && o.x0 <= b.x1 && b.y0 <= o.y1 && o.y0 <= b.y1
}
func (b box) String() string { return fmt.Sprintf("x %d..%d, y %d..%d", b.x0, b.x1, b.y0, b.y1) }

// groupGeo is the grid footprint of a group: interior = its members and nested
// groups; full = interior plus the cells of its boundary components.
type groupGeo struct {
	g        *Group
	interior box
	full     box
	members  map[string]bool // every component id in the subtree
}

func (l *Layout) validate() error {
	if err := validSlug("id", l.ID); err != nil {
		return err
	}
	if err := validTilt(l.Tilt); err != nil {
		return err
	}
	if err := validSources(l.Sources); err != nil {
		return err
	}
	if len(l.Components) == 0 && len(l.Groups) == 0 {
		return fmt.Errorf("layout %q has no components or groups", l.ID)
	}

	// Collect every id (components and groups share one namespace per layout).
	ids := map[string]string{}
	var comps []*Component
	var walkErr error
	addID := func(id, what string) {
		if walkErr == nil && ids[id] != "" {
			walkErr = fmt.Errorf("id %q is used twice in layout %q (ids are unique across components and groups of a layout)", id, l.ID)
		}
		ids[id] = what
	}
	var walk func(gs []Group)
	walk = func(gs []Group) {
		for i := range gs {
			g := &gs[i]
			addID(g.ID, "group")
			for j := range g.Components {
				addID(g.Components[j].ID, "component")
				comps = append(comps, &g.Components[j])
			}
			for j := range g.Boundary {
				addID(g.Boundary[j].ID, "component")
				comps = append(comps, &g.Boundary[j])
			}
			walk(g.Groups)
		}
	}
	for i := range l.Components {
		addID(l.Components[i].ID, "component")
		comps = append(comps, &l.Components[i])
	}
	walk(l.Groups)
	if walkErr != nil {
		return walkErr
	}

	for _, r := range l.Relations {
		for _, end := range []string{r.From, r.To} {
			if ids[end] == "" {
				known := make([]string, 0, len(ids))
				for k := range ids {
					known = append(known, k)
				}
				sort.Strings(known)
				return fmt.Errorf("relation %s -> %s: %q is not a component or group of layout %q (has: %s)",
					r.From, r.To, end, l.ID, strings.Join(known, ", "))
			}
		}
	}

	// Grid sanity: no two components on the same cell.
	cells := map[string]cell{}
	taken := map[cell]string{}
	var unplaced []string
	for _, c := range comps {
		if c.X == nil || c.Y == nil {
			unplaced = append(unplaced, c.ID)
			continue
		}
		p := cell{*c.X, *c.Y}
		if other, dup := taken[p]; dup {
			return fmt.Errorf("components %q and %q are both placed at x=%d, y=%d in layout %q", other, c.ID, p.x, p.y, l.ID)
		}
		taken[p] = c.ID
		cells[c.ID] = p
	}
	if len(l.Groups) == 0 {
		return nil
	}
	if len(unplaced) > 0 {
		return fmt.Errorf("layout %q uses groups, so every component needs x and y; missing on: %s", l.ID, strings.Join(unplaced, ", "))
	}

	// Group geometry: compute footprints bottom-up and check that frames
	// enclose exactly their own members.
	var geos []*groupGeo
	var build func(g *Group) (*groupGeo, error)
	build = func(g *Group) (*groupGeo, error) {
		geo := &groupGeo{g: g, members: map[string]bool{}}
		for _, c := range g.Components {
			geo.interior.add(cells[c.ID])
			geo.members[c.ID] = true
		}
		var kids []*groupGeo
		for i := range g.Groups {
			k, err := build(&g.Groups[i])
			if err != nil {
				return nil, err
			}
			geo.interior.union(k.full)
			for id := range k.members {
				geo.members[id] = true
			}
			kids = append(kids, k)
		}
		if err := siblingsApart(kids); err != nil {
			return nil, err
		}
		geo.full = geo.interior
		for _, b := range g.Boundary {
			p := cells[b.ID]
			if geo.interior.has(p) {
				return nil, fmt.Errorf("boundary component %q (x=%d, y=%d) is inside group %q (%s); put it in a cell next to the group so the frame can run through it",
					b.ID, p.x, p.y, g.ID, geo.interior)
			}
			geo.full.add(p)
			geo.members[b.ID] = true
		}
		geos = append(geos, geo)
		return geo, nil
	}
	var top []*groupGeo
	for i := range l.Groups {
		geo, err := build(&l.Groups[i])
		if err != nil {
			return err
		}
		top = append(top, geo)
	}
	if err := siblingsApart(top); err != nil {
		return err
	}
	for _, geo := range geos {
		for _, c := range comps {
			if !geo.members[c.ID] && geo.interior.has(cells[c.ID]) {
				p := cells[c.ID]
				return fmt.Errorf("component %q (x=%d, y=%d) is inside the area of group %q (%s) but is not its member; move it or add it to the group",
					c.ID, p.x, p.y, geo.g.ID, geo.interior)
			}
		}
	}
	return nil
}

// place gives a cell to every block of a layout that mixes blocks with and
// without coordinates. Blocks with both x and y stay where they are; a block
// with only x (or only y) takes the first free cell of that column (or row);
// the rest fill the free cells row by row, in declaration order, in a grid as
// wide as the viewer's own. Call it after validate.
//
// A layout without any coordinates is left alone: the viewer places it, by the
// same row-by-row rule. A layout with groups has nothing to place, since
// validate requires both coordinates there.
func (l *Layout) place() {
	taken := map[cell]bool{}
	mixed := false
	for _, c := range l.Components {
		mixed = mixed || c.X != nil || c.Y != nil
		if c.X != nil && c.Y != nil {
			taken[cell{*c.X, *c.Y}] = true
		}
	}
	if !mixed || len(l.Groups) > 0 {
		return
	}
	put := func(c *Component, p cell) {
		taken[p] = true
		c.X, c.Y = &p.x, &p.y
	}
	for i := range l.Components {
		c := &l.Components[i]
		if (c.X == nil) == (c.Y == nil) {
			continue
		}
		var p cell
		if c.X != nil {
			for p.x = *c.X; taken[p]; p.y++ {
			}
		} else {
			for p.y = *c.Y; taken[p]; p.x++ {
			}
		}
		put(c, p)
	}
	cols := int64(math.Ceil(math.Sqrt(float64(len(l.Components))))) // as in geom() of viewer.js
	var next int64
	for i := range l.Components {
		c := &l.Components[i]
		if c.X != nil {
			continue
		}
		for taken[cell{next % cols, next / cols}] {
			next++
		}
		put(c, cell{next % cols, next / cols})
	}
}

func siblingsApart(gs []*groupGeo) error {
	for i := range gs {
		for j := i + 1; j < len(gs); j++ {
			if gs[i].interior.overlaps(gs[j].interior) {
				return fmt.Errorf("groups %q (%s) and %q (%s) overlap; sibling groups need separate areas of the grid",
					gs[i].g.ID, gs[i].interior, gs[j].g.ID, gs[j].interior)
			}
		}
	}
	return nil
}
