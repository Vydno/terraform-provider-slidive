package provider

import (
	"context"
	"strings"
	"testing"

	"github.com/hashicorp/terraform-plugin-framework/attr"
	"github.com/hashicorp/terraform-plugin-framework/datasource"
	"github.com/hashicorp/terraform-plugin-framework/diag"
	"github.com/hashicorp/terraform-plugin-framework/provider"
	"github.com/hashicorp/terraform-plugin-framework/tfsdk"
	"github.com/hashicorp/terraform-plugin-framework/types"
)

// read configures the provider with a catalog, then reads m the way the
// framework does: provider Configure, data source Configure, Read.
func read[M any](t *testing.T, ds datasource.DataSourceWithConfigure, catalog types.String, m M) (M, diag.Diagnostics) {
	t.Helper()
	ctx := context.Background()

	p := New("test")()
	var ps provider.SchemaResponse
	p.Schema(ctx, provider.SchemaRequest{}, &ps)
	conf := tfsdk.State{Schema: ps.Schema} // State has Set, Config has not
	if d := conf.Set(ctx, providerModel{Catalog: catalog}); d.HasError() {
		t.Fatal(d)
	}
	var pr provider.ConfigureResponse
	p.Configure(ctx, provider.ConfigureRequest{Config: tfsdk.Config{Schema: ps.Schema, Raw: conf.Raw}}, &pr)
	if len(pr.Diagnostics) > 0 { // must hold for unknown too: destroy configures the provider with it
		t.Fatalf("provider Configure: %v", pr.Diagnostics)
	}

	ds.Configure(ctx, datasource.ConfigureRequest{ProviderData: pr.DataSourceData}, &datasource.ConfigureResponse{})
	var s datasource.SchemaResponse
	ds.Schema(ctx, datasource.SchemaRequest{}, &s)
	in := tfsdk.State{Schema: s.Schema}
	if d := in.Set(ctx, m); d.HasError() {
		t.Fatal(d)
	}
	resp := datasource.ReadResponse{State: tfsdk.State{Schema: s.Schema, Raw: in.Raw}}
	ds.Read(ctx, datasource.ReadRequest{Config: tfsdk.Config{Schema: s.Schema, Raw: in.Raw}}, &resp)
	var out M
	if d := resp.State.Get(ctx, &out); d.HasError() {
		t.Fatal(d)
	}
	return out, resp.Diagnostics
}

// inputs holds the attributes that slidive_component and slidive_group share and
// that decide whether the catalog is needed.
type inputs struct{ ref, typ, kind, cloud, service types.String }

func readComponent(t *testing.T, catalog types.String, b inputs) (inputs, string, diag.Diagnostics) {
	t.Helper()
	m, diags := read(t, &componentDS{}, catalog, componentModel{ID: types.StringValue("x"), Ref: b.ref, Type: b.typ,
		Kind: b.kind, Cloud: b.cloud, Service: b.service, Meta: types.MapNull(types.StringType)})
	return inputs{m.Ref, m.Type, m.Kind, m.Cloud, m.Service}, m.Spec.ValueString(), diags
}

func readGroup(t *testing.T, catalog types.String, b inputs) (inputs, string, diag.Diagnostics) {
	t.Helper()
	member, err := encode("component", Component{ID: "m", Title: "m", Kind: "service"}) // a group must not be empty
	if err != nil {
		t.Fatal(err)
	}
	none := types.ListNull(types.StringType)
	m, diags := read(t, &groupDS{}, catalog, groupModel{ID: types.StringValue("x"), Ref: b.ref, Type: b.typ,
		Kind: b.kind, Cloud: b.cloud, Service: b.service, Meta: types.MapNull(types.StringType),
		Components: types.ListValueMust(types.StringType, []attr.Value{types.StringValue(member)}), Boundary: none, Groups: none})
	return inputs{m.Ref, m.Type, m.Kind, m.Cloud, m.Service}, m.Spec.ValueString(), diags
}

func TestCatalogKnownAndUnknown(t *testing.T) {
	str, null, unknown := types.StringValue, types.StringNull(), types.StringUnknown()
	for _, c := range []struct {
		name     string
		read     func(*testing.T, types.String, inputs) (inputs, string, diag.Diagnostics)
		ref, typ types.String // the same resource, as ref and as type
		kind     types.String
		builtin  string // service in the built-in catalog
	}{
		{"slidive_component", readComponent, str("arn:aws:rds:eu-west-1:123456789012:db:orders"), str("aws_db_instance"), str("database"), "RDS"},
		{"slidive_group", readGroup, str("arn:aws:ec2:eu-west-1:123456789012:vpc/vpc-0a1b2c3d"), str("aws_vpc"), str("network"), "VPC"},
	} {
		t.Run(c.name, func(t *testing.T) {
			custom := str(`[{"match":["aws:rds:db","type:aws_db_instance","aws:ec2:vpc","type:aws_vpc"],` +
				`"service":"Custom","kind":"queue","group_kind":"cluster","cloud":"other"}]`)

			for name, k := range map[string]struct {
				catalog types.String
				want    string
			}{
				"null": {null, c.builtin}, "empty": {str(""), c.builtin}, "known": {custom, "Custom"},
			} {
				for _, b := range []inputs{{ref: c.ref}, {typ: c.typ}} {
					got, _, diags := c.read(t, k.catalog, b)
					if len(diags) > 0 || got.service.ValueString() != k.want {
						t.Errorf("%s catalog, %v: service %s, want %q; diagnostics: %v", name, b, got.service, k.want, diags)
					}
				}
			}

			// The catalog fills at least one field of these, so they are refused.
			aws, mine := str("aws"), str("Mine")
			for name, b := range map[string]inputs{
				"only ref":        {ref: c.ref},
				"only type":       {typ: c.typ},
				"no kind":         {ref: c.ref, cloud: aws, service: mine},
				"no cloud":        {typ: c.typ, kind: c.kind, service: mine},
				"no service":      {ref: c.ref, kind: c.kind, cloud: aws},
				"empty service":   {ref: c.ref, kind: c.kind, cloud: aws, service: str("")},
				"unknown service": {ref: c.ref, kind: c.kind, cloud: aws, service: unknown},
			} {
				_, _, diags := c.read(t, unknown, b)
				if len(diags) != 1 || diags[0].Severity() != diag.SeverityError {
					t.Errorf("unknown catalog, %s: want one error, got %v", name, diags)
					continue
				}
				for _, want := range []string{`"catalog"`, "file()", "depends_on", "-target", "-refresh=false"} {
					if !strings.Contains(diags[0].Detail(), want) {
						t.Errorf("unknown catalog, %s: the message does not mention %s: %s", name, want, diags[0].Detail())
					}
				}
			}

			// These take nothing from the catalog: whatever it turns out to be, the
			// spec is the same, so the next plan has no changes.
			for name, b := range map[string]inputs{
				"all set, ref":    {ref: c.ref, kind: c.kind, cloud: aws, service: mine},
				"all set, type":   {typ: c.typ, kind: c.kind, cloud: aws, service: mine},
				"no ref nor type": {kind: c.kind},
			} {
				_, got, diags := c.read(t, unknown, b)
				if len(diags) > 0 {
					t.Errorf("unknown catalog, %s: %v", name, diags)
				}
				for _, later := range []types.String{null, custom} {
					if _, want, _ := c.read(t, later, b); got == "" || got != want {
						t.Errorf("unknown catalog, %s: spec %s, with the catalog %s it is %s", name, got, later, want)
					}
				}
			}
		})
	}
}
