#!/bin/sh
# Hard rule 12: the Bash hook denies a write to a code file (.rs, .lua, .swift) by sed or perl
# in place, a redirect or tee, and lets every other command through. Needs jq and zsh (the hook
# splits the command into shell words with zsh).
cd "$(dirname "$0")/.." || exit 1
hook=.claude/hooks/code-edit-gate.sh
fail=0
run() {   # run <command>: prints deny, allow, or bad (output that is neither)
    out=$(jq -n --arg c "$1" '{tool_input: {command: $c}}' | "./$hook")
    if [ -z "$out" ]; then echo allow
    elif printf '%s' "$out" | jq -e '.hookSpecificOutput.hookEventName == "PreToolUse"
        and .hookSpecificOutput.permissionDecision == "deny"
        and (.hookSpecificOutput.permissionDecisionReason | test("Hard rule 12"))' >/dev/null 2>&1; then echo deny
    else echo bad; fi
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
check deny "sed -i '' 's|a|b|g' x.rs"
check deny "perl -pi -e 's/a/b/;' x.swift"
check deny "cat > 'My File.rs' <<EOF"
check deny "cd reader && sed -i '' 's/a/b/' src/main.rs"
check deny "sed --in-place 's/a/b/' x.lua"
check deny "echo x | tee -a y.lua"
check deny "if test -f x.rs; then sed -i '' 's/a/b/' x.rs; fi"
check deny "for f in a b; do tee -a x.lua; done"
check deny "echo x &>> log.lua"
check deny "while true; do sed -i '' 's/a/b/' x.swift; done"
check deny "{ sed -i '' 's/a/b/' x.rs; }"
check deny "( cd reader && perl -pi -e 's/a/b/' src/x.rs )"
check deny "! sed -i '' 's/a/b/' x.lua"
check deny "echo x >| x.rs"
check deny "echo x 2> err.lua"
check deny "case \"\$mode\" in fix) sed -i '' 's/a/b/' x.rs ;; esac"
check deny "case \"\$mode\" in fix) tee x.lua ;; esac"
check deny "# Don't overwrite the original
cat input > x.rs"
check deny "diff -u x.rs <(git show HEAD:x.rs | tee old.rs)"
check deny "echo \$(sed -i '' 's/a/b/' x.lua)"
check deny "time -p perl -pi -e 's/a/b/' x.rs"
check deny "command -p sed -i '' 's/a/b/' x.rs"
check deny "cat input > >(tee x.rs)"
check deny "cat < <(git show HEAD:x.rs | tee x.rs)"
check deny "result=\$(generate | tee generated.rs | wc -l)"
check deny "echo \"n: \$(generate | tee generated.lua | wc -l)\""
check deny "diff -u x.rs <(git show HEAD:x.rs | sed 's/old)/new)/g' | tee old.rs)"
check allow "n=\$(grep -c foo x.rs)"
check allow "rg -nF '>(tee x.rs)' tests/code_edit_gate_test.sh"
check allow "rg -F \"check deny \\\"cat input > >(tee x.rs)\\\"\" tests/code_edit_gate_test.sh"
check deny "echo \"a \\\" b\" \$(sed 's/a)/b/' x.rs | tee y.rs)"
check allow "git log -S'>(tee x.rs)' -- tests/code_edit_gate_test.sh"
check allow "git diff -- x.rs # old.rs -> new.rs"
check allow "if [[ \"\$file\" > main.rs ]]; then cat \"\$file\"; fi"
check allow "if test -f x.rs; then sed -n 1p x.rs; fi"
check allow "echo x &>> log.txt"
check allow "cargo build 2>&1 | tee build.log"
check allow "sed -n 1,40p HelloLink/Strip.lua"
check allow "sed -i '' 's/a/b/' docs/STRIP.md"
check allow "grep -n foo reader/src/main.rs > /tmp/out.txt"
check allow "cargo test 2>&1 | tail -5"
check allow "sed -n '/-config/p' reader/src/main.rs"
check allow "git diff -- HelloLink/Strip.lua"
check allow "sed -n '/ -i /p' x.rs"
check allow "git commit -m 'Avoid sed -i on x.rs'"
check allow "echo x > build.rs/report.txt"
check allow "tee log.txt < x.lua"
check allow "perl -ne 'print' x.rs"
check allow "jq -n '{}'"
exit $fail
