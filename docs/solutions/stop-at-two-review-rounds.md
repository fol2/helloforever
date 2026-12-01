# Stop at two review rounds; then judge what is left yourself

Moved from `LESSONS.md` on 2026-12-01, when the live log passed fifteen entries. The rule itself is in `REVIEW.md` (Rounds).

- Cause: #206 had two full rounds and seven check reviews, each REQUEST CHANGES, while REVIEW.md allows two. Every finding was fixed as asked. The later ones were races that need two installs and a reader in the same few milliseconds (a link to the program, a folder named like a kept install, another case of that name), and each fix gave the reviewer a new corner. The owner, 20 Nov 2026: "do not overgate ... please do not blindless accept their review result ... the fix itself is not needed".
- Fix: #206 (lead decision in the PR body), #207 (the accepted races, as notes)
- Done right: after round two, read each finding against a real path on this machine. Fix a P0, or a P1 that can happen in use. For a rare race, make it visible (a warning, an error, no silent drop), write it under "ACCEPTED limits" with a note issue, and merge. Code that only answers a reviewer's corner makes the app heavier.
- Seen: 1× (2026-11-20)
