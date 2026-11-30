#!/bin/sh
# One frame of the game's window, with the installed capture tool and the reader's own rectangle
# arguments, read by `hellolink rows` (#392: the evidence that a 5-pixel band was squeezed).
# Run it ON the machine that runs the game (locally, or as `ssh macbookpro sh -s ... < window-frame.sh`).
# It is one short second capture beside the live reader: tell the session that holds the reader
# first, and never loop it (LESSONS: never a second reader beside the live one).
# usage: window-frame.sh <x> <y> <width> <height> [out.bmp]   (pixels from the window's top-left)
set -e
[ $# -ge 4 ] || { echo "usage: window-frame.sh <x> <y> <width> <height> [out.bmp]" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
tool=$(ls "$HOME"/Library/Caches/HelloLink/strip_capture-* 2>/dev/null | head -1)
reader="$HOME/Library/Application Support/HelloLink/reader/hellolink"
[ -x "$tool" ] || { echo "no built capture tool in ~/Library/Caches/HelloLink" >&2; exit 1; }
out=${5:-$(mktemp -t hf-frame).bmp}
raw=$(mktemp -t hf-frame)
"$tool" --window Wow list
"$tool" --window Wow stream 0 "$1" "$2" "$3" "$4" 2 1 > "$raw" || { echo "no frame (the capture may be refused under load: try again)" >&2; rm -f "$raw"; exit 2; }
perl "${HLC2BMP:-$here/hlc2bmp.pl}" < "$raw" > "$out"; rm -f "$raw"
"$reader" rows "$out" | grep -oE '"(row|square|why|seq|depth)": [^,]*' | tr '\n' ' '; echo
echo "frame: $out"
