#!/bin/zsh
# PreToolUse hook for Bash: hard rule 12 (docs/code-standards.md). Denies a command that writes a
# code file (.rs, .lua, .swift) by sed or perl in place, an output redirect or tee; those files
# change only with the Edit or Write tool. Reading them (sed -n, grep, cat) stays allowed. Needs jq.
#
# This hook is a reminder, not the control, like spend-gate.sh: it catches the usual slips (two
# builders broke the rule on 13 Dec 2026 despite their briefs), and review is the control. zsh
# splits the command into shell words without comments (${(Z+C+)...}), so quoted text stays one
# word. It walks $(...), <(...) and >(...) too. Not seen: a write inside `sh -c "..."`, eval, a
# script, backticks or a heredoc's body (a body is split as words, so it can give a false deny).
emulate -L zsh
setopt extendedglob
cmd=$(jq -r '.tool_input.command // empty' 2>/dev/null) || exit 0
[[ -n $cmd ]] || exit 0
deny=0
code() { [[ ${(Q)1} == *.(rs|lua|swift) ]] }
subs() {   # subs <word>: walks each $( ), <( ) and >( ) inside the word (a target, an assignment, quotes)
    # A substitution starts only outside single quotes (<( and >( outside double quotes too); its
    # parentheses count only outside the quotes inside it.
    local s=$1 inner c
    local -i p q depth sq dq isq idq
    for (( p = 1; p < $#s; p++ )); do
        c=$s[p]
        if [[ $c == '\' ]] && (( ! sq )); then (( p++ )); continue; fi   # an escaped character is text
        if [[ $c == "'" ]] && (( ! dq )); then (( sq = ! sq )); continue; fi
        if [[ $c == '"' ]] && (( ! sq )); then (( dq = ! dq )); continue; fi
        (( sq )) && continue
        [[ $s[p+1] == '(' ]] || continue
        [[ $c == '$' ]] || { [[ $c == [\<\>] ]] && (( ! dq )); } || continue
        depth=0 isq=0 idq=0
        for (( q = p + 1; q <= $#s; q++ )); do
            c=$s[q]
            if [[ $c == '\' ]] && (( ! isq )); then (( q++ )); continue; fi
            if [[ $c == "'" ]] && (( ! idq )); then (( isq = ! isq )); continue; fi
            if [[ $c == '"' ]] && (( ! isq )); then (( idq = ! idq )); continue; fi
            (( isq || idq )) && continue
            [[ $c == '(' ]] && (( depth++ ))
            [[ $c == ')' ]] && (( --depth == 0 )) && break
        done
        inner=$s[p+2,q-1]
        walk "$inner"
        p=$q
    done
}
walk() {   # walk <text>: sets deny=1 when the text writes a code file
    local -a words files
    local w prog= inplace=0 prefix=0 cond=0 f
    local -i i
    words=(${(Z+C+)1})
    for (( i = 1; i <= $#words + 1; i++ )); do
        w=${words[i]-;}
        if [[ $w == (\||\|\||\&\&|\;|\&|\|\&|\;\;|\(|\)|\{|\}) ]]; then   # end of one command
            if (( inplace )); then for f in $files; do code $f && deny=1; done; fi
            prog= inplace=0 prefix=0 files=()
            continue
        fi
        [[ $w == *[\$\<\>]\(* ]] && subs "$w"   # substitutions: their own commands
        if [[ $w == '[[' ]]; then cond=1; continue; fi
        if [[ $w == ']]' ]]; then cond=0; continue; fi
        # Redirects by their characters, in any order (zsh splits Bash's `&>>` as `>>&`, `2>&1` as
        # `2>&` `1`); inside [[ ]] a `>` compares strings.
        if (( ! cond )) && [[ $w == [0-9\&\|\>]## && $w == *\>* ]]; then   # output: its target
            code "$words[i+1]" && deny=1
            subs "$words[i+1]"
            (( i++ )); continue
        fi
        if (( ! cond )) && [[ $w == [0-9\&\<-]## && $w == *\<* ]]; then subs "$words[i+1]"; (( i++ )); continue; fi
        if [[ -z $prog ]]; then   # the program is the first word that does not start or prefix one
            [[ $w == [A-Za-z_][A-Za-z0-9_]#=* ]] && continue
            [[ $w == (if|then|else|elif|fi|while|until|do|done|for|in|case|esac|select|function|\!|\[\[|\]\]) ]] && continue
            if [[ $w == (command|env|nohup|time) ]]; then prefix=1; continue; fi
            (( prefix )) && [[ $w == -* ]] && continue   # a prefix's own options (time -p)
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
}
walk "$cmd"
(( deny )) || exit 0
jq -n '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
  permissionDecisionReason: "Hard rule 12: change a .rs, .lua or .swift file only with the Edit or Write tool, never sed or perl in place, a redirect or tee. Use Edit (replace_all for a rename)."}}'
exit 0
