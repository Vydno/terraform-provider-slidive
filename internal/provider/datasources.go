package provider

import (
	"context"
	"fmt"
	"strings"

	"github.com/hashicorp/terraform-plugin-framework/datasource"
	"github.com/hashicorp/terraform-plugin-framework/datasource/schema"
	"github.com/hashicorp/terraform-plugin-framework/diag"
	"github.com/hashicorp/terraform-plugin-framework/path"
	"github.com/hashicorp/terraform-plugin-framework/types"
)

func specAttr() schema.StringAttribute {
	return schema.StringAttribute{Computed: true, Description: "Serialized spec; pass it to other slidive_* data sources."}
}

// decodeOptional decodes an optional spec attribute; returns nil when unset.
func decodeOptional[T any](kind string, v types.String, attr string, diags *diag.Diagnostics) *T {
	if v.IsNull() || v.ValueString() == "" {
		return nil
	}
	var out T
	if err := decode(kind, v.ValueString(), &out); err != nil {
		diags.AddAttributeError(path.Root(attr), "Invalid "+attr, err.Error())
		return nil
	}
	return &out
}

// decodeList decodes an optional list of specs of one kind; never returns nil.
func decodeList[T any](ctx context.Context, kind string, v types.List, attr string, diags *diag.Diagnostics) []T {
	out := []T{}
	if v.IsNull() {
		return out
	}
	var raw []string
	diags.Append(v.ElementsAs(ctx, &raw, false)...)
	for i, s := range raw {
		var item T
		if err := decode(kind, s, &item); err != nil {
			diags.AddAttributeError(path.Root(attr).AtListIndex(i), "Invalid "+kind, err.Error())
			continue
		}
		out = append(out, item)
	}
	return out
}

func setSpec(ctx context.Context, kind string, v any, target *types.String, state any, resp *datasource.ReadResponse) {
	s, err := encode(kind, v)
	if err != nil {
		resp.Diagnostics.AddError("Cannot serialize spec", err.Error())
		return
	}
	*target = types.StringValue(s)
	resp.Diagnostics.Append(resp.State.Set(ctx, state)...)
}

// -------------------------------------------------------------- sources

type sourceModel struct {
	Kind types.String `tfsdk:"kind"`
	Ref  types.String `tfsdk:"ref"`
	Note types.String `tfsdk:"note"`
}

func sourcesAttr() schema.ListNestedAttribute {
	source := schema.NestedAttributeObject{Attributes: map[string]schema.Attribute{
		"kind": schema.StringAttribute{Required: true, Description: "live (the running resource) | code (application code) | " +
			"deploy (Helm chart, manifests, CI) | iac (Terraform or other infrastructure code) | doc (a document or URL)."},
		"ref": schema.StringAttribute{Required: true, Description: "Where to look: a read-only command or API call, " +
			"repo:path:line, or a URL."},
		"note": schema.StringAttribute{Optional: true, Description: "What to check there."},
	}}
	return schema.ListNestedAttribute{Optional: true,
		Description: "Where the facts shown for this element can be checked, most trustworthy first; " +
			"for whoever updates the diagram later (a person or an agent). " +
			"A source can be written out or passed as a whole object, e.g. sources = [each.value.source].",
		CustomType:   sourcesType{types.ListType{ElemType: source.Type()}},
		NestedObject: source,
	}
}

func toSources(in []sourceModel) []Source {
	if len(in) == 0 {
		return nil
	}
	out := make([]Source, len(in))
	for i, s := range in {
		out[i] = Source{Kind: s.Kind.ValueString(), Ref: s.Ref.ValueString(), Note: s.Note.ValueString()}
	}
	return out
}

// ---------------------------------------------------------------- style

type styleDS struct{}
type styleModel struct {
	Name types.String `tfsdk:"name"`
	CSS  types.String `tfsdk:"css"`
	Spec types.String `tfsdk:"spec"`
}

func NewStyleDataSource() datasource.DataSource { return &styleDS{} }

func (d *styleDS) Metadata(_ context.Context, req datasource.MetadataRequest, resp *datasource.MetadataResponse) {
	resp.TypeName = req.ProviderTypeName + "_style"
}

func (d *styleDS) Schema(_ context.Context, _ datasource.SchemaRequest, resp *datasource.SchemaResponse) {
	resp.Schema = schema.Schema{
		Description: "CSS declarations applied to a component card or a layout. Use file(\"x.css\") to load from disk.",
		Attributes: map[string]schema.Attribute{
			"name": schema.StringAttribute{Required: true, Description: "Style name, used for diagnostics only."},
			"css":  schema.StringAttribute{Required: true, Description: "CSS declarations, e.g. \"--accent: #f43f5e;\"."},
			"spec": specAttr(),
		},
	}
}

func (d *styleDS) Read(ctx context.Context, req datasource.ReadRequest, resp *datasource.ReadResponse) {
	var m styleModel
	resp.Diagnostics.Append(req.Config.Get(ctx, &m)...)
	if resp.Diagnostics.HasError() {
		return
	}
	s := Style{Name: m.Name.ValueString(), CSS: m.CSS.ValueString()}
	if err := validSlug("name", s.Name); err != nil {
		resp.Diagnostics.AddAttributeError(path.Root("name"), "Invalid style", err.Error())
		return
	}
	setSpec(ctx, "style", s, &m.Spec, &m, resp)
}

// ------------------------------------------------------------- identity

// Attributes shared by slidive_component and slidive_group that describe what
// the element is. kind/cloud/service/title are Optional+Computed: set them
// explicitly, or let the catalog derive them from `ref` and/or `type`.
func identityAttrs(isGroup bool) map[string]schema.Attribute {
	kinds, kindDoc := componentKind, "Provider-neutral role"
	if isGroup {
		kinds, kindDoc = groupKind, "Provider-neutral area type"
	}
	return map[string]schema.Attribute{
		"ref": schema.StringAttribute{Optional: true, Description: "Identifier of the real resource: AWS ARN or EC2 id, Azure resource ID, " +
			"GCP id/self_link (e.g. aws_db_instance.x.arn, azurerm_subnet.x.id). Used to derive kind/cloud/service/title and meta (region, account, ...)."},
		"type": schema.StringAttribute{Optional: true, Description: "Terraform resource type (e.g. \"cloudflare_zone\", \"kubernetes_deployment_v1\") or " +
			"any custom type from your catalog. Needed where ids are opaque (Cloudflare, Kubernetes). Each of kind, cloud and service that its catalog entry gives takes precedence over ref, unless the entry matches the type only by a key that ends in *: then an exact entry for ref goes first. Title and meta still come from ref."},
		"kind":    schema.StringAttribute{Optional: true, Computed: true, Description: kindDoc + ": " + strings.Join(kinds, " | ") + ". Derived from the catalog when omitted."},
		"cloud":   schema.StringAttribute{Optional: true, Computed: true, Description: "aws | azure | gcp | cloudflare | k8s | any custom value. Derived from the catalog when omitted, else from ref."},
		"service": schema.StringAttribute{Optional: true, Computed: true, Description: "Display label of the concrete service (\"RDS\", \"VNet\"). Derived when omitted."},
		"title":   schema.StringAttribute{Optional: true, Computed: true, Description: "Defaults to the resource name parsed from ref, else the id."},
	}
}

type identity struct {
	Kind, Cloud, Service, Title string
	Meta                        map[string]string
}

func resolveIdentity(h *catalogHolder, what, id string, ref, tfType, kind, cloud, service, title types.String,
	userMeta map[string]string, isGroup bool, diags *diag.Diagnostics) identity {
	out := identity{Kind: kind.ValueString(), Cloud: cloud.ValueString(), Service: service.ValueString(), Title: title.ValueString()}
	refS, typeS := ref.ValueString(), tfType.ValueString()
	var r Resolved
	if refS != "" || typeS != "" {
		// The catalog gives only kind, cloud and service; title and meta are
		// parsed from ref. A block that sets all three does not depend on it.
		cat, err := h.catalog(out.Kind == "" || out.Cloud == "" || out.Service == "")
		if err != nil {
			diags.AddError("Slidive catalog is not available", err.Error())
			return out
		}
		r = cat.Resolve(refS, typeS)
	}
	auto := r.Kind
	if isGroup {
		auto = r.GroupKind
	}
	if out.Kind == "" {
		out.Kind = auto
	}
	if out.Kind == "" {
		out.Kind = "generic"
		if refS != "" || typeS != "" {
			field := "kind"
			if isGroup {
				field = "group_kind"
			}
			detail := fmt.Sprintf("No catalog entry gives a %s for %s %q, so it is drawn as \"generic\". "+
				"Set type to a Terraform resource type that the catalog knows, or set kind, cloud and service directly, "+
				"or add an entry to the provider's catalog matching one of: %s.",
				field, what, id, strings.Join(r.Keys, ", "))
			if len(r.Keys) == 0 {
				detail = fmt.Sprintf("ref %q of %s %q is not a recognised AWS ARN/EC2 id, Azure resource ID or GCP id. "+
					"Set type to a Terraform resource type that the catalog knows, or set kind, cloud and service directly.", refS, what, id)
			}
			diags.AddWarning("Unrecognised resource in "+what+" "+id, detail)
		}
	}
	if out.Cloud == "" {
		out.Cloud = r.Cloud
	}
	if out.Service == "" {
		out.Service = r.Service
	}
	if out.Title == "" {
		out.Title = r.Name
	}
	if out.Title == "" {
		out.Title = id
	}
	if len(r.Meta) > 0 || len(userMeta) > 0 {
		out.Meta = map[string]string{}
		for k, v := range r.Meta {
			out.Meta[k] = v
		}
		for k, v := range userMeta { // explicit meta wins over parsed facts
			out.Meta[k] = v
		}
	}
	return out
}

func strOrNull(s string) types.String {
	if s == "" {
		return types.StringNull()
	}
	return types.StringValue(s)
}

func mergeAttrs(a, b map[string]schema.Attribute) map[string]schema.Attribute {
	for k, v := range b {
		a[k] = v
	}
	return a
}

// ------------------------------------------------------------ component

type componentDS struct{ catalogHolder }
type componentModel struct {
	ID          types.String  `tfsdk:"id"`
	Ref         types.String  `tfsdk:"ref"`
	Type        types.String  `tfsdk:"type"`
	Title       types.String  `tfsdk:"title"`
	Kind        types.String  `tfsdk:"kind"`
	Cloud       types.String  `tfsdk:"cloud"`
	Service     types.String  `tfsdk:"service"`
	Description types.String  `tfsdk:"description"`
	Meta        types.Map     `tfsdk:"meta"`
	X           types.Int64   `tfsdk:"x"`
	Y           types.Int64   `tfsdk:"y"`
	Detail      types.String  `tfsdk:"detail"`
	Link        *linkModel    `tfsdk:"link"`
	Style       types.String  `tfsdk:"style"`
	Sources     []sourceModel `tfsdk:"sources"`
	Spec        types.String  `tfsdk:"spec"`
}
type linkModel struct {
	Layout    types.String `tfsdk:"layout"`
	Component types.String `tfsdk:"component"`
}

func NewComponentDataSource() datasource.DataSource { return &componentDS{} }

func (d *componentDS) Metadata(_ context.Context, req datasource.MetadataRequest, resp *datasource.MetadataResponse) {
	resp.TypeName = req.ProviderTypeName + "_component"
}

func (d *componentDS) Schema(_ context.Context, _ datasource.SchemaRequest, resp *datasource.SchemaResponse) {
	resp.Schema = schema.Schema{
		Description: "A clickable element of a layout. Set detail to drill down into another layout.",
		Attributes: mergeAttrs(identityAttrs(false), map[string]schema.Attribute{
			"id":          schema.StringAttribute{Required: true, Description: "Unique within its layout; used in deep links."},
			"description": schema.StringAttribute{Optional: true, Description: "Short markdown (paragraphs, - lists, `code`, **bold**)."},
			"meta":        schema.MapAttribute{Optional: true, ElementType: types.StringType, Description: "Key/value facts; merged over facts parsed from ref."},
			"x": schema.Int64Attribute{Optional: true, Description: "Grid column. Required when the layout has groups. Without groups, blocks with both x and y keep their cell, " +
				"a block with only one of them takes the first free cell of that column or row, " +
				"and the rest fill the free cells row by row in the order of slidive_layout.components, " +
				"in a grid from x = 0, y = 0 with as many columns as the square root of the number of blocks, rounded up."},
			"y":      schema.Int64Attribute{Optional: true, Description: "Grid row. Required and auto-placed like x."},
			"detail": schema.StringAttribute{Optional: true, Description: "slidive_layout.spec shown when the component is zoomed into."},
			"link": schema.SingleNestedAttribute{Optional: true,
				Description: "For a box that stands for something drawn on another slide: the card gets a tab that opens that slide, " +
					"and a click goes to the linked block (its own slide when it has one, else its slide with the block highlighted). " +
					"Not together with detail.",
				Attributes: map[string]schema.Attribute{
					"layout": schema.StringAttribute{Required: true, Description: "id of the slidive_layout to open, as a plain string " +
						"(slides that link to each other would make a reference cycle). Checked by slidive_bundle."},
					"component": schema.StringAttribute{Optional: true, Description: "id of a block on that layout to show."},
				}},
			"style":   schema.StringAttribute{Optional: true, Description: "slidive_style.spec"},
			"sources": sourcesAttr(),
			"spec":    specAttr(),
		}),
	}
}

func (d *componentDS) Read(ctx context.Context, req datasource.ReadRequest, resp *datasource.ReadResponse) {
	var m componentModel
	resp.Diagnostics.Append(req.Config.Get(ctx, &m)...)
	if resp.Diagnostics.HasError() {
		return
	}
	var userMeta map[string]string
	if !m.Meta.IsNull() {
		resp.Diagnostics.Append(m.Meta.ElementsAs(ctx, &userMeta, false)...)
	}
	idt := resolveIdentity(&d.catalogHolder, "slidive_component", m.ID.ValueString(), m.Ref, m.Type,
		m.Kind, m.Cloud, m.Service, m.Title, userMeta, false, &resp.Diagnostics)
	c := Component{
		ID: m.ID.ValueString(), Title: idt.Title, Kind: idt.Kind, Cloud: idt.Cloud, Service: idt.Service,
		Description: m.Description.ValueString(), Meta: idt.Meta, Sources: toSources(m.Sources),
	}
	if !m.X.IsNull() {
		v := m.X.ValueInt64()
		c.X = &v
	}
	if !m.Y.IsNull() {
		v := m.Y.ValueInt64()
		c.Y = &v
	}
	c.Detail = decodeOptional[Layout]("layout", m.Detail, "detail", &resp.Diagnostics)
	if m.Link != nil {
		c.Link = &Link{Layout: m.Link.Layout.ValueString(), Component: m.Link.Component.ValueString()}
	}
	c.Style = decodeOptional[Style]("style", m.Style, "style", &resp.Diagnostics)
	if resp.Diagnostics.HasError() {
		return
	}
	if err := c.validate(); err != nil {
		resp.Diagnostics.AddError("Invalid slidive_component", err.Error())
		return
	}
	m.Title, m.Kind, m.Cloud, m.Service = types.StringValue(c.Title), types.StringValue(c.Kind), strOrNull(c.Cloud), strOrNull(c.Service)
	setSpec(ctx, "component", c, &m.Spec, &m, resp)
}

// ------------------------------------------------------------- relation

type relationDS struct{}
type relationModel struct {
	From          types.String  `tfsdk:"from"`
	To            types.String  `tfsdk:"to"`
	Label         types.String  `tfsdk:"label"`
	Kind          types.String  `tfsdk:"kind"`
	Bidirectional types.Bool    `tfsdk:"bidirectional"`
	Style         types.String  `tfsdk:"style"`
	Sources       []sourceModel `tfsdk:"sources"`
	Spec          types.String  `tfsdk:"spec"`
}

func NewRelationDataSource() datasource.DataSource { return &relationDS{} }

func (d *relationDS) Metadata(_ context.Context, req datasource.MetadataRequest, resp *datasource.MetadataResponse) {
	resp.TypeName = req.ProviderTypeName + "_relation"
}

func (d *relationDS) Schema(_ context.Context, _ datasource.SchemaRequest, resp *datasource.SchemaResponse) {
	resp.Schema = schema.Schema{
		Description: "An arrow between two components (or groups) of the same layout.",
		Attributes: map[string]schema.Attribute{
			"from":  schema.StringAttribute{Required: true, Description: "Component or group id (e.g. data.slidive_component.api.id)."},
			"to":    schema.StringAttribute{Required: true, Description: "Component or group id the arrow points to."},
			"label": schema.StringAttribute{Optional: true, Description: "Text drawn on the arrow; keep it to a few words."},
			"kind": schema.StringAttribute{Optional: true, Description: "Predefined connection type: sync (request/response, default) | async (event/message) | " +
				"data (database read/write) | stream (replication/streaming) | network (network path) | dependency (uses/depends on) | control (deploy/management)."},
			"bidirectional": schema.BoolAttribute{Optional: true, Description: "Arrowheads on both ends."},
			"style":         schema.StringAttribute{Optional: true, Description: "slidive_style.spec; CSS for the SVG line, e.g. \"stroke: #f43f5e;\"."},
			"sources":       sourcesAttr(),
			"spec":          specAttr(),
		},
	}
}

func (d *relationDS) Read(ctx context.Context, req datasource.ReadRequest, resp *datasource.ReadResponse) {
	var m relationModel
	resp.Diagnostics.Append(req.Config.Get(ctx, &m)...)
	if resp.Diagnostics.HasError() {
		return
	}
	r := Relation{From: m.From.ValueString(), To: m.To.ValueString(), Label: m.Label.ValueString(),
		Kind: m.Kind.ValueString(), Bidirectional: m.Bidirectional.ValueBool(), Sources: toSources(m.Sources)}
	if r.Kind == "" {
		r.Kind = "sync"
	}
	r.Style = decodeOptional[Style]("style", m.Style, "style", &resp.Diagnostics)
	if resp.Diagnostics.HasError() {
		return
	}
	if err := r.validate(); err != nil {
		resp.Diagnostics.AddError("Invalid slidive_relation", err.Error())
		return
	}
	setSpec(ctx, "relation", r, &m.Spec, &m, resp)
}

// --------------------------------------------------------------- layout

type layoutDS struct{}
type layoutModel struct {
	ID          types.String  `tfsdk:"id"`
	Title       types.String  `tfsdk:"title"`
	Description types.String  `tfsdk:"description"`
	Components  types.List    `tfsdk:"components"`
	Groups      types.List    `tfsdk:"groups"`
	Relations   types.List    `tfsdk:"relations"`
	Style       types.String  `tfsdk:"style"`
	Tilt        types.Float64 `tfsdk:"tilt"`
	Sources     []sourceModel `tfsdk:"sources"`
	Spec        types.String  `tfsdk:"spec"`
}

// optFloat turns an optional number into a pointer (nil when unset).
func optFloat(v types.Float64) *float64 {
	if v.IsNull() || v.IsUnknown() {
		return nil
	}
	f := v.ValueFloat64()
	return &f
}

func tiltAttr(doc string) schema.Float64Attribute {
	return schema.Float64Attribute{Optional: true, Description: doc}
}

func NewLayoutDataSource() datasource.DataSource { return &layoutDS{} }

func (d *layoutDS) Metadata(_ context.Context, req datasource.MetadataRequest, resp *datasource.MetadataResponse) {
	resp.TypeName = req.ProviderTypeName + "_layout"
}

func (d *layoutDS) Schema(_ context.Context, _ datasource.SchemaRequest, resp *datasource.SchemaResponse) {
	resp.Schema = schema.Schema{
		Description: "One slide/level: a set of components and the relations between them.",
		Attributes: map[string]schema.Attribute{
			"id": schema.StringAttribute{Required: true, Description: "Slide id: lowercase letters, digits, '-' and '_'. The target of slidive_component.link. " +
				"Unique within a diagram: slidive_bundle refuses two different layouts with one id; the same layout can be the detail of several components."},
			"title":       schema.StringAttribute{Required: true, Description: "Slide title, shown in the breadcrumbs and the slide tree."},
			"description": schema.StringAttribute{Optional: true, Description: "Short markdown shown under the slide title."},
			"components":  schema.ListAttribute{Optional: true, ElementType: types.StringType, Description: "Top-level (ungrouped) slidive_component.spec list."},
			"groups":      schema.ListAttribute{Optional: true, ElementType: types.StringType, Description: "Top-level slidive_group.spec list; nested groups come in through their parents."},
			"relations":   schema.ListAttribute{Optional: true, ElementType: types.StringType, Description: "List of slidive_relation.spec; endpoints may be anywhere in the layout, groups included."},
			"style":       schema.StringAttribute{Optional: true, Description: "slidive_style.spec"},
			"tilt":        tiltAttr("Canvas tilt in degrees for this level: 0 = straight top-down view, up to 75. Defaults to slidive_bundle.tilt, else 0."),
			"sources":     sourcesAttr(),
			"spec":        specAttr(),
		},
	}
}

func (d *layoutDS) Read(ctx context.Context, req datasource.ReadRequest, resp *datasource.ReadResponse) {
	var m layoutModel
	resp.Diagnostics.Append(req.Config.Get(ctx, &m)...)
	if resp.Diagnostics.HasError() {
		return
	}
	l := Layout{ID: m.ID.ValueString(), Title: m.Title.ValueString(), Description: m.Description.ValueString(),
		Sources: toSources(m.Sources)}
	l.Components = decodeList[Component](ctx, "component", m.Components, "components", &resp.Diagnostics)
	l.Groups = decodeList[Group](ctx, "group", m.Groups, "groups", &resp.Diagnostics)
	l.Relations = decodeList[Relation](ctx, "relation", m.Relations, "relations", &resp.Diagnostics)
	l.Style = decodeOptional[Style]("style", m.Style, "style", &resp.Diagnostics)
	l.Tilt = optFloat(m.Tilt)
	if resp.Diagnostics.HasError() {
		return
	}
	if err := l.validate(); err != nil {
		resp.Diagnostics.AddError("Invalid slidive_layout", err.Error())
		return
	}
	l.place()
	setSpec(ctx, "layout", l, &m.Spec, &m, resp)
}

// ---------------------------------------------------------------- group

type groupDS struct{ catalogHolder }
type groupModel struct {
	ID          types.String  `tfsdk:"id"`
	Ref         types.String  `tfsdk:"ref"`
	Type        types.String  `tfsdk:"type"`
	Title       types.String  `tfsdk:"title"`
	Kind        types.String  `tfsdk:"kind"`
	Cloud       types.String  `tfsdk:"cloud"`
	Service     types.String  `tfsdk:"service"`
	Exposure    types.String  `tfsdk:"exposure"`
	Description types.String  `tfsdk:"description"`
	Meta        types.Map     `tfsdk:"meta"`
	Components  types.List    `tfsdk:"components"`
	Boundary    types.List    `tfsdk:"boundary"`
	Groups      types.List    `tfsdk:"groups"`
	Style       types.String  `tfsdk:"style"`
	Sources     []sourceModel `tfsdk:"sources"`
	Spec        types.String  `tfsdk:"spec"`
}

func NewGroupDataSource() datasource.DataSource { return &groupDS{} }

func (d *groupDS) Metadata(_ context.Context, req datasource.MetadataRequest, resp *datasource.MetadataResponse) {
	resp.TypeName = req.ProviderTypeName + "_group"
}

func (d *groupDS) Schema(_ context.Context, _ datasource.SchemaRequest, resp *datasource.SchemaResponse) {
	resp.Schema = schema.Schema{
		Description: "A container that owns components and nested groups, drawn as a frame around them " +
			"(account > region > network > subnet ...). The frame is sized automatically from the members' grid cells.",
		Attributes: mergeAttrs(identityAttrs(true), map[string]schema.Attribute{
			"id":          schema.StringAttribute{Required: true, Description: "Unique within the layout (shared namespace with components)."},
			"exposure":    schema.StringAttribute{Optional: true, Description: "public | private — e.g. for subnets; changes the frame colour."},
			"description": schema.StringAttribute{Optional: true, Description: "Short markdown shown in the details panel of the group."},
			"meta":        schema.MapAttribute{Optional: true, ElementType: types.StringType, Description: "Key/value facts; merged over facts parsed from ref."},
			"components":  schema.ListAttribute{Optional: true, ElementType: types.StringType, Description: "slidive_component.spec list owned by this group."},
			"boundary": schema.ListAttribute{Optional: true, ElementType: types.StringType, Description: "slidive_component.spec list drawn ON the frame " +
				"(gateways, load balancers). Place each in a grid cell next to the group; the frame runs through it."},
			"groups":  schema.ListAttribute{Optional: true, ElementType: types.StringType, Description: "Nested slidive_group.spec list."},
			"style":   schema.StringAttribute{Optional: true, Description: "slidive_style.spec applied to the frame."},
			"sources": sourcesAttr(),
			"spec":    specAttr(),
		}),
	}
}

func (d *groupDS) Read(ctx context.Context, req datasource.ReadRequest, resp *datasource.ReadResponse) {
	var m groupModel
	resp.Diagnostics.Append(req.Config.Get(ctx, &m)...)
	if resp.Diagnostics.HasError() {
		return
	}
	var userMeta map[string]string
	if !m.Meta.IsNull() {
		resp.Diagnostics.Append(m.Meta.ElementsAs(ctx, &userMeta, false)...)
	}
	idt := resolveIdentity(&d.catalogHolder, "slidive_group", m.ID.ValueString(), m.Ref, m.Type,
		m.Kind, m.Cloud, m.Service, m.Title, userMeta, true, &resp.Diagnostics)
	g := Group{
		ID: m.ID.ValueString(), Title: idt.Title, Kind: idt.Kind, Cloud: idt.Cloud, Service: idt.Service,
		Exposure: m.Exposure.ValueString(), Description: m.Description.ValueString(), Meta: idt.Meta,
		Sources: toSources(m.Sources),
	}
	g.Components = decodeList[Component](ctx, "component", m.Components, "components", &resp.Diagnostics)
	g.Boundary = decodeList[Component](ctx, "component", m.Boundary, "boundary", &resp.Diagnostics)
	g.Groups = decodeList[Group](ctx, "group", m.Groups, "groups", &resp.Diagnostics)
	g.Style = decodeOptional[Style]("style", m.Style, "style", &resp.Diagnostics)
	if resp.Diagnostics.HasError() {
		return
	}
	if err := g.validate(); err != nil {
		resp.Diagnostics.AddError("Invalid slidive_group", err.Error())
		return
	}
	m.Title, m.Kind, m.Cloud, m.Service = types.StringValue(g.Title), types.StringValue(g.Kind), strOrNull(g.Cloud), strOrNull(g.Service)
	setSpec(ctx, "group", g, &m.Spec, &m, resp)
}

// --------------------------------------------------------------- bundle

type bundleDS struct{}
type bundleModel struct {
	Title types.String  `tfsdk:"title"`
	Tilt  types.Float64 `tfsdk:"tilt"`
	Root  types.String  `tfsdk:"root"`
	Files types.Map     `tfsdk:"files"`
}

func NewBundleDataSource() datasource.DataSource { return &bundleDS{} }

func (d *bundleDS) Metadata(_ context.Context, req datasource.MetadataRequest, resp *datasource.MetadataResponse) {
	resp.TypeName = req.ProviderTypeName + "_bundle"
}

func (d *bundleDS) Schema(_ context.Context, _ datasource.SchemaRequest, resp *datasource.SchemaResponse) {
	resp.Schema = schema.Schema{
		Description: "Renders the root layout into a static site (viewer + spec). Write files with local_file, aws_s3_object, etc.",
		Attributes: map[string]schema.Attribute{
			"title": schema.StringAttribute{Optional: true, Description: "Page title; defaults to the root layout title."},
			"tilt":  tiltAttr("Default canvas tilt in degrees for every level without its own tilt: 0 = top-down (default), up to 75; e.g. 32 for a 3D look."),
			"root":  schema.StringAttribute{Required: true, Description: "slidive_layout.spec of the top level."},
			"files": schema.MapAttribute{Computed: true, ElementType: types.StringType, Description: "Relative path => file content."},
		},
	}
}

func (d *bundleDS) Read(ctx context.Context, req datasource.ReadRequest, resp *datasource.ReadResponse) {
	var m bundleModel
	resp.Diagnostics.Append(req.Config.Get(ctx, &m)...)
	if resp.Diagnostics.HasError() {
		return
	}
	var root Layout
	if err := decode("layout", m.Root.ValueString(), &root); err != nil {
		resp.Diagnostics.AddAttributeError(path.Root("root"), "Invalid root", err.Error())
		return
	}
	files, err := BuildSite(m.Title.ValueString(), optFloat(m.Tilt), &root)
	if err != nil {
		resp.Diagnostics.AddError("Cannot build diagram site", err.Error())
		return
	}
	fv, diags := types.MapValueFrom(ctx, types.StringType, files)
	resp.Diagnostics.Append(diags...)
	m.Files = fv
	resp.Diagnostics.Append(resp.State.Set(ctx, &m)...)
}
