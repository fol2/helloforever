# Keep a handover to what the next work needs; a tool states only what its input proves

Moved from `LESSONS.md` on 2026-12-05, when the live log passed fifteen entries.

- Cause: on 30 Nov 2026 the handover PR #397 set out to keep every past measurement as a reusable tool. It took four redesigns under the owner's rule (two `REQUEST CHANGES` rounds mean a design issue): first, tools that stated success or RED with no positive evidence; second, unattended shell tools on live systems (races, timeouts, quoting); third, a span-health tool whose claims a record cannot prove (send boundaries, time anchors, stale spans past the captures, `secret` objects); fourth, one-off measurements of a closed issue kept as tools. Each fix opened a new corner.
- Fix: #397 (tools print facts; live actions are procedures by hand; past measurements stay on their issue; the span-health tool removed). Its requirements are recorded for a design of its own in #398 (open).
- Done right: a handover documents; a tool joins the repository in its own PR when a task needs it. A tool prints what its input shows (a decoded seq, a dropped chunk with the decoder's reason) and leaves judgements to the program that owns them (the reader's own replayed events). Anything that acts on a live system is a procedure a session runs step by step, reading each answer.
- Seen: 1× (2026-11-30)
