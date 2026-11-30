#!/bin/sh
# One mutation: applies a perl substitution to a source file tracked by git, runs a cargo test filter
# in reader/ (at most 30 min), and gives a verdict only on its evidence. The file is restored from
# its copy, also on Ctrl-C (LESSONS: never git checkout to undo); a failed restore exits 6.
# A mutation counts only when it is RED at the assertion it aims at (rule 7): give that assertion's
# text as the fifth argument and RED needs it.
#   RED            cargo failed with "test result: FAILED" and a panic (with the given text)  (exit 0)
#   GREEN          cargo exited 0, "test result: ok" and at least one test passed          (exit 3)
#   DID NOT BUILD  "could not compile" and no test result                                  (exit 4)
#   NO VERDICT     anything else (no test ran, cargo missing, a run cut short, another panic) (exit 5)
# usage (from the repository root):
#   tools/diagnostics/mutate.sh <file> '<perl -0 substitution>' '<label>' '<cargo test args>' ['<assertion text>']
#   e.g. mutate.sh reader/hellolink/src/follow.rs 's~WINDOW_AGAIN: f64 = 60.0~WINDOW_AGAIN: f64 = 30.0~' '30 s' \
#        '-p hellolink --test processes window_comes_first' 'one look at the window, 60 s after'
f=$1; sub=$2; label=$3; args=$4; aim=$5
[ -n "$sub" ] && [ -n "$args" ] || { echo "usage: mutate.sh <file> '<substitution>' '<label>' '<cargo test args>' ['<assertion>']" >&2; exit 1; }
# a source file of this repository only (never a record or any other data)
git ls-files --error-unmatch -- "$f" >/dev/null 2>&1 || { echo "$f is not a file tracked by git here" >&2; exit 1; }
saved=$(mktemp -t hf-mut) && cp "$f" "$saved" && cmp -s "$f" "$saved" || { echo "no copy of $f: nothing changed" >&2; exit 1; }
restore() { cp "$saved" "$f" && cmp -s "$saved" "$f" && rm -f "$saved" || { echo "RESTORE FAILED: the original is in $saved" >&2; exit 6; }; }
trap 'restore' EXIT
trap 'exit 130' INT TERM
perl -0pi -e "$sub" "$f"
if cmp -s "$f" "$saved"; then echo "$label: NOT APPLIED"; exit 1; fi
out=$(cd reader && perl -e 'alarm 1800; exec @ARGV' cargo test -q $args 2>&1); status=$?
has() { echo "$out" | grep -qE "$1"; }
passed=$(echo "$out" | grep -oE 'test result: ok\. [0-9]+ passed' | grep -oE '[0-9]+ passed' | awk '{s += $1} END {print s + 0}')
panic=$(echo "$out" | grep -E 'panicked at' -A1 | head -3 | tr '\n' ' ')
if [ $status -eq 0 ] && [ "$passed" -gt 0 ]; then
  echo "$label: GREEN ($passed tests passed: they did not see it)"; exit 3
elif [ $status -ne 0 ] && has 'test result: FAILED' && [ -n "$panic" ] && { [ -z "$aim" ] || echo "$panic" | grep -qF -- "$aim"; }; then
  echo "$label: RED at: $panic"; exit 0
elif [ $status -ne 0 ] && has 'could not compile' && ! has 'test result:'; then
  echo "$label: DID NOT BUILD: $(echo "$out" | grep -E '^error' | head -2 | tr '\n' ' ')"; exit 4
fi
echo "$label: NO VERDICT (exit $status, $passed passed): ${panic:-$(echo "$out" | tail -3 | tr '\n' ' ')}"; exit 5
