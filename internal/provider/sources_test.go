package provider

import (
	"context"
	"strings"
	"testing"

	"github.com/hashicorp/terraform-plugin-framework/providerserver"
	"github.com/hashicorp/terraform-plugin-go/tfprotov6"
	"github.com/hashicorp/terraform-plugin-go/tftypes"
)

// validateSources sends a configuration whose only set attribute is sources to
// the provider the way `terraform validate` does. Other required attributes are
// left null, so only errors that name sources are returned.
func validateSources(t *testing.T, typeName string, elems func(source tftypes.Object) []tftypes.Value) []string {
	t.Helper()
	ctx := context.Background()
	srv := providerserver.NewProtocol6(New("test")())()
	schemas, err := srv.GetProviderSchema(ctx, &tfprotov6.GetProviderSchemaRequest{})
	if err != nil {
		t.Fatal(err)
	}
	obj, ok := schemas.DataSourceSchemas[typeName].ValueType().(tftypes.Object)
	if !ok {
		t.Fatalf("%s: schema is not an object", typeName)
	}
	list, ok := obj.AttributeTypes["sources"].(tftypes.List)
	if !ok {
		t.Fatalf("%s: sources is not a list", typeName)
	}
	source, ok := list.ElementType.(tftypes.Object)
	if !ok {
		t.Fatalf("%s: a source is not an object", typeName)
	}
	attrs := map[string]tftypes.Value{}
	for name, typ := range obj.AttributeTypes {
		attrs[name] = tftypes.NewValue(typ, nil)
	}
	attrs["sources"] = tftypes.NewValue(list, elems(source))
	config, err := tfprotov6.NewDynamicValue(obj, tftypes.NewValue(obj, attrs))
	if err != nil {
		t.Fatal(err)
	}
	resp, err := srv.ValidateDataResourceConfig(ctx, &tfprotov6.ValidateDataResourceConfigRequest{TypeName: typeName, Config: &config})
	if err != nil {
		t.Fatal(err)
	}
	var out []string
	for _, d := range resp.Diagnostics {
		if strings.Contains(d.Attribute.String(), `"sources"`) {
			out = append(out, d.Summary+": "+d.Detail)
		}
	}
	return out
}

func TestSourcesValidation(t *testing.T) {
	str := func(v any) tftypes.Value { return tftypes.NewValue(tftypes.String, v) }
	source := func(typ tftypes.Object, kind, ref any) tftypes.Value {
		return tftypes.NewValue(typ, map[string]tftypes.Value{"kind": str(kind), "ref": str(ref), "note": str(nil)})
	}
	cases := map[string]struct {
		elems func(tftypes.Object) []tftypes.Value
		want  []string // attributes reported as missing
	}{
		// sources = [each.value.src] in a for_each block, at validation
		"unknown object": {func(typ tftypes.Object) []tftypes.Value {
			return []tftypes.Value{tftypes.NewValue(typ, tftypes.UnknownValue)}
		}, nil},
		"written and unknown objects": {func(typ tftypes.Object) []tftypes.Value {
			return []tftypes.Value{source(typ, "code", "a"), tftypes.NewValue(typ, tftypes.UnknownValue)}
		}, nil},
		"unknown fields": {func(typ tftypes.Object) []tftypes.Value {
			return []tftypes.Value{source(typ, tftypes.UnknownValue, tftypes.UnknownValue)}
		}, nil},
		"complete": {func(typ tftypes.Object) []tftypes.Value {
			return []tftypes.Value{source(typ, "code", "a")}
		}, nil},
		"no kind": {func(typ tftypes.Object) []tftypes.Value {
			return []tftypes.Value{source(typ, nil, "a")}
		}, []string{"sources[0].kind"}},
		"no ref, second source": {func(typ tftypes.Object) []tftypes.Value {
			return []tftypes.Value{source(typ, "code", "a"), source(typ, "code", nil)}
		}, []string{"sources[1].ref"}},
		"null source": {func(typ tftypes.Object) []tftypes.Value {
			return []tftypes.Value{tftypes.NewValue(typ, nil)}
		}, []string{"sources[0].kind", "sources[0].ref"}},
	}
	for _, ds := range []string{"slidive_component", "slidive_group", "slidive_relation", "slidive_layout"} {
		for name, tc := range cases {
			t.Run(ds+"/"+name, func(t *testing.T) {
				got := validateSources(t, ds, tc.elems)
				all := strings.Join(got, "\n")
				if len(got) != len(tc.want) {
					t.Fatalf("want %d errors about sources, got %d:\n%s", len(tc.want), len(got), all)
				}
				for _, w := range tc.want {
					if !strings.Contains(all, "Missing Configuration for Required Attribute: Must set a configuration value for the "+w+" attribute") {
						t.Errorf("%s not reported as missing in:\n%s", w, all)
					}
				}
			})
		}
	}
}
