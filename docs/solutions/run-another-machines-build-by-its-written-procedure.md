# Run another machine's build or install by its written procedure, not from memory

Moved from `LESSONS.md` on 2026-12-08, when the live log passed fifteen entries.

- Cause: on 30 Nov 2026 this lane built reader 8b69962 on the MacBook Pro while its reader ran (to save time in a short install window), and with that machine's default Rust. `docs/code-standards.md` forbids this lane a build there while the reader runs. The procedure it names (`tools/diagnostics/README.md`) sets `RUSTUP_TOOLCHAIN=1.98.1`. The first build failed on Rust 1.88. The companion's session had agreed to the early build and set its times, but the rule was not read first; the review of #413 found it.
- Fix: #413 (the install record states the departure and the failed build)
- Done right: before any build, install or suite on another machine, read its section in `docs/code-standards.md` and run the procedure it names step by step. On the MacBook Pro a reader install is the written procedure of `docs/handoff.md` (`build-reader-mbp.sh`, then `install-reader.sh mbp --prebuilt`), never the diagnostics install build. When a window is short, wait for the next one (on the MacBook Pro the scripts wait by themselves: `docs/handoff.md`, Game or AddOns changes), never a build while the reader runs, and record any agreed departure in the install record.
- Seen: 1× (2026-11-30)
