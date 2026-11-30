# Check an encoder against bytes written by hand, not against its own decoder

Moved from `LESSONS.md` on 2026-11-30, when the live log passed fifteen entries (#397's lesson).

- Cause: the format-1 codec packed `session, seq, dwell` where the spec has `session, dwell, seq`. Every test packed and unpacked with the same code, so both sides were wrong the same way and 57 checks passed. The reviewer found it by reading the spec's table against the code.
- Fix: #34
- Done right: for each format, at least one frame whose bytes are written out by hand from the spec's table, and one committed vector (`tests/vectors/`) that a second implementation reads. A round trip proves only that the two halves agree with each other.
- Seen: 1× (2026-11-13)

