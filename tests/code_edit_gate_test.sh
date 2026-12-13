#!/bin/sh
# Hard rule 12: the Bash hook denies a write to a code file (.rs, .lua, .swift) by sed or perl
# in place, a redirect or tee, and lets every other command through. Needs jq.
cd "$(dirname "$0")/.." || exit 1
hook=.claude/hooks/code-edit-gate.sh
fail=0
run() {   # run <command>: prints deny or allow
    out=$(jq -n --arg c "$1" '{tool_input: {command: $c}}' | sh "$hook")
    case "$out" in *'"deny"'*) echo deny ;; *) echo allow ;; esac
}
check() {   # check <want> <command>
    got=$(run "$2")
    if [ "$got" = "$1" ]; then echo "ok   $1: $2"; else echo "FAIL want $1, got $got: $2"; fail=1; fi
}
check deny "sed -i '' 's/a/b/' reader/src/main.rs"
check deny "sed -E -i.bak 's/a/b/' HelloLink/Strip.lua"
check deny "perl -pi -e 's/a/b/' tools/capture/main.swift"
check deny "cat > reader/src/x.rs <<'EOF'"
check deny "printf 'x' >> HelloLink/Strip.lua"
check deny "echo x | tee tests/a_test.lua"
check allow "sed -n 1,40p HelloLink/Strip.lua"
check allow "sed -i '' 's/a/b/' docs/STRIP.md"
check allow "grep -n foo reader/src/main.rs > /tmp/out.txt"
check allow "cargo test 2>&1 | tail -5"
check allow "sed -n '/-config/p' reader/src/main.rs"
check allow "git diff -- HelloLink/Strip.lua"
exit $fail
