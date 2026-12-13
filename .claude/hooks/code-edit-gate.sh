#!/bin/zsh
# PreToolUse hook for Bash: hard rule 12 (docs/code-standards.md). Denies a command that writes a
# code file (.rs, .lua, .swift) by sed or perl in place, an output redirect or tee; those files
# change only with the Edit or Write tool. Reading them (sed -n, grep, cat) stays allowed. Needs jq.
#
# zsh splits the command into shell words (${(z)...}), so quoted text stays one word: a quoted
# `|` or `;` is not a separator, and a script or commit message is not a flag or a file. It reads
# the command's text only; a write hidden inside `sh -c "..."`, eval or a script is not seen, and
# review still checks (two builders broke the rule on 13 Dec 2026 despite their briefs).
emulate -L zsh
setopt extendedglob
cmd=$(jq -r '.tool_input.command // empty' 2>/dev/null) || exit 0
[[ -n $cmd ]] || exit 0
words=(${(z)cmd})
code() { [[ ${(Q)1} == *.(rs|lua|swift) ]] }
deny=0 prog= inplace=0
files=()
flush() {   # end of one command: an in-place edit or tee that names a code file is a write
    local f
    if (( inplace )); then for f in $files; do code $f && deny=1; done; fi
    prog= inplace=0 files=()
}
for (( i = 1; i <= $#words; i++ )); do
    w=$words[i]
    case $w in
        ('|'|'||'|'&&'|';'|'&'|'|&'|';;') flush; continue ;;
    esac
    # Redirects by their characters, in any order (zsh splits Bash's `&>>` as `>>&`, `2>&1` as `2>&` `1`).
    if [[ $w == [0-9\&\|\>]## && $w == *\>* ]]; then   # output redirect: its target
        code "$words[i+1]" && deny=1
        (( i++ )); continue
    fi
    if [[ $w == [0-9\&\<-]## && $w == *\<* ]]; then (( i++ )); continue; fi   # input: skip its source
    if [[ -z $prog ]]; then
        # Words that start a command, or prefix one: the program is the first other word.
        [[ $w == [A-Za-z_][A-Za-z0-9_]#=* ]] && continue
        [[ $w == (if|then|else|elif|fi|while|until|do|done|for|in|case|esac|select|function|time|\!|\{|\}|\(|\)|\[\[|\]\]|command|env|nohup) ]] && continue
        prog=${${(Q)w}:t}
        [[ $prog == tee ]] && inplace=1
        continue
    fi
    case $prog in
        (sed|gsed) [[ $w == (-[nrEsuz]#i*|--in-place*) ]] && inplace=1 ;;
        (perl) [[ $w == -[a-zA-Z0-9]#i* && $w != -[MmI]* ]] && inplace=1 ;;
    esac
    [[ $w == -* ]] || files+=($w)
done
flush
(( deny )) || exit 0
jq -n '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
  permissionDecisionReason: "Hard rule 12: change a .rs, .lua or .swift file only with the Edit or Write tool, never sed or perl in place, a redirect or tee. Use Edit (replace_all for a rename)."}}'
exit 0
