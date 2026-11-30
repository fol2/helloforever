#!/bin/sh
# One frame of the game's window, with the capture tool the live reader uses and the reader's own
# rectangle arguments, read by `hellolink rows` (#392: the evidence that a 5-pixel band was squeezed).
# Run it ON the machine that runs the game. For the MacBook Pro, copy both files first:
#   scp tools/diagnostics/window-frame.sh tools/diagnostics/hlc2bmp.pl macbookpro:/tmp/
#   ssh macbookpro sh /tmp/window-frame.sh 0 0 1920 4
# It is one short second capture beside the live reader (each step at most 10 s): tell the session
# that holds the reader first, and never loop it (LESSONS: never a second reader beside the live one).
# usage: window-frame.sh <x> <y> <width> <height> [out.bmp]   (pixels from the window's top-left)
[ $# -ge 4 ] || { echo "usage: window-frame.sh <x> <y> <width> <height> [out.bmp]" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
bound() { perl -e 'alarm 10; exec @ARGV' "$@"; }   # every wait has a limit (rule 10)
# the tool the live reader runs, else the newest one built
tool=$(ps -axww -o args | grep -oE '^[^ ]*/strip_capture-[0-9a-f]+' | head -1)
[ -n "$tool" ] || tool=$(ls -t "$HOME"/Library/Caches/HelloLink/strip_capture-* 2>/dev/null | head -1)
reader="$HOME/Library/Application Support/HelloLink/reader/hellolink"
[ -x "$tool" ] || { echo "no capture tool found" >&2; exit 1; }
if [ -n "$5" ]; then
  # a new file only: never write over one that is there (a record, say)
  [ ! -e "$5" ] || { echo "$5 is there already: give a new file" >&2; exit 1; }
  out=$5
else
  out=$(mktemp -t hf-frame).bmp
fi
raw=$(mktemp -t hf-frame)
bound "$tool" --window Wow list || { echo "the window could not be listed" >&2; rm -f "$raw"; exit 2; }
bound "$tool" --window Wow stream 0 "$1" "$2" "$3" "$4" 2 1 > "$raw" || {
  echo "no frame in 10 s (the capture may be refused under load: try again later)" >&2; rm -f "$raw"; exit 2; }
perl "$here/hlc2bmp.pl" < "$raw" > "$out" || { rm -f "$raw" "$out"; exit 2; }
rm -f "$raw"
read=$(bound "$reader" rows "$out") || { echo "hellolink rows failed" >&2; exit 2; }
echo "$read" | grep -oE '"(row|square|why|seq|depth)": [^,]*' | tr '\n' ' '; echo
echo "frame: $out (delete it after: it shows the game)"
# a verdict needs its evidence: a row read
echo "$read" | grep -q '"row": true' || { echo "no row in the frame" >&2; exit 3; }
