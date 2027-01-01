package provider

import (
	"reflect"
	"strings"
	"testing"

	"github.com/hashicorp/terraform-plugin-framework/diag"
	"github.com/hashicorp/terraform-plugin-framework/path"
	"github.com/hashicorp/terraform-plugin-framework/provider"
	"github.com/hashicorp/terraform-plugin-framework/tfsdk"
	"github.com/hashicorp/terraform-plugin-go/tftypes"
)

const (
	fieldList = "The fields of an entry are match, cloud, service, kind, group_kind"
	keyForms  = ". A key must look like type:<resource type>, aws:<service>[:<resource type>], " +
		"azure:<namespace>/<type>[/<child type>] or gcp:[<api>:]<collection>"
)

func TestCatalogMistakes(t *testing.T) {
	for catalog, want := range map[string]string{
		// fields
		`[{"match": ["aws:rds:db"], "servise": "Orders DB"}]`: `catalog entry 0: unknown field "servise", did you mean "service"? ` + fieldList,
		`[{"match": ["type:x"], "groupKind": "network"}]`:     `catalog entry 0: unknown field "groupKind", did you mean "group_kind"? ` + fieldList,
		`[{"match": ["type:x"], "label": "X"}]`:               `catalog entry 0: unknown field "label". ` + fieldList,
		`[{"match": ["type:x"], "id": "X"}]`:                  `catalog entry 0: unknown field "id". ` + fieldList,
		// wrong JSON types
		`{"match": ["type:x"]}`:                                    `catalog must be a JSON array of {match, cloud, service, kind, group_kind} objects, not a single object`,
		`["type:x"]`:                                               `catalog entry 0: must be an object with the fields match, cloud, service, kind, group_kind`,
		`[{"match": "type:x"}]`:                                    `catalog entry 0: match must be a list of strings, e.g. ["type:acme_worker"]`,
		`[{"match": ["type:x", 5]}]`:                               `catalog entry 0: match must be a list of strings, e.g. ["type:acme_worker"]`,
		`[{"match": ["type:x"], "service": 5}]`:                    `catalog entry 0: service must be a string`,
		`[{"match": ["type:x"], "service": 5, "service": "Five"}]`: `catalog entry 0: json: cannot unmarshal number into Go struct field CatalogEntry.service of type string`,
		// match
		`[{"service": "X"}]`: `catalog entry 0: match must list at least one key`,
		`[{"match": []}]`:    `catalog entry 0: match must list at least one key`,
		`[null]`:             `catalog entry 0: match must list at least one key`,
		// kinds
		`[{"match": ["type:x"], "kind": "network"}]`: `catalog entry 0: kind "network" must be one of: ` + strings.Join(componentKind, ", "),
		`[{"match": ["type:x"], "group_kind": "vpc"}]`: `catalog entry 0: group_kind "vpc" must be one of: ` +
			strings.Join(groupKind, ", "),
		// all mistakes of all entries together
		`[{"match": ["type:x"], "servise": "X", "kind": "db"}, {"match": ["type:y"]}, {"match": ["aws"]}]`: `catalog entry 0: unknown field "servise", did you mean "service"? ` + fieldList +
			"\n" + `catalog entry 0: kind "db" must be one of: ` + strings.Join(componentKind, ", ") +
			"\n" + `catalog entry 2: match "aws" can never apply: it does not start with type:, aws:, azure: or gcp:` + keyForms,
	} {
		if _, err := LoadCatalog(catalog); err == nil || err.Error() != want {
			t.Errorf("%s:\n got %v\nwant %s", catalog, err, want)
		}
	}
	if _, err := LoadCatalog(`[{]`); err == nil || !strings.Contains(err.Error(), "invalid character") {
		t.Errorf("syntax error: got %v", err)
	}
}

func TestCatalogDeadKeys(t *testing.T) {
	const (
		prefix = "it does not start with type:, aws:, azure: or gcp:"
		star   = "* works only as the last character"
		space  = "there is a space in it"
		empty  = "a part of it is empty"
	)
	for key, why := range map[string]string{
		"":                                prefix,
		"*":                               prefix,
		"aws":                             prefix,
		"cloudflare:zone":                 prefix,
		"aws :rds:db":                     prefix,
		"arn:aws:rds:eu-central-1:1:db:x": prefix,
		"type:":                           "nothing follows type:",
		"aws:":                            "nothing follows aws:",
		"type: acme_worker":               "there is a space after type:",
		"type:aws_*_table":                star,
		"type:aws_**":                     star,
		"aws:*:db":                        star,
		"aws:rds: db":                     space,
		"azure:microsoft.sql /servers":    space,
		"aws:apigateway:/restapis":        `the parts after aws: are separated by ":", not "/"`,
		"gcp:compute/instances":           `the parts after gcp: are separated by ":", not "/"`,
		"azure:microsoft.sql:servers":     `the parts after azure: are separated by "/", not ":"`,
		"aws:rds:":                        empty,
		"aws::db":                         empty,
		"aws::*":                          empty,
		"azure:/subscriptions":            empty,
		"aws:rds:db:orders":               "at most two parts can follow aws:",
		"aws:rds:db:*":                    "at most two parts can follow aws:",
		"gcp:compute:v1:instances":        "at most two parts can follow gcp:",
		"azure:virtualmachines":           "without a type only azure:subscriptions and azure:resourcegroups exist",
		"gcp:regions":                     `"regions" in a GCP id says where a resource is, not what it is`,
		"gcp:run:locations":               `"locations" in a GCP id says where a resource is, not what it is`,
	} {
		_, err := LoadCatalog(`[{"match": ["type:x", "` + key + `"], "service": "X"}]`)
		want := `catalog entry 0: match "` + key + `" can never apply: ` + why + keyForms
		if err == nil || err.Error() != want {
			t.Errorf("%q:\n got %v\nwant %s", key, err, want)
		}
	}
}

// Every key that comes out of a real reference has to be accepted in an entry,
// alone and as a pattern, and has to match.
func TestCatalogAcceptsDerivedKeys(t *testing.T) {
	for _, ref := range []string{
		"arn:aws:rds:eu-central-1:111122223333:db:orders",
		"arn:aws-cn:s3:::shop-assets",
		"arn:aws:s3:::shop-assets/2026/logs",
		"arn:aws:sns:eu-central-1:111122223333:orders:0a1b2c3d",
		"arn:aws:apigateway:eu-central-1::/restapis/a1b2c3",
		"arn:aws:elasticloadbalancing:eu-central-1:111122223333:loadbalancer/app/shop-alb/50dc6c495c0c9188",
		"arn:aws:logs:eu-central-1:111122223333:log-group:/aws/lambda/orders:*",
		"vpce-0a1b2c3d4e5f60718",
		"/subscriptions/0000-1111",
		"/subscriptions/0000-1111/resourceGroups/rg-shop",
		"/subscriptions/0000-1111/resourceGroups/rg-shop/providers/Microsoft.Network/virtualNetworks/vnet-shop/subnets/app",
		"/subscriptions/0000-1111/providers/Microsoft.Authorization/roleDefinitions/reader",
		"projects/shop-prod",
		"projects/shop-prod/regions/europe-west3",
		"projects/shop-prod/global/networks/main",
		"projects/shop-prod/locations/global/keyRings/shop/cryptoKeys/orders",
		"projects/shop-prod/databases/(default)",
		"locations/europe-west1/namespaces/shop-prod/services/api",
		"https://www.googleapis.com/compute/v1/projects/shop-prod/zones/europe-west3-a/instances/vm-1",
		"https://sqladmin.googleapis.com/sql/v1beta4/projects/shop-prod/instances/orders",
	} {
		p, ok := ParseRef(ref)
		if !ok {
			t.Errorf("%s: not parsed", ref)
			continue
		}
		for _, k := range p.Keys {
			for _, key := range []string{k, strings.ToUpper(k), " " + k + " ", k + "*", k[:strings.Index(k, ":")+2] + "*"} {
				cat, err := LoadCatalog(`[{"match": ["` + key + `"], "cloud": "acme", "service": "Mine"}]`)
				if err != nil {
					t.Errorf("%s: %v", ref, err)
					continue
				}
				if !strings.HasSuffix(key, "*") && cat.Resolve(ref, "").Keys[0] == k && cat.Resolve(ref, "").Service != "Mine" {
					t.Errorf("%s: key %q does not match", ref, key)
				}
			}
		}
	}
}

// Odd, but it works and can be meant.
func TestCatalogLeftAlone(t *testing.T) {
	const rds = "arn:aws:rds:eu-central-1:111122223333:db:orders"
	cases := map[string]struct{ catalog, ref, typ, service, kind string }{
		"no catalog":                {"", rds, "", "RDS", "database"},
		"null catalog":              {"null", rds, "", "RDS", "database"},
		"empty catalog":             {"[]", rds, "", "RDS", "database"},
		"entry that sets nothing":   {`[{"match": ["aws:rds:db"]}]`, rds, "", "RDS", "database"},
		"null and empty values":     {`[{"match": ["aws:rds:db"], "service": null, "kind": "", "group_kind": null}]`, rds, "", "RDS", "database"},
		"field name in other case":  {`[{"Match": ["aws:rds:db"], "SERVICE": "Orders DB"}]`, rds, "", "Orders DB", "database"},
		"field given twice":         {`[{"match": ["aws:rds:db"], "service": "A", "service": "B"}]`, rds, "", "B", "database"},
		"key in other case":         {`[{"match": [" AWS:RDS:DB "], "service": "Orders DB"}]`, rds, "", "Orders DB", "database"},
		"same key, first one wins":  {`[{"match": ["type:x"], "service": "A"}, {"match": ["type:x"], "service": "B", "kind": "queue"}]`, "", "x", "A", "queue"},
		"same key twice in a match": {`[{"match": ["type:x", "type:x"], "service": "A"}]`, "", "x", "A", ""},
		"custom type of any form":   {`[{"match": ["type:Acme: Go package/v2"], "service": "Go"}]`, "", "Acme: Go package/v2", "Go", ""},
		"pattern for all types":     {`[{"match": ["type:*"], "service": "Any"}]`, "", "x", "Any", ""},
		"service unknown to us":     {`[{"match": ["aws:rds:bd"], "service": "Orders DB"}]`, rds, "", "RDS", "database"},
		"cloud of any form":         {`[{"match": ["type:x"], "cloud": "On-prem DC 1", "service": "X"}]`, "", "x", "X", ""},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			cat, err := LoadCatalog(tc.catalog)
			if err != nil {
				t.Fatal(err)
			}
			if r := cat.Resolve(tc.ref, tc.typ); r.Service != tc.service || r.Kind != tc.kind {
				t.Errorf("got service %q, kind %q; want %q, %q", r.Service, r.Kind, tc.service, tc.kind)
			}
		})
	}
}

func TestBuiltinCatalogHasNoMistakes(t *testing.T) {
	entries, err := parseCatalog("built-in catalog", builtinCatalogJSON)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) == 0 {
		t.Fatal("no entries")
	}
}

func TestCatalogFieldsMatchTheEntryType(t *testing.T) {
	typ, tags := reflect.TypeOf(CatalogEntry{}), map[string]bool{}
	for i := range typ.NumField() {
		name, _, _ := strings.Cut(typ.Field(i).Tag.Get("json"), ",")
		tags[name] = true
	}
	for _, f := range catalogFields {
		if !tags[f] {
			t.Errorf("%s is not a field of CatalogEntry", f)
		}
	}
	if len(tags) != len(catalogFields) {
		t.Errorf("fields %v, tags %v", catalogFields, tags)
	}
}

// The author sees the mistake as an error on the provider's catalog argument.
func TestConfigureReportsCatalogMistakes(t *testing.T) {
	ctx, p := t.Context(), New("test")()
	var schema provider.SchemaResponse
	p.Schema(ctx, provider.SchemaRequest{}, &schema)
	config := tfsdk.Config{Schema: schema.Schema, Raw: tftypes.NewValue(
		tftypes.Object{AttributeTypes: map[string]tftypes.Type{"catalog": tftypes.String}},
		map[string]tftypes.Value{"catalog": tftypes.NewValue(tftypes.String, `[{"match": ["aws:rds:db"], "servise": "Orders DB"}]`)},
	)}
	var resp provider.ConfigureResponse
	p.Configure(ctx, provider.ConfigureRequest{Config: config}, &resp)
	if resp.Diagnostics.ErrorsCount() != 1 {
		t.Fatalf("want one error, got %v", resp.Diagnostics)
	}
	want := diag.NewAttributeErrorDiagnostic(path.Root("catalog"), "Invalid slidive catalog",
		`catalog entry 0: unknown field "servise", did you mean "service"? `+fieldList)
	if !resp.Diagnostics.Contains(want) || resp.DataSourceData != nil {
		t.Errorf("got %v, data %v", resp.Diagnostics, resp.DataSourceData)
	}
}
