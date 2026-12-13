#!/bin/sh
# PreToolUse hook for Bash: hard rule 12 (docs/code-standards.md). Denies a command that writes a
# code file (.rs, .lua, .swift) by sed or perl in place, a redirect or tee; those files change only
# with the Edit or Write tool. Reading them (sed -n, grep, cat) stays allowed. Needs jq.
#
# A string match, so a determined command can sidestep it; it stops the usual slips (two builders
# on 13 Dec 2026: a heredoc and `sed -i` on code files, both despite the brief).
cmd=$(jq -r '.tool_input.command // empty')
[ -n "$cmd" ] || exit 0
code='\.(rs|lua|swift)([^A-Za-z0-9_.]|$)'
hit=$(printf '%s' "$cmd" | grep -E \
  -e "(sed|gsed|perl)([[:space:]][^|;&]*)?[[:space:]]-[A-Za-z]*i([[:space:]]|\\.|'|\"|$)[^|;&]*$code" \
  -e ">>?[[:space:]]*[^[:space:]|;&>]*$code" \
  -e "tee[[:space:]][^|;&]*$code" | head -1)
[ -n "$hit" ] || exit 0
jq -n '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
  permissionDecisionReason: "Hard rule 12: change a .rs, .lua or .swift file only with the Edit or Write tool, never sed or perl in place, a redirect or tee. Use Edit (replace_all for a rename)."}}'
exit 0
