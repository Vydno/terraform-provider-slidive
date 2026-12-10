#!/usr/bin/env bash
# Release rules of terraform-provider-slidive. A release is a git tag vX.Y.Z;
# its bump comes from the titles of the pull requests merged into main since
# the last tag, written as Conventional Commits (README, "Releases"):
#
#   any type with "!" (feat!: …), BREAKING CHANGE: …   major (minor while 0.x)
#   feat: …                                             minor
#   fix: …, perf: …                                     patch
#   build, chore, ci, docs, refactor, revert, style, test   nothing
#
# The first release is 0.1.0. Several merged PRs: the largest bump wins.
#
#   release.sh check-title       pull_request (.github/workflows/pr-title.yml):
#                                fails if TITLE is not a Conventional Commits
#                                title, or releases nothing while the PR changes
#                                the provider binary (diff BASE..HEAD; BASE
#                                defaults to HEAD^1, the base branch side of the
#                                PR's merge commit)
#   release.sh tag [--dry-run]   push to main (.github/workflows/release.yml):
#                                tags vX.Y.Z on HEAD and pushes the tag. VERSION
#                                (X.Y.Z) forces the version, or names an
#                                existing tag to publish again.
#
# tag needs GITHUB_REPOSITORY and an authenticated gh (GH_TOKEN) to find the
# PR that merged each commit; a commit without a PR counts by its subject. It
# writes the release notes to NOTES_FILE (release-notes.txt) and, in GitHub
# Actions, the step outputs tag and version.
#
# Titles are user input: they are only ever printed after a fixed prefix, so
# a title can never be read as a workflow command (a line starting with ::).
set -euo pipefail

TYPES='feat|fix|perf|build|chore|ci|docs|refactor|revert|style|test'
SCOPE='(\([a-z0-9][a-z0-9._/-]*\))?'
SEMVER='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
BOT_NAME='github-actions[bot]'
BOT_EMAIL='41898282+github-actions[bot]@users.noreply.github.com'

die() {
	echo "::error::$*"
	exit 1
}

# summary TEXT: to the job summary in GitHub Actions, and to stdout.
summary() {
	if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
		printf '%s\n' "$1" >>"$GITHUB_STEP_SUMMARY"
	fi
	printf '%s\n' "$1"
}

# output NAME VALUE: a step output in GitHub Actions.
output() {
	if [[ -n ${GITHUB_OUTPUT:-} ]]; then
		printf '%s=%s\n' "$1" "$2" >>"$GITHUB_OUTPUT"
	fi
}

# bump_of TITLE: major | minor | patch | none | invalid
bump_of() {
	local breaking="^($TYPES)$SCOPE!: [^ ]" footer='^BREAKING( CHANGE)?: [^ ]'
	local minor="^feat$SCOPE: [^ ]" patch="^(fix|perf)$SCOPE: [^ ]" none="^($TYPES)$SCOPE: [^ ]"
	if [[ $1 =~ $breaking || $1 =~ $footer ]]; then
		echo major
	elif [[ $1 =~ $minor ]]; then
		echo minor
	elif [[ $1 =~ $patch ]]; then
		echo patch
	elif [[ $1 =~ $none ]]; then
		echo none
	else
		echo invalid
	fi
}

rank() {
	case $1 in
	major) echo 3 ;;
	minor) echo 2 ;;
	patch) echo 1 ;;
	*) echo 0 ;;
	esac
}

# shipped: keeps the paths (stdin) that are built into the provider binary;
# viewer/ goes in through go:embed. A change to them must be released.
shipped() {
	grep -E '^(main\.go|go\.(mod|sum)|internal/|viewer/)' | grep -v -E '_test\.go$' || true
}

# latest_tag: the highest vX.Y.Z tag reachable from HEAD, or nothing.
latest_tag() {
	local v
	v=$(git tag --list 'v*' --merged HEAD | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' |
		sed 's/^v//' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1 || true)
	if [[ -n $v ]]; then
		echo "v$v"
	fi
}

# ver_gt A B: true if version A (X.Y.Z) is greater than B.
ver_gt() {
	local a b i
	IFS=. read -r -a a <<<"$1"
	IFS=. read -r -a b <<<"$2"
	for i in 0 1 2; do
		if ((10#${a[i]} > 10#${b[i]})); then return 0; fi
		if ((10#${a[i]} < 10#${b[i]})); then return 1; fi
	done
	return 1
}

# next_version LAST_TAG BUMP: the version after LAST_TAG (empty: 0.1.0).
# While the major version is 0 a breaking change bumps the minor version:
# 1.0.0 is chosen by hand (VERSION).
next_version() {
	local major minor patch bump=$2
	if [[ -z $1 ]]; then
		echo 0.1.0
		return
	fi
	IFS=. read -r major minor patch <<<"${1#v}"
	if ((major == 0)) && [[ $bump == major ]]; then
		bump=minor
	fi
	case $bump in
	major) echo "$((major + 1)).0.0" ;;
	minor) echo "$major.$((minor + 1)).0" ;;
	patch) echo "$major.$minor.$((patch + 1))" ;;
	*) die "next_version: no bump" ;;
	esac
}

# pr_of SHA: "NUMBER<tab>TITLE" of the merged PR that brought SHA into main,
# or nothing for a commit pushed without a PR.
pr_of() {
	gh api "repos/$GITHUB_REPOSITORY/commits/$1/pulls" </dev/null \
		--jq "map(select(.merged_at != null)) | (map(select(.merge_commit_sha == \"$1\")) + .) | first // empty | \"\(.number)\t\(.title)\""
}

# section HEADING LINE...: a markdown section of the release notes, if any lines.
section() {
	if (($# > 1)); then
		printf '### %s\n\n' "$1"
		shift
		printf '%s\n' "$@"
		printf '\n'
	fi
}

check_title() {
	local title=${TITLE?TITLE is not set} base=${BASE:-HEAD^1} bump changed
	bump=$(bump_of "$title")
	if [[ $bump == invalid ]]; then
		summary "The PR title is not a Conventional Commits title: \`$title\`."
		summary "Write it as \`<type>[(scope)][!]: <description>\`, type one of ${TYPES//|/, } (README, \"Releases\")."
		die "The PR title is not a Conventional Commits title (details in the job summary)"
	fi
	git rev-parse --verify --quiet "$base^{commit}" >/dev/null ||
		die "Base $base is not in this clone: check out the PR with fetch-depth: 2"
	changed=$(git diff --name-only --no-renames "$base" HEAD | shipped)
	if [[ -n $changed && $bump == none ]]; then
		summary "This PR changes the provider binary (${changed//$'\n'/, }), so merging it must release a version, but the title \`$title\` releases nothing."
		summary "Use feat (minor), fix or perf (patch), or mark a breaking change with \`!\` (README, \"Releases\")."
		die "The PR title releases nothing, but the PR changes the provider (details in the job summary)"
	fi
	case $bump in
	none) summary "Title OK: merging this PR releases nothing." ;;
	major) summary "Title OK: merging this PR releases a major version (minor while the version is 0.x)." ;;
	*) summary "Title OK: merging this PR releases a $bump version." ;;
	esac
}

tag_release() {
	local dry=false
	if [[ ${1:-} == --dry-run ]]; then dry=true; fi
	: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is not set}"
	local notes_file=${NOTES_FILE:-release-notes.txt} version=${VERSION:-}
	local last range commits sha subject line title ref bump best=none tag notes
	local -a breaking=() features=() fixes=()
	version=${version#v}
	last=$(latest_tag)

	if [[ -n $version ]]; then
		[[ $version =~ $SEMVER ]] || die "VERSION must be X.Y.Z"
		tag=v$version
		if git rev-parse --verify --quiet "refs/tags/$tag" >/dev/null; then
			# An existing tag (its publishing failed): publish it again.
			git tag --list --format='%(contents:body)' "$tag" >"$notes_file"
			summary "Publishing the existing tag $tag again."
			if ! $dry; then
				output tag "$tag"
				output version "$version"
			fi
			return
		fi
		if [[ -n $last ]] && ! ver_gt "$version" "${last#v}"; then
			die "VERSION $version is not greater than the last release $last"
		fi
	fi

	range=${last:+$last..}HEAD
	commits=$(git log --first-parent --format='%H %s' "$range")
	echo "Merged since ${last:-the first commit}:"
	while read -r sha subject; do
		[[ -n $sha ]] || continue
		line=$(pr_of "$sha") || die "Could not look up the PR of commit $sha"
		if [[ -n $line ]]; then
			title=${line#*$'\t'}
			ref="#${line%%$'\t'*}"
		else
			title=$subject
			ref=${sha:0:7}
		fi
		bump=$(bump_of "$title")
		echo "  $bump	$ref	$title"
		case $bump in
		major) breaking+=("- $title ($ref)") ;;
		minor) features+=("- $title ($ref)") ;;
		patch) fixes+=("- $title ($ref)") ;;
		esac
		if (($(rank "$bump") > $(rank "$best"))); then best=$bump; fi
	done <<<"$commits"

	if [[ -z $version ]]; then
		if [[ $best == none ]]; then
			summary "Nothing to release since ${last:-the first commit}: no merged PR is feat, fix, perf or a breaking change."
			return
		fi
		version=$(next_version "$last" "$best")
		tag=v$version
	fi

	notes=$(
		section 'Breaking changes' ${breaking[@]+"${breaking[@]}"}
		section Features ${features[@]+"${features[@]}"}
		section Fixes ${fixes[@]+"${fixes[@]}"}
	)
	if [[ -z $notes ]]; then notes='No user-facing changes.'; fi
	printf '%s\n' "$notes" >"$notes_file"

	if $dry; then
		summary "Dry run: would tag $tag (${last:-first release} → $tag). Release notes:"
		summary "$notes"
		return
	fi

	git -c "user.name=$BOT_NAME" -c "user.email=$BOT_EMAIL" \
		tag --annotate --cleanup=verbatim --file=- "$tag" HEAD <<<"$tag"$'\n\n'"$notes"
	local -a auth=()
	if [[ ${GITHUB_ACTIONS:-} == true && -n ${GH_TOKEN:-} ]]; then
		# actions/checkout keeps no credentials (persist-credentials: false).
		auth=(-c "http.https://github.com/.extraheader=AUTHORIZATION: basic $(printf 'x-access-token:%s' "$GH_TOKEN" | base64 | tr -d '\n')")
	fi
	git ${auth[@]+"${auth[@]}"} push --quiet origin "refs/tags/$tag"
	output tag "$tag"
	output version "$version"
	summary "Tagged $tag (${last:-first release} → $tag). Release notes:"
	summary "$notes"
}

case ${1:-} in
check-title) check_title ;;
tag)
	shift
	tag_release "$@"
	;;
*)
	echo "usage: $0 check-title | tag [--dry-run]" >&2
	exit 2
	;;
esac
