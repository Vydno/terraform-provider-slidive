package provider

import (
	"context"

	"github.com/hashicorp/terraform-plugin-framework/attr"
	"github.com/hashicorp/terraform-plugin-framework/diag"
	"github.com/hashicorp/terraform-plugin-framework/types/basetypes"
	"github.com/hashicorp/terraform-plugin-go/tftypes"
)

// sourcesType is the list type of the `sources` attribute. It differs from a
// plain list in one way: while an element is an unknown object, validation sees
// the whole list as unknown.
//
// The framework validates the nested attributes of every element of a known
// list, and reads those of an unknown object as null, so `[each.value.src]`
// fails `terraform validate` as if the required kind and ref were not set
// (https://github.com/hashicorp/terraform-plugin-framework/issues/1346).
// Terraform validates again once the objects are known, before each read, so a
// source that really lacks a field is still refused, with the same message.
// This type can go when the framework skips unknown objects itself.
type sourcesType struct{ basetypes.ListType }

var (
	_ basetypes.ListTypable  = sourcesType{}
	_ basetypes.ListValuable = sourcesValue{}
)

func (t sourcesType) Equal(o attr.Type) bool {
	other, ok := o.(sourcesType)
	return ok && t.ListType.Equal(other.ListType)
}

func (t sourcesType) String() string { return "sourcesType" }

func (t sourcesType) ValueType(context.Context) attr.Value { return sourcesValue{} }

func (t sourcesType) ValueFromList(_ context.Context, v basetypes.ListValue) (basetypes.ListValuable, diag.Diagnostics) {
	return sourcesValue{v}, nil
}

func (t sourcesType) ValueFromTerraform(ctx context.Context, in tftypes.Value) (attr.Value, error) {
	v, err := t.ListType.ValueFromTerraform(ctx, in)
	if err != nil {
		return nil, err
	}
	list, ok := v.(basetypes.ListValue)
	if !ok {
		return v, nil
	}
	return sourcesValue{list}, nil
}

type sourcesValue struct{ basetypes.ListValue }

func (v sourcesValue) Type(ctx context.Context) attr.Type {
	return sourcesType{basetypes.ListType{ElemType: v.ElementType(ctx)}}
}

func (v sourcesValue) Equal(o attr.Value) bool {
	other, ok := o.(sourcesValue)
	return ok && v.ListValue.Equal(other.ListValue)
}

// ToListValue is what the framework's validation reads the elements from.
func (v sourcesValue) ToListValue(ctx context.Context) (basetypes.ListValue, diag.Diagnostics) {
	for _, e := range v.Elements() {
		if e.IsUnknown() {
			return basetypes.NewListUnknown(v.ElementType(ctx)), nil
		}
	}
	return v.ListValue, nil
}
