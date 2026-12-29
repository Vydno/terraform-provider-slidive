package provider

import (
	"context"
	"strings"
	"testing"

	"github.com/hashicorp/terraform-plugin-framework/datasource"
	"github.com/hashicorp/terraform-plugin-framework/diag"
	"github.com/hashicorp/terraform-plugin-framework/provider"
	"github.com/hashicorp/terraform-plugin-framework/tfsdk"
	"github.com/hashicorp/terraform-plugin-framework/types"
)

// readComponent configures the provider with a catalog, then reads m the way
// the framework does: provider Configure, data source Configure, Read.
func readComponent(t *testing.T, catalog types.String, m componentModel) (componentModel, diag.Diagnostics) {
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

	ds := &componentDS{}
	ds.Configure(ctx, datasource.ConfigureRequest{ProviderData: pr.DataSourceData}, &datasource.ConfigureResponse{})
	var s datasource.SchemaResponse
	ds.Schema(ctx, datasource.SchemaRequest{}, &s)
	m.Meta = types.MapNull(types.StringType)
	in := tfsdk.State{Schema: s.Schema}
	if d := in.Set(ctx, m); d.HasError() {
		t.Fatal(d)
	}
	resp := datasource.ReadResponse{State: tfsdk.State{Schema: s.Schema, Raw: in.Raw}}
	ds.Read(ctx, datasource.ReadRequest{Config: tfsdk.Config{Schema: s.Schema, Raw: in.Raw}}, &resp)
	var out componentModel
	if d := resp.State.Get(ctx, &out); d.HasError() {
		t.Fatal(d)
	}
	return out, resp.Diagnostics
}

func TestCatalogKnownAndUnknown(t *testing.T) {
	db := componentModel{ID: types.StringValue("db"), Ref: types.StringValue("arn:aws:rds:eu-west-1:123456789012:db:orders")}
	custom := types.StringValue(`[{"match":["aws:rds:db"],"service":"Orders DB"}]`)

	for name, c := range map[string]struct {
		catalog types.String
		want    string
	}{
		"null":  {types.StringNull(), "RDS"},
		"empty": {types.StringValue(""), "RDS"},
		"known": {custom, "Orders DB"},
	} {
		got, diags := readComponent(t, c.catalog, db)
		if len(diags) > 0 || got.Service.ValueString() != c.want {
			t.Errorf("%s: service %s, want %q; diagnostics: %v", name, got.Service, c.want, diags)
		}
	}

	_, diags := readComponent(t, types.StringUnknown(), db)
	if diags.ErrorsCount() != 1 || !strings.Contains(diags[0].Detail(), `"catalog"`) {
		t.Errorf("unknown catalog: want one error naming the argument, got %v", diags)
	}

	// Without ref and type the catalog is not consulted, so nothing is wrong.
	plain := componentModel{ID: types.StringValue("api"), Kind: types.StringValue("service")}
	if _, diags := readComponent(t, types.StringUnknown(), plain); len(diags) > 0 {
		t.Errorf("unknown catalog, no ref or type: %v", diags)
	}
}
