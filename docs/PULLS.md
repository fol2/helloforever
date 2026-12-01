# The record of each pull (format 1)

`hellolink watch --pulls DIR` appends one JSON line for each pull to `DIR/<YYYY-MM-DD>.jsonl`, by
the local date of the pull's start (#361). `hellolink replay RECORD --pulls DIR` builds the same
lines from a `--record` file. The reader builds the line from what it reads on the strip
(`docs/STRIP.md`): the fast block and the level squares of each frame, object 10 (the character)
and object 24 (the units). The addons save nothing for it.

The files hold the character's state. Keep them out of this repository.

## When a pull starts and ends

- A pull starts at the first frame whose state flags have the in-combat bit (128), and ends at
  the first frame whose flags do not. A frame whose state group is unknown neither starts nor ends
  a pull.
- `t0` and `t1` are Unix seconds, two decimals: the reader's clock when it read those frames.
  Under `replay`, the run's times are set by the first frame's `clock` (the client's `time()`
  modulo 65536), so they are within one second of the client's time when the reader waited less
  than 18 hours for its first capture.
- To join a line to a HelloForever fight record (`docs/SCHEMA.md`, the `pull` block): the line
  whose `t0` is within 2 s of `pull.t0` (whole seconds, `PLAYER_REGEN_DISABLED`).
- `t1` is `null` when the end was not seen: the reader stopped, or read no frame for 120 s.
- With no reader running there is no line. The fight record and the client's combat log stay.

## The line

```json
{"v": 1, "reader": "<build>", "char": "<GUID>", "t0": 1794516378.42, "t1": 1794516401.9,
 "samples": [[dt, map, x, y, facing, flags, hp, pw, petHp, tgtHp, thrP, thrPet, cast], ...],
 "units": [{"i": 1, "id": 740, "g": null, "lvl": 35, "cls": "normal", "seen": 5, "last": 15,
            "dead": 15, "thr": [[5, 3], [15, 2]], "thrPet": [], "tgt": [[5, "player"], [15, "pet"]]}],
 "near": [[5, 1], [15, 0]], "gaps": [[9, 35]], "gclash": false,
 "acts": [[-6, 1, "spell", 133], [12, 61, "macro", null]], "errs": [[13, 50]], "lost": []}
```

Every `dt` is tenths of a second from `t0`, a whole number. `null` is unknown, never 0. A reader
of this format ignores keys it does not know.

- `v`: 1, this format.
- `reader`: the build that wrote the line (`hellolink built-from`).
- `char`: object 10's `guid`, `Player-<server id>-<hex>`; `null` until the reader got object 10
  in this strip session (a reload or another character starts a new one).
- `samples`: at most 5 a second, from the frames (16 to 27 a second):
  - `map`, `x`, `y`, `facing`: the fast block's position group. `x` and `y` are the map
    fraction times 65535; `facing` is 0 to 255, 0 north, counter-clockwise.
  - `flags`: the fast block's state flags (in combat 128, dead 64, mounted 32, indoors 512,
    swimming 1024, flying 2048, and the rest of `docs/STRIP.md`, section 5).
  - `hp`, `pw`, `petHp`, `tgtHp`: the level squares, per cent, 0 to 100 (steps of 1/127):
    the player's health and power, the pet's health, the target's health.
  - `thrP`, `thrPet`: the fast block's threat group: the player's and the pet's threat on the
    target, per cent; 0 for a unit not on the target's list.
  - `cast`: the spell the player casts or channels (the cast group), else `null`. Instant spells
    are not here: take them from the combat log.
  - Speed is not given (the client keeps `GetUnitSpeed` secret in combat): work it out from the
    positions.
- `units`: each hostile nameplate (it can be attacked) seen in combat during the pull, in the
  order first seen. Object 24 comes about twice a second, so these times are that fine.
  - `i`: its index in this pull, from 1.
  - `id`: the creature's npc id (`null` for a player or a player's pet).
  - `g`: a 16-bit check over the unit's GUID (`docs/STRIP.md`, section 6), sent since HelloLink
    2.8.0 (#372); `null` from an older addon. Two creatures of one kind with different `g` are two
    units, with no clash. The GUID is the client's `UnitGUID` text, which on this client is not the
    combat log's GUID for a creature (`docs/PLATES.md`, `g`). So `g` does not join a pull's unit to
    the log: its `id` and the time give only candidates, and with more than one creature of that
    `id` in the log at that time the unit stays unmatched.
  - `lvl`, `cls`: its level (-1 for a hidden one) and classification when first seen.
  - `seen`, `last`: when it was first and last seen. It counts as seen at each frame while it is
    in the newest object 24 and the reader does not call that object stale. `dead`: when it was
    first seen dead, or `null`. A living nameplate of the same creature after a dead one is a
    new unit.
  - `thr`: `[dt, situation]` at each change, `UnitThreatSituation("player", unit)`, 0 to 3.
  - `thrPet`: the same for the pet, `UnitThreatSituation("pet", unit)`, sent since HelloLink 2.8.0;
    `null` at a change when it cannot be read (no pet, or a secret answer); `[]` from an older addon.
  - `tgt`: `[dt, target]` at each change: `"player"`, `"pet"`, `"other"`, or `null` for none.
  - No health: the client keeps every unit's health secret. Take a creature's health from the
    combat log's advanced fields.
- `near`: `[dt, n]` at each change: hostile nameplates not dead and not in combat (a risk of a
  further pull).
- `gaps`: `[dt0, dt1]` for each stretch of more than 1.5 s with no frame inside the pull.
- `gclash`: `true` when two nameplates of the pull could not be told apart surely: the same
  creature with no `g` at once (the reader then tells them apart by their place in the client's
  list, which can change), a unit with no `g` gone from the list and back (the same creature, or
  another of its kind), or the same `g`. Units of such a pull may be mixed up.
- `acts` (#406, `docs/specs/406.md`; readers of 1 Dec 2026 on): `[dt, slot, type, id]` for each action used from an
  action bar (a call of `UseAction`), in order. `type` is `"spell"`, `"item"` or `"macro"`; `id` a spell's or an
  item's id, for a macro its spell. `null` each when not known: a macro whose spell is not readable gives
  `"macro"` and `null`, never the macro's index. An action used another way (`/cast` in a chat line, a spell
  button) is not in it. `[]` from a HelloLink before 0.21.0.3: the line cannot tell that from no action used (the
  install record, `plan/README.md`, says which HelloLink ran).
- `errs`: `[dt, error]` for each UI error, in order; `error` the client's number. Nothing links an error to an
  action.
- `lost`: `[dt, count]` for each place where `count` events of the ring were not said; `acts` and `errs` can
  miss some up to that `dt`. Not every loss is seen (a new strip session, a reader start): a `gaps` entry marks
  the other places to distrust.
- In `acts`, `errs` and `lost`, `dt` is when the reader saw the event, not when it happened: late by up to one
  dwell (0.1 s by default), more after a wait. The 3 s before `t0` go in too, with a negative `dt` (the opening
  press comes before the in-combat flag). The events of the frame that ends the pull are its own, at `t1`.

## Size

About 240 bytes a second in combat (537 pulls of 20 to 28 Nov 2026, rebuilt from records): about 7
KB for a 30-second pull.

A line that does not parse is a write that failed part way: skip it. The next line starts on a
line of its own.

## Changes to this format

A new key may come in any version. A change to the meaning of a key makes `v` 2.
