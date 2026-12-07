#!/bin/sh
# Read-only: are the add-ons and the reader installed on this Mac the same as main? One line each, GREEN or RED,
# then exit 0 (all GREEN), 1 (any RED) or 2 (the check could not run: nothing it printed before counts).
# Run it on the trading Mac before each trade slot, after each install, and before a Mac takes a new role: a Mac
# behind main shows as a RED line at once, not as a missing result later (LESSONS.md, "Before a machine takes a new
# role"). It compares the files, so a change with no `.toc` bump shows too.
# Usage: installed-vs-main.sh [ADDONS_DIR] [READER_DIR]
#   ADDONS_DIR  default: the game's Interface/AddOns on this Mac
#   READER_DIR  default: the live reader's folder (its VERSION file names the commit it was built from)
#   REF         environment, default origin/main: main as this checkout last fetched it (the line "main" says when)
# It never fetches (GIT_NO_LAZY_FETCH: a partial clone does not fetch a missing object either), never writes
# (`hash-object` without -w), and uses /usr/bin tools only (Homebrew's disk may not answer).
# The add-ons: each top-level folder of REF that holds <folder>/<folder>.toc. In each, every file of REF but `.md`
# must be installed with the same bytes (git blob ids), and every installed file, at any depth and hidden ones too,
# must be one of them; `.DS_Store` (Finder's, never loaded by the game) is left out.
# The reader is RED when REF's reader/ or tools/strip_capture.swift differ from those of the commit in VERSION.
GIT=/usr/bin/git
GIT_NO_LAZY_FETCH=1 GIT_OPTIONAL_LOCKS=0; export GIT_NO_LAZY_FETCH GIT_OPTIONAL_LOCKS
fail() { echo "ERROR $*"; exit 2; }
here=$(cd "$(dirname "$0")" && pwd) || fail "no folder for the script"
repo=$($GIT -C "$here" rev-parse --show-toplevel 2>/dev/null) || fail "not in a checkout"
ref=${REF:-origin/main}
addons=${1:-"/Applications/World of Warcraft/_forever_/Interface/AddOns"}
reader=${2:-"$HOME/Library/Application Support/HelloLink/reader"}
sha=$($GIT -C "$repo" rev-parse --verify -q "$ref^{commit}") || fail "no commit $ref"
[ -d "$addons" ] || fail "no folder $addons"
fetched=$(/usr/bin/stat -f '%Sm' -t '%Y-%m-%d %H:%M' "$repo/.git/FETCH_HEAD" 2>/dev/null || echo unknown)
tmp=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/ivm.XXXXXX") || fail "no temporary folder"
trap '/bin/rm -rf "$tmp"' EXIT
$GIT -C "$repo" ls-tree --name-only "$sha" > "$tmp/top" || fail "cannot list $ref"
: > "$tmp/addons"
while IFS= read -r d; do
    $GIT -C "$repo" ls-tree --name-only "$sha" -- "$d/$d.toc" > "$tmp/toc" || fail "cannot list $d in $ref"
    if [ -s "$tmp/toc" ]; then echo "$d" >> "$tmp/addons"; fi
done < "$tmp/top"
[ -s "$tmp/addons" ] || fail "no add-on folder in $ref"
echo "main $ref = $(echo "$sha" | /usr/bin/cut -c1-7), fetched $fetched"
red=0
while IFS= read -r a; do
    $GIT -C "$repo" show "$sha:$a/$a.toc" > "$tmp/toc" || fail "cannot read $a/$a.toc in $ref"
    want=$(/usr/bin/sed -n 's/^## Version: *//p' "$tmp/toc" | /usr/bin/head -1 | /usr/bin/tr -d '\r')
    if [ ! -d "$addons/$a" ]; then echo "RED $a: not installed (main $want)"; red=1; continue; fi
    have=$(/usr/bin/sed -n 's/^## Version: *//p' "$addons/$a/$a.toc" 2>/dev/null | /usr/bin/head -1 | /usr/bin/tr -d '\r')
    # REF's files: "<blob id> <path in the folder>", `.md` left out
    $GIT -C "$repo" ls-tree -r "$sha" -- "$a/" > "$tmp/tree" || fail "cannot list $a in $ref"
    /usr/bin/awk -F '\t' -v p="$a/" '$2 !~ /\.md$/ { split($1, m, " "); print m[3] " " substr($2, length(p) + 1) }' \
        "$tmp/tree" > "$tmp/want" || fail "cannot read the list of $a"
    [ -s "$tmp/want" ] || fail "no files of $a in $ref"
    diff=""
    while IFS= read -r line; do
        blob=${line%% *}; f=${line#* }
        if [ ! -f "$addons/$a/$f" ]; then diff="$diff -$f"; continue; fi
        h=$($GIT hash-object --no-filters -- "$addons/$a/$f") || fail "cannot hash $a/$f"
        [ "$h" = "$blob" ] || diff="$diff $f"
    done < "$tmp/want"
    (cd "$addons/$a" && /usr/bin/find . \( -type f -o -type l \) ! -name .DS_Store) > "$tmp/have" || fail "cannot list $addons/$a"
    nl=$(/usr/bin/printf '\n_'); nl=${nl%_}
    (cd "$addons/$a" && /usr/bin/find . -name "*$nl*") > "$tmp/odd" || fail "cannot list $addons/$a"
    [ -s "$tmp/odd" ] && diff="$diff +(a file name with a line break)"
    while IFS= read -r f; do
        f=${f#./}
        F="$f" /usr/bin/awk 'BEGIN { f = ENVIRON["F"] } substr($0, index($0, " ") + 1) == f { found = 1 } END { exit !found }' "$tmp/want" ||
            diff="$diff +$f"
    done < "$tmp/have"
    if [ -z "$diff" ]; then echo "GREEN $a $have = main"
    else /usr/bin/printf '%s\n' "RED $a: installed ${have:-no version}, main $want; differs:$diff"; red=1; fi
done < "$tmp/addons"
if [ ! -f "$reader/VERSION" ]; then echo "RED reader: no VERSION in $reader"; red=1
else
    v=$(/usr/bin/head -c 40 "$reader/VERSION")
    short=$(echo "$v" | /usr/bin/cut -c1-7)
    if ! $GIT -C "$repo" cat-file -e "$v^{commit}" 2>/dev/null; then echo "RED reader $short: not in this checkout"; red=1
    else
        $GIT -C "$repo" diff --quiet "$v" "$sha" -- reader tools/strip_capture.swift; s=$?
        case $s in
            0) echo "GREEN reader $short: no reader change on main since" ;;
            1) echo "RED reader $short: its reader files differ from main's"; red=1 ;;
            *) fail "cannot compare the reader $short with $ref" ;;
        esac
    fi
fi
exit $red
