#!/bin/sh
# #377: the strip's state events in the minute before and the minute of a frames order at 3 fps
# (the frames must not slow the strip down). Needs a reader with --serve 8787 reading the window,
# and no frames order running (a start replaces the order before it: docs/STRIP.md, section 10).
# A verdict needs its evidence (exit 2 otherwise): the API's own answers, both counts over a full
# 60 s, the order given to a window stream, and frames written. Every request has a limit.
# usage: frames-check.sh <empty folder, absolute path>   (the frames show other players: delete them after)
D=${1:?usage: frames-check.sh <empty folder, absolute path>}
case $D in /*) ;; *) echo "the folder must be an absolute path" >&2; exit 1 ;; esac
mkdir -p "$D" || exit 1
[ -z "$(ls -A "$D")" ] || { echo "$D is not empty" >&2; exit 1; }
api=http://127.0.0.1:8787
no_order() {
  now=$(curl -fsS -m 5 $api/frames) || { echo "no reader API on :8787" >&2; exit 2; }
  echo "$now" | grep -q '"order": null' || { echo "a frames order runs, or the answer is not as expected: $now" >&2; exit 2; }
}
# the state events of one minute, only when the event stream lasted the whole minute
count() {
  t0=$(date +%s)
  n=$(curl -sN -m 60 $api/events 2>/dev/null | grep -c '"kind": "state"')
  [ $(( $(date +%s) - t0 )) -ge 59 ] || { echo "the event stream ended early: no count" >&2; exit 2; }
  echo "$n"
}
no_order
before=$(count) || exit 2
echo "before: $before state events in 60 s"
no_order   # again, right before the start (ACCEPTED: a start by another program in between is replaced)
started=$(curl -fsS -m 10 -X POST "$api/frames/start?fps=3&scale=0.5&seconds=70&dir=$D") || { echo "the frames order was refused" >&2; exit 2; }
echo "$started" | grep -q '"until"' || { echo "the start's answer holds no order: $started" >&2; exit 2; }
during=$(count) || exit 2
echo "during: $during state events in 60 s"
after=$(curl -fsS -m 5 $api/frames) || exit 2
echo "$after" | grep -q '"streaming": true' || { echo "the order was not given to a window stream: $after" >&2; exit 2; }
jpg=$(ls "$D" | grep -c '\.jpg$')
[ "$jpg" -gt 0 ] || { echo "no frame was written" >&2; exit 2; }
echo "frames: $jpg jpg, $(ls -a "$D" | grep -c part) part; state events before $before, during $during"
