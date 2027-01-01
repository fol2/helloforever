#!/bin/sh
# The test lock of a fix/ branch: once the failing test is committed, no test file changes. The workflow's own step
# (.github/workflows/ai-sdlc-checks-impl.yml, locked-tests) and the edit hook (.claude/hooks/guard-edits.sh) are run
# in a scratch repository, for a test in tests/ and one in reader/hellolink/tests/.
# Usage: sh tests/locked_tests_test.sh   (git, jq, bash; no network)
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/locked-tests.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
n=0 bad=0
check() { # NAME GOT WANT
    n=$((n + 1))
    [ "$2" = "$3" ] || { bad=$((bad + 1)); echo "FAIL $1: got '$2', want '$3'"; }
}

# the step's `run: |` block, and the paths that the caller gives (else the implementation's default)
awk '
  /^  locked-tests:/ { job = 1; next }
  /^  secret-scan:/ { job = 0 }
  job && !body && $0 == "        run: |" { body = 1; next }
  body { if ($0 ~ /[^ ]/ && substr($0, 1, 10) != "          ") exit; print substr($0, 11) }
' "$ROOT/.github/workflows/ai-sdlc-checks-impl.yml" > "$T/step.sh"
[ -s "$T/step.sh" ] || { echo "FAIL no locked-tests step found"; exit 1; }
paths=$(sed -n 's/^ *test_paths: "\(.*\)"$/\1/p' "$ROOT/.github/workflows/ai-sdlc-checks.yml")
[ -n "$paths" ] || paths=$(sed -n '/^      test_paths:/,/default:/s/^ *default: "\(.*\)"$/\1/p' "$ROOT/.github/workflows/ai-sdlc-checks-impl.yml")
[ -n "$paths" ] || { echo "FAIL no test paths found"; exit 1; }

g() { git -C "$T/repo" -c user.name=t -c user.email=t@example.test -c commit.gpgsign=false "$@"; }
git init -q --bare "$T/origin.git"
git init -q -b main "$T/repo"
g remote add origin "$T/origin.git"

step() { # the step's exit code for the branch as it is
    g push -qf origin HEAD:refs/pull/1/head
    # refs/remotes/pr/head stays from the step before, as on the Studio's runner, which keeps its checkout
    (cd "$T/repo" && BASE=main PR=1 BRANCH=fix/x TEST_PATHS=$paths bash -e "$T/step.sh" > "$T/out" 2>&1)
    echo $?
}
hook() { # the hook's exit code for an edit of FILE
    jq -n --arg p "$T/repo/$1" '{tool_input: {file_path: $p, new_string: "x"}}' |
        CLAUDE_PROJECT_DIR="$T/repo" sh "$ROOT/.claude/hooks/guard-edits.sh" > /dev/null 2>&1
    echo $?
}

check "each fetch of a pull request's head replaces an earlier one's" \
    "$(grep -c "\"refs/pull/" "$ROOT/.github/workflows/ai-sdlc-checks-impl.yml")" 0

mkdir -p "$T/repo/tests" "$T/repo/reader/hellolink/tests/watch" "$T/repo/reader/hellolink/src"
for f in tests/a_test.lua reader/hellolink/tests/b.rs reader/hellolink/tests/watch/c.rs reader/hellolink/src/d.rs; do
    echo old > "$T/repo/$f"
done
g add -A; g commit -qm base; g push -q origin main; g fetch -q origin

for f in tests/a_test.lua reader/hellolink/tests/b.rs reader/hellolink/tests/watch/c.rs; do
    g checkout -q -B fix/x origin/main
    check "$f: open before the failing test is committed" "$(hook "$f")" 0
    echo red > "$T/repo/$f"; g commit -qam "red"
    check "$f: the hook blocks an edit after it" "$(hook "$f")" 2
    echo code > "$T/repo/reader/hellolink/src/d.rs"; g commit -qam "code"
    check "$f: the code changes, the test does not" "$(step)" 0
    check "$f: the hook lets the code change" "$(hook reader/hellolink/src/d.rs)" 0
    echo green > "$T/repo/$f"; g commit -qam "the test bent"
    check "$f: a test changed afterwards fails the check" "$(step)" 1
done

echo "== $n checks, $bad failed"
[ "$bad" -eq 0 ]
