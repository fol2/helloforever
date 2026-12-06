# Strip local paths from a reviewer's text before posting it

Moved from `LESSONS.md` on 2026-12-05, when the live log passed fifteen entries.

- Cause: on 30 Nov 2026 two codex reviews of #408 were posted as PR comments with their links as the reviewer wrote them: absolute paths under the local home folder, which name the user. The repository is public. The next review found it.
- Fix: #408 (both comments edited to paths relative to the repository; the edit history keeps the old text)
- Done right: before `gh pr comment` with a reviewer's output, replace the repository's absolute path with nothing (`perl -pi -e 's~/Users/[^/]+/[^ )]*?helloforever/~~g'`) and check `grep -c "/Users/"` is 0. Ask the reviewer for paths relative to the repository too.
- Seen: 1× (2026-11-30)
