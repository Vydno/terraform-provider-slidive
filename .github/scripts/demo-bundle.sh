#!/usr/bin/env bash
# Builds the demo bundle: one archive from which a website can serve the live
# demo without running Terraform (README, "The demo bundle").
#
#   demo-bundle.sh BINARY VERSION OUT_DIR
#
# Applies every example below with the provider BINARY and writes
# slidive-demo_VERSION.zip and slidive-demo_VERSION.zip.sha256 to OUT_DIR:
#
#   LICENSE
#   manifest.json                the examples: id, title, description, entry slide
#   viewer/                      viewer.js and viewer.css, the same for all examples
#   examples/ID/source/          the Terraform source
#   examples/ID/site/            index.html, spec.js and spec.json
#
# Run by `make demo-bundle`: by hand, in the tests, and in the release workflow
# in a job of its own that holds neither the signing key nor a token that can
# write (.github/workflows/release.yml). It runs Terraform and a downloaded
# provider, so it must not run where those are.
# Needs terraform (or TF), jq, zip and network access for hashicorp/local, whose
# version and checksums are pinned in demo-bundle.lock.hcl beside this script.
set -euo pipefail

EXAMPLES=(shop floodwatch playcount)

if (($# != 3)); then
	echo "usage: $0 BINARY VERSION OUT_DIR" >&2
	exit 2
fi
binary=$1 version=$2 out=$3
tf=${TF:-terraform}
# Terraform and the providers it downloads have no use for a token. This is a
# second line only: the job that runs this must not hold one worth taking.
unset GITHUB_TOKEN GH_TOKEN

die() {
	echo "demo bundle: $*" >&2
	exit 1
}

for tool in "$tf" jq zip; do
	command -v "$tool" >/dev/null || die "$tool is not installed"
done
[[ -f $binary ]] || die "no provider binary at $binary"
mkdir -p "$out"
binary=$(cd "$(dirname "$binary")" && pwd)/$(basename "$binary")
out=$(cd "$out" && pwd)
cd "$(dirname "$0")/../.."
lock=$PWD/.github/scripts/demo-bundle.lock.hcl
[[ -f $lock ]] || die "no lock file at $lock"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bundle=$tmp/bundle

# The binary is installed from a filesystem mirror. The version there is only a
# label that satisfies the constraint of the examples ("~> 0.1"), as in the
# Makefile: a snapshot version would not satisfy it.
plugin_dir=$tmp/mirror/registry.terraform.io/vydno/slidive/0.1.0/$(go env GOHOSTOS)_$(go env GOHOSTARCH)
mkdir -p "$plugin_dir" "$bundle/viewer"
cp "$binary" "$plugin_dir/terraform-provider-slidive_v0.1.0"
export TF_CLI_CONFIG_FILE=$tmp/terraform.tfrc
cat >"$TF_CLI_CONFIG_FILE" <<TFRC
provider_installation {
  filesystem_mirror {
    path    = "$tmp/mirror"
    include = ["vydno/slidive"]
  }
  direct {
    exclude = ["vydno/slidive"]
  }
}
TFRC

cp LICENSE "$bundle/"
for id in "${EXAMPLES[@]}"; do
	work=$tmp/work/$id example=$bundle/examples/$id
	mkdir -p "$work" "$example/source" "$example/site"
	# Tracked files only: a working copy may hold state and an older site.
	git ls-files -z "examples/$id" | while IFS= read -r -d '' f; do
		cp "$f" "$work/"
		cp "$f" "$example/source/"
	done
	# hashicorp/local comes at the pinned version with the pinned checksums, or
	# init fails. Terraform adds the entry of the binary under test itself.
	cp "$lock" "$work/.terraform.lock.hcl"
	echo "demo bundle: applying examples/$id"
	"$tf" -chdir="$work" init -input=false -no-color >"$tmp/log" || { cat "$tmp/log" >&2; die "init of $id failed"; }
	"$tf" -chdir="$work" apply -auto-approve -input=false -no-color >"$tmp/log" || { cat "$tmp/log" >&2; die "apply of $id failed"; }

	cp "$work/site/"{index.html,spec.js,spec.json} "$example/site/"
	# Every site carries the same viewer; the bundle holds it once.
	for f in viewer.js viewer.css; do
		if [[ -e $bundle/viewer/$f ]]; then
			cmp "$bundle/viewer/$f" "$work/site/$f" || die "$f of $id differs from the other examples"
		else
			cp "$work/site/$f" "$bundle/viewer/"
		fi
	done
	(($(find "$work/site" -type f | wc -l) == 5)) || die "the site of $id has a file that the bundle does not know"

	# The provider only warns about a block that the catalog does not recognise,
	# and draws it without a badge. In an example that is a mistake.
	generic=$(jq -r '[.. | objects | select(.kind? == "generic") | .id] | join(", ")' "$example/site/spec.json")
	[[ -z $generic ]] || die "$id draws these blocks as generic, set their type: $generic"

	.github/scripts/check-example.sh "$example/site/spec.json" || die "$id has blocks, zones, slides or arrows without text"

	jq -e --arg id "$id" '
		{id: $id, title: .title, description: .root.description, entry: .root.id}
		| if all(.[]; type == "string" and . != "" and (contains("\n") | not)) then .
		  else error("id, title, description and entry must each be one line of text") end
	' "$example/site/spec.json" >>"$tmp/examples.jsonl" || die "no manifest entry for $id"
done
jq -s --arg version "$version" '{version: $version, examples: .}' "$tmp/examples.jsonl" >"$bundle/manifest.json"

# The files carry the time of the commit and are packed in a fixed order, so the
# same commit gives the same archive.
archive=slidive-demo_$version.zip
stamp=$(TZ=UTC git log -1 --date=format-local:%Y%m%d%H%M.%S --format=%cd)
find "$bundle" -type f -exec chmod 644 {} +
find "$bundle" -type f -exec env TZ=UTC touch -t "$stamp" {} +
rm -f "$out/$archive" "$out/$archive.sha256"
(cd "$bundle" && find . -type f | LC_ALL=C sort | TZ=UTC zip -q -X "$out/$archive" -@)
(cd "$out" && if command -v sha256sum >/dev/null; then sha256sum "$archive"; else shasum -a 256 "$archive"; fi) >"$tmp/sum"
mv "$tmp/sum" "$out/$archive.sha256"
echo "demo bundle: $out/$archive"
