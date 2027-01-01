# Never tell a build tool its inputs are older than they are; measure a cache shortcut before keeping it
- Cause: CI dated the reader's sources to 2000 after an exact cache hit, so cargo would reuse the cached build. On 2 Dec 2026 the same cache key gave one pass and two fails (`trade::owned` not found) with identical `.rs` files, on #467 and #462: cargo trusted a build that did not match the sources. Those runs showed no clear speed gain from the shortcut: the tests step took 61 and 68 s after it, 64 and 66 s after a partial hit that rebuilds the workspace's crates.
- Fix: #468 (the sources dated now after the restore, `.github/workflows/ci.yml`)
- Done right: let the build tool see the real dates and decide; cache the dependencies, not trust in a workspace build. Before keeping a speed-up, measure it against the plain way on CI, and drop it when it saves under a few seconds.
- Seen: 1× (2026-12-02)
