# Count a mutation as red only when its test fails at the check it aims at

Moved from `LESSONS.md` on 2026-12-01, when the live log passed fifteen entries (#419).

- Cause: in #206 the install tests installed from this repository's commit. Any mutation of `src/` changed the program's build digest, so the first install was refused and the test failed at its first line, whatever the mutation was. Several red runs of rounds 0 to 4 were that refusal, not the check they named; two "red" mutations did not even build. The review found the same blindness from the other side: a shell's `; :` made a test's exit-code check always pass.
- Fix: #206 (the tests install from a copy of the working tree; `mut3b-final` in the PR)
- Again on 20 Nov 2026 (#206): a mutation that panicked mid-test left its `sleep 60` runner in the test's folder, and the next eleven mutations went red at their first install ("runs from"), not at their own checks. Each runner is now a guard that stops its process group on drop, a panic included.
- Done right: read where each red run failed: the line must be the assertion the mutation targets, and the run must have built. A mutation script reports "did not build" and "timed out" apart from "red", and prints the failing file:line. A test whose first step depends on the code being unchanged (a digest, a commit, a cache) cannot judge a mutation. A test that starts processes stops them on drop, so a red run leaves nothing for the next one.
- Seen: 2× (2026-11-19, 2026-11-20)
