package provider

import (
	"context"

	"github.com/hashicorp/terraform-plugin-framework/datasource"
	"github.com/hashicorp/terraform-plugin-framework/path"
	"github.com/hashicorp/terraform-plugin-framework/provider"
	"github.com/hashicorp/terraform-plugin-framework/provider/schema"
	"github.com/hashicorp/terraform-plugin-framework/resource"
	"github.com/hashicorp/terraform-plugin-framework/types"
)

type slidiveProvider struct{ version string }

func New(version string) func() provider.Provider {
	return func() provider.Provider { return &slidiveProvider{version: version} }
}

func (p *slidiveProvider) Metadata(_ context.Context, _ provider.MetadataRequest, resp *provider.MetadataResponse) {
	resp.TypeName = "slidive"
	resp.Version = p.version
}

func (p *slidiveProvider) Schema(_ context.Context, _ provider.SchemaRequest, resp *provider.SchemaResponse) {
	resp.Schema = schema.Schema{
		Description: "Builds multi-level, zoomable architecture diagrams from Terraform code.",
		Attributes: map[string]schema.Attribute{
			"catalog": schema.StringAttribute{
				Optional: true,
				Description: "Extra catalog entries as a JSON array, e.g. file(\"catalog.json\") or jsonencode([...]). An unknown field or a key that can never match is an error. " +
					"Entry: {match = [\"type:<resource type>\" | \"aws:...\" | \"azure:...\" | \"gcp:...\"], cloud, service, kind, group_kind}. " +
					"Each field comes from the first of these that gives it: the attribute of the block or group; the entry for its type; " +
					"the entry for its ref, most specific key first; an entry whose key ends in * (type, then ref); the ref itself. " +
					"For the same key a custom entry takes precedence over the built-in one and may override single fields (e.g. only the label or the cloud).",
			},
		},
	}
}

type providerModel struct {
	Catalog types.String `tfsdk:"catalog"`
}

func (p *slidiveProvider) Configure(ctx context.Context, req provider.ConfigureRequest, resp *provider.ConfigureResponse) {
	var m providerModel
	resp.Diagnostics.Append(req.Config.Get(ctx, &m)...)
	if resp.Diagnostics.HasError() {
		return
	}
	cat, err := LoadCatalog(m.Catalog.ValueString())
	if err != nil {
		resp.Diagnostics.AddAttributeError(path.Root("catalog"), "Invalid slidive catalog", err.Error())
		return
	}
	resp.DataSourceData = cat
}

func (p *slidiveProvider) Resources(context.Context) []func() resource.Resource { return nil }

func (p *slidiveProvider) DataSources(context.Context) []func() datasource.DataSource {
	return []func() datasource.DataSource{
		NewStyleDataSource,
		NewComponentDataSource,
		NewRelationDataSource,
		NewGroupDataSource,
		NewLayoutDataSource,
		NewBundleDataSource,
	}
}

// catalogHolder gives a data source access to the provider's catalog.
type catalogHolder struct{ cat *Catalog }

func (h *catalogHolder) Configure(_ context.Context, req datasource.ConfigureRequest, _ *datasource.ConfigureResponse) {
	if c, ok := req.ProviderData.(*Catalog); ok {
		h.cat = c
	}
}

func (h *catalogHolder) catalog() (*Catalog, error) {
	if h.cat != nil {
		return h.cat, nil
	}
	return BuiltinCatalog()
}
