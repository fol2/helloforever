#!/bin/sh
# #377: the strip's state events a minute before and during a one-minute frames order at 3 fps
# (the frames must not slow the strip down). Needs a reader with --serve 8787 reading the window.
# usage: frames-check.sh <empty folder for the frames>   (the frames show other players: delete after)
set -e
D=${1:?usage: frames-check.sh <empty folder>}; mkdir -p "$D"
count() { curl -sN -m 60 http://127.0.0.1:8787/events 2>/dev/null | grep -c '"kind": "state"'; }
echo "before: $(count) state events in 60 s"
curl -s -X POST "http://127.0.0.1:8787/frames/start?fps=3&scale=0.5&seconds=60&dir=$D"; echo
sleep 3; curl -s http://127.0.0.1:8787/frames; echo
echo "during: $(count) state events in 60 s"
sleep 3; curl -s http://127.0.0.1:8787/frames; echo
echo "frames: $(ls "$D" | grep -c '\.jpg$') jpg, $(ls -a "$D" | grep -c part) part"
