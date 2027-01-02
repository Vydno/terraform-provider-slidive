#!/usr/bin/env bash
# Checks that a built example explains itself: every slide, block and zone has a
# description and every arrow has a label. Prints the counts of each example,
# names what is missing, and fails if anything is.
#
#   check-example.sh SPEC_JSON...    spec.json files that Terraform wrote
#
# Run by `make examples` and by demo-bundle.sh, so CI checks every example that
# the website shows. Needs jq.
set -euo pipefail

if (($# == 0)); then
	echo "usage: $0 SPEC_JSON..." >&2
	exit 2
fi

failed=0
for spec in "$@"; do
	# A slide is checked once, also when it is the detail of several blocks.
	report=$(jq -r '
		def blank: (. // "") | test("^\\s*$");
		def zones: (.groups // [])[] | ., zones;
		def blocks: (.components // [])[], (zones | (.components // [])[], (.boundary // [])[]);
		def slides: ., (blocks | .detail // empty | slides);

		[.root | slides] | unique_by(.id) as $slides
		| [$slides[] | .id as $s | blocks | {s: $s, id, description}] as $blocks
		| [$slides[] | .id as $s | zones | {s: $s, id, description}] as $zones
		| [$slides[] | .id as $s | (.relations // [])[] | {s: $s, from, to, label}] as $arrows
		| "\($slides | length) slides, \($blocks | length) blocks, \($zones | length) zones, \($arrows | length) arrows",
		  ($slides[] | select(.description | blank) | "slide \(.id) has no description"),
		  ($blocks[] | select(.description | blank) | "slide \(.s): block \(.id) has no description"),
		  ($zones[] | select(.description | blank) | "slide \(.s): zone \(.id) has no description"),
		  ($arrows[] | select(.label | blank) | "slide \(.s): arrow \(.from) -> \(.to) has no label")
	' "$spec")
	echo "$spec: ${report%%$'\n'*}"
	if [[ $report == *$'\n'* ]]; then
		printf '%s\n' "${report#*$'\n'}" >&2
		failed=1
	fi
done
exit "$failed"
