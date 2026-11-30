#!/bin/sh
# One mutation: applies a perl substitution to a file, runs a cargo test filter in reader/, prints
# GREEN or RED with the failing assertion, and restores the file from its copy (LESSONS: never
# git checkout to undo). A mutation must be RED at the assertion it aims at.
# usage (from the repository root): tools/diagnostics/mutate.sh <file> '<perl -0 substitution>' '<label>' '<cargo test args>'
#   e.g. mutate.sh reader/hellolink/src/follow.rs 's~WINDOW_AGAIN: f64 = 60.0~WINDOW_AGAIN: f64 = 30.0~' '30 s' '-p hellolink --test processes window_comes_first'
f=$1; sub=$2; label=$3; args=$4
[ -f "$f" ] && [ -n "$sub" ] && [ -n "$args" ] || { echo "usage: mutate.sh <file> '<substitution>' '<label>' '<cargo test args>'" >&2; exit 1; }
saved=$(mktemp -t hf-mut)
cp "$f" "$saved"
perl -0pi -e "$sub" "$f"
if cmp -s "$f" "$saved"; then echo "$label: NOT APPLIED"; rm -f "$saved"; exit 1; fi
out=$(cd reader && cargo test -q $args 2>&1)
if echo "$out" | grep -q "test result: ok"; then echo "$label: GREEN (the tests did not see it)"
else echo "$label: RED at: $(echo "$out" | grep -E 'panicked at|error\[' -A1 | head -3 | tr '\n' ' ')"; fi
cp "$saved" "$f"; rm -f "$saved"
