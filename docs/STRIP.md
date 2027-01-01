# The live-state strip: a reader's reference (format 1)

HelloLink draws one row of coloured squares along the top of the game. The row carries the
character's live state. Any program may read it from the screen; this page is what such a
program needs. Why the format is as it is, is in `docs/specs/29.md`. The addon side is
`HelloLink/Strip.lua`; a reference reader is `reader/hellolink/src/strip1.rs` (no I/O) with
`hellolink watch` (`reader/README.md`).

**Status: format 1, read in the game on 13 Nov 2026; the format stands.** A reader followed
it through 34 minutes of play: 18 615 frames, every one with a good check, a new one each
0.106 s (median), at six bits a square except for 12 s (118 frames) switched to three
bits by hand; the reader never asked to fall back. `plan/05-assistant-link.md` (section 5)
has the results and what is still open. A
change to the format changes this page and the vectors in `tests/vectors/` in the same pull
request.

The strip only shows what the addon may read, or what the client colours itself. A reader
only looks. Nothing here presses a key, casts or moves.

## 1. Find the row

Squares are `S` physical pixels on a side: 2 by default, 3 or 4 by setting. The row is `S`
pixels high and starts at the game's top-left corner by default; the player can move it.

1. Look for the **finder**: eight squares whose colours are the digits `4 2 1 7 0 6 3 5`
   (red, green, blue, white, black, yellow, cyan, magenta). A digit is
   `4*red + 2*green + blue`, each channel fully on or off; read a channel as on above half.
2. Take the square's width from the row, not only from the finder: eight squares give it to
   a sixth of a pixel, and the row is hundreds of squares long. The frame check (section 3)
   is the judge. The reference reader lines up the colour changes along the row.
3. Refuse a row whose squares are under 2 pixels in your capture. Format 2
   (`docs/specs/213.md`) draws squares of exactly 1 pixel: read those only when the depth
   square says format 2 (the digit 6 or 3). **Squares of 1 game pixel scaled up** (the reader, 11 Dec 2026): when
   the window has more pixels than the game draws, the window server scales the game's picture up with a
   bilinear filter. On the mini on 11 Dec 2026 the game drew 3840 pixels in a window of 5120 (a 4K display
   set to look like 2560 x 1440), so each square came out 1.33 pixels, and capture pixel `j` was
   `(1 - f) s[k] + f s[k + 1]` of the game's pixels `s`, with `k + f = (j + 0.5) / ratio - 0.5`, edges
   clamped (the finder's first four pixels: `ff0200 60a000 039f60 2020ff`). For a finder whose squares
   measure 1.1 to 2 pixels and whose row gave no frame read as before, the reference reader undoes that filter along the row's top line (each game
   pixel from the capture pixel with its largest share, less its neighbour's share), tries the measured
   ratio and the near fractions with a denominator up to 6, and reads 1 pixel a square. A format 3 frame
   whose fixed part passes but whose chunk fails is not taken at once: a ratio a little off does that
   (the game's width is any whole number, so 5120 / 3842 is a ratio too). Around the first ratio that
   gives a frame, ratios 0.0005 apart, 8 each way, are tried too. The first frame whose chunk
   passes its own check is the read. A frame with no chunk is given only when no ratio tried read a chunk
   there (a ratio a little off can read a chunk's id as 0, "no chunk"; a chunk that fails at such a ratio
   is what it makes of most bytes, and does not count) and when the picture has room after the frame for
   the longest chunk, 263 bytes: next to the edge a chunk may have been cut away. A frame whose chunk failed at every
   ratio tried is the row refused, with the why "a scaled row: the chunk was not read whole at any ratio
   tried" and its bytes as read (the record's `bad`). A hint of a scaled side read straight off the
   capture is taken only with a checked chunk. So no caller gets a part of a frame. The row's place and side come back in capture pixels. Limits: the row on the window's top
   line from its left edge (the default place), one lane; a ratio whose fixed part no tried ratio (the measured side and
   those fractions) reads, which is a ratio more than about 0.004 from each of them, and even some
   nearer (5120 / 3844, 0.0014 from 4/3) is not read that way. **When no row is read so** (1 Jan 2027), the reference
   reader takes the picture's top-left corner, undoes the filter there at each ratio from 1.1 to under 1.995
   that a whole game width gives (the picture's width over it), and looks for the finder only then: in the scaled picture itself the finder can blend into other
   digits (at 1.25, 1.5 and 1.75). The true ratio is one of those. From the lowest whose fixed part passes on, they are judged as
   above, a near fraction first (the Studio: 3840 game pixels in 6720, 1.75). The trade area (`docs/specs/414-strip.md`) is not read in such a capture.
4. Once found, capture only the row's rectangle. Look again when captures stop decoding.
5. On macOS with ScreenCaptureKit (measured 13 Nov 2026):
   - One stream a display at a time. A second stream on a display stops the first one
     ("application connection being interrupted"), and sometimes gets no frame itself. Two
     readers of one display cannot run side by side; streams on different displays can.
   - A stream gives its first frame at once on an idle machine, also of a display where
     nothing moves. Under load it does not: on 15 Nov 2026, with the machine busy (load
     about 11), the first frame came after 4.5 to 10 s. Never wait without a limit either:
     once, 40 minutes into a reader's run, the capture service (`replayd`) gave no frame to
     any program on any display until it was restarted; the cause is not known. The
     reference reader waits 30 s for a first frame (15 s until 23 Dec 2026, when 6 of 987 starts had needed 15 to 20 s, #829), then tries the stream again after a pause
     of 2, 4, 8 and 16 s, then every 30 s, and says `waiting` with the reason meanwhile. It
     never falls back to `screencapture` while it has a capture program (#103; owner, 15 Nov
     2026: "i always wanted streaming not capturing"): a fall-back of whole-display
     screenshots added load and lost the row again and again under load. With no capture program (its build
     failed) it takes screenshots, and tries the program again 30 minutes after the end of each try; once it is there, the
     stream reads the row.
   - Seen on 15 Nov 2026, with the capture service (`replayd`) running for 1 day 16 h: first
     frames took 4 to 11 s, and another tool's screenshots failed. After `killall replayd`
     (macOS starts it again at once), 5 of 6 first frames came in 1.06 to 2.03 s, and 1 of 6
     gave none in 40 s. What made the starts slow is not known. A restart is cheap to try;
     in that run the reference reader took its stream again by itself. After three failed
     starts in a row the reference reader says so on stderr, once a run (#113). Since #770 it
     also restarts the service by itself. It does so after 3 captures in a row that failed: a failed
     stream, also one that stopped right after its first frames, or a look at the game's window with no frame. Two looks in a row
     with no frame are enough (#777): each waits up to 30 s for its frame. A stream ends the count once it has given frames for
     0.5 s: on 31 Dec 2026 each stream gave frames for about 0.1 s and was then interrupted, 21 times in 2 minutes.
     A frame of a look ends only the count of the looks: the window's own stream starts
     only after a look that saw the row. A rectangle that the tool refused and a window that changed its size are not counted. The
     game must run, checked right before the restart. One restart comes for each process of the
     game, and 10 minutes at least lie between two in a run. A refused restart counts as one, and
     changes nothing else. Each is one line on stderr that starts with `capture service: `
     (`restarted`, or `not restarted` with the reason).
   - Stop your stream before your program leaves, and ask a capture process to stop (SIGTERM)
     before you kill it. This is good manners towards the service, not a proven cure.
   - Do not stop a slow start early (#804, measured on 22 Dec 2026). A program killed during its
     start leaves its session in the service: the start still completes, and the session then
     runs with no reader, at about 50 to 60 frames a second, until the service restarts.

A capture can show the row at another scale than the game drew it; in the game the squares
were seen exact to the pixel at a scale of 1.

## 2. The row, in squares from its left edge

| From | Squares | Part |
|---|---|---|
| 0 | 8 | finder |
| 8 | 12 | level squares: four values, three squares each (section 4) |
| 20 | 1 | depth: the digit 4 or 2 |
| 21 | 6 | session: the frame's session number as six two-level digits (18 bits, the top two 0, most significant first) |
| 27 | 64 | palette, only at depth 4 |
| 27, or 91 at depth 4 | to the frame's end | the frame (section 3); black after it |

**Depth 2**: a frame square is a digit, 3 bits.

**Depth 4**: a frame square is one of 64 colours, 6 bits. Colour `i` (0 to 63) has red level
`floor(i / 16)`, green level `floor(i / 4) modulo 4`, blue level `i modulo 4`; a level `k` is
the channel at `k / 3` of full. The palette shows the 64 colours in order. **Read the palette
first** and name each frame square by the palette colour nearest to it (the smallest sum of
squared differences of red, green and blue). Do not compare against fixed levels: a display
moves them (sent 51, 102, 153 came back 38, 90, 146 on one) and lets blue add green.

**Bytes from squares**: the squares' bits, each square most significant bit first, make one
string; cut it into bytes. The last square is filled with 0 bits; ignore them. `01 00 2A` is
the colours 0, 16, 0, 42 at depth 4 and the digits 0, 0, 2, 0, 0, 0, 5, 2 at depth 2. The
same rule holds at 9 bits a square (format 3, section 8): `01 00 2A` is the squares 2, 0, 336
(the bits `000000010 000000000 101010000`, the last three of them fill).

## 3. The frame

Numbers are unsigned, big-endian.

| Bytes | Field | Meaning |
|---|---|---|
| 1 | version | 1. Refuse another. |
| 2 | session | 1 to 65535: one more at every UI load. When it changes in a frame that passed its check, forget every object and partial object. It must equal the session squares of the row. |
| 1 | dwell | How long a chunk stays on the row, in hundredths of a second, 5 to 100. |
| 2 | seq | One more, wrapping, each time the frame's bytes change. |
| 1 | fastLen | Bytes of the fast block: 58 in version 1. Skip bytes you do not know at its end. |
| fastLen | fast block | Section 5. |
| 6 | object part | objectId (1), objectVersion (2), chunkIndex (1), chunkCount (1), chunkLen (1). objectId 0: no object, all six bytes 0 and no chunk. Otherwise `1 ≤ chunkCount ≤ 12`, `chunkIndex < chunkCount`, `1 ≤ chunkLen ≤ 255`; refuse a frame that breaks one. |
| chunkLen | chunk | Section 6. |
| 2 | check | Over every byte before it. |

**The check**: two sums, both from 0. For each byte `b`: `s1 = (s1 + b) modulo 255`, then
`s2 = (s2 + s1) modulo 255`. The two bytes are `s1`, then `s2`. The bytes of `abcde` give
`F0 C8`.

Report nothing from a frame whose finder, version, lengths or check is wrong, whose session
is 0 or differs from the row's session squares, or whose dwell is outside 5 to 100. The `seq`
goes up at least once a second while the game runs (the clock field changes): after 3 s
without a new one, what you hold is stale, and the row may have moved (to another display,
or away): look for it again. A capture of a place the row left never changes, so only time
tells.

## 4. The level squares

Four values the client keeps secret from addons, each as three squares the client colours
itself: player health, player power, target health, pet health, in that order.

`level = 16 * square1 + 2 * square2 + (1 if square3 is yellow, 0 if it is green)`, from 0 to
127, and the value is `round(100 * level / 127)` per cent. Square 3 is yellow (digit 6) or
green (digit 2); anything else means unknown: no such unit, or the client did not colour it.

The level squares are not in the frame and change without a new `seq`. Read them from the
same capture as the frame. They carry no check.

## 5. The fast block (58 bytes)

First `known`, 2 bytes: one bit a group, group 1 in the most significant bit. A group whose
bit is 0 is **unknown** (not read, secret, or not there) and its bytes are 0: do not read
them as zeros.

| # | Group | Fields, in order | Bytes |
|---|---|---|---|
| 1 | clock | the client's time in seconds, modulo 65536 (2) | 2 |
| 2 | health | maximum health (3) | 3 |
| 3 | power | maximum power (3), power type (1) | 4 |
| 4 | level | level (1), XP (3), XP for the level (3) | 7 |
| 5 | state | flags (2): in combat 128, dead or ghost 64, mounted 32, resting 16, AFK 8, casting or channelling 4, has target 2, has pet 1, loot window open 256, indoors 512, swimming 1024, flying 2048 (#101), on a flight path 4096 (HelloLink 2.1.0: `UnitOnTaxi("player")`; 0 from a client without it), a chat input open 8192 (#131: the client's active chat edit box; the whole group is unknown when the client cannot say), falling 16384 (HelloLink 2.8.0: `IsFalling()`, a jump, a fall or a knockback; a missing, failing or secret answer leaves the bit 0, and the group stays known; 0 from an older addon), the auction house frame open 32768 (HelloLink 0.21.0.1: set at `AUCTION_HOUSE_SHOW`, cleared at `AUCTION_HOUSE_CLOSED`; clear when the UI loads; 0 from an older addon; the strip does not carry the addon's version, so a reader that must tell "closed" from "an older addon" checks the installed HelloLink). 32768 is the top bit: read the two bytes unsigned, 0 to 65535. The two bytes are now full: a new flag needs a new field. Indoors, swimming and flying are hints about where the player is, not a level: the client gives no height, and two floors indoors look the same. `flying` is `IsFlying()`: true on a flying mount; it was false on a flight path (15 Nov 2026), which is what 4096 tells. | 2 |
| 6 | cast | spell id (3), tenths of a second left, rounded up, 255 = more than 25.4 s (1). Unknown when not casting. | 4 |
| 7 | target | level (1; 255 = hidden), flags (1): hostile 128, dead 64, elite 32, rare 16, tapped by another 8, a player 4, its target is the player 2, its target is the player's pet 1; name hash (2): the check of section 3 over the name's UTF-8 bytes | 4 |
| 8 | pet | maximum health (3) | 3 |
| 9 | position | map id (2), x (2), y (2): the map fraction times 65535, rounded; facing (1): radians / 2π × 256, rounded | 7 |
| 10 | purse | money in copper (4), free bag slots (1) | 5 |
| 11 | hand | main-hand item id (3; 0 = empty), seconds left of its temporary enchant, rounded up (2; 0 = none) | 5 |
| 12 | loot | items-received counter (1), the last item's id (3), its quantity (1) | 5 |
| 13 | uiError | the client's number of the last UI error message (2), error counter (1) | 3 |
| 14 | threat | the player's threat on the target (1), the pet's (1): per cent, 0 to 100. 0 for a unit not on the target's list. | 2 |

Conversions the addon makes:

- A number too large for its field is the field's largest value, except `facing`.
- `x`, `y`: `floor(fraction × 65535 + 0.5)`, the fraction being the client's map position, 0
  to 1.
- `facing`: `floor(radians / 2π × 256 + 0.5) modulo 256`, so a facing just under a full turn
  is 0, not 255. 0 is north and the number grows as the character turns left
  (counter-clockwise), so 64 is west: measured in the game on 13 Nov 2026 (2 facing north,
  59 after a quarter turn to the left).
- target `level`: 255 is a level the client hides. (A target whose level could not be read
  makes the whole target group unknown; 0 is not used.)
- `threat`: the client's scaled per cent for that unit on the target, rounded to the nearest
  whole number, at most 100; 0 for a unit that is not on the target's list. The group is
  unknown with no target, or when either value cannot be read.
- The two counters (loot, uiError) go up by one, wrapping, for each event: the difference
  between two readings, modulo 256, is how many happened in between.

## 6. Objects

Larger data comes one chunk a frame. The addon sends whole objects one after the other in
the order of their ids, then starts again; nothing jumps the queue. An object is at most 12
chunks. Object 30, the fight records (HelloLink 0.23.1.21, #754; `docs/specs/449.md`), is up to 64
chunks and is not in that order: HelloLink gives it turns of its own (`docs/plans/449.md`, section 2.1). Its
content is one fight record as HelloForever stored it: its JSON text, object format 0, or 1 (Deflate); 254 when it
is too large for 64 chunks, 255 when it cannot be read. A reader before #449's step (c) refuses a chunk whose
count is over 12 ("bad object part"); the reference reader writes each record with `--fights` (`docs/FIGHTS.md`).

**Versions.** `objectVersion` starts at a random number when the UI loads and goes up by one,
wrapping from 65535 to 0, each time the object's content changes: at most once a second for
one object (quests: once in 2 s). The name `(session, objectId, objectVersion)` therefore
does not come back while a reader can still hold a piece of it.
Besides its own events, the addon reads every object again every 30 s, in case the client
sent no event; not object 1 (the question) and not object 19 (completed quests: login and
turn-in only).

**Joining.** Build an object only from chunks seen one after the other: index 0, 1, ...,
all with the same session, objectId, objectVersion and chunkCount.

- A frame whose whole object part and chunk equal the chunk you accepted last is that chunk
  again: ignore it.
- Drop the partial object when a frame's object part is anything else than that or the next
  chunk, and when `5 × dwell` pass after a chunk without the next.

The joined bytes: `format` (1 byte), the content, then the check of section 3 over both.

| format | Content |
|---|---|
| 0 | UTF-8 text |
| 1 | Deflate of UTF-8 text (try a raw stream, then one with a zlib header) |
| 2 | format 3 only: the object's binary form (`docs/specs/232.md`, part E); a reader gives its JSON |
| 3 | format 3 only: format 2's binary form, deflated (try a raw stream, then one with a zlib header) |
| 4 | format 3 only, objects 24 and 26 (HelloLink 2.8.0; object 26 since 0.23.1.20, #489): the binary form of shape revision 2: object 24's units longer, object 26's auras with their points and the pet's list (below) |
| 5 | format 4's binary form, deflated, as format 3 |
| 6 | format 3 only, object 24 only (#401): the binary form of shape revision 3, each nameplate with its range answers and the record's `range` (below) |
| 7 | format 6's binary form, deflated, as format 3 |
| 254 | none: the object is too large to send. Drop your copy. |
| 255 | none: the addon cannot read the object now. Drop your copy. |

Object 24 (the units, `docs/specs/213.md`, section 7) goes as format 4 or 5 from HelloLink 2.8.0
(#372). Each unit has two more values at its end, 11 in all: `g`, the check of section 3 over the
unit's GUID (its UTF-8 bytes) as one number 0 to 65535, and the pet's threat on the unit,
`UnitThreatSituation("pet", unit)`, 0 to 3. Each is `null` when it cannot be read: the pet's threat
with no pet, or a secret answer. A unit whose GUID cannot be read has no reference and is not sent at
all, so a sent unit has its `g`. `g` tells two creatures of one kind apart (`docs/PULLS.md`). A reader
older than 2.8.0 drops format 4 as unknown: install the reader first, then the addon. Formats 2 and 3
stay as they are for every object.

Object 26 (the auras, `docs/specs/489.md` section 6) goes as format 4 or 5 from HelloLink 0.23.1.20: shape
revision 2. `{"player": [aura, ...], "target": [...], "pet": [...]}`: `pet` is there only while `UnitExists("pet")` is
plainly true (presence bit 2). Each aura has a sixth place, `points`: the aura's `points` list in tenths, `[]` for an
empty table, `null` when the aura has none, it is no table, or a value is not a finite number. A secret `points`
table or value makes the whole object format 253, as a secret aura does. A reader older than 0.23.1.20 drops format
4 for object 26 as unknown: install the reader first, then the addon.

From the release of #401 (`docs/specs/401.md`, section 3) object 24 goes as format 6 or 7: shape revision 3.
Each nameplate unit has a 12th value, `range`: six range answers (`CheckInteractDistance` 3, 2, 1, 4;
`C_Spell.IsSpellInRange(75)`, Auto Shot; `C_Item.IsItemInRange(18904)`), each `true`, `false` or `null`,
in binary a `Packed` of six `Opt(Bool)` (one byte of present bits, then a byte for each answer present).
They are asked only for a plate that can attack, is not dead and is a creature; any other plate has six
`null`. The units by token keep 11 values. The record has a 57th field, `range`, always present:
`[autoMin, autoMax, plateMax, seq, clock, me]`: Auto Shot's range and the cvar `nameplateMaxDistance`
in yards (one decimal, `null` when not read); the `seq`, the fast block's `clock` and `me`, `[map, x, y]`,
all of the build's frame: the last frame that went up before the build (`seq` and `clock` 0 before the
first; `me` `null` with no position or no hostile plate). A change of `seq`, `clock` or
`me` alone makes no new version, and a version is never older than 30 minutes. A reader older than
#401 drops format 6 as unknown: install the reader first, then the addon.

An object you have not seen whole for `3 × 36 × 12 × dwell` (129.6 s at the default) is stale:
three rounds of the thirty-six objects (ids 1 to 29 and 31 to 37), each as large as it may be. (Six objects and 21.6 s until 14 Nov 2026, #62; eight and 28.8 s until #64; nine and 32.4 s until #68; ten and 36 s until #74; eleven and 39.6 s until #109; twelve and 43.2 s until #127; thirteen and 46.8 s until #138; sixteen and 57.6 s until #141; seventeen and 61.2 s until #180; eighteen and 64.8 s until #191; twenty-three and 82.8 s until #735, though objects 24 to 32 had come since; thirty-two and 115.2 s until #489; thirty-three and 118.8 s until object 35; thirty-four and 122.4 s until object 36; thirty-five and 126 s until object 37.)
The last chunk of an object you hold, seen again, counts as seeing it whole: with one
one-chunk object in the queue the row shows nothing else.

| Id | Object | Text |
|---|---|---|
| 1 | question | Plain text the player typed (`/hlink send`). Sent in two rounds, then gone. Act once for each `(session, objectVersion)` that differs from the last one you acted on. |
| 2 | target | `{"name": "Wetlands Crocolisk", "type": "Beast", "class": "normal", "level": 23, "id": 1984, "reaction": 4}`, or `null` with no target. When the target is lost, the `null` is built at the next decision (HelloLink 0.23.1.8; before, at the object's turn in the scan, up to about 5 s), also while another object's chunks go, and goes before any other waiting version: the directory names it at once, and the `null` itself comes when the chunk send under way ends (up to 12 chunks, 1.2 s at the default dwell), or one decision later when the refresh round's chunk is due then (every 6th decision). A later version of object 2 (a target back) has no such priority. Object 2 is built at most once a second, so a loss less than 1 s after the last build waits for that second. A new target still waits for that turn: until then object 2 holds the last one, so check it against the fast block's `target` group (its name hash) and the has-target flag, which change in the next frame. `type` may be `null`. `class`: `normal`, `elite`, `rare`, `rareelite`, `worldboss`, `trivial`, `minus`. `level` -1 = hidden. `id` is the creature's id, for a creature or a vehicle, a whole number of at most 9 digits; `null` for a player, a pet, another thing, a GUID of another shape, or when the client keeps it secret. `reaction` is the client's reaction of the target to the player: 1 to 3 hostile, 4 neutral, 5 to 8 friendly; `null` when the client gives none or keeps it secret. A hostile reaction does not say that the creature attacks first. |
| 3 | place | `{"map": 1437, "zone": "Wetlands", "sub": "Black Channel Marsh", "instance": false, "instanceType": "none", "instanceMap": 0, "instanceName": "Eastern Kingdoms"}`; `sub` may be `""`. `instance` is true in a dungeon, raid, battleground or other instance. `instanceType` is the client's word: `none`, `party`, `raid`, `pvp`, `arena`, `scenario`. `instanceMap` is the instance's map id (outside an instance, the continent's: 0 for the Eastern Kingdoms); `instanceName` its name (outside, the continent's). Each of the four is `null` when the client gives none or keeps it secret. Inside an instance the fast block's position may be unknown. |
| 4 | bags | `{"free": 12, "items": [[2318, 16], [4234, 3]]}`: item id and how many the bags hold, by id. The items are those of bags 0 to 5; `free` is the free slots of bags 0 to 4, as `bagFree` of the fast block. A change of the ammunition's count alone (a shot), or a slot freed because a stack of ammunition ran out, does not make a new version: those two are as of the last other change of the bags. Since HelloLink 0.23.1.29 two shots do: the one that takes the count of the item in the ammunition slot (all its stacks) under 200, and the one that takes it under 50; so does a change of that count alone back to 50 or more, or to 200 or more. So a reader can show "low" at those two marks in a long fight; between them the count can be too high. |
| 5 | quests | `[{"id": 290, "title": "...", "state": "accepted", "objectives": [{"text": "...", "have": 0, "need": 9, "done": false}]}]`, by id. `state`: `accepted`, `in_progress`, `ready`, `failed`, `unknown`. `have` and `need` are `null` for an objective without a count. |
| 6 | skills | `[{"id": 165, "name": "Leatherworking", "rank": 75, "max": 150}]`, by id. |
| 7 | waypoint | `{"source": "RXPGuides", "active": true, "guide": "29-32 Duskwood", "map": 1434, "x": 21823, "y": 7799, "title": null, "step": 109, "text": "   Kill \|cFFFF5722Young Stranglethorn Tigers\|r\n6/10 Young Stranglethorn Tiger slain"}`, or `null`: where a guide addon's arrow points. `map`, `x`, `y` are as the fast block's position has them. `guide` is the name of the guide that is followed; `title` is the place's title or the step's arrow text; `step` is the step's number in the guide; `text` is the step's text. Each of the four is `null` when the addon holds none. The texts are as the addon holds them: with the client's colour codes (`\|c...\|r`), texture codes (`\|T...\|t`) and line breaks; a `guide` or `title` that is not UTF-8 or is over 200 bytes is `null`. A `text` that is not UTF-8 is `null`; a `text` over 600 bytes is cut and ends with `…`, the whole within 600 bytes. The cut is at a character's border and outside a texture code and the ten characters of a colour code; a cut text can lack its closing `\|r`. `source` names the addon; RestedXP Guides is the only one read. The whole object is `null` with no such addon, or when its arrow holds no place. `active` (HelloLink 0.23.1.33): `true` while the guide shows the arrow's step now, a sticky step before the current one too; `false` when that step is done or passed, so the arrow was left behind; `null` with no step (the arrow at the corpse). It follows the arrow, and a count in the text, within about a second. |
| 8 | rest | `{"rested": 12345}`: the rested XP, 0 for none. Format 255 when the client's value is no amount. |
| 9 | route | `{"source": "ShortestPathForever", "owner": "RestedXP", "goal": {"map": 1415, "x": 31934, "y": 34315, "title": "RestedXP"}, "seconds": 40, "index": 1, "guided": true, "legCount": 1, "legs": [{"mode": "walk", "seconds": 40, "text": "Walk to RestedXP"}]}`, or `null`: the journey that a route addon has planned. `goal` is where it ends: `map`, and `x`, `y` as the fast block's position has them, on that map, which can be a continent's; `title` as the addon names it. `seconds` is the time left, `legs` the legs from the one under way on, each with `mode` (the addon's word: `walk`, `flight`, ...), `seconds` and `text` (what to do). `index` is the number of the leg under way in the whole plan, `guided` whether the addon guides now, `owner` who asked for the journey. `legCount` is how many legs are left, or `null` when there are more than 200; `legs` has the first 20 of them. Seconds are cut to whole seconds. A value that is no amount, no word or no UTF-8 text of a fit length (120 bytes for a leg's `text`) is `null`. A leg has no place: the addon's interface gives none. `source` names the addon; Shortest Path Forever is the only one asked, through its public interface, which only reads. `null`: no such addon, no journey, or a plan that is not ready. While a journey goes on the time left changes, so the object comes anew about every two seconds. |
| 10 | who | `{"name": "FakeHunter", "realm": "Test Realm", "class": "HUNTER", "race": "NightElf", "fullName": "FakeHunter Family", "fullNameSource": "loot", "guid": "Player-1-0000ABCD", "realmSaved": "Test Realm", "talents": {"spent": 30, "unspent": 0, "tabs": [{"name": "Beast Mastery", "points": 21}, {"name": "Marksmanship", "points": 0}, {"name": "Survival", "points": 9}], "nodes": [[19552, 5, 5], [19577, 1, 1], [19583, 3, 5], [19590, 2, 2], [19596, 1, 1], [19598, 5, 5], [19616, 5, 5], [19621, 5, 5], [1223755, 2, 2], [1293241, 1, 1]]}}`: `talents` (HelloLink 2.2.0): the talent points spent and unspent, and each tab's points in the client's order (`C_SpecializationInfo`'s combat config and `C_Traits`' groups, as HelloForever reads them on this client; a tab with nothing spent is 0), read again at the talent events; `null` when a read fails or is secret, or (2.2.1) when the tabs' points do not add up to `spent`. `nodes` (HelloLink 2.4.0, for a gear score that weighs a node's own effect): the bought talent nodes, each `[spell, rank, most]` (the node's spell id, its rank bought, its most ranks), by spell id (`C_Traits.GetTreeNodes` and `GetNodeInfo`, an entry's definition for the spell, its override when it has one, as HelloForever's snapshot reads them); read again only after a talent event (a spec switch included) or a change of the config or the tabs' points (object 10 is built at least every 30 s); `null` when a read fails or is secret (no fall-back to another entry or spell then), when the ranks do not add up to `spent`, or for more than 80 nodes, while the tabs stay; a `null` is read again at the next build. the character in the game, by the name and the realm that the client gives (`UnitName("player")`, `GetRealmName()`). `name` has no family name. `name`, a hyphen and `realm` is the key of that character in HelloForever's saved data (`characters`, `docs/SCHEMA.md`) for a record keyed by name; see below for the realm `""` and the GUID. They are not the names of the client's own folders of saved files (seen 14 Nov 2026: a number and the name with its family name). `realm` is `""` when the client's `GetRealmName` answers `""` (a realm that is `nil`, secret or not read still makes the object format 255): this client has done so since 20 Nov 2026 (`GetRealmName`, `GetNormalizedRealmName` and `GetPlayerInfoByGUID` all give `""`; seen 22 Nov), and HelloLink then keys the character `Name-` (HelloLink 1.16.0; before it, object 10 was format 255). HelloForever 0.18.4 then keeps the one realm it saved before for that name, so its key can be `Name-<realm>` while `realm` here is `""`. From HelloForever 0.19.0 match a HelloForever record by its `guid` (object 10's `guid` below) (`docs/SCHEMA.md`, Character key), not by its key: two characters with one first name have one `name` and `realm` here, and one of their records is keyed by its GUID. A record with no `guid` yet is matched by `name`, unconfirmed. Format 255 when the client gives no name. `class` and `race` are the client's file names (the second values of `UnitClass` and `UnitRace`; #138), `null` when the client gives none. A failed or secret read of either makes the object format 255. `fullName` (HelloLink 0.8.1) is the name with the family name, as the player's own loot message gave it (`HelloLinkDB.fullNames`, section 11, under this character's GUID; sent only while its first word is `name`), and `fullNameSource` is `"loot"`; both are `null` until this character has looted once with HelloLink 0.8.1 or later. No client getter is read for it yet: the probe's `fullName` line decides that (a later release). `guid` (HelloLink 1.18.0) is `UnitGUID("player")`, `Player-<server id>-<hex>`: the character's identity, the key of `seen`, `looks` and `fullNames` (section 11) and the `guid` of its HelloForever record (0.19.0). `null` while the client gives no GUID of that form, or keeps it secret. `realmSaved` (HelloLink 1.19.0) is the realm HelloForever saved for this character before the client stopped giving one: the realm part of the key `"<name>-<realm>"` of the HelloForever record whose `guid` is this one (HelloForever 0.19.0), whatever the name in the key (a renamed character keeps its old record). `null` when HelloForever is not loaded, has no such record, or its key has no realm part (the split `"<name>-"` record, or a record keyed by the GUID). `realm` stays the client's own answer; a reader that needs a realm takes `realm` when it is not `""`, else `realmSaved`. `spells` (HelloLink 2.6.0, spec 232 part D item 5) follows `talents`: each spellbook line in the client's order, `[name, [[spell id, type, passive], ...]]` (the type as `C_SpellBook.GetSpellBookItemInfo` gives it, 1 a spell; the spell id `null` when the item has none). `null` when a read fails, raises or is secret; left out (no `spells` key) when object 10 with it would not fit the row's 12 chunks: object 10 then goes as it was before 2.6.0, so the rest always arrives. Read again after `SPELLS_CHANGED`, `LEARNED_SPELL_IN_SKILL_LINE` or `LEARNED_SPELL_IN_TAB`, and at the next build after a null. The professions and their ranks are object 6's. The getters are those HelloLink 2.5.1's probe saw answer in the game (`plan/05`). After a login or a reload (HelloLink 0.23.1.22), object 10 also goes whole once again every 5 s for 60 s, as it is: a reader whose capture gave no frame for a while after the strip's first frame (about 20 s, seen 15 to 17 Dec 2026) missed the login's new send and its send once again, and had the GUID only at the next round (60 to 100 s). Such a reader now has it within about 5 s of its capture coming back. Each such send costs object 10's chunks times the dwell: a 583-byte object 10 at a full-width row (chunks of 128 bytes) is 5 chunks, 0.5 s at the default dwell, so about 5.5 s of the 60 s. |
| 11 | steps | `{"source": "RXPGuides", "guide": "29-32 Duskwood", "steps": [{"step": 109, "text": "Go to the camp", "map": 1434, "x": 21823, "y": 7799, "tags": ["accept", "goto"], "quests": [33], "done": false, "lines": [{"map": 1434, "loop": false, "pts": [20316, 8519, 21823, 7799]}]}, ...], "orphans": [], "targets": {"target": ["Defias Thug"], "mobs": [], "scan": [], "rares": []}}`, or `null`: the current step of the guide and at most four after it, in the guide's order (HelloLink 0.8.0; before, the three after the current step); `[]` past the last step. The current step is the one RXP keeps for the guide (`RXPCData.guideProgress[<guide key>].step`); only when it keeps none, object 7's `step` (the arrow can point at the corpse, a waypoint with no step). `text` is as object 7's `text`, with a limit of 400 bytes: a longer text is cut in the same way and ends with `…`. `text` is `null` when the step has no text or the text is not UTF-8. `map`, `x`, `y` are the step's first place, as object 7 has them, or `null` for a step without a place among its first 20 elements. `tags` are the guide's words for what the step's first 20 elements do (`accept`, `turnin`, `goto`, ...; a word of letters, digits and `_`, at most 40 bytes), each once, in order; `quests` are the quest ids those elements name (an element's `questId`, and the list `questIds` of an `isOnQuest` or `isQuestTurnedIn` element), each once, in order, at most 200. `done` is true when the guide marks the step completed. `elements` (HelloLink 0.8.1) are the step's first 20 elements in order, each as `[tag, questId]`: `tag` as in `tags` or `null` (no tag, not a plain word, or secret), `questId` the element's quest id or `null`; an element with a list `questIds` gives one pair for each id of the list (one pair with `null` when the list is empty; a secret id in the list is a pair with `null`, and the list goes on). Repeats stay. At most 40 pairs a step (`quests` keeps its 200). Example: `"elements": [["accept", 33], ["goto", null], ["isQuestTurnedIn", 34], ["isQuestTurnedIn", 36]]`. `orphans` is RXP's own list of quests that no guide step names, as RXP keeps it (`orphanedList`, a table keyed by quest id; the ids sorted, at most 200; read only: the function that makes the list is never called, because it writes the list anew), `[]` when RXP holds none (seen 18 Nov 2026: none). `targets` are the names RXP's targeting looks for now, four lists of at most 20 names each (each name as a `text`, limit 60 bytes), `null` when RXP has no targeting or its answer cannot be read. `null` for the object: no guide addon, or no current step. `lines` (HelloLink 2.3.0, the current step only): its `.line` and `.loop` elements of RestedXP (a patrol path), at most 2, each at most 24 points taken evenly with the first and the last, in the 0..65535 units of the step's place, on the map `map` (a dashed part's negative points as their absolute values); `loop` is true when RestedXP draws the last point back to the first (`connectPoints`). The steps after it have no `lines`. When the object with its lines would not fit its chunks, it goes without them (`"lines": []`), not as format 254. |
| 12 | baseline | `{"fight": "hf1-0000abcd-1794516378-12-1", "rev": 1, "counted": true, "id": 1984, "level": 14, "name": "Defias Thug", "dur": [12, 15, 8], "dps": [38, 31, 8], "taken": [210, 340, 8], "died": [false, 0, 8]}`, or `{"fight": "...", "rev": 2, "counted": false}`, or `null`: the last counted fight against one enemy and how it went against the usual fight with that enemy at that player level (HelloForever, `docs/specs/93.md`, section 4). `fight` is the fight's key and `rev` its revision: two fights with the same numbers are two versions. `id` is the creature's id, `level` the player's level at the pull, `name` the enemy's name (`null` when it is not UTF-8 or is over 200 bytes). Each of `dur` (seconds), `dps` and `taken` is `[this fight, usual, how many earlier fights know it]`: `usual` is the median of those earlier fights (at most 10), `null` under 3. `died` is `[this fight, how many of the earlier fights died, how many know it]`, the count `null` under 3. A value this fight does not know is `null`. Numbers are rounded to whole numbers. Sent after a counted new fight; sent again for each revision of that fight, as `counted: false` (with no other keys) when the fight no longer counts. `null` before the first counted fight of the session (a reload, or no HelloForever), and after `/hello baseline reset`. |
| 13 | assist | `{"on": true, "lang": "en", "seq": 12, "re": 3, "ask": {"n": 4, "topic": "session", "t": 1794516375}, "left": 163, "taken": 1, "refused": 0, "shown": "bags"}`, or `null`: the acknowledgement of the assistant's way in (`docs/specs/115.md`, section 6). `seq` and `re` are those of the last set of cards the game took in this session, `null` before the first. `ask` is the player's last question (`n` counts from 1 in a UI session, `t` is when it was asked), `null` before the first. `left` is the session's slots not yet used, `null` before the first look. `taken` and `refused` count the cards of the last set. `shown` is the key of the card on the assistant's bar (`out:<id>` for a card from outside), or `null`. `lang` is the language the player chose for the cards. `null` for the object when HelloForever's assistant is off or HelloForever is not there. |
| 14 | gear | `{"slots": {"16": {"item": 2504, "enchant": 1887, "suffix": -9, "dur": [50, 60]}, ...}}`: the equipped gear, slots 1 to 19 (the client's inventory slots), an empty slot left out (#138). `enchant` and `suffix` are fields 2 and 7 of the item's link (`item:itemID:enchantID:gem1:...:gem4:suffixID:...`, warcraft.wiki.gg, ItemLink): the permanent enchant and the random suffix, `null` when the field is empty. A negative suffix is one of ItemRandomSuffix, a positive one of ItemRandomProperties. `dur` is `[current, max]`, `null` for an item without durability. Slot `"0"` is the ammunition, `{"item": 3030, "count": 2783}` (HelloLink 0.8.0; `GetInventoryItemID` and `GetInventoryItemCount` for slot 0), left out when the slot is empty (this client gives 0 for an empty slot 0: left out too, since HelloLink 1.16.0). A shot takes one from `count` and makes no new version: `count` is as of the last other change of the gear, also at object 4's marks of 200 and 50. Sent when the gear or its durability changes. When a call fails or answers a secret the object cannot be read (format 255). |
| 15 | bagslots | `{"bags": [{"bag": 0, "size": 16, "family": 0, "slots": [[1, 2318, 16], [4, 4234, 3]]}, ...]}`: the bags slot by slot (#138): the keyring (-1), the backpack (0), bags 1 to 4 and the reagent bag (5), this client's indices (its UI source, `BagIndexConstants`, 1.60.1). Each slot `[slot, item id, count]`; an empty slot and a container of no slots left out. `family` (HelloLink 0.8.0) is what the container may hold: the second value of `C_Container.GetContainerNumFreeSlots`, 0 for any item (seen 18 Nov 2026: 1 for a quiver); a family the client does not give or keeps secret makes the object format 255. Object 16's tabs have no `family`. A change of the ammunition's count alone (a shot) makes no new version, also at object 4's marks of 200 and 50; a stack shot empty does, since its slot is then free (seen about once in 200 shots, 16 Nov 2026). |
| 16 | bank | `{"tabs": [{"bag": 6, "size": 98, "slots": [[1, 9999, 5]]}, ...]}`, or `null`: the bank's purchased tabs, the character's then the account's (`C_Bank.FetchPurchasedBankTabIDs`), each as a container of object 15, while the bank is open (#138). `null` while it is closed: the last bank seen is not kept. A bank too large for one object is sent as format 254 (too large); object 15 still goes. When one tab list or one tab cannot be read, the whole object is format 255, never the tabs that could be read. |
| 17 | trainer | `{"npc": 1700, "pet": false, "skill": "Skinning", "step": 3, "filter": {"available": true, "unavailable": true, "used": false}, "services": [["Skinning", "Journeyman", "available", 10, ["Skinning", 50], 500], ...]}`, or `null`: the trainer window while it is open (#141), read as the client's own trainer UI reads it (`Blizzard_TrainerUI`, 1.60.1). `npc` is the trainer's creature id (from `UnitGUID("npc")`, as in object 2), `null` for one that is no creature. `pet` is true at a pet trainer (`C_Trainer.GetTrainerType()` is `Enum.TrainerType.Pet`): its costs are pet training points, not copper. `skill` is the profession the window trains (`GetTrainerServiceSkillLine`); `null` for a trainer that is not a profession trainer, and also when the filter hides every service, so the profession is not known. `step` is the index in `services` of the stage the trainer teaches (`GetTrainerServiceStepIndex`: the service the client shows apart, Journeyman, Expert and so on), `null` when there is none, and when the client's index is not in `services` (seen once, most likely after a service was bought, #160). `filter` is the window's own filter (`GetTrainerServiceTypeFilter`): the client lists only the services of the states that are on, and the addon does not change it, so a list with a filter off is partial. Each service is `[name, rank, state, level, skill, cost]` in the client's order: the rank text (`null` when empty), the state (`"available"`, `"unavailable"`, `"used"`), the required level, the required skill as `[name, rank]` (`null` for none), the cost (copper, or pet training points when `pet` is true). `null` while no trainer window is open: the last trainer seen is not kept. A failed or secret read, or a name the client does not have yet, makes the object format 255 (a name that comes later sends it again); a list too large for one object is format 254. |
| 18 | hearth | `{"bind": "Gadgetzan", "item": 6948, "readyAt": 1794516378}`, or `null` when the bags hold no hearthstone (#180). `bind` is where it is bound (`GetBindLocation()`), `null` when the client gives none, or a name that is not UTF-8 or is over 200 bytes. `item` is the hearthstone's item id. `readyAt` is when it is ready, in Unix seconds: the clock of the fast block's `clock` group (the client's `time()`); 0 when it is ready now. Count down with your own clock: `readyAt` minus now, at least 0. `readyAt` is worked out once for each cooldown start, with the end the client tells at that moment: it stays the same while a cooldown runs, and the countdown itself makes no new version. A bind, a use, the end of a cooldown, a hearthstone that comes or goes, and a change between format 255 and a readable object do. A whole second either way is possible. A new cooldown start with a duration of 1.5 s or less is the global cooldown and counts as ready; a duration told later for a start already known changes nothing, even 1.5 s: that cooldown ends at the end taken at its start. A count or cooldown that the client does not give, fails or keeps secret makes the object format 255; a bind it does not give is `null` in a readable object. **Not seen in the game (18 Nov 2026)**: whether this client answers these calls, or keeps them secret (`plan/05-assistant-link.md`, section 22). |
| 19 | done | `{"ids": [7, 33, 783]}`: the quests this character has completed, by id (`C_QuestLog.GetAllCompletedQuestIDs`; seen 18 Nov 2026: 480 ids in 21 ms). HelloLink 0.8.0. Read only at a login or a reload (`PLAYER_ENTERING_WORLD` with its `isInitialLogin` or `isReloadingUi` true; not at the loading screen of an instance) and when a quest is turned in (`QUEST_TURNED_IN`), never on a timer: the object stays as it was between them, and does not come round before the login's event. It takes several chunks; a very long list can be too large (format 254). A failed or secret read, an id that is no whole number, or a client without the function: format 255. |
| 20 | corpse | `{"map": 1437, "x": 32768, "y": 16384}`, or `null` when the client gives no corpse (the player is alive): where the corpse lies on the player's map (`C_DeathInfo.GetCorpseMapPosition` for `C_Map.GetBestMapForUnit("player")`), `x`, `y` as the fast block's position. HelloLink 0.8.0. Read again at a death, a release, a return to life, a login and a new zone. A failed or secret read, a place out of the map, or a client without the function: format 255. **Not seen while dead (18 Nov 2026)**: only the alive answer (none) was seen. |
| 21 | rep | `[{"id": 72, "name": "Stormwind", "standing": 6, "value": 3200, "min": 3000, "max": 9000, "watched": true, "header": false}, ...]`: the reputations in the client's order, headers included (`C_Reputation.GetFactionDataByIndex`, 1 to `GetNumFactions()`). HelloLink 0.8.0. `id` is `factionID`, `standing` the reaction (1 hated to 8 exalted), `value` the current standing, `min` and `max` the thresholds of this standing and the next, `watched` whether it is the watched reputation, `header` whether the line is a header. A field the client does not give is `null` (a header has no id). Read at each loading screen and on `UPDATE_FACTION`, at most once in 2 s, also when a read changes nothing. A failed or secret read, or a client without these functions: format 255. |
| 22 | ah | `{"source": "Auctionator", "prices": [[2318, 95, 2], [4234, null, null]]}`, or `null` without Auctionator: the price the auction addon Auctionator last scanned for each of the character's items: a price of the listings it saw, not a sale (its API README: "the last scanned price"). HelloLink 0.8.0. The items are those of the bags (0 to 5), of the bank while it is open, and of the worn gear (slots 0 to 19), each once, by id. Since HelloLink 0.23.1.24 also those of the bank and the mail as Syndicator last saw them, also while closed (object 33's items, by its own read; #769). When all do not fit 12 chunks, a quarter of these stored items after another is left out, the highest ids first, until they fit; the items of the bags, the open bank and the gear always stay. An item of object 33 with no row here was left out, or came after this version: its price is not known here. Without Syndicator, or when its record cannot be read, the items are those of the bags, the open bank and the gear. Each is `[item id, last scanned price in copper, age in days of that scan]`; `null` when Auctionator has no price or its call fails or answers a secret. Asked through Auctionator's public interface (`Auctionator.API.v1`); HelloLink asks once to be told when Auctionator's prices change, and reads them again then, at a change of the bags, the bank (its slots or tabs too) or the gear, or when Syndicator says the current character's bags or mail changed. It is read at most once in 2 s, also when a read changes nothing. A failed or secret read of the bags, the open bank or the gear: format 255. |
| 23 | pet | `{"xp": [1200, 5600]}`, or `null` without a pet (`HasPetUI()` false): the pet's experience, current and needed (`GetPetExperience`). HelloLink 0.8.0. The pet's happiness is not sent: this client has no `GetPetHappiness` (seen 18 Nov 2026). Read on `UNIT_PET`, `UNIT_PET_EXPERIENCE` and `PET_UI_UPDATE`. A failed or secret read, or a client without `HasPetUI`: format 255. |
| 28 | window | `{"merchant": {"npc": 3518, "items": [[159, 23, 5, null, false]]}, "loot": [[2, null, null, 1], [1, 2589, 2, 1]], "quest": {"page": "detail", "id": 332, "title": "Wine Shop Advert", "xp": 130, "money": 0, "rewards": 1, "choices": 0}, "gossip": {"npc": 2455, "at": 81234.567}, "bank": null, "taxi": null}`, or `null` while none of the six windows is open and no flight is on (HelloLink 2.5.0, spec 232, part D item 4; `gossip`, `bank` and `taxi` since HelloLink 0.23.1.2, #571). Each key is `null` while its window is closed. `merchant`: the creature id (`null` for a merchant that is no creature, or when the client does not give it) and each item `[item id, price in copper, stack, available, extended cost]`: the id `null` while the client has no link for it yet, available `null` for no limit. `loot`: each slot `[type, id, quantity, quality]`, type 0 (seen in play as `[0, null, null, null]`; its id is `null`, the rest as the client gives it), 1 an item, 2 money (its amount is only text in this client: id and quantity `null`), 3 a currency (its id the currency's). `quest`: the quest window, its `page` "detail" (a quest offered, `QUEST_DETAIL`), "progress" (`QUEST_PROGRESS`) or "complete" (its rewards, `QUEST_COMPLETE`), the quest's id, title (`null` when not UTF-8 or over 200 bytes), the XP and copper it rewards, and how many reward items and choices it has. Sent at the window's events (`MERCHANT_SHOW`, `MERCHANT_UPDATE`, `GET_ITEM_INFO_RECEIVED` while a merchant is open, `MERCHANT_CLOSED`, `LOOT_OPENED`, `LOOT_SLOT_CHANGED`, `LOOT_SLOT_CLEARED`, `LOOT_CLOSED`, `QUEST_DETAIL`, `QUEST_PROGRESS`, `QUEST_COMPLETE`, `QUEST_FINISHED`). The getters are those the 1.15.0 probe saw answer in the game (`plan/05`). `gossip` (a gossip window: most capital NPCs, innkeepers, guards; `GOSSIP_SHOW` to `GOSSIP_CLOSED`), `bank` (`BANKFRAME_OPENED` to `BANKFRAME_CLOSED`) and `taxi` (a flight master's map, `TAXIMAP_OPENED` to `TAXIMAP_CLOSED`) (#571): each `{"npc": <creature id>, "at": <seconds>}` while open. `npc` is read from `UnitGUID("npc")` at the open event, `null` for an NPC that is no creature or when the client gives none. `at` is the client's clock (`GetTime()`, 3 decimals) of the first frame update after the open event (an event asks no `GetTime`, as the event ring): the open time to within one update. `at` is `null` (not known) for a window that opened while the strip was off: no update runs then (review of #572). A show again by the same NPC (a gossip's next page) is the same open and keeps its `at`; a show by another NPC is a new open. A gossip that leads to another window (a merchant, a trainer, a flight map) usually closes at that window's open: a walk that asks "is this NPC's window open" checks any of the keys whose `npc` is that NPC, and object 17 for a trainer. A reader without these keys reads object 28 as before. `flight` (HelloLink 0.23.1.32): `{"path": [22, 25, 23], "to_name": "Orgrimmar, Durotar", "at": 81234.567}` from the click on the flight map to the landing; the key is absent with no flight. In the air every window is `null`, so test each key, not the object. `path`: the client's taxi node ids, the departure first, then each hop, the destination last; at least two, each `null` when not read. `to_name`: the client's name of the destination, or `null`. `at`: `GetTime()` of the first update after the click, or `null` when the strip was off then. It is heard by a post-hook of `TakeTaxiNode`, so also when another add-on takes the flight. It ends when the taxi flag (object 5's 4096) falls, or after 20 s with no take-off. After a `/reload` in the air it comes back (and goes within 3 s when the flag is not up); after a login it does not. |
| 29 | merchant | `{"read": 1, "npc": 3518, "at": 1796300000, "realm": "", "faction": "Alliance", "class": "HUNTER", "name": "Innkeeper Farley", "filter": 1, "count": 2, "items": [{"id": 159, "price": 25, "stack": 5, "stock": -1}, {"id": 2901, "price": 0, "stack": 1, "stock": 3, "costs": [{"currency": 1901, "count": 30}, {"item": 12345, "count": 2}, {"name": "Honor", "count": 5}]}]}`, or `null` (HelloLink and HelloForever 0.23.1, #481): the open merchant's whole list as HelloForever read it. HelloForever states its last whole read, never saved, in `HelloForeverLive.merchant` = `{ seq, visit, npc, block }`, and the open visit in `HelloForeverLive.merchantVisit` (one more at each `MERCHANT_SHOW`, before its first read). `block` is the entry it saves in `HelloForeverDB.merchants.npcs[npc]` (`docs/SCHEMA.md`, "Each merchant's whole list"); it goes with its keys as saved, with `read` (= `seq`, one more at each read, from 1 at each UI load) and `npc` first. HelloForever reads at the window's first event (`MERCHANT_SHOW`, `MERCHANT_UPDATE`, `GET_ITEM_INFO_RECEIVED`) and then at most once a second, and keeps only a whole read (HelloForever 0.23.0), so a part never goes. HelloLink sends a read only while its `visit` is the open visit and its `npc` is the open npc's creature id; it infers nothing from times or the saved data. It looks for a new read every 0.5 s, also while other objects' chunks go (not while object 29's own version is in its chunks), and sends each read it finds once (and once again, as every new version). The newest read wins: while any version goes (another object's chunks, or object 29's own), HelloForever can make a newer read of the same visit, and a version begins to go, on any path, only while its read is the newest of the open visit: a read replaced before then is not sent, and the next `read` shows the gap. A version's first delivery is always its own new send (a refresh round never begins on a version that has not gone whole), and no newer version is built while that send goes, so a reader can take it whole; the look goes on during a refresh round, which only resends. A version of a read whose visit has ended (the window closed, or another opened) never begins to go; a send already begun goes on, so a read can come whole after its window closed: its `npc` and `at` say whose it is. A value the block lacks is `null`; an item's `costs` only for an item with an extended cost. `null` while no merchant is open, while HelloForever has no read of this visit and this npc, and without HelloForever 0.23.1 or later. A block not in the saved shape, or whose rows 1 to `count` are not all there: format 255. One version is at most 12 chunks: about 80 rows (half of them with two costs) fit, deflated (an estimate with random ids); a larger list goes as format 254, and the saved data still gets it. **Estimate**: a list of 20 rows with two costs each is 5 chunks, 0.5 s at the default dwell; with the look's 0.5 s, it comes within about 1 to 2 s of the window opening. The look runs at the carousel's decisions (about one each dwell, fewer while a low frame rate holds a chunk longer): it runs at the first decision at or after it is due, at any dwell (`/hlink strip dwell`; at 0.4 s, a look due at 0.5 s runs at 0.8 s). The reference reader keeps the last whole read for `GET /merchant` (section 10). Object 28's `merchant` stays as it is. |
| 30 | fights | `{"v":4,"key":"hf1-7f3a9c21-1797260000-12-1","rev":2,"sid":12,"name":"Defias Thug","start":1797260000,"stop":1797260029,"dur":29,"char":"FakeHunter-TestRealm", ...}` (HelloLink 0.23.1.21, `docs/specs/449.md`, `docs/plans/449.md` section 2): one fight record of this session, as HelloForever stored it. HelloForever puts each record it stores in its outbox, the plain global table `HelloForeverOutbox` (HelloForever 0.23.9); HelloLink reads it with `rawget` and calls no HelloForever code. A record stored as `d1:` goes as format 1 (its deflated bytes), one stored as `j1:` as format 0 (the JSON text); a stored blob that cannot be decoded goes as format 255, and a record that does not fit 64 chunks at the row's chunk length as format 254 (HelloLink counts both in `fightStrip`, `docs/SCHEMA.md`). Up to **64 chunks**. Not in the carousel: its own cursor (`HelloLink/Outbox.lua`) sends one record at a time, records never sent first (the oldest first), then retries; each record three times: at its store, 30 s after that send ends, and 5 min after the second; then it leaves the outbox. It takes every decision the carousel leaves empty, and at most one in three by force (after two of the carousel's decisions); the carousel's own order stays. Each send is a new version, one up from the last send's (a retry included): the version is the send, not the record; a reader keeps the `(key, rev)` it has, not the version. A send is cut, and starts again as a new version, only at a new chunk length, when the row starts afresh, or when the record is stored again with a higher `rev`; a cut send leaves the directory at once, and the next version comes in with its chunk 1. In the directory only while a send runs, from its first chunk's frame to its last, other objects' frames between them included; never in the directory without HelloForever. The reference reader writes each new revision with `--fights` (`docs/FIGHTS.md`); it is never an `object` event. |
| 31 | cast | `{"generation":7,"mods":{"player":"","party1":"SHIFT-","party2":"CTRL-","party3":"ALT-","party4":"ALT-SHIFT-"},"rows":[{"key":"NUMPAD1","spell":2053,"units":["player","party1","party2","party3","party4"]},{"key":"NUMPADMINUS","spell":588,"units":["player"]}]}`, or `null` (HelloLink 0.23.1.11 with HelloCast 0.1.0, `docs/specs/685.md` part B, B3): HelloCast's manifest, the keys it binds now, as compact JSON. `generation` is HelloCast's binding generation (1 to 255, each once in a UI load: after the 255th set HelloCast makes none until a `/reload`), the same number as the party section's byte 3 (`keys`, section 8) while this set is in force. `mods`: each unit's modifiers, in the client's order (`ALT-CTRL-SHIFT-`). `rows`: each row bound, in HelloCast's key table order (B2): the key, the spell id of the rank bound, and its units. A key's binding string is `mods[unit]` then `key` (`party4` and NUMPAD1: `ALT-SHIFT-NUMPAD1`). A whole priest table (15 rows, 63 keys) is about 1.3 KB as text, so it fits 12 chunks at a display's full width; deflated it is about 270 bytes (a `gzip -9` estimate), so a narrow row needs chunks of 23 bytes or more (at 440 pixels it goes as format 254, and a reader presses no key). Absent (no directory entry, no chunk, and no 3 bytes of it in `HEAD3`) until HelloCast's first set of the UI load (`HelloCast.everSet`), so a strip without HelloCast, or with it never on in this load, is as before object 31; `null` after that while HelloCast holds no set (`/hcast off`, or during its hold before a change of the bindings). Absent or `null`, a reader holds no manifest and presses no key. A manifest not in this shape: format 255. Looked for at each carousel decision (not while its own new version goes) and built only when HelloCast makes a new set, so it goes first, as any new version. A reader presses a key only with the manifest whose `generation` equals byte 3 (685, B3). |
| 32 | auras | `{"generation":3,"layout":2,"state":"set","side":1,"width":3840,"row":[0,0],"top":12,"cell":[100,2,4],"perRow":36,"cells":[{"unit":"target","filter":"HARMFUL\|PLAYER","bar":"time"}, ...]}`: the aura area's manifest (HelloLink 0.23.1.16, `docs/specs/719.md` section 6). Absent (no directory entry) until the area's first manifest. Each cell's meaning and the geometry a reader needs to measure the cells beside the strip; the marker in the area names the `layout`. |
| 33 | stores | `{"source": "Syndicator", "bank": [[2318, 21], [4234, 3]], "mail": [[2318, 2], [9999, 1]]}` (HelloLink 0.23.1.18, `docs/specs/735.md`): the bank and the mail of the current character as the add-on Syndicator last saw them, also while the bank and the mailbox are closed. A new feed from another add-on takes the next id from 33 on (object 22, Auctionator's, came before this rule). Read through Syndicator's public interface only (`Syndicator.API.GetCurrentCharacter`, `GetByCharacterFullName`), every table with `rawget`. Each list is `[item id, count]`, summed by id and sorted by id, as object 4. `bank` comes from Syndicator's bank tabs when any tab has a slot, otherwise from its bank bags; `null` when its record has neither. `mail` is the items of the mailbox as last seen there; `null` when its record has none. Both `null` before Syndicator knows the character. No time of the last read: show it as "last seen". Absent (no directory entry, no 3 bytes of it in `HEAD3`) without Syndicator, so a strip without it is as before object 33. Built again when Syndicator says the current character's bags or mail changed (`BagCacheUpdate`, `MailCacheUpdate`), and by the 30 s safety net; at most once in 2 s. A failed call, a secret value, a part that is no table or an id or count that is no number: format 255, never part of the data. Too large for 12 chunks: format 254. |
| 34 | sheet | `{"at":1794516378,"ms":81234567,"secret":[],"player":{"stat":[[21,26,5,0],[95,118,23,0],[60,75,15,0],[40,44,4,0],[45,50,5,0]],"ap":[300,40,-5],"rap":[400,30,0],"crit":1250,"rcrit":1421,"hit":300,"dodge":512,"parry":0,"block":0,"armor":[900,1000]},"pet":{"level":40,"stat":[[10,12,2,0],[50,60,10,0],[30,36,6,0],[40,48,8,0],[50,60,10,0]],"ap":[150,20,0],"armor":[1200,1300]}}` (HelloLink 0.23.1.20, `docs/specs/489.md` sections 2 to 5): the character sheet, compact JSON. `player`: `UnitStat` 1 to 5 (each its first four returns), `UnitAttackPower` and `UnitRangedAttackPower` (three each), the six chances `GetCritChance`, `GetRangedCritChance`, `GetHitModifier`, `GetDodgeChance`, `GetParryChance`, `GetBlockChance` in hundredths of a per cent (`floor(v × 100 + 0.5)`), and `UnitArmor` (two). `pet`: its level, `UnitStat`, `UnitAttackPower` and `UnitArmor`, while `UnitExists("pet")` is plainly true; else `null`. Every other number is `floor(v + 0.5)`. One getter is one value: missing, failing, or with a return that is no finite number, it is `null`; with a secret return it is `null` and its path goes into `secret` (`"player.ap"`, `"pet.stat.3"`; `"pet"` when `UnitExists("pet")` is secret). `at`: the client's `time()`; `ms`: `floor(GetTime() × 1000)`, both of the read; each `null` when its clock cannot be read. The key is the text without `at` and `ms`, so a re-read with the same values makes no new version. Marked 1 s after `UNIT_STATS`, `UNIT_ATTACK_POWER`, `UNIT_RANGED_ATTACK_POWER` or `UNIT_RESISTANCES` for the player or the pet, or `UNIT_PET` for the player, never later than 2 s after the first event not yet marked; also by the 30 s safety net. Built at the next decision when marked, at most once a second, and not while its newest version has not gone whole once (the mark stays). Always present, so its 3 bytes are always in `HEAD3`. The spec's example of all 22 getters secret, with a pet and an `ms` of 8 digits, is 582 bytes with its format byte and check, uncompressed: more than 12 chunks of 48 bytes (format 254), 12 chunks of 49. It is an example, not a maximum: `ms` has 9 digits after 100,000 s of `GetTime()` (583 bytes). Deflated, as the client sends it when it can, it needs far smaller chunks. |
| 35 | tree | `{"tree": 9, "tabs": [[11372, "Beast Mastery", 901], [11373, "Marksmanship", null], [11374, "Survival", 903]], "nodes": [[101, 1, 600, 1200, 5, [19552], [[102, 2]], [501]], [103, 3, 3600, 1200, 2, [19300, null], [], []]], "conds": [[501, 1, 901, 5, null, false], [503, 1, 901, 10, null, true]], "gates": [[102, 503]]}`, or `null` (HelloLink 0.23.1.23): the shape of the class's talent tree, every node bought or not, as this client's `C_Traits` gives it (the config and the tree as object 10 reads them; the calls and fields of the client's API documentation, the forever-branch mirror `Ketho/wow-ui-source-forever` at 28a0b34, "1.60.1 (71427)"). `tree`: the tree's id. `tabs`: each tab of `GetGroupDisplayInfoByTreeID`, as `[group, name, currency]`: `currency` is the tab's `traitCurrencyID` from `GetGroupCurrencyInfo`, `null` when the client gives none (it leaves out a group with nothing spent). `nodes`: each node of `GetTreeNodes`, in the client's order, as `[node, tab, x, y, most, spells, edges, conds]`: `tab` is the 1-based place in `tabs` of the first of the node's `groupIDs` that is a tab, 0 for none; `x` and `y` are `posX` and `posY` as the client gives them (the talent frame's place; their step for a tier and a column is not measured on this client yet); `most` is `maxRanks`; `spells` has the spell of each entry (`entryIDs`, at most 4): `overriddenSpellID`, else `spellID`, of the entry's definition, as object 10's `nodes` give it, so the two join by spell; `null` for an entry with no definition. `edges`: each of `visibleEdges` as `[targetNode, type]`, an edge from this node to the target (`type` is the client's `Enum.TraitEdgeType`; which types make a prerequisite on this client is not measured yet). `conds`: the ids of the node's `conditionIDs` and of its entries', each once. `conds` (the key): each condition that a node or a gate names, as `[id, type, currency, spent, level, gate]`: `GetConditionInfo`'s `type`, `traitCurrencyID`, `spentAmountRequired`, `playerLevel` (each of the last three `null` when the client gives none; a `type` that is not a number, or an `isGate` that is not true or false, makes the whole read `null`) and `isGate`. Which condition is the points-in-tab gate on this client is not measured yet. `gates`: the tree's gates (`GetTreeInfo`), as `[topLeftNodeID, conditionID]`. The ranks bought are not here: they are object 10's `nodes`, by spell. This client gives one spell a node, the same at every rank (HelloForever's saved data on the mini, written 13 Dec 2026: Mortal Shots at ranks 1, 2 and 3 all spell 19485; Efficiency at ranks 4 and 5 both 19416), so no spell of a later rank is here. Read once for each tree in a UI session (the shape changes only with the client's data, at a patch, which needs a new UI session), at a login, a `TRAIT_CONFIG_UPDATED` or the 30 s safety net until one read is whole. The object is absent (no directory entry, no chunks) until that first whole read in the UI session, as objects 31 to 33: a reader holds no object 35 before it. After it, `null` when a read fails or is secret, or when the tree has more than 200 nodes; a `null` is read again at the next mark. Past the other caps the rest is left out and the shorter text is kept: 8 tabs, 8 groups a node (a tab later in its `groupIDs` gives tab 0), 4 entries and 8 edges a node, 8 condition ids on one list, 100 conditions (a node may then name an id that `conds` leaves out), 20 gates. Whether a class tree on this client is under each is not measured: the live check, plan/01 section 38, counts them. Format 254 when it does not fit 12 chunks. A reader before #764 counts thirty-three objects for the stale time: install the reader first, then the addon. |
| 36 | account | `{"tag": "Tester#0000", "characters": [{"guid": "Player-1-0000ABCD", "name": "FakeHunter", "fullName": "FakeHunter Family", "class": "HUNTER", "race": "NightElf", "level": 40, "faction": "Alliance", "at": 1794516378}]}` (HelloLink 0.23.1.24, #768): who the account is, and the characters it has. `tag`: the account's BattleTag, `BNGetInfo`'s second value; `null` when the client has none yet, and for a failed or secret read. It is private: a reader keeps it on this machine, and HelloLink puts it in no saved file. `characters`: the register, `HelloLinkDB.seen` (section 11), which is one file for each game account; so it is that game account's register, not the whole Battle.net account's. Only the entries under a GUID, each once, the latest seen first (`at`, the client's `time()`, of the last login, reload or level up, or of the write that gave its family name). `fullName` as object 10's; `class` and `race` are the client's own tokens; `faction` is `UnitFactionGroup`'s first value (`Alliance`, `Horde`). A field the client did not give, or that an entry from an older HelloLink does not have yet, is `null`: it comes at that character's next login. At most 20 characters; when they do not fit 12 chunks, the latest 10, else 5, 2 or 1. Read again at the client's `BN_CONNECTED` and `BN_INFO_CHANGED` (a BattleTag that came after the login), at each write of the register, and by the 30 s safety net; at most one new version in 2 s. Absent (no directory entry, no 3 bytes of it in `HEAD3`) on a client with no `BNGetInfo`. Format 254 only when the BattleTag and one character do not fit 12 chunks. A reader before #768 counts thirty-four objects for the stale time: install the reader first, then the addon. |
| 37 | way | `{"seq": 12, "state": "shown", "why": null}` (HelloLink 0.23.1.27, #799): what became of a waypoint from outside. `seq`: the number of the request it speaks of. `state`: `shown`, `paused`, `arrived`, `cleared` or `refused`. `why`: one word for `refused`, else `null`. The words, and the request itself, are in section 12. Absent (no directory entry, no 3 bytes in `HEAD3`) until HelloLink took a request in this UI session, or found its own waypoint again after a `/reload`. |

JSON keys are exactly those shown; ignore keys you do not know. "Nothing there" is content
(`null`, `[]`), not a missing object.

## 7. When six bits do not hold

The addon cannot see the screen. With its depth setting on `auto` (the default) it starts
each UI session at depth 4 and falls back to depth 2 when a reader asks. With the setting on
`2` or `4` the player fixed the depth: the addon keeps it and looks at no request, so a
reader must not wait for a fall-back that the depth square never shows. A reader that finds
depth 4 unreadable asks by writing a field into the slot files that carry text into the
game (`hellolink write <AddOns> --strip-session <n>`):

```lua
HelloLink_Inbox = { seq = 1794516378971, text = "", slots = 200, strip = { session = 4711, depth = 2 } }
```

`session` is the number from the row's session squares, which are two-level and readable
when no six-bit frame is. `depth = 2` asks for 3 bits a square, and every HelloLink reads it.
Strip format 3 (`docs/specs/232.md`, part C) steps down by bits, one step at a time: 9 to 6,
6 to 3. A request for 6 bits names them, `strip = { session = 4711, bits = 6 }`; a request
for 3 bits is still written `depth = 2`. The reference reader asks for one step fewer bits
than the row has (its `ask` event carries `bits`), and so writes `depth = 2` for every row of
6 bits, in formats 1, 2 and 3. The addon takes `bits` (6 or 3) or `depth = 2` only when it is
fewer bits than the strip has now; a request never makes it step up. In `.parts.json`,
`hellolink write` keeps the session as `strip` and, for more than 3 bits, the bits as
`stripBits`. Ask when, over your last 200 frames at depth 4, more than 2 in 100
failed the check (count every frame as failed if you never read one), or when the two
nearest palette colours came back less than 12 apart (the largest of the three channel
differences, 0 to 255). The addon looks at a slot 30 s, 1, 2 and 5 minutes after the UI
loaded and every 10 minutes after that, and acts only on a request that names its own
session. Leave the request in every slot while the row shows that session (a later write of
a text must carry it over; `hellolink write` does). Each look uses one of the session's
slots (200 as installed); when they are used up the addon stops looking and keeps its depth.
Until the depth square shows 2, drop the frames that fail.

The slot file has four parts, each with one writer: the text (`seq`, `text`), this request
(`strip`), the assistant's cards (`assist`, `docs/specs/115.md`, section 6) and a waypoint (`way`, section 12). `slots` is
how many slots there are. A write through `hellolink write` replaces its own part and
carries the others over; a write of `strip`, `assist` or `way` keeps the top `seq` and `text`. With
HelloForever's assistant on, the addon also looks at the moments and after a question that
section 6 of that spec names, at any depth; never in combat; and with 20 slots left only
after a question.

## 8. Later versions

Version 1 only grows: bytes at the end of the fast block, `known` bits, object ids, JSON
keys. Ignore what you do not know. Version 2 is `docs/specs/213.md`: its row has the digit
6 or 3 in the depth square, and the reference reader reads both. Format 2 was the default in
HelloLink 1.0.0 (0.9.0 and 0.10.0 drew it after `/hlink strip format 2`). Version 3 is
`docs/specs/232.md`: the digit 5 or 7 in the depth square, then the layout square (below,
"Format 3 with lanes"); format 3 is the default since
HelloLink 1.1.0, and the only format HelloLink draws since 2.0.0 (the owner, 22 Nov 2026: formats 1
and 2 are legacy). The reader still reads all three, for the records of earlier play. A change of the layout, the finder, the bit order, a
frame field or the meaning of an existing field is a new version, announced in
`CHANGELOG.md`.

**The time section** (format 3, section id 4, HelloLink 2.8.0, #372): 2 bytes, big-endian, the
client's `GetTime()` in milliseconds, modulo 65536, when the addon built the frame:
`floor(GetTime() × 1000) modulo 65536`. It comes after the other sections. It wraps every 65.536 s,
so take the difference of two frames modulo 65536. With it, a frame changes each time it is built,
and so does its `seq`. The reference reader refuses a time section not of 2 bytes, and gives it as
a group of the state's `fast`: `"time": {"ms": 54919}`. A frame without it (an addon before 2.8.0)
has no `time` group. A reader that does not know id 4 skips it (`docs/specs/232.md`, section 6).

**The focus section** (format 3, section id 5, HelloLink 0.23.1.3): keyboard focus for an app reader. 1 byte:
1 while any edit box has the keyboard (`GetCurrentKeyBoardFocus()` is not nil: the chat, the auction search, mail,
a macro, a note), else 0. It differs from the state's chat bit 8192, which is the chat's box only. It comes after
the event ring and before the time section. When the client cannot say (the call missing, failing or secret), the
frame has no focus section: not known, never 0. The state group is not touched. A frame too long for its row
leaves out the rate section first (HelloLink 0.23.1.5), then the speed, pitch and breath sections together (0.23.1.9), then the soft section (0.23.1.6) with its soft name section (0.23.1.7), then the party section (0.23.1.10), then the focus section with the gains section (not
known), and only then trims its event ring. A row on which even that frame does
not fit keeps the frame before it up, as for every other group: a reader that must be sure the focus is current
checks that the time section moves. The reference reader refuses a
focus section not of 1 byte, and gives it as a group of the state's `fast`: `"focus": {"box": 1}`. A frame
without it (an addon before 0.23.1.3, or not known) has no `focus` group: a program that must know there is no
edit box treats that as not known. A reader that does not know id 5 skips it.

**The gains section** (format 3, section id 6, HelloLink 0.23.1.4): 1 byte, how many times an edit box gained the
keyboard, modulo 256. The addon counts it at every update of the game, not only when it builds a frame: an update
with a box focused after one with none counts one. A box that has the keyboard at one or more updates between two
frames therefore moves the count, which the focus bit alone cannot show. A box opened and closed inside one update
is not seen. Each span the addon cannot watch counts one, as a box may have opened then: an update the client cannot
answer (the call missing, failing or secret) after one it answered, the strip turned on again, and more than 0.5 s
with no update (the strip hidden with the interface, a long hitch). The frame's focus byte and its count come from
the same update's read. The gains section comes right after the focus section and only with it, and is left out
with it. The reference reader refuses a gains section not of 1 byte or not right after the focus section, and adds
it to the `focus` group: `"focus": {"box": 0, "gains": 17}`. A frame without it has no `gains`: a program that must
know no box opened between two frames treats that as not known. The count starts at 0 at each load of the addon (a
`/reload`, a login), which also starts a new strip session: compare counts only within one session. A key pressed
between two frames of one session went to the game only if both frames say `box` 0 and the same `gains`. The same
byte after a multiple of 256 gains is possible: the format sets no bound on the gains between two frames. A reader
that must rule that case out needs a bound of its own. A reader that does not know id 6 skips it.

**The rate section** (format 3, section id 7, HelloLink 0.23.1.5): the game's frame rate for a reader (spec #409,
`docs/specs/409.md` section 11, takes it from here, never from saved data). 1 byte: `GetFramerate()` as the addon
read it for its back-off (once a second), floored, at most 255. The frame carries the latest read, so the value can
be up to 1 s old. Before the first read, or when the call is missing, fails or is secret, the frame has no rate
section: not known, never 0. It comes after the event ring, the focus section and the gains section, and before the
time section. A frame too long for its row leaves the rate section out first, before the motion, soft, party and focus sections. The
reference reader refuses a rate section not of 1 byte, and gives it as a group of the state's `fast`:
`"rate": {"fps": 58}`. A frame without it (an addon before 0.23.1.5, or not known) has no `rate` group. A reader
that does not know id 7 skips it.

**The soft section** (format 3, section id 8, HelloLink 0.23.1.6): the client's soft interact target, for a walk that
must end facing an object (a mailbox) and interact with it. 4 bytes: the kind (1) and the entry id (3, big-endian) of
`UnitGUID("softinteract")`. Kind 0 there is no soft interact target (the GUID is nil); 1 a game object, 2 a creature,
3 a pet, 4 a vehicle (the entry is the GUID's sixth field, `Kind-0-server-instance-zone-ENTRY-spawn`, at most
16777215); 5 a player and 255 another kind (entry 0). When the call is missing, fails or is secret, or a GUID of kind
1 to 4 has no entry, the frame has no soft section: not known, never kind 0. It comes after the focus and gains
sections and before the rate and time sections. A frame too long for its row leaves the rate section out first, then
the speed, pitch and breath sections (0.23.1.9), then the soft section, then the party section (0.23.1.10), then the focus section. The reference reader refuses a soft section not of 4 bytes, and gives it as
a group of the state's `fast`: `"soft": {"entry": 32349, "kind": 1}`. A frame without it (an addon before 0.23.1.6, or
not known) has no `soft` group. A reader that does not know id 8 skips it. **Limit**: a client without the
`softinteract` unit token would answer nil, which reads as kind 0. This client has soft-target interact (the probe's
`GetCVar("SoftTargetInteract")` answered "3" on both accounts, 6 Dec 2026); the token itself is checked in the game
(`plan/01` section 21). Live on 7 Dec 2026 (the trading session's test at 02:21 on the mini, HelloLink 0.23.1.6) the
client answered: at a mailbox in Stormwind, kind 1 and entry 696264, the same through a whole turn of the body; the
interact key there opened the mailbox. The data's object id for a mailbox is 32349, so the entry differs from it;
the owner notes that each mailbox has its own entry (one mailbox measured), so the entry alone cannot find a mailbox
not seen before: the soft name section below.

**The soft name section** (format 3, section id 9, HelloLink 0.23.1.7): the soft interact target's name, for a walk
that must know what a game object is on its first visit. 2 bytes: the hash of `UnitName("softinteract")`, the same
hash as the target's name hash (section 5, group 7: the check of section 3 over the name's UTF-8 bytes, s1 then s2;
"Mailbox" is 52900), 0 when the client gives no name. Only for kind 1, a game object, whose entry differs from the
data's id; a creature's entry is its NPC id, so the other kinds send no name and their frames are as long as before.
It comes right after the soft section and only with it; a frame too long for its row leaves both out together. When
the call is missing, fails, is secret or gives no string, the frame has the soft section without it: the name not
known. The reference reader refuses a soft name section not of 2 bytes or not right after the soft section, and adds
it to the `soft` group: `"soft": {"entry": 696264, "kind": 1, "nameHash": 52900}`. A reader that does not know id 9
skips it. A reader compares the hash with the hash of a name from the data: two names can share a hash (16 bits), so
a match is a name that hashes the same, not proof. Live on 7 Dec 2026 (03:28:21, the mini), at the mailbox, the reader gave `"nameHash": 52900` with kind 1 and entry
696264, which matches the hash of "Mailbox" (`plan/01` section 22).

**The speed, pitch and breath sections** (format 3, section ids 10, 11 and 12, HelloLink 0.23.1.9): for a walk that
swims, rides or dives, and for its twin's calibration. Each comes only when the client can say, so a missing one is not
known, never 0; each read is the client's at the frame's build.

- **Speed** (id 10, 2 bytes): `GetUnitSpeed("player")`'s first value, the current speed in yards a second, in
  hundredths: `floor(v × 100 + 0.5)`, at most 65535. One value for every way of moving: run (7 yards a second by
  default), swim, a mount, an aura (Aspect of the Cheetah), a ghost; 0 standing still. The client keeps it secret in
  combat (the probe, `plan/05` section 26): then the frame has no speed section.
- **Pitch** (id 11, 2 bytes): `GetUnitPitch("player")`, radians, as a 65536th of a turn, modulo 65536, as the facing:
  `floor(radians / 2π × 65536 + 0.5) modulo 65536`. 0 is level; up is a small number (0.5 radians up: 5215), down
  just under 65536 (0.25 radians down: 62928). In water, forward goes where the body points, so a pitch down dives.
- **Breath** (id 12, 5 bytes): the BREATH mirror timer, found among the client's three (`GetMirrorTimerInfo(1)` to
  `(3)`): tenths of a second left (2 bytes: `GetMirrorTimerProgress("BREATH")`, milliseconds, / 100, rounded up),
  tenths of a second at most (2 bytes: the timer's max, rounded up; 600 for the 60 s seen in the probe) and flags (1
  byte): draining 1 (the timer's scale under 0), paused 2. When no BREATH timer runs (not under water), all five bytes
  are 0: max 0 is no timer. When a call is missing, fails or is secret, the frame has no breath section.

They come after the soft sections and before the rate and time sections, in the order speed, pitch, breath. A frame too
long for its row leaves the rate section out first, then these three together, then the soft sections, then the party
section. The reference
reader refuses a speed or pitch section not of 2 bytes and a breath section not of 5, and gives them as groups of the
state's `fast`: `"speed": {"ydx100": 875}`, `"pitch": {"angle": 62928}`, `"breath": {"flags": 1, "left": 544, "max":
600}`. A frame without one (an addon before 0.23.1.9, or not known) has no such group. A reader that does not know ids
10 to 12 skips them. **Not checked in the game yet** (`plan/01` section 25): whether this client has `GetUnitPitch`,
whether pitch is secret in combat, and the breath timer's scale while it refills.

**The party section** (format 3, section id 13, HelloLink 0.23.1.10; `docs/specs/685.md`, part A, is the contract):
what a program that heals a party it follows needs each frame. 4 bytes, then 3 bytes a unit:

- **follow** (1): 0 not following; 1 to 4 following `party1` to `party4`; 5 following a unit not in the party; 255
  not known. At `AUTOFOLLOW_BEGIN` the addon keeps `UnitGUID("target")` when the target exists and its name is the
  event's (a follow begun on the target); else it keeps no GUID. `AUTOFOLLOW_END` sets 0. A load of the UI starts at
  255: a follow can survive a load and no event says so. Each frame the GUID is found among `party1` to `party4`; 255
  when no GUID is kept or a party member's GUID cannot be read.
- **roster** (1): one more, modulo 256, at each `GROUP_ROSTER_UPDATE`; 0 at each load. A decision made on one roster
  is dropped when a later frame's roster differs. At that event the addon paints the four party level triples black
  in the handler, and colours them again only at the first level turn after it built the first frame with the new
  roster byte. A reader takes no health from a black triple (`null` in `more`).
- **keys** (1): HelloCast's binding generation (`HelloCast.generation`, 1 to 255) while a set of its bindings is in
  force, else 0 (HelloCast not loaded, off, or in its hold). Object 31 (section 6) is the manifest of that set.
  HelloLink calls `HelloCast.frameBuilt(keys)` with this byte (0 for a frame with no party section) each time it puts
  a frame up: HelloCast's hold counts from the first frame up with 0 (`docs/specs/685.md`, B3).
- **units** (1): bit 0 `player` (always set), bits 1 to 4 `party1` to `party4` (set when `UnitExists`), bits 5 to 7
  0. A record follows for each set bit, in bit order: **flags**, **known** and **auras**, 1 byte each.

The flags bits, each the client's answer this frame: 1 dead (`UnitIsDeadOrGhost`), 2 offline (`UnitIsConnected`
false), 4 aggro (`UnitThreatSituation(unit)` 2 or 3; known only for a plain number 0 to 3), 8 heal range
(`C_Spell.IsSpellInRange(2050, unit)`, Lesser Heal, with no fall-back: a character without the spell has it not known),
16 follow range (`CheckInteractDistance(unit, 4)`), 32 near (`CheckInteractDistance(unit, 3)`), 64 magic and 128
disease (a harmful aura of that `dispelName`). The known byte has the same bits: 1 when the client answered (a boolean;
for aggro the number), 0 when the call is missing, fails or is secret. A flags bit whose known bit is 0 is 0 and means
nothing: not known is never "no". The player's range bits (8, 16, 32) are never known.

The auras byte: 1 Fortitude missing, 2 Divine Spirit missing, 4 Shadow Protection missing, 8 Inner Fire missing (the
player only), 16 Weakened Soul on, 32 Renew on, 64 none yet, 128 known. Names are matched against
`C_Spell.GetSpellName` of the rank 1 ids (1243 and 21562, 14752 and 27681, 976 and 27683, 588, 6788, 139), so any rank
and the group version match. The magic and disease bits and the auras byte come from a kept aura scan of
`C_UnitAuras.GetAuraDataByIndex` over both filters. Only a whole scan counts: every aura read, each with a readable
name and dispel type (none is no type). Else the auras byte is 0 and the magic and disease known bits are 0. The scan
is dropped at the unit's `UNIT_AURA`, at `GROUP_ROSTER_UPDATE`, at `PLAYER_REGEN_DISABLED` and at every frame while
`UnitAffectingCombat("player")` is true (or cannot be read). Out of combat the next frame scans again; in combat none is
made, as the client refuses aura reads to an addon there.

When a party slot's `UnitExists` cannot be read, the frame has no party section. The section comes right
after the directory and before the event ring (the fast section stays first and the directory second). The ring's
length changes with each event and moves every byte after it, and rule 4 of the perf checks counts the squares painted
again. Its length is 4 + 3 × the set bits of the units
byte: 7 bytes alone, 19 in a party of five. A frame too long for its row leaves the rate section out first, then the
speed, pitch and breath sections, then the soft sections, then the party section (with the threat and fight sections), then the focus section: a program
that presses keys needs the focus bit most. The reference reader refuses a party section of fewer than 4 bytes (before
it reads byte 4), one whose units byte has bit 0 clear or a bit of 5 to 7 set, and one of another length. It gives the
section as a group of the state's `fast`: `"party": {"follow": 1, "keys": 7, "roster": 3, "units": [{"auras": 136,
"flags": 0, "known": 199, "unit": "player"}, {"auras": 129, "flags": 92, "known": 255, "unit": "party1"}]}`. A frame
without it (an addon before 0.23.1.10, or a frame that trimmed it) has no `party` group: the party state is not known
for that frame. A reader that does not know id 13 skips it. **Not checked in the game yet** (`plan/01` section 26):
which of these reads are secret in combat, whether aura reads give a party member's `name` and `dispelName` out of
combat, and whether `AUTOFOLLOW_BEGIN` gives the name on this client.

**The threat section** (format 3, section id 14, HelloLink 0.23.1.13; `docs/specs/685.md`, A6, is the contract): who
the mob hits, and each unit's threat. 13 bytes, built only with the party section, right after it; a frame too long
for its row leaves both out together. A frame with no party section has no threat section.

- **mob** (1): which unit the player's target's target is. 0 no target, or the target has no target; 1 `player`;
  2 `pet`; 3 to 6 `party1` to `party4`; 7 to 10 `partypet1` to `partypet4`; 11 another unit; 255 not known.
  `UnitExists("target")`, then `UnitExists("targettarget")`, must be plain booleans (else 255; false gives 0). Then
  `UnitIsUnit("targettarget", unit)` for each of the ten units in that order: the first plain true gives its code;
  with none true, an answer that is not a plain boolean gives 255, else 11.
- Then two bytes for each of `player`, `pet`, `party1` to `party4`, in that order: **state**, `UnitThreatSituation(unit)`
  (0 to 3; 254 nil; 255 not known: secret, failed or another value), and **per cent**, the third value of
  `UnitDetailedThreatSituation(unit, "target")` (0 to 100, rounded down; 254 nil; 255 not known, or outside 0 to 100).

The paint probe read these plain in combat for the player and the pet (`docs/SECRETS.md`); party units are not
measured yet. The reference reader refuses a threat section not of 13 bytes or not right after the party section, and gives it as the state's `fast` group
`aggro` (`threat` is format 2's group): `"aggro": {"mob": 2, "units": [{"pct": 41, "state": 0, "unit": "player"}, {"pct": 100, "state": 3, "unit": "pet"},
...]}`, all six units always. A reader that does not know id 14 skips it.

**The fight section** (format 3, section id 15, HelloLink 0.23.1.17; RA2, `docs/SECRETS.md` section 3): the fight
values that the paint probe read plain in combat and that no other section carries. 4 bytes, built only with the
threat section, right after it; a frame too long for its row leaves the party, threat and fight sections out together.
A frame with no threat section has no fight section.

- **flags** (1) and **known** (1), each the client's answer this frame: 1 the pet dead (`UnitIsDeadOrGhost("pet")`),
  2 the target in the client's interact distance 4 (`CheckInteractDistance("target", 4)`, about 28 yards; the client's
  answer only, no distance). A known bit is 1 only when the client gave a plain boolean; a missing, failing or secret
  answer, or nil, leaves both bits 0. A flags bit whose known bit is 0 is 0 and means nothing: not known is never "no".
  What the client answers with no pet or no target is not confirmed (`plan/01` section 33; false is likely): read bit 1
  with the state's "has pet" flag (fast group 5, bit 1) and bit 2 with "has target" (bit 2).
- Then one byte for each of `player` and `pet`, in that order: the threat state against the target,
  `UnitThreatSituation(unit, "target")` (0 to 3; 254 nil; 255 not known: secret, failed or another value). The threat
  section's state is `UnitThreatSituation(unit)`, the unit's highest state on any mob; this one is on the target alone.
  Party units are left out: no live read of them yet, the threat section gives their full state on any mob (0 to 3), and the party section's aggro bit only whether it is 2 or 3.

The section with its id and length is 6 bytes, 8 squares at 6 bits: the bytes after it keep their squares, so the
squares painted a second stay inside rule 4 of `docs/specs/232.md` (`tests/strip_perf_test.lua` on CI, 13 Dec 2026; a first
build of 10 bytes went over its bars: 770 of 759 squares a second in the play, 1025 of 1020 in the raid of 40).

Carried elsewhere, and so not here (RA2's gap analysis): the target's target as a unit (the threat section's `mob`;
the target flags 2 and 1), the per cent on the target (the threat section), the player dead (fast group 5, 64; the
party section's bit 1), a party member dead and its interact distances (the party section). The paint probe read these
plain for the player and the pet (`docs/SECRETS.md`); party units are not measured yet. The reference reader refuses a
fight section not of 4 bytes or not right after the threat section, and gives it as the state's `fast` group `fight`:
`"fight": {"flags": 2, "known": 3, "pet": 3, "player": 1}`.
A frame without it (an addon before 0.23.1.17, or a frame that trimmed it) has no `fight` group: not known. A reader
that does not know id 15 skips it: install the reader first or the addon first, either way.

### Format 3 with the computed palette (the digit 1)

`docs/specs/232.md`, part C, "The computed palette", and section 6 are the contract. The
reference reader reads these rows. The addon draws them only behind two switches, off by
default, until the hour on the capture stream passes (part C, "Measure first", steps 3 and 4). A
row with the digit 1 in the depth square has no drawn palette. It carries a ramp, and a reader
builds every colour from the ramp.

**The addon's switches** (format 3 only; both saved in `HelloLinkDB`, both shown in the reply to any
`/hlink strip <setting>` and in the settings window; `/hlink strip` alone shows the usage):

- `/hlink strip ramp on|off`: a row at 6 bits has the ramp (4 levels) in place of the drawn
  palette. Off, the row is the drawn palette (digit 5). `ramp off` also sets the bits back to 6.
- `/hlink strip bits 9|6`: with 9, a session starts at 9 bits, a ramp of 8 levels. 9 needs the
  ramp on: with the ramp off the addon refuses it in chat and keeps 6. It also needs depth
  `auto`: a fixed depth 4 keeps 6 bits.

A change of either switch starts the row at the top the settings allow. The addon draws level `k`
of `L` at `0.29 + k × 0.71 / (L − 1)` of full: 0.29, 0.526667, 0.763333 and 1 at 4 levels
(captured as 74, 134, 195, 255 on a screen that keeps the values). The floor 0.29 is the
addon's; a reader takes the levels from the ramp. The frame's bytes are the same whatever the
palette. At 9 bits the frame's bytes are packed 9 bits a square, by the rule of section 2.

**The steps down.** A 9-bit row steps to the 6-bit ramp row at `bits = 6`, and to 3 bits at
`bits = 3` or `depth = 2`; a 6-bit ramp row steps to 3 bits. The session stays at each step, so
a reader asks once for each step: the reference reader asks again when the row's bits change
in the same session (9, then 6), and starts its count of 200 frames again at the step.

| From | Squares | Part |
|---|---|---|
| 0 to 27 | 28 | as format 3 with the digit 5: finder, level triples, the digit 1, the layout square, the session |
| 28 | 1 | levels: the digit `L - 1`, 3 (4 levels a channel, 6 bits a square) or 7 (8 levels, 9 bits). Refuse another |
| 29 | `3 × (L - 1) + 1` (10 or 22) | the ramp |
| 39 or 51 | 2 + 3 × `more` | `more` and the further level triples, as format 2 |
| then | to the frame's end | the frame (format 3); black after it |

**The formula.** Code `i` (0 to L³ − 1) has red level `floor(i / L²)`, green level
`floor(i / L) modulo L`, blue level `i modulo L`. A frame square is one code, `log2(L³)` bits,
in the order of "Bytes from squares" (section 2).

**The ramp's order.** Code 0; then the codes L², 2L², …, (L − 1)L² (red rising, green and blue
at level 0); then L, 2L, …, (L − 1)L (green); then 1, 2, …, L − 1 (blue). At 4 levels: the codes
0, 16, 32, 48, 4, 8, 12, 1, 2, 3. `v[c][0]` is channel `c` of the first square; `v[c][k]` is
channel `c` of the square that drives channel `c` at level `k`.

**Do not assume black is level 0, and do not assume the drawn values.** The addon draws the
lowest level above black and chooses the levels. Take every level from the ramp of the same
capture.

**Naming.** Name a frame square channel by channel: the level `k` whose `v[c][k]` is nearest to
the square's channel `c`; of two equally near, the lower. The code is
`(red × L + green) × L + blue`. The reference reader keeps three tables of 256 entries and
builds them again when the ramp as read changes.

**`gap` and `leak`**, in capture units (0 to 255). `gap` is the smallest `v[c][k] − v[c][k − 1]`
over the three channels. `leak` is the largest distance, over the ramp's squares, of a channel
that the square does not drive from that channel's `v[c][0]`. When a channel does not rise
strictly (`gap` 0 or less), the row has no frame: `why` is `ramp`.

**Failed frames.** A frame counts as failed when its check fails, when its ramp does not rise, or
when `gap − 2 × leak` is under 12. Use a frame whose check holds, also when it counts as failed.
Ask for fewer bits (9 to 6, 6 to 3) when more than 2 in 100 of the last 200 frames of a ramp row
failed. A row with a drawn palette keeps the rule of section 7 (ask at once when `apart` is
under 12). The reference reader's `ask` event has `bits`, the bits it asks for (one step fewer than the
row's: 6 for a 9-bit row, 3 for a 6-bit row). The count of the last 200 frames starts again when a
session changes between a drawn palette and a ramp, or when the row's bits change (a step); it asks once
for each step of a session; its `state` event and its `rows` lines have `gap` and `leak`; its `depth` is `L` (4 or
8).

The hand-written rows are `tests/vectors/ramp3.json`: rows as captured colours with the game
around them, each with its codes, `gap`, `leak` and the frame's bytes.
`reader/hellolink/tests/ramp3.rs` reads them with the reference reader.

### Format 3 with lanes (the layout square)

`docs/specs/232.md`, part C, "Lanes", and section 6 are the contract. The reference reader reads
these rows. The addon draws them only behind a switch, off by default, until lanes have their
measure on the stream and their hour (spec 232, section 11).

**The layout square** is square 21 of a format 3 row, after the depth square: the digit
`lanes − 1`, 0 to 3. Refuse a row whose layout square is 4 to 7. A row with the digit 0 has one
lane, as before.

**The lanes.** A lane is a screen line of squares. Lane 1 is the row's own line. Lane `k` is
`k − 1` squares under it, and starts under the frame's first square: the same column, the same
square size. The fixed head (finder, level triples, depth, layout, session, levels square, palette
or ramp, `more` and its triples) is in lane 1 only. The palette and the ramp of lane 1 serve every
lane. The frame's squares run along lane 1 to the game's right edge, then along lane 2 from its
start, then lane 3, and so on. The bits in the squares and the order of the bytes are those of
section 2, "Bytes from squares", as if the lanes were one line: lane 2 goes on where lane 1
stops, in the middle of a byte when the bits fall so. Black follows the frame's last square, in
whatever lane it ends.

**A lane's length.** Lane 1 holds the frame's squares from its first to the game's right edge.
Each lane under it holds as many. A reader takes the game's right edge from the capture's right
edge: the reference reader takes `round((width − x0) / w) − first` squares a lane, where `width`
is the capture's width, `x0` the row's left edge, `w` the square's side and `first` the frame's
first square. The addon takes the game's width from `GetPhysicalScreenSize`. **ACCEPTED
limit**: so the capture's right edge must be the game's right edge (the game full screen, as the
owner plays it). A game in a window is not tested. A frame that fits lane 1 does not depend on
this.

**The addon's switch** (format 3 only; saved in `HelloLinkDB`; shown in the reply to any
`/hlink strip <setting>` and in the settings window):

- `/hlink strip lanes 1|2|3|4`: the lanes, 1 by default. More than one lane needs format 3 and
  squares of 1 pixel: otherwise the addon refuses it in chat and keeps the lanes. At another
  size or format the setting is kept and the row has one lane.

More lanes are more room, not more squares painted: the chunk stays at most 128 bytes (the paint
budget, spec 232, section 4 B), so at the full width of a display a frame fits lane 1 and the lanes
under it stay empty. The lanes fill only when the row is narrow (a game window, or the row placed
far to the right). Before a chunk, a row keeps room for the rest of the frame at its longest
(`HEAD3`, 213 bytes in format 3 with 27 objects, 216 with 28 since HelloLink 2.5.0, 220 with the time section since 2.8.0, 228 with a ring of 8 actions since 0.21.0.3, 231 with object 29 since 0.23.1, 234 once object 31 exists in the load since 0.23.1.11 (HelloCast's first set: the row is then laid out again), 3 more once object 32 exists (0.23.1.16) and 3 more once Syndicator's interface is there (object 33, 0.23.1.18), each the same way; 3 more for object 34, always, since 0.23.1.20 (234 with no object 31); 3 more once HelloForever's outbox (`HelloForeverOutbox`) is a table in the load (object 30, 0.23.1.21), the same way; 3 more for object 35 (0.23.1.23) and 3 more for object 36 (0.23.1.24) and 3 more for object 37 (0.23.1.27), once each is there; the focus section of 0.23.1.3, the rate section of 0.23.1.5, the soft section of 0.23.1.6, the motion sections of 0.23.1.9 and the party section of 0.23.1.10 are not in it: a frame too long for its row leaves the rate section out first, then the motion sections, then the soft section, then the party section, then the focus section, then trims its ring); when its place, size and lanes leave no byte for a chunk, no
object reaches a reader, and the addon says so while the strip is on (since HelloLink 1.25.0): in
the reply to any `/hlink strip <setting>` and in the settings window. Seen on 22 Nov 2026 on a 2560-pixel display:
at `/hlink strip at 2400 0` and 6 bits, 4 lanes held no frame at all; at `2300 0` they held a
chunk of 128 bytes. The reference reader's capture stream covers 4 lanes for a row of 1-pixel
squares. Its `rows` lines have `lanes` for a row of more than one lane, and its record has
`lanes` when they change (section 10).

The hand-written rows are `tests/vectors/lanes3.json`: a row of 2 lanes at 3 bits and a row of 4
lanes at 6 bits with the ramp, whose bytes cross the lanes' boundaries, as captured colours with
the game before, after and under them, and the layout squares a reader refuses.
`reader/hellolink/tests/lanes3.rs` reads them with the reference reader.

## 9. Test vectors

`tests/vectors/strip1.json` has one state, the frame's bytes (`frame`, 139 bytes), its
squares at both depths, the object it carries, and what the level squares read. Two images
are that row as the addon draws it at 2 pixels a square, from the image's top-left corner:
`tests/vectors/strip1_depth4.bmp` and `tests/vectors/strip1_depth2.bmp`. A reader is right
when it gets the state, the session 4711, the seq 9, the object and the levels 76, 83, 12
and unknown from each image. `reader/hellolink/tests/vectors.rs` does that with the reference reader.
`tests/make_vectors.py` made the files; #195 step 3c deleted it, and the files stay.

`objects` in the same file has eight more frames of that state, each with one whole object
in one chunk: a waypoint, a waypoint of `null`, the rested XP, a route, a route of `null`,
the character, the next steps and a fight baseline (ids 7, 7, 8, 9, 9, 10, 11, 12). For each:
`text`, `bytes` (the joined object: format, text, check) and `frame`. A reader is right when
it joins each frame to the id and the text.

## 10. The reference reader's local API

One display takes one capture stream (section 1), so two readers cannot run side by side.
A second program on the same computer asks the one reader instead:

    reader/target/release/hellolink watch --serve 8787

A program that keeps the reader running for play starts it from an installed copy, never
from a git checkout, where a checkout or a branch switch would change the code it runs next:

    reader/target/release/hellolink install-reader
    ~/Library/Application\ Support/HelloLink/reader/hellolink watch --serve 8787

`install-reader` copies the program (`hellolink`, which is also the assistant program,
`docs/specs/115.md`, section 7), the capture tool's source and a `VERSION` file (the commit)
into that folder (`--to <dir>` for another). It refuses, and changes nothing but the lock file
beside the folder, when the program was not built from the commit, when the folder holds
anything but a whole earlier install, or when the reader or the assistant program runs from
the folder (each holds that lock while it runs). The earlier install is kept beside the new
one as `reader-previous-<n>`. After a merge that changes them, when nobody plays: stop both,
build (`cargo build --release --locked` in `reader/`), install, start them again. The
assistant program runs beside the reader:

    ~/Library/Application\ Support/HelloLink/reader/hellolink assist --addons <AddOns> --reader http://127.0.0.1:8787

With `--pulls <dir>` the reader appends a line for each pull (in combat, then out of it) to
`<dir>/<date>.jsonl`: samples at 5 a second, the hostile nameplates in the fight, their threat and
targets (#361). The format is `docs/PULLS.md`. `replay <record> --pulls <dir>` builds the same lines
from a record.

With `--fights <dir>` (#449) the reader appends a line to `<dir>/<date>.jsonl` for each new revision of a
fight record that the strip sends as object 30, and `{"key", "rev"}` to `<dir>/index.jsonl`; after each line it
says a `fight` event (`kind`, `key`, `rev`, `char`, `file`, `line`). The format, the retry of a failed write and the
counts are `docs/FIGHTS.md`. The reader takes a format-3 chunk of object 30 with a count up to 64 (every other
object: 12, and 12 in formats 1 and 2). A whole object 30 is never an `object` or `stale-object` event and is not
in `/state`; without `--fights` it is dropped.

With `--record <file>` the reader also appends a record of every capture to that file, for
measurement offline (#178): how many bytes another format would need, how often a frame was
lost, how the palette moved. The first line of each run is `{"record": 1, "started": <Unix
time>, "colour": "srgb"}` (`colour`: the capture stream's colour space, below; a record
written before 22 Nov 2026 has no `colour` and is in sRGB); then comes one JSON line a capture:

| Key | When | Value |
|---|---|---|
| `t` | always | seconds since the run's first capture, to the millisecond |
| `at` | the run's first capture only (since 30 Nov 2026, #398) | its Unix time, to the millisecond: the run's time anchor, so a line's Unix time is `at + t` (`started` is when the record was opened, which can be earlier); a record of an older reader has none |
| `frame` | the frame's bytes changed | the frame's bytes (section 3), hex |
| `depth` | the depth changed | 4 or 2; 8 for a ramp row of 8 levels (section 8) |
| `levels` | the level squares changed | the four per cent values of section 4, `null` for unknown |
| `palette` | the palette as read changed | 64 `[red, green, blue]`, 0 to 255 |
| `ramp` | the ramp as read changed (a row with the digit 1, section 8, in place of `palette`) | 10 or 22 `[red, green, blue]`, 0 to 255 |
| `lanes` | the lanes changed (format 3, section 8, "Lanes"); not written while they stay 1 | 1 to 4 |
| `why` | the capture gave no frame | the reason |
| `bad` | bytes were read, but no frame passed | the bytes as read, hex: the whole failed frame, or as much as was read when the frame ran off the image |

`depth`, `levels`, `palette` and `ramp` are written also on a capture whose frame failed. A
`palette` forgets the last `ramp` and a `ramp` the last `palette`, so a switch between them is
always written; a replay takes `gap` and `leak` from the last `ramp`. A row cut
short before its frame begins (in its palette) is no row to the reader, and `no row` here. A capture
with no change is `{"t": ...}` alone. The captures with which the reader looks for the row
(at the start, when it looks again, and each display's image in the slow fall-back) are recorded too: one line each, `why` `no row` when
the row was not on it. The stream gives a capture when its rectangle changes; the rectangle runs
from the row to the display's right edge, so a change of the game beside the row also gives a
line. An estimate, not measured: with ten new frames a second (the default dwell) and a frame
of about 330 bytes, a record grows about 25 MB an hour. A record that cannot be opened or written (a full
disk) is said once on stderr; the reader reads on and records nothing more until its next start. The record holds the character's state: the
place, the money, the bags, the name in object 10. It stays on this computer; never commit one.

To read a record back, `reader/target/release/hellolink replay <file>` feeds it through the
same Watcher as `watch` (section 8) and prints each event that `watch --json` said, one JSON
line each, with the capture's `t` added. Each run's header comes out as `{"kind": "record",
"started": ..., "colour": ..., "at": ...}` (`colour` as in the header, `"srgb"` when it has none; `at`, #787,
the Unix time of the run's first capture, its `t` = 0, left out when the record has none: `t` begins at 0 again at
each start in one file, so an event's own time is `at` + `t`), and a
new Watcher starts with it. A line with only `t` is the last good
frame again. The record holds no picture, so the replay knows only what it holds: the
session is the frame's, a capture with no frame keeps the last depth and levels (but a row of
squares too small to read, which has no depth live either, so it is no failed frame), and at
depth 4 the palette gives how far apart its colours are (the `ask` of section 8). Not in a
record, so not replayed: which captures were the search's (the reader feeds them to no
Watcher; a replay does, which can add a `relocate` and an earlier `state` when the reader
starts or looks again), time passing with no capture, and the reader's `waiting` line.

With a row of format 2 (`docs/specs/213.md`) the events gain fields. A `state` has `format`
(2), `more` (the further level triples, per cent or `null`) and `keyAge` (seconds since its
keyframe first came). A `stale` comes 1.5 s after the keyframe, not 3 s after the last
`seq`. A delta whose keyframe is not held says no `state`. An `object` has `session`. An
object of format 253 ("secret now") has `"secret": true` on its event, and `/state` keeps the
last copy with `stale` and `secret` true, until a version that can be read. A `bad-object` (`id`, `version`, `why`) says that an
object came whole but could not be read. A record (`--record`) has `more` when it changes.
With `--names FILE` the reader keeps the names of object 25 (`"kind:id": [name, hash]`) in
FILE across runs, puts a name over the one held when its hash changes, and gives them in
`/state` as `names` (only when it holds any).

No picture while the game is not running (#348; the owner, 24 Nov 2026: "if game is not on don't
bother to read the screen. it's privacy issue"). The reader asks whether the game's own program
runs (below; at most 2 s for the whole check) before each search; again before a search reads the
displays (a game that quits closes its window seconds before its process ends) and before each
capture of a display; before a row found or a remembered place is streamed; before each turn of
the slow fall-back; and every 2 s while a stream runs. While the game does not run, it takes no
picture of any display or window: no list, no look, no stream, no `screencapture`. A stream is
left at its first turn after the next check (a turn comes at least every 0.5 s; the check waits at
most 2 s), so usually 2 to 3 s after the game's end and at most about 5 s (more only when `pgrep`
or `lsof` hangs and is stopped). It says `waiting` with the `why` "the game is not running" (once
a minute, as every `waiting`) and asks again every 2 s. A check that fails (`pgrep` or `lsof` exits
with an error, or gives no answer in time) counts as not running, and its `why` says so: "the game
is not running (its process could not be checked: ...)". The check: `/usr/bin/pgrep '^World of
Warcra'` lists the candidates by name (macOS compares the executable's name, kept to 15 or 16
characters, and the base name of `argv[0]`), and the game runs when one of them has the game's
executable as the kernel knows it (the first program text `/usr/sbin/lsof -a -p <pid> -d txt -Fn`
lists; on Linux, `/proc/<pid>/exe`): with `--addons <flavour>/Interface/AddOns`, exactly the
installed `<flavour>/World of Warcraft.app/Contents/MacOS/World of Warcraft` (its real path); with
no `--addons`, any program whose path ends so. Not the command line (`pgrep -f`): a shell whose
arguments name the game's path matches `-f`, and on 24 Nov 2026 at 11:33 the reader of #349 took a
capture with the game closed. Not the name alone: the game's launcher, `World of Warcraft
Launcher`, has the same 15 characters, and a process can set its own `argv[0]` (review of #351).
The tests give the command-line pattern of a stand-in process in `HELLOLINK_GAME_PROCESS` (an
empty one is not taken).

The capture takes the game's own window (the application "Wow") since 23 Nov 2026, not a
rectangle of a display, so that another window over the game does not hide the row (the owner's
decision of that day; `docs/owner-decisions.md`). The search lists the game's window first
(`strip_capture --window Wow list`: one line, index 0, the window's size in pixels) and looks for
the row in it; the stream then takes the same window (`--window Wow stream 0 ...`), the rectangle
from the window's top-left corner. When the game has no window, or its capture gives no frame (a
minimised window), the search looks at the displays as before. A window whose frames show no row
(most likely a loading screen, as at a `/reload`) is no row for that search: the reader waits and
looks at the window again, five searches in a row, then once at the displays, so that a
window that never shows the row cannot hold it from a display that does (seen 23 Nov 2026: at two
`/reload`s it turned to a display, which then showed the row, and stayed there; the window's frames
were not recorded). On a display while the window comes first, after 10 s (then 20 and 40 s, then every 60 s; a
frame from the window starts this again, #475), the reader says `waiting`
("looking at the game's window again") and looks at the window once, the list and the frame within
3 s, and not while the game does not run: when it
shows the row the window is streamed, else the same display again, with no search (#395: on the
MacBook Pro the window stream gave no frame for 27 s, the search took display 0, and the reader
stayed there until the next restart; the stops came during heavy builds there, the cause is not
known). While the window cannot be read, each look leaves a gap of a few seconds in the display. A place in
the window has the display -1, in the reader and in the file of `--remember`, so that a restart
streams the window again. A remembered place is taken at the start only when it is of the source
the search reads first: with the window first, a display's place (kept when the window showed no
row) is not taken, and the start looks at the window again (seen 23 Nov 2026: the first start after
the install streamed a remembered display). `watch --display` takes the displays only (a remembered
-1 is not taken then). The tool picks the
largest window of "Wow" at the normal window level (layer 0) at each call (ACCEPTED limit, review
of #316: the game has one main window; a stream that no longer shows the row sends the reader to
search again). Since 22 Dec 2026 it picks among the windows of the game's process only: the reader
gives each listing, look and stream of the window the process id of its last game check
(`--window Wow --pid <id>`), so that at a restart the tool does not take the window of the other
process (review of #666). When that process has no window, the tool picks by the name alone, as
before, and a wrong id never leaves the reader blind. A stream with `--shots` then says so in the
reader's log (`the capture tool: window: process <id> has none; the window of process <other id>`).
The commands below leave `--pid` out. A tool given with `--capture` must take `--pid`. Windows at other levels are left out since #547: on 4 Dec 2026 the game held an
off-screen menu window (layer 101, 2333 x 3057 points) larger than its own, which gave no frame
and sent the reader to display 0. When
the search finds the row on a display, not in the window, the reader says so on its error output
("the row is read from display N, not from the game's window"). A remembered place in the window
is not used with `--colour display`. Also ACCEPTED (review of #316, round 2): a Ctrl-C while the
window is listed lets the display list notice it; the hand-over of a found -1 to the stream is tested through the stream's
command and a remembered -1, not a stubbed search. A window is taken in
sRGB only: with `--colour display` the reader looks at the displays. Not seen yet: the window read
while it is covered, on another Space or minimised (`plan/05`, the window-capture box).

The start since #651 (target: under 1 s from the first frame of the window that shows the row to
the first decided state; the owner, 8 Dec 2026: no time or schedule, all by triggers). With the
window first, the row is found by a look at the window, and then read by the window's own stream:

1. The reader lists the game's window at each game check. Not listed yet: `waiting` with `the
   game's window is not listed yet (<why>)`, where `<why>` is the failed listing's reason (`no
   list of the game's window in 3 s`, or the tool's `no window of Wow to capture`); with no
   `(<why>)` when the list has no window (#651). Not listed for 60 s since the game start (a
   minimised or hidden window): the search above, the displays too.
2. The window listed: one look at it (the row first, #651, the redesign of 9 Dec 2026). The look
   takes the listed size and lists the window no more: one frame of the window's top 64 lines;
   one look in ten (`WHOLE_WINDOW_EVERY`) then reads the whole window too, for a row the player moved
   down (the owner, 12 Dec 2026: a 4K window is 59 MB a frame). All in `capture::START_WAIT`
   (30 s since #829; 15 s since #709; before, `LOOK_AGAIN_WAIT`, 3 s. Under load a stream's first frame takes up to
   about 10 s, #103. The mini's looks of 12 Dec 2026 got no frame from a stuck replayd, not from
   the 3 s). While the looks see no row, they come back to back: the listing, a game check, the look,
   a game check, and the next listing. A look that gave a frame with no row is a miss: its frame
   paces it, and the next listing comes at once. A look that gave no frame (a capture error,
   Ctrl-C, no frame in its wait) is a failure: the next listing comes after `STREAM_PAUSES[0]`
   (2 s), a fixed pause with no growth, so that a capture that fails at once does not loop the
   looks as fast as processes start. The pause can delay the start: a failed look can miss a row
   that already shows, and the row can appear during the pause (review of #666). A look with no row says `waiting` with `no row in the game's window yet`; a look with no frame says `the game's window gives no frame (...)` (12 Dec 2026: macOS's capture service, replayd, gave every capture 0 frames on the mini for hours; since #770 the reader restarts it after 3 such looks, section 1; by hand as in `tools/diagnostics/README.md`)
   when that `why` is new, and again after 60 s, as each `waiting` is said. Before each capture
   after a wait (the listing, or the capture before it), the look asks whether the game runs, and
   it takes its time left after that check. No process starts after Ctrl-C (a capture, a listing,
   a check). A listing ended by Ctrl-C, or one that left a pipe's reader thread, ends the look and
   the search, as a capture does. A listing or a look of another game process than the one before
   it starts nothing: the new process's window is listed.
3. The look sees the row: the reader starts one tool on the whole window: `--window Wow --shots
   stream 0 0 0 <width> <height> <fps>`, with `--frames` on or off (the frames are `HLC2`). No
   stream of the game's window starts before a look has seen the row, but for the one after a
   silence ("After a silence", below). The look's own row, when
   its frame decoded and gives a state, is the first decided state at once: the stream's start,
   its first frame and the row's band take seconds (C - B was 4.08 s and 2.39 s at two game
   starts on the mini on 9 Dec 2026, before this rule). A look whose frame did not decode gives no
   state, and neither does a format 2 delta whose keyframe the reader does not have
   (docs/specs/213.md, section 6): the stream gives the first one (step 4). The game is checked
   again after the look's state is told (the telling can wait for the output or the slot file's
   lock): a game that ended meanwhile gets no
   stream. ACCEPTED (the lead, review of #669): a short `stale` may come between the look's state
   and the stream's first state. A state goes `stale` when it is not fresh for 3 s (strip format
   1) or 1.5 s (formats 2 and 3, `KEY_OLD`), and the stream's start can take longer. A state of
   format 1 or 3 is fresh at each new frame; a state of format 2 is fresh as its keyframe, so it
   goes `stale` 1.5 s after the last keyframe even while new deltas come. It is honest, and the
   callers already handle `stale`.
4. Each frame is read for the row: its top 64 lines first, then the whole frame. The stream stays
   on the whole window until a frame shows the row; there is no find band and no look after a
   time. A frame of the whole window whose row decoded is fed to the state too, so that a state of
   format 1 or 3 stays fresh (no `stale`) while the row's band is asked and switched; a state of
   format 2 stays fresh only while its keyframes come (step 3).
5. The row found: a `band` line narrows the stream to the row's band (or the trade area's band,
   with the row in it). The frames of that size are the strip; the first decided state came before
   them, from the look or from a frame of the whole window. The tool is not started again.
6. A failed start goes back to step 2 at once: the same rule, the row first. There is no count of
   failed starts and no fall-back to the search.

Why the row first (#651; replaces the 3-try fall-back of #660 and the reopen of #662). On both
Macs, 8 to 9 Dec 2026, each window stream started during the game's load ended with
`application connection being interrupted`. On the mini at 00:29 on 9 Dec, the window's streams
were interrupted at 26.10 and 29.70 s; a frame of the window came at 35.30 s and the stream opened
again; it was interrupted at 38.75, 42.18 and 46.05 s; then the search went on until the game's
next start, with its pauses (`STREAM_PAUSES`), and its start note gave B at 62.08 s with seq 152:
the strip was up long before the reader saw it. On the MacBook Pro at 00:21 the stream opened again
at 60.86 s worked, and B was 61.16 s with seq 6. A frame of the window proves only that capture
works, not that the load has ended. The addon draws its row only once the game's UI is up, so the
row is the only sign of the load's end that the reader has. HYPOTHESIS, not proved: a stream
started after a look saw the row is not interrupted. The live check that settles it is in
`docs/plans/651.md` (Divergences).

After a silence (#810). A stream that showed the row and then gave no frame for 1 s or more when it is left (nothing new for
3 s) went silent. The first stream after it starts with no look: the window is listed, the game is checked, and the stream
starts on the whole window. When the capture service is slow, each start costs seconds, a look's as a stream's: at 04:16 on
22 Dec 2026 the look took 11 s and the stream after it 4 s. The place is not taken from before: the size comes from the new
listing, and the stream's own frames find the row, so a window that moved or changed its size, and a row at another place, are
found as before. The look comes first again when the stream's frame shows no row before a band is asked (the stream is left at
that frame), when the stream fails (a failed start, counted as each other), when the window is not listed, for another game
process, and for a row that went away while the frames came. The cost: when the service gives nothing at all, a failed stream
takes the place of the first failed look, so the restart of the service comes at the third failure and not at the second look.

The cost of the looks, from the code (not measured). Each command that the reader runs starts 2
processes: the command and a keeper of its process group (`sleep`). A loop with a miss runs one
listing, a game check, the capture of the top 64 lines, and a game check; one look in ten also
captures the whole window, with one more game check (12 Dec 2026). A game check is `pgrep`, then `lsof` for each process named as the game
(one, as a rule). So a miss starts up to 18 processes (9 commands, 3 of them the capture tool),
and more for the signals that stop a capture. A capture that gives no frame waits for what is left
of the look's 30 s (`START_WAIT`); a capture that fails ends the look at once, and the pause of 2 s follows. So a miss
takes as long as its captures and checks, up to about 30 s for the captures, and a failed look
comes at most once in 2 s. The CPU of a look is an estimate: the process starts, `replayd`'s set-up of
each capture, and the reader's read of one whole frame (a 2560 x 1440 window is 14.7 MB of
pixels). The live check measures a part of it (`docs/plans/651.md`).

One switch at a time. After a `band` line, no frame is the new band until `band: on`; from then
on its frames are told by their size. Each band of the window starts at x 0 and the window's top
and is the window's width wide, so two bands of one size are the same band, and each switch (the
whole window to the row's band, then to a larger band) changes the size. The trade area's larger
band is a `band` line on the same stream; a refused one is not asked again on that stream. A
refused row's band, or `shots: band outside window`, is a failed start at once, at the receive
that brings the refusal: the next start lists the window again. A stream that ends or fails before
its first frame with pixels is a failed start too, and the reader goes back to the looks at once
(step 2). So is a stream that gives nothing for 30 s (`START_WAIT`; 15 s before #829, 5 s
before #804), or only layout records for 5 s (`LAYOUT_START_WAIT`), both checked at each receive. A still
picture while the find runs (a login or loading screen: frames came, then no new sample) is no
failure: the stream stays, with no limit, until it ends, fails, is refused or shows the row. A
failed start of the window's own stream goes back to the looks with no pause; a failed stream of
the search or of a display is tried again after its pause (`STREAM_PAUSES`). Its note is `the
capture stream does not answer (<why>): it is started again at once, once a look at the game's
window sees the row`. When a stream's frame comes after such a failure, or after a look with no frame, one line
says so: `the capture stream answers again after N s (last error: <why>)`, one for each stall (#792). `N`
counts from the last frame of a stream, or, with none since the game's start, from the first failure. A
refused rectangle is no stall, and another process of the game starts with none. The reader never waits for a game event while the game runs (#660, the live
fault of 8 Dec 2026 at 18:14 on the MacBook Pro).

A game start or end is a change of the game's process id at a check that could see the process: a
game that the reader saw end, or a new process id with no check between that saw the game not
running. Each one clears the start's times and its looks, so the new start begins with the looks
at the window (step 2) and has its own start note. A band-only tool prepared for the last process
(after a refused `--shots`) is dropped. A place of the last process (a search's, or a look's from
a display) starts no stream either, and so does a place whose listing before its stream, or
whose `--remember` write, saw the game end or change. A place that the last process gave back
to try again (a display's after a look at the window that saw no row, a larger band, a place
whose listing saw no game) is dropped at the first check that sees a new process: the new
process gets its own listing or search first (review of #667). A place of `--remember` has no
process and waits for the game, as before. A stream that sees another process at its
game check (each 2 s) is left, and the new process starts from the looks. A tool that answers
`shots: ready` when the game is a new process gets `shots off`, and no `shots` again; the order
ends with the reason `the game is a new process` (#409, section 4, step 3). So does an order whose
`shots: ready` is not read yet when the stream's own check sees a new process: the reply may be
queued or not sent yet. A new process means that the last game ended, and a game end ends the
order too. The next tool gets no `shots` for that order (review of #667, round 1 of #668). A check that fails (a timeout) takes no picture, as
before, but is no game start or end: the start keeps its times and its looks. Only the row's band in use clears the count of
failed streams in a row (the count of the note that names `killall replayd`; a tool's first frame
does not clear it). At the first frame of a stream with no row, the reader lists the window again: a window that grew after its listing gives the old size, which the tool takes and
which then shows as the whole window; a new size is a failed start, and the next start streams
the new size. A remembered place starts no stream and gives no band, and a find run does not write
the `--remember` file (only the search below writes it); at each game start a find run drops the
display's place of the last game, so that the window's listing comes first and the 60 s rule
holds. Only a tool that refuses `--shots` with `usage:`, or that answers `control: not understood:
band ...`, turns this off for the run: the search by one-frame looks, as before. `GET /band` gives
only frames read as the strip's band, and never a frame of the whole window's size: while the
row's band is the whole window (a strip near the window's bottom, or a window as small as the
band), `GET /band` gives no new frame. Each selected frame has one line in `strip.jsonl` while an
order is in force: a frame of the find, a frame of a band not answered yet, the frame that comes
with a refusal and the frame in hand when the stream is left (null fields when the row was not
decoded), and each frame read as the strip's band.

Notes on stderr: `start: the game's window listed at A s, the strip's first frame at B s (seq S),
the first decided state at C s, the stream's first frame fed at D s` once at each game start, when
B, C and D are known (a start whose stream feeds no frame, as when the game ends first, gives no
start note). With no stream (no capture tool: one screencapture a frame), the note comes at C,
with `no stream` in place of the D part. With the window listed, B is the
reader's clock when the look that saw the row ended, and S is the seq of that look's frame (#651,
the row first): the look's frame has no display time. C is the reader's clock when the first
decided state is given to the callers (`/state`, `/events`, the output). When the look's frame
decoded and gave a state, C - B runs from the end of the first look that saw the row to that
state's publication: the game check after the look, and the state's hand-over (step 3). When that
check fails (a time-out), the reader keeps B and lists and looks again, so C - B includes those
retries too. When the look gave no state, the stream's start, its first frame with the row, the
decode and the hand-over are in C - B as well. D is the reader's clock when the first frame of a stream was fed to the state (a frame of
the whole window with the row, or a frame of the band), taken at the feed: a game check between
the frame's receive and its feed is in D. D - B measures the stream's own start apart from C. C - B
does not count the time from the row's first appearance to the end of the look that saw it: a
miss can end just before the row shows, and the next look can end some time later (no bound is
given, review of #667). A failed look can also miss a row that already shows, and the row can
appear during the 2 s pause after it; that time is not in C - B either (review of #666). Right
after the start note, `looks: N (M with a frame, F failed) at the game's window before the first
decided state, T s in all, the longest L s; listings: K (U not listed), T2 s in all, the longest
L2 s` gives the looks of this start (step 2), those that gave a frame and those that gave none
apart, with their time in all and the longest; and the listings of the looks' loop (step 1),
those that gave no window apart, with their time in all and the longest. These are the data for
the live check of their cost, and for the next step of `docs/plans/651.md` (one listing a game
start). The looks and the listings are counted up to the first decided state. The line follows
each start note, of either form. A start by the search, with no listing of the window, gives `start: by the
search, with no listing of the game's window: the first frame that showed the strip at B s (seq
S), the first decided state at C s, the stream's first frame fed at D s` (or `no stream`). There B
is the first frame of a stream that showed the
row (the search's look before it is not counted), at its own display time (`display_ns`), put on
the reader's clock by the least offset (the read time less the display time) of the start's
frames up to and with that frame (without one, the time the reader read the frame). So B is never
after the frame's own read, and never after C; B is late by the least queue delay seen up to that
frame, so C - B is short by that delay (#664). `watch --display` gives
no start note. All times are from the reader's start. `the capture tool: <line>` for each line of
a `--shots` tool's stderr that is not a `band:` answer or a `shots:` line, while it runs and at
its close; `the capture tool refused --shots: ...` when the tool refuses `--shots`.

Frames of the game's window on demand (#409, `docs/specs/409.md`; it replaces the second stream
of #377), for a program that needs to see the game, such as a test of movement. The strip's own
stream saves them: the capture tool cuts the band from the same samples as before and, on an
order, also saves every n-th sample of the whole window as a JPEG. There is no second stream.

- **The capability.** `watch --frames` turns it on for the reader's run; it is off by default.
  With it off, an order answers 409, and the tool is the band-only tool (`HLC1`), except the
  window's own stream of the start since #651: with the window first it gets `--shots` (`HLC2`)
  with `--frames` off too, for its `band` lines, and saves no frames. With it on,
  the tool of the game's window gets `--shots` after `--window Wow --pid <id>`; a display's tool and the
  search's one-frame probe never do. The band in the tool's arguments stays as before. Before a
  `--shots` tool starts, the reader lists the window's size, clamps the band to it (at 1 pixel a
  point an odd-width window was passed by 1 pixel) and, when the size changed since the last
  tool's start, drops the run's retained band and takes the search's.
- **Fall-back.** A `--shots` tool that ends before its first frame with exit 1 and `usage:` (an
  old tool) turns the capability off for the rest of the run; so does `shots: band outside
  window`, except on the window's own stream of the start since #651, where it is a failed start:
  the window is listed again and a new tool starts, and the capability stays.
  The reader keeps the reason for `GET /frames` and ends the order in force. It runs band-only
  on the same source and rectangle first, as the refused tool had them (no new list of the
  window, no new rounding); only a failure of that stream gives a new search.
- **The pipe.** A `--shots` tool writes `HLC2`: 32 bytes of header, little-endian (`HLC2`,
  width, height, flags, `display_ns` (8), `order` (8)), then the pixels as in `HLC1`. Flag bit 0
  is a layout record: width and height 0, no pixels. It is not a strip frame: it never opens the
  start of an order. The reader counts it as a failed read
  (`"why": "layout"` in `--record`) and it gives no frame. After 3 s of layout records and no strip
  frame, the reader leaves the stream by its normal restart path and drops the retained band.

Three routes of the local API, and one to check the band:

    curl -X POST 'http://127.0.0.1:8787/frames/start?every=20&scale=0.5&seconds=600&dir=/abs/folder'
    curl -X POST http://127.0.0.1:8787/frames/stop
    curl http://127.0.0.1:8787/frames
    curl http://127.0.0.1:8787/band > band.bin

| Name | Default | Limits | Meaning |
|---|---|---|---|
| `every` | 20 | 1 to 600 | every n-th eligible sample, from its first after the saving starts. An eligible sample passes the tool's 1:1 check; it counts towards the selection even when the saver is busy or the sample has no display time (at 60 a second, 20 is about 3 a second) |
| `scale` | 0.5 | 0.25 to 1.0 | the JPEG's size, as a part of the window's size in pixels |
| `seconds` | 600 | 1 to 1800 | the order's length, from its acceptance on the reader's clock |
| `cap` | `ceil(seconds × 60 / every)`, at least 1 | 1 to that | the most frames the order saves, over all its tools |
| `dir` | none: it is needed | an absolute path of a folder that exists, not inside a git checkout (links resolved); `%XX` is decoded | the recording's folder |

- **Refusals.** 403 for a POST with an `Origin` header (a web page). 409 with the capability
  off (`frames: off in this reader; start it with --frames (#409)`), and for a folder that
  holds `shots.jsonl` or `strip.jsonl` (`dir: holds a recording`), and while the game does not
  run (`the game is not running`, before any manifest is made). 400 for `fps`
  (`fps: gone, use every (#409)`) and any other bad query, with the reason. Each refusal of the
  order is kept as `reason`, but the one with the capability off. The `Origin` refusal comes
  before the order: it is not kept either.
- **A start** answers 200 at once (it never waits for a frame) with the status below. The order's
  identity `order` is the Unix time in ms at acceptance, above the last one, never 0. The start
  creates the two manifests, new and empty, in the folder: `shots.jsonl` (the tool's) and
  `strip.jsonl` (the reader's). One recording is one order and one folder.
- **The end.** An order ends at the first of: its `seconds`, a stop, a new order, a
  `shots: busy` or `shots: refused` reply, a failed game check (it never resumes when the game
  returns), a fall-back, or an old tool that could not be reaped (`shots: old tool not gone`).
  No new `--shots` tool starts until the old one is reaped: the reader tries again each second,
  and the strip waits. A band-only tool restarts as before #409: a bounded close, then the next
  stream.
  A stop always answers 200.
- **`GET /frames`** gives `capability`, `order` (null, or the order with `order` and `until` in
  Unix ms), `saving` (true from the tool's `shots: on` to the order's end, or to the tool's own
  `shots: off`), `strip_dropped` and
  `reason` (the last refusal, fall-back, end, `shots: write` of the order in force, or other
  `shots:` line of the tool that is not a step).
- **`GET /band`** gives the last strip frame as received: its header and its BGRA pixels, alpha
  kept (404 before one). On the window's own stream (#651) it is only a frame read as the strip's
  band, never one of the whole window's size. A stream keeps a frame's raw bytes only within 5 s of a `GET /band`:
  the first one after 5 s without one answers 404, and the ones after it give the last strip
  frame. Without `--serve`, no frame keeps them. It is for the live 1:1 check of
  `docs/specs/409.md`, section 11.
- **The tool's control lines**, on its standard input, each with its order:
  `shots <every> <scale> <ms_left> <cap> <order> <dev> <ino> <dir>` (the folder last: it may hold
  spaces), `shots go <order>` and `shots off <order>`. Its replies on stderr:
  `shots: ready|on|off|refused|busy|write <order> ...`. The reader sends `shots` after the tool's
  first `HLC2` frame with pixels, with `ms_left` rounded up (never 0; none at or past the end),
  and `shots go` after `shots: ready` and a fresh game check, in one step with the check that
  the order is still in force. It ignores a reply for another order. A `shots off` that the tool
  cannot take (its queue is full) is kept and sent before anything else. A `shots: off` that the
  reader did not ask for (the tool reached the cap, or a write failed) ends the saving: that tool
  gets no `shots` for the order again; a new tool after a restart may resume it. A planned
  restart sends `shots off <order>` and waits at most 1.2 s for `shots: off` (a `shots: on`
  meanwhile still gets its line in `strip.jsonl`); the next tool gets the same order with the
  time left, and the tool keeps the cap by counting the saved lines. From the tool's first
  `shots` line, every end of its stream that the tool did not make (a close, Ctrl-C, an off not
  confirmed, a bad record) ends its input first and gives the tool 1.2 s to finish the saving
  (`end: input`). The reader then ends the process in any case: the tool leaves that to the
  reader. A `shots: on` that the tool sent before its end still gets its line in `strip.jsonl`,
  on a failed stream too. A `shots: write` is the `reason` only for the order in force.
- **The files.** The tool writes `<display_ns>.jpg` and a line for each in `shots.jsonl`
  (`docs/specs/409.md`, section 6). The reader writes one line in `strip.jsonl` for each strip
  frame of the order in force with a display time,
  `{"display_ns": 123456789012345, "session": 87, "seq": 4711, "time_ms": 54919}` (null
  `session` and `seq` when the frame did not decode; `time_ms` is null when the addon sends no
  time section, and wraps every 65.536 s), and a line
  `{"tool": 4242, "on_ns": 123456700000000}` at each `shots: on`. A thread of its own writes them;
  a line that finds its 64 places full is dropped and counted in `strip_dropped`. A short or
  failed write is cut back to the last whole line; when that cut fails, the writer stops for the
  order. A program joins the two files by `display_ns`.
- **The folder.** The reader opens it with `O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK` and takes its
  real path from the open folder (`F_GETPATH` on macOS, `/proc/self/fd` on Linux). The
  checkout rule applies to that path, which `GET /frames` gives as `dir`. Its `st_dev` and
  `st_ino` come from the same descriptor and go to the tool. The manifests are made in that
  folder by `openat` with `O_EXCL`, `O_NOFOLLOW` and `O_NONBLOCK`, then checked (a regular file
  with one link). The creates are the check: a name that is there already, another start's
  manifest too, is 409 `dir: holds a recording`, and a manifest this start made is removed. When
  the capability goes off during a start, the start is refused and its manifests are removed.
  The reader keeps the folder's descriptor with the order, and closes it at the order's end.
- The frames show other players' names: they are private. They stay in the caller's folder,
  never in a repository.

The capture stream gives its pixels in sRGB by default. With `--colour display` the reader
asks it for the display's own colour space instead (`docs/specs/232.md`, part C, "Deeper
colour"). It is for diagnosis: the computed palette fails there (the channels mix, `leak` 44 on
22 Nov 2026), so the hour of 9 bits runs on the default sRGB stream. Then the
capture tool gets `--colour display` before its command, for the look and for the stream, so
that a run's captures are all in one colour space, and the record's first line has
`"colour": "display"`. With `--colour display` `watch` takes no screenshots in place of the
stream: when the stream cannot run, it stops with an error. Each display has its own colour space:
keep the game on one display for a diagnostic run (the record does not mark a move to another display). The tool then names no colour space for ScreenCaptureKit, which gives
the display's own (seen on 22 Nov 2026 on this Mac: every frame carries the colour space of
`CGDisplayCopyColorSpace`; a display's colour space has no name, so it cannot be named). The
tool checks each frame: a frame in another colour space ends the stream (exit 2, "the frame is
not in the display's colour space"), and the reader starts it again. The Rust tests check the
option, the tool's arguments and the record. The tool's own part needs a screen, so CI does
not test it; on 22 Nov 2026 one frame of each was taken on this Mac: the two differed, the
display frame passed the check, and a tool that expected sRGB in its place ended with exit 2.

With a row of format 3 (`docs/specs/232.md`, section 6) and HelloLink 1.5.0, the frame's event ring gives `ring` events, each once, in order: `{"kind": "ring", "what": "loot", "item": 2589, "quantity": 3}`; `"what": "error"` with `error` (the UI error's number); `"money"` with `change` (copper, less than 0 for money lost); `"xp"` with `xp` (gained); `"level"` with `level` (the new level); `"death"`; and from HelloLink 0.21.0.3 `"action"`, an action used from an action bar, with `slot`, `type` (`"spell"`, `"item"`, `"macro"`) and `id` (a macro's spell), each `null` when not known (`docs/specs/406.md`). A reader before kind 8 refuses a frame with one: install the reader first. When more events came in a gap than the ring keeps (8, of the last 10 s), `{"kind": "ring-lost", "count": 5}` comes first. The events that came before the reader read its first frame of a UI load are not said. `/state` does not keep them.

From HelloLink 0.23.1.25 the ring has four events more, for a journey view (#787). `null` is not known.

| Event | From | Fields |
|---|---|---|
| `{"what": "quest", "quest": 332}` | `QUEST_TURNED_IN` | `quest`: the id of the quest turned in. |
| `{"what": "loading", "spell": 8690, "ago": 3, "summon": false}` | `LOADING_SCREEN_ENABLED` | `spell`: the last spell that the player cast before the loading screen; `null` with no cast seen in this UI load, or when the client keeps it secret. `ago`: the whole seconds from that cast to the loading screen, by the strip's last frame; 254 is 254 or more; `null` with no cast seen. `summon`: `true` when a summons was accepted (the client's `ConfirmSummon`) in the 30 s before, `false` when not, `null` when the addon cannot see it. The event says what came before, not why the screen came: the reader of it decides. |
| `{"what": "kill", "npc": 1984, "by": "player", "count": 4}` | `PARTY_KILL` | `npc`: the NPC's id. `by`: `"player"` or `"pet"`; `null` when the client does not say who. `count`: how many of this NPC by this killer since its last event. A kill by another player of the party or by that player's pet, and a player killed, give no event. While the client keeps the GUID of the player's own pet secret, one pet can not be told from another: a kill by any pet then gives an event with `by` `null`. |
| `{"what": "killer", "npc": 1984, "clock": 54321}` | the client's own record of the player's last death (`C_DeathRecap`) | `npc`: the NPC that the newest damage of the record came from; `null` when that was no NPC (a fall, a player). `clock`: the time of the death that it belongs to, as the fast block's `clock` (the computer's Unix time modulo 65536); the first frame drawn after that death has the same `clock` within 1 s, but for a death while the strip was off or not drawn, whose `death` comes later. |

- **`killer` comes after `death`**, often by some seconds: the client can keep the record secret until the fight ends. The
  addon asks once a second for at most 300 s, and takes only a record whose newest damage is within 5 s of the death. A
  second death before the first one's record was read leaves the first with no `killer`. No `killer`: not known.
- **Kills are counted**, since a fight can end many NPCs at once. At most one `kill` event goes in the ring a second,
  one NPC and killer at a time, the oldest first. It waits while the ring is full, and while a `level`, `death`,
  `quest`, `loading` or `killer` event is in it (at most 10 s after the last of them). So a `kill` never pushes an
  event out, and nothing that a kill adds comes behind one of those five. A `kill` can so come seconds after the kill
  itself; the counts stay right. Kills still waiting at a `/reload` or a logout are lost, with no `ring-lost`.
- **A full ring**: as for every event, the oldest leaves, and `ring-lost` counts what the reader did not see.
- **Not proved in play yet** (22 Dec 2026): that `QUEST_TURNED_IN`, `LOADING_SCREEN_ENABLED` and `PARTY_KILL` come as
  the client's documents say. The reader's log has one line at the first of each of the four in a run: ``the first ring
  event `quest` of this run, at <Unix time> (Unix): <the event>``. The death record's form is known from 54 saved
  records (HelloForever): the newest damage first, 47 with an NPC's id, 5 of the surroundings, 2 of a player.
- A reader before 0.23.1.25 refuses a frame with one of the four: install the reader first.

To measure how many colours a square can carry on a display (#213, step 4), draw the rows of
`/hlink probe depth <2 to 8 levels a channel> [1 to 8 pixels a square] [1 to 4 lines] [0 to 90 floor
per cent]` in the game, take a screenshot (`screencapture -x -t bmp <file>`), and read it with `hellolink depth
<file>...`. It prints one JSON line an image: `levels`, `px`, `wrong` (pattern squares named
wrong, of `of`: 240 for one line, else 256 a line), `apart` (the nearest two palette colours as
they came back), `bits` (a square), `lines` and `wrongByLine` (the wrong squares of each screen
line the pattern is on, from its first). With more than one line the pattern starts a line of its
own: the rest of the palette's line is not drawn, so a reader skips it. `/hlink probe lanes` is `depth 4 1 4`: rows of 1-pixel
squares one under the other, as format 3's lanes would be (`docs/specs/232.md`, part C). The
lines are in the first levels digit: `floor(levels / 8) + 2 * (lines - 1)`. With a floor `f`
(`docs/specs/232.md`, part C, "The computed palette"), the probe draws level `k` of the palette
and the pattern at `lo + k × (1 − lo) / (L − 1)` of full, `lo` = `f` / 100 (no floor: 0); the client
makes the bytes from that fraction (the tests round it to the nearest). The rows do not carry the floor, and the reader does
not need it: it names each pattern square by the nearest palette colour as drawn. A screenshot is not the capture stream: the two can give a colour back differently.

The same line also reads the image by a ramp, as a reader of the computed palette would
(`docs/specs/232.md`, part C, "The computed palette"). The ramp is the palette squares at its
codes: 0; L², 2L², …; L, 2L, …; 1, 2, …, L − 1 (L is `levels`). A `gap` of 0 or less means a channel's ramp does not rise: a reader of the strip refuses such a frame
(`why`: `ramp`), but this tool still prints `rampWrong`, as a diagnosis. `rampWrong` is the pattern squares
named wrong when each square is named channel by channel against the ramp (of two equally near
levels, the lower). `gap` and `leak` are those of the spec's "The reader", step 4. `floors` has an
object for each floor from 1 to L − 2: `floor`, `levels` (the floor to L − 1), and over only
the pattern squares and palette squares whose three levels are all in `levels`: `pattern` (how
many pattern squares), `wrong` (by the nearest drawn palette colour of those levels),
`rampWrong`, `gap` and `leak`. Of a floor's ramp, the other two channels are at the floor, not at
0. With `--levels 2,4,6,7` (rising, two at least), `given` is the same object for those levels,
without `floor`. `given` is `null` without `--levels`, or when the image does not draw one of
the levels.

The reader says `{"kind": "waiting", "why": "looking for the row"}` as soon as it starts, so
both requests answer at once; the first state comes when the row is found, which takes
seconds. With `--remember <file>` the reader keeps the row's display and rectangle in that
file (five whole numbers, no picture; the display -1 is the game's window) and tries that place
first at the next start, without a look at every display, when it is of the source the search
reads first (above). With the window first, a look at the window finds the row, and the window's
own stream then reads it (the start since #651): a remembered place is not tried, and only the
search writes the file. A place that shows no row, or gives no stream, is looked for again. A
rectangle in the game's window is streamed grown to even pixels (whole points at 2 pixels a
point): one that is found is kept so; a remembered one is grown when it is read, and the file
keeps it until the next search writes it (#392: ScreenCaptureKit rounds a window's source
rectangle to whole points and keeps its shape, so a band of 5 pixels showed the window in 5/6 of
its width). A display's rectangle is streamed as it is (a display's band of 5 pixels read).

| Request | Answer |
|---|---|
| `GET http://127.0.0.1:8787/state` | The present, as one JSON object (below). |
| `GET http://127.0.0.1:8787/events` | Server-sent events: a line `data: <JSON>` and an empty line for each. The first is the present, `{"kind": "snapshot", ...}` with the keys of `/state` except two: it has no `started` and no `beatAge`. Then comes every event after it, the JSON that `watch --json` prints. Nothing is missed between the two. A line that starts with `:` is a sign of life, sent after 15 s without an event. |
| `GET http://127.0.0.1:8787/clients` | The `/events` clients now, in the order they joined: `{"clients": [{"age": 812.43, "behind": 0, "id": 3, "written": 6123}]}`. `id` counts from 1 in each run of the reader. `age` is seconds since the client joined. `written` counts the events written to it, the snapshot too. `behind` counts the events in its queue and in its write. |

`/state`:

    {"state": {"kind": "state", "session": 4711, "seq": 9, "depth": 4, "fast": {...}, "levels": {...}},
     "levels": {"health": 76, ...},
     "objects": {"4": {"format": 1, "text": "{\"free\": 12, ...}", "stale": false}},
     "condition": "live",
     "age": 0.12,
     "started": 1797771600.25,
     "beatAge": 0.31}

- `state` is the last state read, or `null` before the first. `age` is how many seconds ago
  it was read. `levels` is the last reading of the level squares (section 4). With a row of
  format 2 or 3, every `levels` event also gives `more`, the further level triples, so its
  presence is no sign of a change. A `levels` event comes when the level squares or the further
  triples changed with no new seq (the party's go black at a roster change, `docs/specs/685.md`,
  A2), and the state's `more` takes it: `null` is not known, never the old members' health.
- `objects` has the last of each object by its id (section 6): `format` and `text` as the
  reader's `object` event gives them, and `stale` as its `stale-object` and `fresh-object`
  events say. `text` is the object's own JSON, as text. The objects are dropped when a state
  of another session comes.
- `condition`: `live` after a state; `stale`, `lost` or `waiting` after the reader's event of
  that name. The last state stays in the answer: judge it by `condition` and `age`.
- `started` and `beatAge` are the reader's sign of life, for a program that runs the reader (a
  supervisor). They come last, in `/state` only. `started` is the Unix time of the reader's
  start (seconds). `beatAge` is the seconds since the reader's loop last read its clock, on the
  reader's monotonic clock; `null` before the first read, which comes as the loop starts, before
  the capture tool is built. The API answers on threads of its own, so a reader whose loop
  stopped still answers `/state`: its `beatAge` grows. `condition` and `age` cannot show this,
  because they change only on an event.
- While a capture stream runs, the loop reads its clock at each frame, and at least every 0.5 s
  with no frame (the stream's idle turn). The longest waits between two reads, from the code's
  limits (not measured):
  - the longest: a failed stream's pause (at most 30 s), then a search by one-frame looks, with
    no clock read between them (without `--record`, also none at a frame of the search). The
    search: a game check (at most 2 s); the game's window listed (at most 15 s); its two frames;
    a game check; the displays listed (at most 15 s); two frames of each display; a game check.
    Each frame is a game check (2 s), the frame (15 s) and the stop of its capture (2 s): at
    most 19 s. With D displays: 30 + 2 + 15 + 38 + 2 + 15 + 38 × D + 2 = 104 + 38 × D s (142 s
    with one display, 256 s with four);
  - only at a start whose capture tool must be built (the first start after an install that
    changed it): the build, at most 300 s, before the first stream.
- A supervisor may take the reader as stopped, and start it again, when `beatAge` (or, while it
  is `null`, the time since `/state` first answered) passes 150 + 40 × D s (190 s with one
  display), or 450 + 40 × D s before the reader's first `live` of the run (the build, then a
  search). A reader that does not answer `/state` at
  all has not opened its port, or has ended.

A program that follows the state listens to `/events` only: the snapshot it gets first and
the events after it leave no gap, so it has no need of `/state`. `/state` is for a program
that asks now and then. A client that is 1000 events behind is dropped. So is one that does
not take what is sent to it for 10 s, or takes more than 10 s to send its request. In both
cases listen again.

The reader notes each `/events` client on its stderr: a line when it joins, and a line when it ends.

    the local API: /events client 3 joined (1 now)
    the local API: /events client 3 left after 812.4 s, 6123 events written (0 now); the write: Broken pipe (os error 32)

`(1 now)` is the count of clients after the change. The end is one of these:

- `left`: a write to the client failed, and the write's error follows. The client closed, or it took
  nothing for 10 s. After a client closes, the next write can still succeed, so the line comes at the
  first write that fails: an event or a sign of life.
- `dropped, N events behind,`: N is counted just after the reader drops it: its 1000 queued events
  and the one in its write, less any write that ended in that moment. The line comes when the
  client's write in progress ends: at once, or when the write fails. Each part of a write may wait
  10 s, so a large event can take longer; the line then waits for the notes' writer too.
- `ended by the reader's close`. The close waits 1 s at most for these lines, and 1 s at most for
  them to be written; a client in a write then is noted only if its write ends in that time.

The notes have a writer thread of their own: a note never holds a client or the capture. When 256
notes wait for it (a stderr that nobody reads), a new note is lost. When the writer can write again, a
line of its own says how many were lost, after the next note it writes:

    the local API: 44 notes lost: the notes' queue was full

A program whose events stopped can put its own times beside these lines, and ask `/clients` whether
the reader still lists it and how far behind it is.

The API only reads. It listens on 127.0.0.1, sends no CORS header, and answers 403 to a
request whose `Host` is not `127.0.0.1` or `localhost` with its own port: a web page in a
browser cannot read it. Another program of the same user on the same computer can. It keeps
nothing on disk. It is HTTP and not a WebSocket because the data goes one way, and a
WebSocket is open to any web page unless the server checks where the page came from.

**The trade block.** HelloTrade's trade strip is a separate area under this row, from the game
window's left edge (`docs/specs/414-strip.md`, section 8). The reader reads it only from a stream
of the game's window, in a capture where this row decodes, and only when its presence marker is
there. A candidate row with the trade area's marker is never taken for this row. The first time
the row is found at a place or side, the reader grows the window's stream to the area's band
at its largest (from x 0 and the window's top to the row's top + 8 + ceil(4,000 / per line) ×
side). It keeps that rectangle in the `--remember` file, and starts the stream again through the
game check. While one game process runs, the band never gets smaller, with two exceptions: a
layout restart (#409, section 3) and a change of the window's size at a listing. A new game
process starts with no band (review of #667). With the window's own stream (the start since #651), that band is a `band` line on the
same stream, and the `--remember` file is not written. `/state` then has `trade`: the last good frame's time (`at`, Unix time) and `age`,
the header's fields by name, the last 64 messages, the scan's progress (`scan id`, `cut`,
`chunks`, `have`) and the last complete scan (`complete`). `trade.hover` is the newest `hover` message (HelloTrade 0.4.6, `docs/specs/414.md`
section 15.3): `number`, `what`, `text` (UTF-8), `at` (Unix time) and `age` (on the reader's monotonic clock, since a frame
first carried that session's hover number, so it goes on while no frame comes); `null` before one and after a new session. It is
state, kept apart from the 64 messages, and HelloTrade sends it again each 1 s while it does not change. `GET /trade/scan` gives the last
complete scan (`scan id`, `cut`, `at`, `items`), 404 before one; a partial scan is never served. Format 2 frames (HelloTrade 0.3.0 on) carry
also the owned list (`docs/specs/414-strip.md`, section 8, "The owned list"): `trade.owned` has the pending list's
progress and the newest complete list's head; `GET /trade/owned` gives the newest complete list, and
`GET /trade/owned?seq=N` the newest one an `owned` command of that `seq` made (the reader keeps the last 8); 404
without one. Format 3 frames (HelloTrade 0.4.43 on) are format 2's with the gossip byte (`docs/specs/414-strip.md`,
section 8, "The gossip byte"): `trade.gossip` is `{"options": n}` while a gossip window is open and the client lists n
options, and `null` otherwise (no window open, no frame yet, or a frame of format 1 or 2). Format 4 frames (HelloTrade
0.4.45 on) are format 3's with the panels byte (`docs/specs/414-strip.md`, section 8, "The panels byte"):
`trade.game_menu` is `true` while the client's game menu (`GameMenuFrame`) shows, `false` while it does not, and
`null` with no frame yet or for a frame of format 1, 2 or 3.
`trade.why` is a reason while no trade area can be read, set at a stream's start: on a display's stream (the row
found on a display, not in the game's window) it says so (#475). On the window's stream it is `null`, which says only
that the reader reads the area there when one decodes: a window stream that gives no frame, or whose area does not
decode, leaves it `null` with the last frame's `at` and a growing `age` (on the reader's monotonic clock). With the game's window first (not `--display`) the reader looks at the window again from a display, as said
above.
Neither is in `--record`. The reasons: `docs/plans/414-T2.md`.

**The merchant's whole read** (#481). `GET /merchant` gives the last whole read of object 29 (section 6): the
object's JSON as it came, with `whole` (`true`), `session` (the UI load it came in) and `age` (seconds since a new
`read` came, on the reader's monotonic clock); 404 before one. A whole read is an object 29 with a whole-number
`read`, a whole-number `count` and a list `items` of that many rows. It stays after the window closes (object 29 `null`) and after a new UI load, until a new
read replaces it. The same `read` seen again (a version sent once more) keeps its `age`. Once one is held, `/state` has `merchant`: `{"session": 4, "read": 7, "npc": 12777}`, the last whole read's key (absent before one, so `/state` stays as it was): a client fetches `/merchant` only when it changes. An object 29 too large to
send (format 254) or unreadable (255) is never served, and a part of one never is: the joining of section 6 drops
it. `/state`'s `objects` has object 29's text as it came; `/merchant` keeps its own copy of the last whole read, with its own `age`, which `null` and a new UI load do not clear. `--record` keeps the frames, so a replay gives object 29 again; it keeps no `/merchant`.

## 11. Saved data, not on the strip: the character's looks

One thing HelloLink gives is not on the strip and not in the API of section 10: the
character's own appearance choices (skin, face, hair and what else the race has). The client
gives them only at a barber, so HelloLink takes them there and keeps them in its saved
variables (HelloLink 0.6.0, #168). A program reads them from the saved file
`WTF/Account/<account>/SavedVariables/HelloLink.lua`, in the global table `HelloLinkDB`. The
client writes that file at a logout and at a `/reload`, not before.

```lua
HelloLinkDB.looks = {
    ["Player-1-0000ABCD"] = {                 -- the GUID (1.18.0); "<name>-<realm>" before it, or with no GUID
        at = 1794516378,                     -- the client's time() when the record was taken; nil if unreadable
        race = "NightElf",                   -- the race's file name, the second value of UnitRace; nil if unreadable
        sex = 3,                             -- UnitSex("player"): 2 male, 3 female; nil if unreadable
        models = { [3] = 124, [9] = false }, -- [category id] = the category's chrModelID, or false when it has none
        choices = { [501] = 7002 },          -- [option id] = the id of the option's current choice
    },
}
```

- From HelloLink 1.18.0 the key is the character's GUID (`UnitGUID("player")`, object 10's
  `guid`; spec 276), as for `fullNames`: look a character up by its GUID first. Only while the
  client gives no GUID is the key the name and realm, as before.
- Before 1.18.0 the key was `UnitName("player")`, `-`, `GetRealmName()`: the name and the realm of
  object 10. Such a record stays until the next barber writes the GUID's. It was the key of
  HelloForever's saved data, except while the client gives `""` for the realm
  (since 20 Nov 2026): the key here is then `<name>-`, and HelloForever 0.18.4 can keep
  `<name>-<realm>` (`docs/SCHEMA.md`, Character key). So one character can have a
  `<name>-<realm>` record from before 20 Nov 2026 and a `<name>-` record from after it: take
  the one with the later `at`. The key has no family name: two characters with one first name on
  one realm share it, and a join by name cannot tell them apart: an answer from an old key is not
  confirmed.
- All ids are numbers, as `C_BarberShop.GetAvailableCustomizations()` gives them: a category's
  `id` and `chrModelID`, an option's `id`, and the `id` of `choices[currentChoiceIndex]`.
  `choices` holds the options of every category in one table.
- An option with no current choice, or with a field that is missing or of another type, is
  not in `choices`. So an option that is absent is unknown, not "the first choice".
- The record is taken when the barber's window opens (`BARBER_SHOP_OPEN`) and when a new
  appearance is applied (`BARBER_SHOP_APPEARANCE_APPLIED`). It replaces the character's older
  record whole. When the client answers nothing, or the answer holds no current choice, or
  the name or the realm cannot be read, nothing is written and the older record stays.
- `HelloLinkDB.looks` is absent until the first record. A character that never sat in a
  barber's chair with HelloLink 0.6.0 or later has no entry.
- The client writes a table whose keys are 1, 2, 3... without the keys (`{ 124, 125 }`); a
  reader must take both forms.
- The other keys of `HelloLinkDB` (`on`, `x`, `y`, `size`, `depth`, `dwell`, `session`) are
  the strip's own settings and may change without notice. Only `looks`, `recipes`, `probe`, `probeWindows`
  and `seen` are for a reader.
- `HelloLinkDB.probe` (HelloLink 0.7.1, #185) holds the last 8 runs of `/hlink probe api`,
  newest first: `{ at = <Unix second or nil>, why = "login" | "command" | "TAXIMAP_OPENED" |
  "MERCHANT_SHOW" | "target" | "combat" | "raid", map = <text>, level = <text>, results = {
  "<probe> [<ms> ms] <answer>", ... } }`. A login or command run has every probe; a flight
  master's map runs the taxi probe only, a merchant the two repair probes. The format-2 probes
  (HelloLink 0.8.2, #213: the `unit ...`, `nameplates`, `auras ...`, `cooldowns`, `action bar`,
  `group`, `hunter` and `timers` lines; since HelloLink 2.9.0, #375, also `range` and `camera`) run alone once in a UI session at each of: the first
  target (`target`), a second into the first fight (`combat`), the first raid (`raid`). The
  `addon cost` line runs only at login and on the command (HelloLink 0.8.3; it took 55.5 to 77.6 ms in 0.8.2's
  event runs, 87.2 ms at a 0.8.3 login).
  An answer is text for a person: `<secret>` for a value the client keeps secret, `absent` for a
  function that is not there, `ERROR` for a call that failed; the format-2 lines give the error's text after it (`ERROR <text>`, since 0.8.3), and the `range` and `camera` lines say `refused <text>` (2.9.0). Its form may change in any version; it is the ground for HelloLink 0.8.0 and for
  format 2 (#213), not an interface.
- `HelloLinkDB.probeWindows` (HelloLink 1.15.0, #232, part D): the newest answer of each window's
  probe line, by its name: `{ ["window merchant"] = { at = <Unix second or nil>, why = <the event>,
  map = <text>, result = "<probe> [<ms> ms] <answer>" }, ... }`, for `window merchant`
  (`MERCHANT_SHOW`), `window loot` (`LOOT_OPENED`), `window quest` (`QUEST_DETAIL`, `QUEST_PROGRESS`,
  `QUEST_COMPLETE`; and `QUEST_GREETING` and `GOSSIP_SHOW` once each, which can come with no quest, so a
  quest window after them still samples) and `window trade skill` (`TRADE_SKILL_SHOW`; its recipes from
  `GetFilteredRecipeIDs` or `GetAllRecipeIDs`). Each runs once a UI session, when its window first opens; it never takes
  one of `probe`'s 8 runs. The same lines, and `spellbook`, are also in every login and command
  run of `probe`. Answers as in `probe`. Since HelloLink 2.5.1 also `window trade skill list`: the
  trade skill line again at the first `TRADE_SKILL_LIST_UPDATE` after a profession window opened,
  as the window fills its recipe list then (at `TRADE_SKILL_SHOW` both lists were empty, 23 Nov 2026).
  The same release adds to every login and command run `professions` (`GetProfessions`, then
  `GetProfessionInfo` for each index it gives) and two getters to `spellbook`
  (`C_SpellBook.GetSpellBookSkillLineInfo`, `C_SpellBook.GetSpellBookItemInfo`): what object 29
  (the spellbook and professions, spec 232 part D item 5) needs to know first.
  HelloLink 2.7.0 (#359) adds, for the per-pull record (`docs/PULLS.md`): to each `unit ...` line
  `UnitThreatSituation("pet", unit)` and `UnitDetailedThreatSituation` for the player and the pet; to
  `hunter`, `IsFalling` and `GetBindingKey` for three action buttons; to the event counts,
  `UNIT_SPELLCAST_SENT`, `UNIT_SPELLCAST_FAILED` and `UNIT_SPELLCAST_SUCCEEDED`, and `hook <name>`
  counts of calls to `UseAction`, `CastPetAction`, `PetAttack`, `PetFollow` and `PetPassiveMode`
  (`hooksecurefunc`: counted with the last arguments, nothing called; `absent` for a function the
  client lacks, `refused` when the hook could not be set).
  HelloLink 0.23.1.1 (#489) adds three format-2 lines for the sheet object's design: `auras pet HELPFUL` and
  `auras pet HARMFUL` (as the player's), and `sheet`: `player` then `pet`, each getter alone with every
  value it returns, in this order: player `UnitStat` 1 to 5 (strength, agility, stamina, intellect,
  spirit), `UnitAttackPower`, `UnitRangedAttackPower`, `UnitArmor`, `UnitDamage`, `UnitAttackSpeed`,
  `GetCritChance`, `GetRangedCritChance`, `GetHitModifier`, `GetDodgeChance`, `GetParryChance`,
  `GetBlockChance`; pet `UnitExists`, `UnitLevel`, `UnitStat` 1 to 5, `UnitAttackPower`, `UnitArmor`,
  `UnitDamage`, `UnitAttackSpeed`. The `combat` run says which of them are secret in a fight. The event
  counts add `UNIT_STATS`, `UNIT_ATTACK_POWER`, `UNIT_RANGED_ATTACK_POWER`, `UNIT_RESISTANCES`,
  `UNIT_DAMAGE`, `UNIT_ATTACK_SPEED`, `UNIT_PET` and `UNIT_AURA`, each by the kind of its unit.
  HelloLink 0.23.1.2 (#571) adds two answers to the format-2 line `hunter`: `GetBindingKey("INTERACTTARGET")` (the keys bound to "interact with target") and `GetCVar("SoftTargetInteract")` (nil when this client has no such setting).

- `HelloLinkDB.eventsAtLogout` (HelloLink 2.2.1): `{ at = <time()>, seen = "<name>=<count> ... | ..." }`, the
  API probe's event counts of the whole UI session (the quest log's and the talents' events among
  them), written at the logout or a `/reload`, as the "events seen" line of `/hlink probe api`. A count of 0 is an event
  this client knows that did not come in the session; `refused`, one it would not register; `at` is left
  out when the clock cannot be read, and `seen` is `"ERROR"` when the counts cannot be written.
- `HelloLinkDB.eventsSessions` (HelloLink 2.6.1): the same counts for the last 6 UI sessions, newest first:
  `{ { from = <time() when the UI loaded>, at = <time() at the logout or /reload>, seen = "..." }, ... }`. A
  `/reload` ends a session too, so `eventsAtLogout` alone held only the last one: on 23 Nov 2026 a 2.5-minute session
  after a reload replaced the counts of three hours of play. `from` and `at` give each session's length; either is left out when the clock could not be read then, so a reader takes a rate only from an entry with both and `at > from`. A list in the saved data that is not as written (an entry that is no table, a gap) is cut at that point.
- `HelloLinkDB.frames` (HelloLink 1.0.0, formats 2 and 3): `{ at = <last slot>, t = {...}, seq =
  {...} }`, a ring of the last 512 frames drawn in this UI session (`session`; a /reload starts it
  afresh): when each went up by the client's `GetTime()`, and its seq. It is set against a reader's record to tell a frame that was up too short from one
  no capture got (#213). `HelloLinkDB.format` (3 since HelloLink 2.0.0, which writes it at every load; 1, 2 or 3 before, 3 the default from 1.1.0),
  `size2` (the square size, 1 to 4) and `formatRelease` (3; the release that last moved the saved
  data to its default: 2 by 1.0.0, 3 by 1.1.0 and since) are the strip's settings.

- `HelloLinkDB.seen` (HelloLink 0.8.0) says which account folder holds the live character. Each
  login or reload (not an instance's loading screen) writes `seen["<GUID>"] = { name = "FakeHunter", realm = "Test Realm", guid = "Player-1-0000ABCD", at = 1794516378 }`
  (HelloLink 1.18.0; before it, and while the client gives no GUID, the key is `"<name>-<realm>"`
  and there is no `guid`): the name and the realm exactly as object 10 sends them, and the client's `time()` of the login
  or reload (`nil` if unreadable). A name or realm that cannot be read writes nothing. A program that
  knows object 10 looks for its `guid` as the key in every account's `SavedVariables/HelloLink.lua`
  first: the file that has it is the live character's account (a GUID is one character's). Only when
  no file has it (an install not yet logged in with 1.18.0, or a `guid` of `null`), it looks for
  `"<name>-<realm>"`, takes the file with the latest `at`, and holds the answer as unconfirmed: two
  characters with one first name, on two accounts, share that key. One entry for each
  character, kept until removed by hand. The file is written at a logout and a `/reload`.
  From HelloLink 0.8.1 an entry also has `fullName`, the name with the family name from
  `HelloLinkDB.fullNames` (below), under the character's GUID, at the login or reload, and set as soon as
  the loot gives it; `nil` before. A loot that gives the cached name rewrites the GUID's entry
  (`at` then the loot's time) when it lacks that name: after a reload with no GUID, the GUID's entry
  gets it when the GUID comes back, at the next loot or the next loading screen (whichever is first),
  not only at the next login (#201); `at` is then that loot's or loading screen's time. A logout before
  either leaves only the `"<name>-<realm>"` entry, which a reader takes as unconfirmed (an accepted limit:
  it needs a GUID that is nil at a reload, not seen in this client). The WTF folders of a character are named after it
  (`Name-Surname`), so a program can match them.
  From HelloLink 0.23.1.24 an entry also has `class`, `race` (the client's tokens, the second values of
  `UnitClass` and `UnitRace`), `level` and `faction` (#768), and a level up writes the entry again too (`at` then
  the level up's time). A value the client does not give keeps the GUID's last one. An older entry has none of
  them until that character's next login. Object 36 sends the entries under a GUID, the latest seen first.

- `HelloLinkDB.recipes` (HelloLink 0.23.1.28, #833): the recipes each character has learnt, by profession.

  ```lua
  HelloLinkDB.recipes = {
      ["Player-1-0000ABCD"] = {              -- the character's GUID, object 10's `guid`; no GUID, no record
          [185] = {                          -- the profession: its skill line id, as `id` in object 6
              at = 1798000000,               -- the client's time() of the reading; nil if unreadable
              rank = 225, max = 300,         -- the skill at the reading; nil if unreadable
              learned = { 2538, 2540 },      -- the recipe (spell) ids learnt, in order
              notLearned = { 2539 },         -- the other recipes that the client lists for the profession
          },
      },
  }
  ```

  A reader has four answers. No record of the profession: **unread**. The id in `learned`: **learnt**. The id in
  `notLearned`: **not learnt**. The id in neither list: **not known** (the client did not list it, or gave no answer for it).
  Unread and not known are never "not learnt".

  HelloLink reads the list only while the client names an open profession (an id above 0) and says that the list is ready, does not
  change, and is not another player's, a guild's or an NPC's. A recipe counts only when the client says that it is this
  profession's; one recipe of another profession stops the reading. HelloLink reads once each time the window opens, and again for a
  recipe learnt with the window open. It tries for up to 60 s, and again at the next update of the list. The new record replaces that
  profession's older one whole. When the client does not answer, nothing is written and the older record stays. At
  `NEW_RECIPE_LEARNED` with no window open, the recipe moves from `notLearned` to `learned`; `at` stays the time of the reading.

  Not measured in this client: when the list is filled (empty at the first two events; 132 ids while no profession was open, after a
  `/reload`, 23 Nov 2026), whether `NEW_RECIPE_LEARNED` comes for a recipe learnt at a trainer, and which
  professions have a list. A gathering profession can stay unread for ever. `plan/01`, section 46, has the check.
  `HelloLinkDB.recipesUnread` (`at`, `why`, `profession`) says why the last such window stayed unread: for a person, not an interface.

  A record says what was true at `at`. It stays after the character gives the profession up: take it only while object 6 has the
  profession, and as out of date when object 6's `rank` is lower than the record's (given up and learnt again). The file is
  written at a logout and a `/reload`, so a recipe learnt in this session is not in it yet.

- `HelloLinkDB.fullNames` (HelloLink 0.8.1): `fullNames["<player GUID>"] = { fullName = "FakeHunter Family", source = "loot", at = 1794516378 }`, keyed by `UnitGUID("player")` (two characters can share a first name and a realm). Only a GUID of the form `Player-<server id>-<hex>` counts: `""` or another form is no GUID, and nothing is kept or sent under it (#201).
  The client's `UnitName("player")` gives the first name only. The loot message gives the name
  with the family name (seen 13 Nov 2026), so HelloLink takes argument 2 of `CHAT_MSG_LOOT` when
  argument 12 is `UnitGUID("player")`, the value is no secret, is UTF-8, at most 60 bytes, and
  is `UnitName("player")`, a space and a family name (the first name alone never counts).
  Argument 5 is not read. The same name again does not write the entry again. Another player's loot never sets it. `at` is the
  client's `time()` when the name was first taken or changed. One entry for each character.

**Not seen in the game (16 Nov 2026).** The event names and the fields are from the client's
own documentation for this build (`BarberShopDocumentation.lua`,
`CharacterCustomizationSharedDocumentation.lua`); nobody has sat in the chair with this
version. It is not known whether every race can use a barber. `plan/05-assistant-link.md`,
section 21, has the check.

## 12. A waypoint from outside

A program outside can ask HelloLink (0.23.1.27, #799) to show one point of the world: a map id, x, y and a short name. The
game's own user waypoint shows it: the pin on the map and the tracking arrow. HelloLink adds the name, a line at the top of the
screen. HelloLink presses no key and moves nobody.

**The request** is the `way` part of the slot file (section 7 has the slots):

```
hellolink write <AddOns> --way FILE      (`-` for stdin)
{"session": 4711, "seq": 12, "map": 1434, "x": 21823, "y": 7799, "name": "Silverleaf"}
{"session": 4711, "seq": 13, "clear": true}
```

- `session`: the strip's session now (the `session` of a frame). HelloLink leaves a request of another session alone and gives
  no answer.
- `seq`: a whole number, another one for each request. HelloLink takes a number once.
- `map`: the client's map id. `x`, `y`: whole numbers, 0 to 100000, the parts of the map in hundred-thousandths (100000 = the whole width or height). This is not the unit of objects 7 and 11 or of the position section, which count in 65535ths: a place from there is `floor(v × 100000 / 65535 + 0.5)` here.
- `name`: 1 to 60 bytes of UTF-8 on one line. A `|` in it is drawn as text.
- `clear`: `true` removes the waypoint that HelloLink set. It never removes the player's own pin.
- The writer adds `t`, the Unix time of the write, and leaves the other parts of the slot file as they are. A request with a
  wrong field is not written, and the command fails with the reason. The part stays in the slots; a new request replaces it.

**When HelloLink takes it.** At its next look at a slot (section 7), and when the player opens the world map. The world map
makes at most one look in 20 s, none in a fight, and none when 60 slots or fewer are left. So: tell the player to open the
map. With no map opened, the strip's own looks take it at most 10 minutes later, while they go on.

**The answer** is object 37: the request's `seq` with a `state`.

| `state` | What it means |
|---|---|
| `shown` | The pin is set, and the name is on the screen. The arrow is on, unless the player turned it off |
| `paused` | The pin is set. The arrow and the name are off, for a fight or a restricted area; they come back after it |
| `arrived` | The client said that the player reached it. The waypoint is gone |
| `cleared` | Gone: a click on the name, a request to clear, or the player removed or moved the pin |
| `refused` | Not shown; `why` says it. An earlier waypoint of HelloLink's stays |

| `why` | What it means |
|---|---|
| `bad` | A field is missing or outside its limits |
| `old` | `t` is more than 15 minutes before the client's time, or more than 5 s after it: write it again. A `clear` is never `old` |
| `map` | The client takes no waypoint on this map |
| `own` | The player has a pin of their own there. It is never replaced |
| `restricted` | The player is in an instance, or the client restricts add-ons there |
| `client` | This client has no user waypoint |

The client keeps one user waypoint and does not say who set it. HelloLink takes it for its own while it stands on the place that
HelloLink set, also after a `/reload` (`HelloLinkDB.way`, not for a reader).

**Not seen in the game (22 Dec 2026).** The functions and events are from the client's own code (the mirror
`Ketho/wow-ui-source-forever` at 28a0b34, "1.60.1 (71427)"). `plan/01` section 44 has the check.
