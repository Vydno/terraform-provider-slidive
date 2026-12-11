package provider

import (
	"strings"
	"testing"
)

func TestParseRef(t *testing.T) {
	cases := []struct {
		ref, cloud, firstKey, name string
		meta                       map[string]string
	}{
		{"arn:aws:rds:eu-central-1:111122223333:db:orders", "aws", "aws:rds:db", "orders",
			map[string]string{"region": "eu-central-1", "account": "111122223333"}},
		{"arn:aws:s3:::shop-assets", "aws", "aws:s3", "shop-assets", nil},
		{"arn:aws:sqs:eu-central-1:111122223333:orders-queue", "aws", "aws:sqs", "orders-queue", nil},
		{"arn:aws:elasticloadbalancing:eu-central-1:111122223333:loadbalancer/app/shop-alb/50dc6c495c0c9188", "aws",
			"aws:elasticloadbalancing:loadbalancer", "shop-alb", nil},
		{"arn:aws:ecs:eu-central-1:111122223333:service/shop/orders-api", "aws", "aws:ecs:service", "orders-api", nil},
		{"arn:aws:apigateway:eu-central-1::/restapis/a1b2c3", "aws", "aws:apigateway:restapis", "a1b2c3", nil},
		{"nat-0a1b2c3d4e5f60718", "aws", "aws:ec2:natgateway", "nat-0a1b2c3d4e5f60718", nil},
		{"/subscriptions/0000-1111/resourceGroups/rg-shop/providers/Microsoft.Network/virtualNetworks/vnet-shop/subnets/app",
			"azure", "azure:microsoft.network/virtualnetworks/subnets", "app", map[string]string{"resource_group": "rg-shop", "subscription": "0000-1111"}},
		{"/subscriptions/0000-1111/resourceGroups/rg-shop", "azure", "azure:resourcegroups", "rg-shop", nil},
		{"projects/shop-prod/regions/europe-west3/subnetworks/app", "gcp", "gcp:subnetworks", "app",
			map[string]string{"project": "shop-prod", "region": "europe-west3"}},
		{"https://sqladmin.googleapis.com/sql/v1beta4/projects/shop-prod/instances/orders", "gcp", "gcp:sqladmin:instances", "orders", nil},
		{"https://www.googleapis.com/compute/v1/projects/shop-prod/zones/europe-west3-a/instances/vm-1", "gcp", "gcp:compute:instances", "vm-1",
			map[string]string{"zone": "europe-west3-a"}},
		{"https://www.googleapis.com/storage/v1/b/shop-assets", "gcp", "gcp:storage:b", "shop-assets", nil},
	}
	for _, tc := range cases {
		p, ok := ParseRef(tc.ref)
		if !ok {
			t.Errorf("%s: not parsed", tc.ref)
			continue
		}
		if p.Cloud != tc.cloud || p.Keys[0] != tc.firstKey || p.Name != tc.name {
			t.Errorf("%s: got cloud=%s keys=%v name=%s", tc.ref, p.Cloud, p.Keys, p.Name)
		}
		for k, v := range tc.meta {
			if p.Meta[k] != v {
				t.Errorf("%s: meta[%s]=%q want %q", tc.ref, k, p.Meta[k], v)
			}
		}
	}
	for _, opaque := range []string{"023e105f4ecef8ad9ca31a8372d0c353", "orders/orders-api", "", "arn:aws"} {
		if _, ok := ParseRef(opaque); ok {
			t.Errorf("%q must not be parsed", opaque)
		}
	}
}

func TestResolveBuiltin(t *testing.T) {
	cat, err := BuiltinCatalog()
	if err != nil {
		t.Fatal(err)
	}
	cases := []struct {
		ref, typ                    string
		cloud, service, kind, gkind string
	}{
		{"arn:aws:rds:eu-central-1:1:db:orders", "", "aws", "RDS", "database", ""},
		{"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Sql/servers/s/databases/d", "", "azure", "Azure SQL", "database", ""},
		{"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v", "", "azure", "VNet", "", "network"},
		{"arn:aws:ec2:eu-central-1:1:vpc/vpc-0a1b2c3d", "", "aws", "VPC", "", "network"},
		{"projects/p/global/networks/main", "", "gcp", "VPC network", "", "network"},
		{"", "cloudflare_zone", "cloudflare", "Zone", "dns", ""},
		{"", "kubernetes_deployment_v1", "k8s", "Deployment", "service", "cluster"},
		// explicit type wins over the ref (function app shares the web app's Azure type)
		{"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Web/sites/fn", "azurerm_linux_function_app", "azure", "Functions", "function", ""},
		// unknown type of a known provider: wildcard gives the cloud only
		{"", "cloudflare_something_new", "cloudflare", "", "", ""},
	}
	for _, tc := range cases {
		r := cat.Resolve(tc.ref, tc.typ)
		if r.Cloud != tc.cloud || r.Service != tc.service || r.Kind != tc.kind || r.GroupKind != tc.gkind {
			t.Errorf("%s %s: got %+v", tc.ref, tc.typ, r)
		}
	}
	if r := cat.Resolve("", "cloudflare_something_new"); r.Matched {
		t.Error("wildcard-only match must not count as recognised")
	}
}

func TestCustomCatalog(t *testing.T) {
	cat, err := LoadCatalog(`[
	  {"match": ["type:acme_pricing"], "cloud": "acme", "service": "Pricing engine", "kind": "service"},
	  {"match": ["aws:kafka:cluster"], "service": "Kafka (MSK)"}
	]`)
	if err != nil {
		t.Fatal(err)
	}
	if r := cat.Resolve("", "acme_pricing"); !r.Matched || r.Cloud != "acme" || r.Kind != "service" {
		t.Errorf("custom type: %+v", r)
	}
	// override only the label; kind and cloud still come from the built-in entry
	r := cat.Resolve("arn:aws:kafka:eu-central-1:1:cluster/events/uuid", "")
	if r.Service != "Kafka (MSK)" || r.Kind != "queue" || r.Cloud != "aws" {
		t.Errorf("override merge: %+v", r)
	}

	for bad, want := range map[string]string{
		`{"match": []}`:                                "JSON array",
		`[{"match": []}]`:                              "at least one key",
		`[{"match": ["no-colon"]}]`:                    "must look like",
		`[{"match": ["type:x"], "kind": "spaceship"}]`: "must be one of",
	} {
		if _, err := LoadCatalog(bad); err == nil || !strings.Contains(err.Error(), want) {
			t.Errorf("%s: want error containing %q, got %v", bad, want, err)
		}
	}
}
