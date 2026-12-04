# Check a transform over all the real data, not the newest part

Moved from `LESSONS.md` on 2026-12-04, when the live log passed fifteen entries.

- Cause: on 28 Nov 2026 `replay --pulls` (#362) was checked on the newest 40 of 136 records: every pull looked right. The simulator lane replayed all 136 and got 1,447 pulls; 117 of them, from three older records, were 65,536 s late, after their record had ended. The replay took the first frame's clock as at most 1 s behind the capture; in those records it was 2 s behind, and the rule picked the next cycle. The code assumed "the true time is never before the guess" without measuring a frame's age.
- Fix: #364 (the median of all frames' clocks; a test with a stale first frame, committed first)
- Done right: run a new transform over every real input there is, and check an invariant on each output (here: each pull inside its record's time span). A subset chosen for speed (`ls -t | head -40`) hides the old formats and the rare cases. Before relying on "X is never before Y", measure the gap on the data.
- Seen: 1× (2026-11-28)
