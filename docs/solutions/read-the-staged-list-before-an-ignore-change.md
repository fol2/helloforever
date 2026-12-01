# Read the staged list before a commit that changes an ignore file

Moved from `LESSONS.md` on 2026-12-01, when the live log passed fifteen entries.

- Cause: in #210 a change removed two lines of `reader/.gitignore`. Those lines ignored rust-anything's recorded cases (11 MB). The next `git add -A` staged 1,853 files, 1,813 of them generated cases. The commit was seen and undone before the push.
- Fix: #210 (the generated folder deleted, the commit made again)
- Done right: when a change removes an ignore line, delete only what is confirmed disposable output, or stage the intended paths by name. Read `git diff --cached --stat` before the commit. Stop when the count does not fit the change.
- Seen: 1× (2026-11-20)
