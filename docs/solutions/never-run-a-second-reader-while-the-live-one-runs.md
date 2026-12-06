# Never run a second reader while the live one runs

Moved from `LESSONS.md` on 2026-12-05, when the live log passed fifteen entries.

- Cause: on 28 Nov 2026 at about 05:07 a second `hellolink watch` ran for 150 s beside the live reader, to measure how soon a fresh reader gets object 10. Its capture stream broke the live reader's ("the capture stream does not answer (... application connection being interrupted)"): /state said `waiting` for about 3 minutes, a partner session ran `killall replayd` and nearly restarted the reader before a timed job, and the objects went stale.
- Fix: this entry (the measurement itself: object 10 came 8 s after the fresh reader's first frame, all 28 objects within 55 s, with no /reload)
- Done right: measure through the live reader (`:8787/state`, `/events`) or from a `--record` file, never with a second capture while one runs. If a test needs its own reader, ask the session that holds the reader, and stop the live one only with the owner's word.
- Seen: 1× (2026-11-28)
