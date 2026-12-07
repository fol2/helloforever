#!/bin/sh
# Read-only: are the add-ons and the reader installed on this Mac the same as main? One line each, GREEN or RED,
# then exit 0 (all GREEN), 1 (any RED) or 2 (the check could not run). For a check at each slot: a Mac behind main
# shows as a RED line at once, not as a missing result later (LESSONS.md, "Before a machine takes a new role").
# Usage: installed-vs-main.sh [ADDONS_DIR] [READER_DIR]
#   ADDONS_DIR  default: the game's Interface/AddOns on this Mac
#   READER_DIR  default: the live reader's folder (its VERSION file names the commit it was built from)
#   REF         environment, default origin/main: main as this checkout last fetched it (the line "main" says when)
# It never fetches (a fetch can wait on a credential helper), never writes, and uses /usr/bin tools only.
# The add-on list: each top-level folder of REF that holds <folder>/<folder>.toc. Files compared: every file of the
# folder in REF but `.md`; a file in the installed folder that REF does not hold is RED too.
# The reader is RED when REF changed reader/ or tools/strip_capture.swift since the commit in VERSION.
GIT=/usr/bin/git
here=$(cd "$(dirname "$0")" && pwd) || exit 2
repo=$($GIT -C "$here" rev-parse --show-toplevel 2>/dev/null) || { echo "ERROR not in a checkout"; exit 2; }
ref=${REF:-origin/main}
addons=${1:-"/Applications/World of Warcraft/_forever_/Interface/AddOns"}
reader=${2:-"$HOME/Library/Application Support/HelloLink/reader"}
sha=$($GIT -C "$repo" rev-parse --verify -q "$ref^{commit}") || { echo "ERROR no commit $ref"; exit 2; }
[ -d "$addons" ] || { echo "ERROR no folder $addons"; exit 2; }
fetched=$(/usr/bin/stat -f '%Sm' -t '%Y-%m-%d %H:%M' "$repo/.git/FETCH_HEAD" 2>/dev/null || echo unknown)
echo "main $ref = $(echo "$sha" | /usr/bin/cut -c1-7), fetched $fetched"
red=0
version() { /usr/bin/sed -n 's/^## Version: *//p' "$1" 2>/dev/null | /usr/bin/head -1 | /usr/bin/tr -d '\r'; }
for a in $($GIT -C "$repo" ls-tree --name-only "$sha" | while read -r d; do
        $GIT -C "$repo" cat-file -e "$sha:$d/$d.toc" 2>/dev/null && echo "$d"; done); do
    want=$($GIT -C "$repo" show "$sha:$a/$a.toc" | /usr/bin/sed -n 's/^## Version: *//p' | /usr/bin/head -1 | /usr/bin/tr -d '\r')
    if [ ! -d "$addons/$a" ]; then echo "RED $a: not installed (main $want)"; red=1; continue; fi
    have=$(version "$addons/$a/$a.toc")
    diff=""
    for f in $($GIT -C "$repo" ls-tree -r --name-only "$sha" -- "$a/" | /usr/bin/grep -v '\.md$'); do
        w=$($GIT -C "$repo" show "$sha:$f" | /usr/bin/shasum -a 256 | /usr/bin/cut -c1-64)
        h=$(/usr/bin/shasum -a 256 "$addons/$f" 2>/dev/null | /usr/bin/cut -c1-64)
        [ "$w" = "$h" ] || diff="$diff ${f#"$a"/}"
    done
    for f in "$addons/$a"/*; do
        n=${f##*/}
        $GIT -C "$repo" cat-file -e "$sha:$a/$n" 2>/dev/null || diff="$diff +$n"
    done
    if [ -z "$diff" ]; then echo "GREEN $a $have = main"
    else echo "RED $a: installed ${have:-no version}, main $want; differs:$diff"; red=1; fi
done
if [ ! -f "$reader/VERSION" ]; then echo "RED reader: no VERSION in $reader"; red=1
else
    v=$(/usr/bin/head -c 40 "$reader/VERSION")
    if ! $GIT -C "$repo" cat-file -e "$v^{commit}" 2>/dev/null; then echo "RED reader $(echo "$v" | /usr/bin/cut -c1-7): not in this checkout"; red=1
    elif $GIT -C "$repo" diff --quiet "$v" "$sha" -- reader tools/strip_capture.swift; then
        echo "GREEN reader $(echo "$v" | /usr/bin/cut -c1-7): no reader change on main since"
    else
        echo "RED reader $(echo "$v" | /usr/bin/cut -c1-7): its reader files differ from main's"; red=1
    fi
fi
exit $red
