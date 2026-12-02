# Track the build that follows a probe, not only the probe

Moved from `LESSONS.md` on 2026-12-02, when the live log passed fifteen entries.

- Cause: format 3's parts C and D put each feature behind a probe (rule 1). `plan/05` got a box for each probe, but the build after it was written nowhere but the spec's prose. On 22 Nov 2026 a summary read only the boxes and said format 3's code was done; lanes in the frame, 9 bits, the fall-back by bits and four records of part D were not built. The owner asked why 9 bits was dropped.
- Fix: #284 (`docs/specs/232.md`, section 11: each unbuilt item, what it waits for, what to build)
- Done right: when a feature waits for a probe, track two items: the probe's game check and the build that follows it, with what it waits for. Before saying a spec is done, read its parts and its plan, not only the open boxes.
- Seen: 1× (2026-11-22)
