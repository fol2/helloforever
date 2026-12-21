#!/bin/sh
# tools/reader-artifact.sh, offline: a small repository of its own and a `gh` that answers from files. It proves
# which build is taken, and that nothing is put in place when a check fails.
# Usage: sh tests/reader_artifact_test.sh   (git; no network, no GitHub sign-in)
repo=$(cd "$(dirname "$0")/.." && pwd) || exit 1
T=$(mktemp -d "${TMPDIR:-/tmp}/artifact-test.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
trap 'exit 130' INT TERM
n=0 bad=0
G() { git -C "$T/r" -c user.name=Tester -c user.email=tester@example.invalid -c commit.gpgsign=false "$@"; }
save() { G add -A && G commit -q -m "$1" && G rev-parse HEAD; }

# The repository: the build's commit, then a commit that changes no reader file, then one that does.
mkdir -p "$T/r/tools" "$T/r/reader" "$T/bin" || exit 1
git init -q "$T/r" && cp "$repo/tools/reader-artifact.sh" "$T/r/tools/" || exit 1
echo one > "$T/r/reader/source"; echo one > "$T/r/tools/strip_capture.swift"; built=$(save build)
echo text > "$T/r/README.md"; same=$(save docs)
echo two > "$T/r/reader/source"; reader=$(save reader)
G checkout -q "$same"; echo two > "$T/r/tools/strip_capture.swift"; capture=$(save capture)
G checkout -q "$same"; mkdir -p "$T/r/.github/workflows"; echo other > "$T/r/.github/workflows/reader-artifact.yml"; flow=$(save workflow)
G checkout -q "$same"; mkdir "$T/r/.cargo"; echo other > "$T/r/.cargo/config.toml"; cargo=$(save cargo)
[ -n "$built" ] && [ -n "$same" ] && [ -n "$reader" ] && [ -n "$capture" ] && [ -n "$flow" ] && [ -n "$cargo" ] ||
    { echo "FAIL no test repository"; exit 1; }

# gh: `run list` gives $T/runs; `run download` copies $T/files; `attestation verify` writes down what it was asked
# and refuses the file named in $T/refuse.
cat > "$T/bin/gh" <<'GH'
#!/bin/sh
case "$1 $2" in
    "run list") cat "$T/runs" ;;
    "run download")
        while [ "$1" != --dir ]; do shift; done
        mkdir -p "$2" && cp "$T"/files/* "$2"/ ;;
    "attestation verify")
        echo "$*" >> "$T/verified"
        [ "$(basename "$3")" != "$(cat "$T/refuse")" ] || { echo "no attestation"; exit 1; } ;;
    *) echo "gh: not expected: $*" >&2; exit 9 ;;
esac
GH
chmod +x "$T/bin/gh"; export T
tool=strip_capture-0123456789abcdef
fresh() {   # one good build, nothing in place yet
    rm -rf "$T/files" "$T/out" "$T/cache" "$T/verified"; mkdir "$T/files"; : > "$T/refuse"
    printf '#!/bin/sh\necho 00000000deadbeef\n' > "$T/files/hellolink"; echo tool > "$T/files/$tool"
    echo "7 $built" > "$T/runs"
}
check() {   # check <name> <wanted exit> <wanted text (grep -E)> <commit>
    n=$((n + 1))
    PATH="$T/bin:$PATH" CACHE="$T/cache" sh "$T/r/tools/reader-artifact.sh" "$4" "$T/out" > "$T/said" 2>&1; got=$?
    [ "$got" -eq "$2" ] && grep -Eq "$3" "$T/said" ||
        { bad=$((bad + 1)); echo "FAIL $1: exit $got (want $2), text /$3/"; sed 's/^/    /' "$T/said"; }
}
holds() { n=$((n + 1)); name=$1; shift; "$@" || { bad=$((bad + 1)); echo "FAIL $name"; }; }
absent() { [ ! -e "$T/out/hellolink" ] && [ ! -e "$T/cache/$tool" ]; }
nothing() { holds "$1: nothing is put in place" absent; }

fresh; check "a commit with the build's reader files gets the build" 0 "run 7, built from $built .*verified" "$same"
holds "the reader is in place and runs" [ "$("$T/out/hellolink")" = 00000000deadbeef ]
holds "the capture tool is in the cache and can run" [ -x "$T/cache/$tool" ]
holds "both files were verified, each for this repository, workflow and commit, built on GitHub's runner" \
    [ "$(grep -c -- "--repo fol2/helloforever --signer-workflow fol2/helloforever/.github/workflows/reader-artifact.yml --source-digest $built --deny-self-hosted-runners" "$T/verified")" = 2 ]

fresh; check "another reader file: no build" 1 "^STOP: no CI build" "$reader"; nothing "another reader file"
fresh; check "another capture source: no build" 1 "^STOP: no CI build" "$capture"; nothing "another capture source"
# a build of equal sources by another workflow, or with a cargo setting of its own: signed, and not what COMMIT makes
fresh; echo "7 $flow" > "$T/runs"; check "a build by another workflow file" 1 "^STOP: no CI build" "$same"; nothing "a build by another workflow file"
fresh; echo "7 $cargo" > "$T/runs"; check "a build with a cargo setting" 1 "^STOP: no CI build" "$same"; nothing "a build with a cargo setting"
fresh; printf '9 %s\n8 %s\n7 %s\n' 1111111111111111111111111111111111111111 "$reader" "$built" > "$T/runs"
check "a build of an unknown commit, or of other files, is passed over" 0 "run 7," "$same"
fresh; : > "$T/runs"; check "no build at all" 1 "^STOP: no CI build" "$same"; nothing "no build at all"

fresh; echo hellolink > "$T/refuse"; check "a reader with no provenance" 1 "^STOP: hellolink .*not verified" "$same"
nothing "a reader with no provenance"
fresh; echo $tool > "$T/refuse"; check "a capture tool with no provenance" 1 "^STOP: $tool .*not verified" "$same"
nothing "a capture tool with no provenance"
fresh; echo x > "$T/files/extra"; check "one file too many" 1 "^STOP: run 7 holds other files" "$same"; nothing "one file too many"
fresh; rm "$T/files/$tool"; check "no capture tool" 1 "^STOP: run 7 holds other files" "$same"; nothing "no capture tool"
fresh; printf '#!/bin/sh\nexit 1\n' > "$T/files/hellolink"
check "a reader that does not start" 1 "^STOP: the reader does not start" "$same"; nothing "a reader that does not start"

fresh; mkdir "$T/cache"; echo used > "$T/cache/$tool"; check "a capture tool that is there stays" 0 "kept, it was there" "$same"
holds "its bytes are the same as before" [ "$(cat "$T/cache/$tool")" = used ]
fresh; check "no such commit" 1 "^STOP: no commit" 2222222222222222222222222222222222222222

echo "reader-artifact: $n checks, $bad failed"
[ "$bad" -eq 0 ]
