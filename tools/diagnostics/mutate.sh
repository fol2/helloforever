#!/bin/sh
# One mutation: applies a perl substitution to a file, runs a cargo test filter in reader/, prints
# RED (the tests failed: read the assertion), GREEN (they passed: the tests did not see it) or
# DID NOT BUILD, and restores the file from its copy, also on Ctrl-C (LESSONS: never git checkout to
# undo). A mutation counts only when it is RED at the assertion it aims at (rule 7).
# Exit: 0 RED, 1 usage or not applied, 3 GREEN, 4 did not build.
# usage (from the repository root): tools/diagnostics/mutate.sh <file> '<perl -0 substitution>' '<label>' '<cargo test args>'
#   e.g. mutate.sh reader/hellolink/src/follow.rs 's~WINDOW_AGAIN: f64 = 60.0~WINDOW_AGAIN: f64 = 30.0~' '30 s' '-p hellolink --test processes window_comes_first'
f=$1; sub=$2; label=$3; args=$4
[ -f "$f" ] && [ -n "$sub" ] && [ -n "$args" ] || { echo "usage: mutate.sh <file> '<substitution>' '<label>' '<cargo test args>'" >&2; exit 1; }
saved=$(mktemp -t hf-mut) && cp "$f" "$saved" && cmp -s "$f" "$saved" || { echo "no copy of $f: nothing changed" >&2; exit 1; }
trap 'cp "$saved" "$f" && rm -f "$saved"' EXIT
trap 'exit 130' INT TERM
perl -0pi -e "$sub" "$f"
if cmp -s "$f" "$saved"; then echo "$label: NOT APPLIED"; exit 1; fi
out=$(cd reader && cargo test -q $args 2>&1); status=$?
if [ $status -eq 0 ]; then echo "$label: GREEN (the tests did not see it)"; exit 3; fi
if echo "$out" | grep -qE '^error(\[E[0-9]+\])?:' && ! echo "$out" | grep -q 'test result:'; then
  echo "$label: DID NOT BUILD: $(echo "$out" | grep -E '^error' | head -2 | tr '\n' ' ')"; exit 4
fi
echo "$label: RED at: $(echo "$out" | grep -E 'panicked at' -A1 | head -3 | tr '\n' ' ')"
