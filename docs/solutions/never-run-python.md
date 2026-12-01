# Never run Python, not even a version check

Moved from `LESSONS.md` on 2026-12-01, when the live log passed fifteen entries. The rule holds: nothing here runs Python, the reviewer included (every review prompt says so).

- Cause: the owner, 20 Nov 2026: "remember we wont go back to python. we are in fully rust". On 20 Nov an agent ran `python3 --version` and made an empty `.py` file; on 21 Nov, in the HelloLink 1.0.0 work, a shell call held `python3 --version >/dev/null` again, a line copied out of habit. Nothing read its output, but the rule is that nothing runs Python.
- Fix: #233 (this entry)
- Done right: before a shell call, read it for `python`, `python3`, `pip` and `.py`. A check uses `jq`, `luajit`, `perl`, `sed` or a Rust tool. Never test for Python's presence either. The rule holds for the reviewer too: in #262 codex ran Python in its own sandbox, so every review prompt says "Never run Python".)
- Seen: 2× (2026-11-20, 2026-11-21)
