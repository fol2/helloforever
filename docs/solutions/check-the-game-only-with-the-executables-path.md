# Check whether the game runs only with the executable's path; never `pgrep Wow`

Moved from `LESSONS.md` on 2026-12-09, when the live log passed fifteen entries.

- Cause: on 1 Dec 2026 at 02:19 the new account's first session checked the mini's game with `pgrep -l Wow`, which never matches (the process name is "World of Warcraft", cut to 16 characters), and wrote "no game process" into #419. The game was in fact closed then (the companion's report), so the claim held by luck; the same check was used on 23 Nov 2026 before an install. The local memory had the rule; the check was typed from habit.
- Fix: #419 (the claim now cites the companion's report; the game's start time taken from the right process)
- Done right: run the game check exactly as `docs/STRIP.md` gives it ("No picture while the game is not running"), every step of it. Never `pgrep Wow` or `pgrep -x`.
- Seen: 2× (2026-11-23, 2026-12-01)
