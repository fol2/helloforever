#!/bin/sh
# Fetches the reader that CI built (.github/workflows/reader-artifact.yml), checks it, and lays it out for an
# install with no compiler on this Mac. It installs nothing and stops nothing.
# Usage: sh tools/reader-artifact.sh COMMIT OUT_DIR
#   Then, with the reader stopped and the checkout at COMMIT:
#   OUT_DIR/hellolink install-reader --checkout <this checkout>
# Which build: the newest whose commit has the same files as COMMIT that make the reader ($inputs, compared by git): its
# sources, and what decides the build (the workflow itself, a cargo setting at the repository's root). The provenance
# names the workflow's path and the commit, not what that commit's workflow did. So the build of a swap branch's last
# commit serves the squash commit that main gets from it.
# The checks, each before any file leaves the temporary folder: GitHub's signed provenance says that this
# repository's workflow made both files from that commit on a GitHub runner; there are these two files and no other;
# the reader starts here and says what it was built from.
# The capture tool goes to the reader's cache, under the name the reader looks for (capture.rs, build_capture). A
# tool that is there already stays: the reader has used it, and its name says it is of the same source.
# Exit 0: both are in place. 1: no such build, or a check failed; nothing was put in place. 2: wrong usage.
# Needs git and gh (signed in). CACHE: another cache folder, for the test.
fail() { echo "STOP: $*" >&2; exit 1; }
[ $# -eq 2 ] || { echo "usage: sh tools/reader-artifact.sh COMMIT OUT_DIR" >&2; exit 2; }
out=$2
repo=$(cd "$(dirname "$0")/.." && pwd) || fail "no checkout"
cache=${CACHE:-"$HOME/Library/Caches/HelloLink"}
slug=fol2/helloforever
workflow=reader-artifact.yml
inputs="reader tools/strip_capture.swift .github/workflows/$workflow .cargo rust-toolchain rust-toolchain.toml"
cd "$repo" || fail "no checkout"
commit=$(git rev-parse --verify -q "$1^{commit}") || fail "no commit $1 in this checkout"
runs=$(gh run list --repo $slug --workflow $workflow --status success --limit 200 \
    --json databaseId,headSha --jq '.[] | "\(.databaseId) \(.headSha)"') || fail "gh run list failed"
run='' built=''
while read -r id sha; do
    [ -n "$sha" ] && git cat-file -e "$sha^{commit}" 2> /dev/null || continue   # not fetched here: cannot compare
    if git diff --quiet "$sha" "$commit" -- $inputs; then run=$id built=$sha; break; fi
done <<END
$runs
END
[ -n "$run" ] || fail "no CI build with the reader files of $commit (is its run done, and its commit fetched?)"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/reader-artifact.XXXXXX") || fail "no temporary folder"
trap 'rm -rf "$tmp"' EXIT
gh run download "$run" --repo $slug --name reader --dir "$tmp/got" || fail "the download of run $run failed"
names=$(ls -A "$tmp/got")
tool=$(printf '%s\n' "$names" | grep -Ex 'strip_capture-[0-9a-f]{16}')
[ "$names" = "hellolink
$tool" ] || fail "run $run holds other files: $names"
for f in hellolink "$tool"; do
    gh attestation verify "$tmp/got/$f" --repo $slug --signer-workflow "$slug/.github/workflows/$workflow" \
        --source-digest "$built" --deny-self-hosted-runners > "$tmp/said" 2>&1 ||
        { cat "$tmp/said" >&2; fail "$f of run $run: its provenance was not verified"; }
    chmod 755 "$tmp/got/$f" || fail "chmod $f"
done
from=$("$tmp/got/hellolink" built-from) || fail "the reader does not start on this Mac"
mkdir -p "$out" "$cache" || fail "no folder $out or $cache"
cp "$tmp/got/hellolink" "$out/.hellolink.new" && mv "$out/.hellolink.new" "$out/hellolink" || fail "the reader: copy"
if [ -e "$cache/$tool" ]; then kept="kept, it was there"
else
    # under another name first: the reader takes the tool by its name as soon as it is there
    cp "$tmp/got/$tool" "$cache/.$tool.new" && mv "$cache/.$tool.new" "$cache/$tool" || fail "the capture tool: copy"
    kept="new"
fi
echo "reader of $commit: run $run, built from $built ($from), provenance verified: $out/hellolink"
echo "capture tool $cache/$tool ($kept)"
