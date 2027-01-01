package provider

import (
	"testing"

	"github.com/hashicorp/terraform-plugin-framework/diag"
)

// identityOf resolves a block (or group) the way the data sources do.
func identityOf(t *testing.T, cat *Catalog, ref, tfType string, explicit identity, isGroup bool) identity {
	t.Helper()
	var diags diag.Diagnostics
	got := resolveIdentity(&catalogHolder{cat: cat}, "slidive_component", "the-id", strOrNull(ref), strOrNull(tfType),
		strOrNull(explicit.Kind), strOrNull(explicit.Cloud), strOrNull(explicit.Service), strOrNull(explicit.Title),
		nil, isGroup, &diags)
	if diags.HasError() {
		t.Fatal(diags)
	}
	return got
}

// The one order all identity fields follow. Every step sets every field to its
// own value; case N drops the steps above N, so step N must beat all the steps
// below it.
func TestIdentityPrecedence(t *testing.T) {
	const ref, tfType = "arn:aws:rds:eu-central-1:111122223333:db:orders", "acme_db"
	steps := []struct {
		name, match string
		custom      bool
	}{
		{"custom type key", "type:acme_db", true},
		{"built-in type key", "type:acme_db", false},
		{"custom ref key", "aws:rds:db", true},
		{"built-in ref key", "aws:rds:db", false},
		{"custom broader ref key", "aws:rds", true},
		{"built-in broader ref key", "aws:rds", false},
		{"custom type pattern", "type:acme_*", true},
		{"built-in type pattern", "type:acme_*", false},
		{"custom ref pattern", "aws:*", true},
		{"built-in ref pattern", "aws:*", false},
	}
	catalogFrom := func(first int) *Catalog {
		var own, builtin []CatalogEntry
		for _, s := range steps[first:] {
			e := CatalogEntry{Match: []string{s.match}, Cloud: "cloud of " + s.name, Service: "service of " + s.name,
				Kind: "kind of " + s.name, GroupKind: "group kind of " + s.name}
			if s.custom {
				own = append(own, e)
			} else {
				builtin = append(builtin, e)
			}
		}
		return &Catalog{entries: append(own, builtin...)}
	}
	check := func(t *testing.T, field, got, want string) {
		t.Helper()
		if got != want {
			t.Errorf("%s: got %q, want %q", field, got, want)
		}
	}

	t.Run("explicit attribute", func(t *testing.T) {
		explicit := identity{Kind: "k", Cloud: "c", Service: "s", Title: "t"}
		for _, isGroup := range []bool{false, true} {
			got := identityOf(t, catalogFrom(0), ref, tfType, explicit, isGroup)
			check(t, "kind", got.Kind, "k")
			check(t, "cloud", got.Cloud, "c")
			check(t, "service", got.Service, "s")
			check(t, "title", got.Title, "t")
		}
	})
	for i, s := range steps {
		t.Run(s.name, func(t *testing.T) {
			got := identityOf(t, catalogFrom(i), ref, tfType, identity{}, false)
			check(t, "kind", got.Kind, "kind of "+s.name)
			check(t, "cloud", got.Cloud, "cloud of "+s.name)
			check(t, "service", got.Service, "service of "+s.name)
			check(t, "title", got.Title, "orders") // no catalog entry has a title
			group := identityOf(t, catalogFrom(i), ref, tfType, identity{}, true)
			check(t, "group kind", group.Kind, "group kind of "+s.name)
			check(t, "group cloud", group.Cloud, "cloud of "+s.name)
		})
	}
	t.Run("ref itself", func(t *testing.T) { // it tells the cloud and the title only
		got := identityOf(t, catalogFrom(len(steps)), ref, tfType, identity{}, false)
		check(t, "kind", got.Kind, "generic")
		check(t, "cloud", got.Cloud, "aws")
		check(t, "service", got.Service, "")
		check(t, "title", got.Title, "orders")
	})
	t.Run("fallback", func(t *testing.T) {
		got := identityOf(t, catalogFrom(len(steps)), "", tfType, identity{}, false)
		check(t, "kind", got.Kind, "generic")
		check(t, "cloud", got.Cloud, "")
		check(t, "service", got.Service, "")
		check(t, "title", got.Title, "the-id")
	})
}

// The same order with the catalog that ships.
func TestIdentityCloud(t *testing.T) {
	const (
		rds      = "arn:aws:rds:eu-central-1:111122223333:db:orders"
		eks      = "arn:aws:eks:eu-central-1:111122223333:cluster/shop"
		endpoint = "vpce-0a1b2c3d4e5f60718"
	)
	cases := map[string]struct {
		custom, ref, typ     string
		cloud, service, kind string
	}{
		"type and ref of different clouds": {"", rds, "cloudflare_zone", "cloudflare", "Zone", "dns"},
		"workload with its cluster as ref": {"", eks, "kubernetes_deployment_v1", "k8s", "Deployment", "service"},
		"custom entry sets only the cloud": {`[{"match": ["aws:ec2:vpc-endpoint"], "cloud": "acme"}]`, endpoint, "", "acme", "VPC endpoint", "gateway"},
		"custom entry without a cloud":     {`[{"match": ["aws:rds:db"], "service": "Orders DB"}]`, rds, "", "aws", "Orders DB", "database"},
		// Why the most specific key goes first, custom or not: function and
		// web apps share an Azure type, and a child has the keys of its parent.
		"custom entry for a shared ref type": {`[{"match": ["azure:microsoft.web/sites"], "cloud": "acme", "service": "Site", "kind": "external"}]`,
			"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Web/sites/fn", "azurerm_linux_function_app", "azure", "Functions", "function"},
		"custom entry for the parent": {`[{"match": ["azure:microsoft.network/virtualnetworks"], "cloud": "acme", "service": "Hub"}]`,
			"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/app", "", "azure", "Subnet", "generic"},
		"custom pattern": {`[{"match": ["aws:*"], "cloud": "acme"}]`, rds, "", "aws", "RDS", "database"},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			cat, err := LoadCatalog(tc.custom)
			if err != nil {
				t.Fatal(err)
			}
			got := identityOf(t, cat, tc.ref, tc.typ, identity{}, false)
			if got.Cloud != tc.cloud || got.Service != tc.service || got.Kind != tc.kind {
				t.Errorf("got cloud %q, service %q, kind %q; want %q, %q, %q",
					got.Cloud, got.Service, got.Kind, tc.cloud, tc.service, tc.kind)
			}
		})
	}
}
