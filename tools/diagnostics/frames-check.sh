#!/bin/sh
# #377: the strip's state events a minute before and during a one-minute frames order at 3 fps
# (the frames must not slow the strip down). Needs a reader with --serve 8787 reading the window,
# and no frames order running already (a new one would replace it).
# usage: frames-check.sh <empty folder, absolute path>   (the frames show other players: delete them after)
D=${1:?usage: frames-check.sh <empty folder, absolute path>}
case $D in /*) ;; *) echo "the folder must be an absolute path" >&2; exit 1 ;; esac
mkdir -p "$D" || exit 1
[ -z "$(ls -A "$D")" ] || { echo "$D is not empty" >&2; exit 1; }
now=$(curl -fsS -m 5 http://127.0.0.1:8787/frames) || { echo "no reader API on :8787" >&2; exit 2; }
[ "$now" = null ] || { echo "a frames order runs already ($now): not replacing it" >&2; exit 2; }
count() { curl -sN -m 60 http://127.0.0.1:8787/events 2>/dev/null | grep -c '"kind": "state"'; }
echo "before: $(count) state events in 60 s"
curl -fsS -X POST "http://127.0.0.1:8787/frames/start?fps=3&scale=0.5&seconds=60&dir=$D" || { echo "the frames order was refused" >&2; exit 2; }; echo
sleep 3; curl -fsS http://127.0.0.1:8787/frames; echo
echo "during: $(count) state events in 60 s"
sleep 3; curl -fsS http://127.0.0.1:8787/frames; echo
echo "frames: $(ls "$D" | grep -c '\.jpg$') jpg, $(ls -a "$D" | grep -c part) part"
