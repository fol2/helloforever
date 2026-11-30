#!/bin/sh
# #377: the strip's state events a minute before and during a one-minute frames order at 3 fps
# (the frames must not slow the strip down). Needs a reader with --serve 8787 reading the window,
# and no frames order running (a start replaces the order before it: docs/STRIP.md, section 10).
# A verdict needs its evidence: the API's own answers (exit 2 when one is missing or not as shown).
# usage: frames-check.sh <empty folder, absolute path>   (the frames show other players: delete them after)
D=${1:?usage: frames-check.sh <empty folder, absolute path>}
case $D in /*) ;; *) echo "the folder must be an absolute path" >&2; exit 1 ;; esac
mkdir -p "$D" || exit 1
[ -z "$(ls -A "$D")" ] || { echo "$D is not empty" >&2; exit 1; }
# no order runs: the answer itself says "order": null
no_order() {
  now=$(curl -fsS -m 5 http://127.0.0.1:8787/frames) || { echo "no reader API on :8787" >&2; exit 2; }
  echo "$now" | grep -q '"order": null' || { echo "a frames order runs, or the answer is not as expected: $now" >&2; exit 2; }
}
no_order
count() { curl -sN -m 60 http://127.0.0.1:8787/events 2>/dev/null | grep -c '"kind": "state"'; }
echo "before: $(count) state events in 60 s"
no_order   # again, right before the start (ACCEPTED: a start by another program in between is replaced)
started=$(curl -fsS -X POST "http://127.0.0.1:8787/frames/start?fps=3&scale=0.5&seconds=60&dir=$D") || { echo "the frames order was refused" >&2; exit 2; }
echo "$started" | grep -q '"until"' || { echo "the start's answer holds no order: $started" >&2; exit 2; }
echo "started: $started"
sleep 3; curl -fsS http://127.0.0.1:8787/frames; echo
echo "during: $(count) state events in 60 s"
sleep 3; curl -fsS http://127.0.0.1:8787/frames; echo
echo "frames: $(ls "$D" | grep -c '\.jpg$') jpg, $(ls -a "$D" | grep -c part) part"
