#!/usr/bin/env bash
# Tests of release.sh (CI: the "Release script" job of test.yml; locally:
# bash .github/scripts/release_test.sh). Each case builds a throwaway
# repository with a local "origin" and a stub gh that answers the PR lookup
# from files, so no network is needed. Runs in bash 3.2 (macOS) as well.
#
# "cond && pass || fail" is safe here: pass always succeeds. The directive
# must come before the first command to cover the whole file.
# shellcheck disable=SC2015

set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/release.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Isolated git: no user config (signing, hooks), fixed identity.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GITHUB_REPOSITORY=o/r PRS=$tmp/prs PATH=$tmp/bin:$PATH
unset GITHUB_ACTIONS GITHUB_OUTPUT GITHUB_STEP_SUMMARY GH_TOKEN VERSION TITLE BASE

mkdir -p "$tmp/bin"
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
# gh api repos/o/r/commits/SHA/pulls --jq …: prints $PRS/SHA ("N<tab>title").
[[ -e $PRS/fail ]] && { echo "gh: HTTP 502" >&2; exit 1; }
sha=${2#repos/o/r/commits/}; sha=${sha%/pulls}
if [[ -f $PRS/$sha ]]; then cat "$PRS/$sha"; fi
EOF
chmod +x "$tmp/bin/gh"

fails=0
pass() { printf 'ok    %s\n' "$1"; }
fail() {
	printf 'FAIL  %s\n' "$1"
	fails=$((fails + 1))
}

# repo: a fresh repository with an origin and one commit without a PR.
repo() {
	rm -rf "$tmp/work" "$tmp/origin.git" "$PRS"
	mkdir -p "$PRS"
	git init --quiet --bare "$tmp/origin.git"
	git init --quiet -b main "$tmp/work"
	cd "$tmp/work"
	git remote add origin "$tmp/origin.git"
	commit README.md 'Initial commit'
}

# commit FILE SUBJECT: changes FILE and commits it.
commit() {
	mkdir -p "$(dirname "$1")"
	echo "$RANDOM" >>"$1"
	git add "$1"
	git commit --quiet -m "$2"
}

# merged N TITLE FILE: a PR squash-merged into main as one commit.
merged() {
	commit "$3" "$2 (#$1)"
	printf '%s\t%s\n' "$1" "$2" >"$PRS/$(git rev-parse HEAD)"
}

# release [ARGS]: runs "release.sh tag"; sets $rc (exit code), $out (stdout
# and stderr) and $tag (the step output). Never fails itself.
release() {
	: >"$tmp/output"
	rc=0
	out=$(GITHUB_OUTPUT=$tmp/output NOTES_FILE=$tmp/notes "$script" tag "$@" 2>&1) || rc=$?
	tag=$(sed -n 's/^tag=//p' "$tmp/output")
}

expect_tag() { # NAME WANT
	if [[ $rc == 0 && $tag == "$2" ]] && git ls-remote --exit-code --tags origin "refs/tags/$2" >/dev/null; then
		pass "$1"
	else
		fail "$1: want $2, got '${tag}'"$'\n'"$out"
	fi
}

# --- check-title --------------------------------------------------------

title_case() { # WANT(ok|fail) TITLE [FILE]
	repo
	git checkout --quiet -b pr
	commit "${3:-docs/x.md}" change
	if TITLE=$2 BASE=main "$script" check-title >/dev/null 2>&1; then got=ok; else got=fail; fi
	git checkout --quiet main
	if [[ $got == "$1" ]]; then pass "check-title $1: $2 (${3:-docs/x.md})"; else fail "check-title: want $1, got $got: $2 (${3:-docs/x.md})"; fi
}

title_case ok 'feat: add search'
title_case ok 'feat(viewer): add search'
title_case ok 'fix(deps): bump github.com/x/y from 1.0.0 to 1.1.0'
title_case ok 'perf: faster layout'
title_case ok 'feat(component)!: drop meta'
title_case ok 'refactor!: rename attribute'
title_case ok 'BREAKING CHANGE: new schema'
title_case ok 'docs: explain tilt'
title_case ok 'ci(deps): bump the github-actions group'
title_case fail 'Update stuff'
title_case fail 'feat:add search'
title_case fail 'feat : add search'
title_case fail 'Feat: add search'
title_case fail 'feat(): add search'
title_case fail 'feature: add search'
title_case fail 'Revert "feat: add search"'
title_case fail ''
# A change to the provider binary must release; tests and docs need not.
title_case fail 'docs: tidy' internal/provider/model.go
title_case fail 'chore: tidy' viewer/viewer.js
title_case fail 'refactor: tidy' go.mod
title_case ok 'fix: tidy' internal/provider/model.go
title_case ok 'test: more cases' internal/provider/model_test.go
title_case ok 'ci: lint' .github/workflows/test.yml

# --- tag ----------------------------------------------------------------

repo
release
[[ $rc == 0 && -z $tag && $out == *'Nothing to release'* ]] && pass 'nothing merged: no tag' || fail "nothing merged: $out"

# The first release is 0.1.0 whatever the bump; a merge's side branch is
# not read (first parent only), so its "feat!" commit does not count.
git checkout --quiet -b side
commit internal/a.go 'feat!: inside a merged branch'
git checkout --quiet main
git merge --quiet --no-ff -m 'Merge pull request #1 from o/side' side
printf '1\tfeat: Slidive provider\n' >"$PRS/$(git rev-parse HEAD)"
release
expect_tag 'first release is v0.1.0' v0.1.0
grep -q -- '- feat: Slidive provider (#1)' "$tmp/notes" && pass 'notes list the PR title' || fail "notes: $(cat "$tmp/notes")"
! grep -q 'inside a merged branch' "$tmp/notes" && pass 'commits inside a merged branch are not read' || fail "notes: $(cat "$tmp/notes")"
[[ $(git cat-file -t v0.1.0) == tag ]] && pass 'the tag is annotated' || fail 'the tag is not annotated'
git tag --list --format='%(contents)' v0.1.0 | grep -q '^### Features' && pass 'the tag message keeps markdown headings' || fail 'tag message lost the headings'

release
[[ $rc == 0 && -z $tag ]] && pass 'nothing new since the tag: no tag' || fail "rerun: $out"

merged 2 'fix: wrong arrow' internal/b.go
merged 3 'docs: readme' README.md
release
expect_tag 'fix → patch' v0.1.1

merged 4 'feat(viewer)!: new hash format' viewer/v.js
merged 5 'fix: other' internal/c.go
release
expect_tag 'breaking while 0.x → minor' v0.2.0
grep -q '^### Breaking changes' "$tmp/notes" && grep -q '^### Fixes' "$tmp/notes" && pass 'notes are grouped' || fail "notes: $(cat "$tmp/notes")"

commit internal/d.go 'fix: pushed without a PR'
release
expect_tag 'a commit without a PR counts by its subject' v0.2.1

merged 6 'chore: tidy' Makefile
release
[[ $rc == 0 && -z $tag ]] && pass 'chore only: no tag' || fail "chore only: $out"

VERSION=1.0.0 release
expect_tag 'VERSION forces 1.0.0' v1.0.0
merged 7 'feat!: drop attribute' internal/e.go
release
expect_tag 'breaking after 1.0 → major' v2.0.0
merged 8 'feat: new data source' internal/f.go
release
expect_tag 'feat → minor' v2.1.0

VERSION=2.0.5 release
[[ $rc != 0 ]] && pass 'VERSION lower than the last release fails' || fail 'VERSION lower than the last release is accepted'
VERSION=2.1 release
[[ $rc != 0 ]] && pass 'VERSION must be X.Y.Z' || fail 'VERSION 2.1 is accepted'
VERSION=v2.1.0 release
[[ $rc == 0 && $tag == v2.1.0 && $out == *'existing tag'* ]] && pass 'VERSION of an existing tag publishes it again' || fail "existing tag: $out"
grep -q -- '- feat: new data source (#8)' "$tmp/notes" && pass 'notes of an existing tag come from its message' || fail "existing tag notes: $(cat "$tmp/notes")"

merged 9 'fix: x' internal/g.go
release --dry-run
[[ $rc == 0 && -z $tag && $out == *'would tag v2.1.1'* ]] && ! git ls-remote --exit-code --tags origin refs/tags/v2.1.1 >/dev/null &&
	pass 'dry run tags nothing' || fail "dry run: $out"

touch "$PRS/fail"
release
[[ $rc != 0 && -z $tag ]] && pass 'a failed PR lookup fails the run' || fail "a failed PR lookup is ignored: $out"
rm "$PRS/fail"

echo
if ((fails > 0)); then
	echo "$fails failed"
	exit 1
fi
echo 'all passed'
