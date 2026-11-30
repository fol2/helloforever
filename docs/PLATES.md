# The record of the hostile nameplates (format 1)

`hellolink watch --plates DIR` appends a JSON line to `DIR/<YYYY-MM-DD>.jsonl`, by the local date
of the line's `t`, each time the hostile nameplates change (#378). `hellolink replay RECORD
--plates DIR` builds the same lines from a `--record` file. The reader builds each line from what
it reads on the strip (`docs/STRIP.md`): object 24 (the units), the fast block of the last frame and
object 10 (the character). The addons save nothing for it.

It is for the combat simulator: how near a creature must be before it joins a fight, by level gap.
The pull record (`docs/PULLS.md`) sees only the creatures inside a pull; this one also sees those
that stay out.

The files hold the character's state. Keep them out of this repository.

## When a line comes

- At each object 24 whose hostile plates (below, sorted) differ from the last line's: a plate came
  or went, or a plate's level, classification, flags or band changed. The first object 24 of a run
  always gives a line, an empty list included.
- The same plates in another order give no line. A change of `me` or `char` alone gives no line.
- An object 24 with no content (secret, too large or unreadable) is unknown: no line, and the last
  list stays.
- Object 24 comes about twice a second when it changes, so a line is that fine.
- `replay` starts each run of the record afresh, as each run was a reader of its own.

## The line

```json
{"v": 1, "t": 1795930000.42, "char": "Player-…", "me": [map, x, y, facing, flags],
 "bands": null, "plates": [[g, npc, level, class, flags, band], ...]}
```

`null` is unknown, never 0. A reader of this format ignores keys it does not know, and takes the
keys in any order (the reader writes them in its JSON library's order).

- `v`: 1, this format.
- `t`: Unix seconds, two decimals: the reader's clock when it read the object 24. Under `replay`,
  each run is timed by its frames' `clock` as the pulls are (`docs/PULLS.md`).
- `char`: object 10's `guid`, `Player-<server id>-<hex>`; `null` until the reader got object 10
  in this strip session (a reload or another character starts a new one).
- `me`: the last frame's fast block: its position group (`map`, `x`, `y`, `facing`, in the units of
  the pull samples: `x` and `y` the map fraction times 65535, `facing` 0 to 255, 0 north,
  counter-clockwise) and its state flags (`docs/STRIP.md`, section 5; `null` when the state group
  is unknown). `null` before the first frame, or while the position group is unknown.
- `bands`: the band edges in yards; `null` in format 1, while no range check is proven (#375's
  probe decides).
- `plates`: each nameplate unit of object 24 that is hostile (flag 4, can attack), not dead (flag
  1), and a creature (`who` is `C:<npcid>:<hash>`; a player or a player's pet is left out):
  - `g`: a 16-bit check over the unit's GUID (`docs/STRIP.md`), sent since HelloLink 2.8.0;
    `null` from an older addon (object formats 2 and 3, units of 9 values). The GUID is the
    client's `UnitGUID` text. On this client that text is not the combat log's GUID for a creature
    (seen 30 Nov 2026: one creature at one moment had another server part, zone uid and spawn part
    to `UnitGUID` than in the log, and the plate's `g` equals the check of the `UnitGUID` text; the
    simulator session found no plate's `g` among the log's GUIDs over that play). So `g` tells
    creatures apart within these records but does not join them to the log. `npc` and the time
    give only candidates in the log: when more than one creature of that `npc` is in the log at
    that time, leave the plate unmatched.
  - `npc`: the creature id.
  - `level`: its level (-1 for a hidden one).
  - `class`: its classification text (`normal`, `elite`, `rare`, ...).
  - `flags`: object 24's flags (dead 1, in combat 2, can attack 4, and the rest of
    `docs/specs/213.md`).
  - `band`: `null` in format 1.

The client shows a nameplate only within its nameplate distance, the cvar `nameplateMaxDistance`: `"41"` (yards) in the six per-character `config-cache.wtf` files of this machine's install on 29 Nov 2026 (the top `Config.wtf` and the two account files do not set it). So a plate's first line bounds its distance at the moment the client read the units for object 24: within the cvar's distance then (41 yd), until the bands exist. Between that read and the line's `t` the player or the creature may move. A cvar the owner changes moves the bound, and the line does not carry it.
  - Sorted by `g` (`null` first), then `npc`, then the other fields, so that the client's order of
    the plates never shows.

## Size

Over the 156 records of 20 to 29 Nov 2026 (`replay --plates`): 16,004 lines with 19,085 plates.

A line that does not parse is a write that failed part way: skip it. The next line starts on a
line of its own.

- `watch --plates`: a failed write is said once on stderr and the reader goes on.
- `replay --plates`: a failed write stops the replay with exit 1, as `--pulls`.

## Changes to this format

A new key may come in any version. A change to the meaning of a key makes `v` 2.
