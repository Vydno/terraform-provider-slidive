#!/usr/bin/env bash
# Tests of check-example.sh: a complete spec passes, and each gap is reported by
# name wherever it is: on the first slide, in a nested zone, on an edge, in a detail.
set -euo pipefail
cd "$(dirname "$0")"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() {
	echo "FAIL: $*" >&2
	exit 1
}

cat >"$tmp/good.json" <<'JSON'
{"root": {"id": "top", "description": "d",
  "components": [{"id": "a", "description": "d", "detail":
    {"id": "inner", "description": "d", "components": [{"id": "x", "description": "d"}]}}],
  "groups": [{"id": "g", "description": "d", "boundary": [{"id": "b", "description": "d"}],
    "groups": [{"id": "h", "description": "d", "components": [{"id": "c", "description": "d"}]}]}],
  "relations": [{"from": "a", "to": "b", "label": "l"}]}}
JSON
out=$(./check-example.sh "$tmp/good.json") || fail "a complete spec does not pass"
[[ $out == *": 2 slides, 4 blocks, 2 zones, 1 arrows" ]] || fail "wrong counts: $out"

# gap JQ_EDIT MESSAGE: the spec with one thing removed fails with MESSAGE only.
gap() {
	jq "$1" "$tmp/good.json" >"$tmp/bad.json"
	if ./check-example.sh "$tmp/bad.json" >/dev/null 2>"$tmp/err"; then fail "passes after: $1"; fi
	[[ $(<"$tmp/err") == "$2" ]] || fail "after $1: $(<"$tmp/err")"
}
gap 'del(.root.description)' 'slide top has no description'
gap 'del(.root.components[0].detail.description)' 'slide inner has no description'
gap '.root.components[0].detail.components[0].description = " \n"' 'slide inner: block x has no description'
gap 'del(.root.groups[0].boundary[0].description)' 'slide top: block b has no description'
gap 'del(.root.groups[0].groups[0].components[0].description)' 'slide top: block c has no description'
gap 'del(.root.groups[0].groups[0].description)' 'slide top: zone h has no description'
gap 'del(.root.relations[0].label)' 'slide top: arrow a -> b has no label'
echo "check-example.sh: all tests passed"
