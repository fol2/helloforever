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

## What `record` holds

`record` is the record that HelloForever stores in `fightLog`, the same object as the SavedVariables export: field
for field, `docs/SCHEMA.md` (Fight ID, Fight context, Pull stats) and `HelloForever/Fights.lua` (`newRecord`). The
example line above shows only a few fields. A reader asks most often for these:

| Asked for | Field in `record` |
|---|---|
| The revision to use | Of all the lines of one `key`, the one with the highest `rev`. Each revision is the whole record, not a change to an earlier one. A later revision can still come while the client lists the session (a fight that grows, a read again); no field marks a record as final. |
| `v` | The fight log's encoding version (`FL_VERSION`, 4: JSON, Deflate, Base64), the same in `fightLog` and on the strip. The data version is `schemaVersion` (6), set with `addonVersion`, `gameBuild` and `installId` on every record that HelloForever stores. The test record of `/hello fights test big` (`test = "big"`) is not stored and has none of them. |
| `sid` | The client's damage-meter session id (`C_DamageMeter`). The client may use it again, for example after a meter reset: the `key` is unique, `sid` is not. |
| Start, stop, duration | `start` and `stop`: Unix seconds from the game's `time()`. `startApprox` is `true` when the start is an estimate. `dur`: the meter's `durationSeconds`. `pull.t0` and `pull.t1`: Unix seconds of the start and end of combat. |
| The player's level | `pull.start.level` and `pull.stop.level` (at the start and end of combat); `lvl` (at the read) |
| The target | `pull.target`: `name`, `level`, `classification`, `creatureType` of the target when combat started; no creature id |
| Creature ids, damage to each | `types.EnemyDamageTaken.combatSources[]`: the source rows the meter gives for that type in this session (one row per enemy is not proved), each with its `sourceCreatureID`, `sourceGUID`, `name` and `totalAmount` (the damage it took). |
| Pull size | Absent. The rows above are the enemies of one meter session; a session can span more than one pull, and one pull can give more than one session (`docs/SCHEMA.md`, Pull stats), so their count is not the pull size. |
| A group flag | Absent |
| Damage by attacker and spell | `types.DamageDone.combatSources[]` (one row a source, `isLocalPlayer` on the player's own row), and `types.DamageDone.bySource[i]` with that row's `combatSpells[]` (`spellID`, `totalAmount`, and so on). The addon copies the fields the client gives. The addon leaves out `specIconID` when it is secret and counts it in `skipped`; any other secret value makes the addon wait and read again. A type whose read failed is `{err = ...}` or `{none = true}`. `bySource[i]` is the source's table, `{err = ...}` when its call failed, or `false` when it gave nothing; `bySource` is empty when the client has no source call. In which row the pet's damage comes is not stated here: read it on a live record. |
| Damage taken | `types.DamageTaken`: the same shape (totals per source, and its spells by `bySource`). A split by creature is not a field of its own. |
| Casts by spell | `pull.casts` (the player) and `pull.petCasts` (the pet): spell id (a string) to count, successful casts only. `pull.castsDropped`: casts of further spells, past 40 different spells, not counted by spell. `spellNames`: spell id to name. |
| Health and mana at most | `pull.start` and `pull.stop`: `hpMax`, `mpMax` (the primary power: mana for a hunter), `petHpMax`. The pet's power is absent. |
| Build | `context.gear`, `context.talents`, `context.pet`: hashes (`g-`, `t-`, `p-` and 8 hex). What each hash stands for (the slots, the talents, the pet's summary) is in the saved data (`contextBlobs`) and in `builds.jsonl` (below), never on the strip. |
| Stats and auras before the pull (HelloForever 0.24.0) | `context.sheet` and `context.auras`: hashes (`s-`, `a-` and 8 hex), with `sheetAt` and `aurasAt`, the Unix second of each read. `context.pending`: a change may not have been read yet. `context.sheetLate`, `context.aurasLate`: a read from after the start, not the pre-pull state. The sheet's hash is that of object 34's text without `at` and `ms`, so a kept version of object 34 can be found by it. The auras' text is in the saved data only. All of these keys are absent where they alone would make the record too large for the strip (`docs/specs/449.md`, Size). `docs/SCHEMA.md`, Fight context. |
| The pet's kind and level | Absent from the record. The saved snapshot has them (`snapshot.pet`). |

In `pull`, `spellNames`, `context` and `types`, any field can be absent: absent means not known, never zero (`docs/SCHEMA.md`, Pull stats). A fight record always has `key`, `rev`, `v`, `sid` and `start`. A gap record (a session never read; `gap` says why: `vanished` from the client's list, or `reset` of the meter) has no `rev` and no `types`, and may have no `start` (the key then holds the time it was noted); the test record has no `sid`. `record.char` is the
saved data's key, `<name>-<realm>`; `combatSources[].name` and `recaps` can hold names of other players. Key a
character by the line's `char`, the GUID.

## The day files are the truth

The day files are the one source of truth; `DIR/index.jsonl` is derived from them. At its start the writer reads
every day file of `DIR` (`YYYY-MM-DD.jsonl`) whole: each key's highest `rev`, and each file's line count. A record is
written only when its `rev` is higher than that key's highest, and this set in memory is the only check: no write
reads a day file. Each day line's `(key, rev)` that the index lacks is then appended to the index. So no `(key, rev)`
is written twice, whatever happened to the index. A folder or day file that cannot be read is said on stderr, and
nothing is written until a read works (tried again each 5 s, with or without a new record). A folder that does not
exist yet holds no file.

For each record, in this order: its day line, then the set in memory, then `{"key":"...","rev":N}` in
`DIR/index.jsonl`. Index lines are appended one at a time, and each one written is kept, so a try again writes
only the lines still missing. After an index append fails, the index is read again before the next try, so a line
written whole whose newline failed counts as written (the next append puts the newline first). An index that cannot
be read is no empty index: no index line is appended until it reads. An index line that fails waits; it is tried again at the next record or 5 s later. It never holds a
record back or drops one.

All file work runs on one writer thread. The capture loop only hands a record over, and never waits for a file.

## The `fight` event

After each line, the reader says and tells (`--serve`'s `/events`) one event:

```json
{"kind":"fight","key":"hf1-...","rev":2,"char":"Player-0000-00000000","file":"DIR/2026-12-14.jsonl","line":7}
```

`line` is the line's number in `file`, from 1. The line is in the file before the event comes: the writer thread
sends the event right after its day line, before its index line, and the capture loop says it at its next turn (at the reader's end, after the
writer has written what was handed to it). Object 30 is never an `object` or `stale-object` event and is not in
`/state`.

## The build records: `builds.jsonl`

A fight names its gear, talents, pet, sheet and auras by hash. The strip never carries what a hash stands for, and the add-on keeps only
the latest 200 of each kind. With `--addons` too, the reader copies each of them to `DIR/builds.jsonl`, append-only, with no limit:

```json
{"t":1798800000.12,"char":"Player-1-0000ABCD","id":"g-1a2b3c4d","kind":"gear","used":1798799000,"data":{"head":"..."}}
```

- `t`: the Unix time of the write. `char`: the GUID, `null` when the saved data has none. `used`: the add-on's time of last use at the
  write; it is not updated. The order of the keys is not fixed.
- `id`, `kind`, `data`: as in `contextBlobs` (`docs/SCHEMA.md`). A Lua table whose keys are 1 to n is a list, any other an object with text
  keys. A record with no `data` is not written.
- Each `(char, id)` has one line, also after a restart of the reader: the file is read at the first write. The same `id` has the same hashed
  content for every character.
- **When.** The client writes its saved file at a logout or a `/reload`. The reader looks at the dates of `HelloForever.lua` and its `.bak`
  of each account each 5 s, and at its start. So a fight's `id` can come before its line.
- A file that cannot be read or written is said once on stderr. A write is tried again each 5 s, a saved file cut short when it changes.

## Failures

- A day line that fails (a full disk, a folder that is a file) is tried again each 5 s, and the writer takes no other
  record meanwhile. The first failure of a run of failures is said once on stderr (`--fights DIR: ...`); a line written
  ends the run. After a failure the writer reads the day files again before the next try, so a line that was written
  whole is not written twice; when the failed record's line is then its day file's last line (only its newline
  failed), it counts as written, with its event and its index line. A line written
  in part stays as a broken line, and the record is written whole on the next line. The line's `t` stays the frame's time; `w` is the time of its own write.
- A day file whose last line lacks its newline gets one before the next line, so a half line stays a line of its own.
- At most 300 records wait for the writer. A record that comes while 300 wait is dropped, counted and said on stderr
  with its key and rev; HelloLink sends each record up to three times (spec 449, 3 A), so a later send can still land,
  and the game's saved data holds it.
- An index line that fails is said once until the index is written again.
- A record the game sent as format 254 (too large for 64 chunks) or 255 (not readable), or whose text is no JSON
  object with a `key` on one line, gets no line. Each is said on stderr and counted (`too large`, `bad`).
- Chunks that join to bytes that do not unpack give the usual `bad-object` event with id 30.
- Without `--fights`, object 30 is dropped: no line and no event.
- At the reader's end the writer writes the records handed to it; at a failure it stops at once. The end waits 5 s
  at most: a writer stuck in a file call is left running, and the records handed to it and not written are counted
  on stderr. With no reader
  running there is no line; the game's saved data keeps the record.

## Not done

`hellolink replay RECORD --fights DIR` (plan 449, step (c), left out).
