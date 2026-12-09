# Never wait with `gh pr checks --watch` when a check stays pending by a lead decision

Moved from `LESSONS.md` on 2026-12-09, when the live log passed fifteen entries. The merge gate it names is in `docs/solutions/merge-only-after-reading-the-checks-as-all-pass.md`.

- Cause: on 1 Dec 2026 two background waits (#426, #427) ran `gh pr checks <n> --watch` and then the merge gate. After a lead decision at round 2, `ai-sdlc/review-on-head` stays pending by design, so `--watch` never ended and the merges waited until the lead stopped the waits by hand. A second wait polled the other checks but read them twice, and a check that went back to pending between the two reads made the gate fail once.
- Fix: #426 and #427 merged by hand behind the lead-decision gate
- Done right: when a check stays pending by decision, poll the other checks in one read (`gh pr checks <n> --json name,bucket`, leaving that check out) until none is pending, then run the merge gate on a fresh read, and merge.
- Seen: 2× (2026-12-01)
