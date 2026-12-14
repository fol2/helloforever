# The record of each fight (`--fights`)

`hellolink watch --fights DIR` appends one JSON line to `DIR/<YYYY-MM-DD>.jsonl` for each new revision of a fight
record that the strip sends as object 30 (#449; `docs/specs/449.md`, `docs/plans/449.md` sections 2.3 and 4). The
day is the local date of the frame that made the record whole. HelloForever stores the record (`docs/SCHEMA.md`,
`fightLog`) and puts it in its outbox; HelloLink sends it on the strip, up to 64 chunks (`docs/STRIP.md`, section 6,
row 30). The reader writes each `(key, rev)` once, and only a `rev` higher than every `rev` of that key it wrote.

The files hold the character's fights. Keep them out of this repository.

## The line

Keys in this order:

```json
{"t":1797260031.42,"w":1797260031.58,"char":"Player-0000-00000000","key":"hf1-7f3a9c21-1797260000-12-1","rev":2,"record":{"v":4,"key":"hf1-7f3a9c21-1797260000-12-1","rev":2,"sid":12,"name":"Defias Thug","dur":29,"char":"FakeHunter-TestRealm"}}
```

| Key | Value |
|---|---|
| `t` | Unix seconds, two decimals: the reader's clock at the frame that made the record whole. It names the day file. |
| `w` | Unix seconds, two decimals: when the line was written. Equal to `t`, or later after a failed write (below). |
| `char` | object 10's `guid` in this strip session (`docs/STRIP.md`, section 6), `null` until the reader has it. A new strip session sets it to `null` again, as `--pulls` does. |
| `key` | the record's `key`. |
| `rev` | the record's `rev`; 1 for a record with no `rev` (a gap record, `record.gap` set). |
| `record` | the record's JSON text as the strip gave it, not parsed and written again, so its SHA-256 equals the one the game prints (`/hello fights test on`). |

`DIR/index.jsonl` gets `{"key":"...","rev":N}` after each line. At its start the reader reads the index whole (each
key's highest `rev`; a line that does not parse is skipped). When the last line of the newest day file is not in the
index (the index write failed), the reader appends its index line first.

## The `fight` event

After each line, the reader says and tells (`--serve`'s `/events`) one event:

```json
{"kind":"fight","key":"hf1-...","rev":2,"char":"Player-0000-00000000","file":"DIR/2026-12-14.jsonl","line":7}
```

`line` is the line's number in `file`, from 1. The line is in the file before the event comes. Object 30 is never an
`object` or `stale-object` event and is not in `/state`.

## Failures

- A write that fails (no folder, a full disk, a file that is a folder) is tried again each 5 s, oldest first, from
  the reader's next turn. The first failure of a run of failures is said once on stderr (`--fights DIR: ...`); a write
  that works ends the run. The line's `t` stays the frame's time; `w` is the time of the write that worked.
- A failed write can leave the record's line in the day file without its index line, or without its newline. The next
  try reads the day file: when its last line is already this `(key, rev)`, it counts as written (a newline is added if
  it lacks one) and only the index line is appended. A day file that ends in half a line of another record gets a
  newline first, so the new line is a line of its own.
- At most 300 records wait for a write. A 301st drops the oldest that waits, said on stderr with its key and rev; the
  game's saved data still holds it.
- A record the game sent as format 254 (too large for 64 chunks) or 255 (not readable), or whose text is no JSON
  object with a `key` on one line, gets no line. Each is said on stderr and counted (`too large`, `bad`).
- Chunks that join to bytes that do not unpack give the usual `bad-object` event with id 30.
- Without `--fights`, object 30 is dropped: no line and no event.
- With no reader running there is no line. HelloLink sends each record up to three times (spec 449, 3 A); the
  game's saved data keeps it.

## Not done

`hellolink replay RECORD --fights DIR` (plan 449, step (c), left out).
