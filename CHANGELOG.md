# Changelog

See also [`HelloForever/HISTORY.md`](HelloForever/HISTORY.md) for API / schema detail.

## HelloForever 0.24.5 — 2027-01-02 (fights in a group: their pull, and one record each)

**Fixed** (`docs/SCHEMA.md`, Pull stats). Seen in the first play in a group:

- A session that another player started more than 2 s before the player's own combat had no `pull`. It has the block of the player's first
  pull in it now.
- A session that went on over the player's next pull was filed a second time, with all the damage of the first record in it. It is the next
  revision of the first record now.
- Another fight announced on a session id while a re-read of the earlier one waited could take the earlier record's place. It has its own now.

Live check: `plan/01` section 55.

## HelloForever 0.24.4 — 2027-01-01 (a fight that starts just before its pull, on an id used again)

**Fixed** (`docs/SCHEMA.md`, Pull stats). After the client restarts its session numbers, a fight on an id used again, not announced, whose
first update came just before the pull, had no pull. With the same damage as the fight before it, it was not stored. Live check: `plan/01`
section 53.

## HelloForever 0.24.3, and the reader — 2027-01-01 (no gear, talents or pet record is lost)

**Added** (`docs/FIGHTS.md`, The build records). With `--fights` and `--addons`, the reader copies each gear, talents, pet, sheet and
auras record of the saved file to `builds.jsonl` in the fights folder, once each and with no limit. It sees them at a logout or a
`/reload`, when the game writes the file.

**Changed** (`docs/SCHEMA.md`, Fight context). The add-on keeps the latest 200 of each kind. Before, it kept 40 of gear, talents and
pet together, so a long play lost the oldest. The form of the saved data does not change. Live check: `plan/01` section 54.

## HelloForever 0.24.2 — 2027-01-01 (a fight's record has all its parts, once)

**Fixed** (`docs/SCHEMA.md`, Pull stats). Found in the records of the Studio, 31 Dec 2026 and 1 Jan 2027.
- A fight that the client never announced has the block of its pull. Before, it had no `pull`.
- The record waits for the end of combat, at most 3 s. Before, about a third of the first revisions had no `stop` and no `pull.t1`.
- A fight announced again after its read, or listed again after a login, is not filed twice.

Records already written do not change. The saved-data version stays 6. Live check: `plan/01` section 53.

## HelloLink 0.23.1.33 — 2027-01-01 (the arrow's step: still to do, or left behind)

**Added** (`docs/STRIP.md` section 6, object 7). `active` is `true` while RestedXP shows the arrow's step, a sticky one too, `false` once
the step is done or passed, and `null` with no step. Before, a reader could not tell a sticky step before the current one from an arrow
left behind. The reader does not change. Live check: `plan/01` section 52.

## HelloLink 0.23.1.32 — 2027-01-01 (the flight taken)

**Added** (`docs/STRIP.md` section 6, object 28). `flight` says which flight the player took: the taxi node ids from the departure over
each hop to the destination, the destination's name and the time; an id not read is `null`. It is there from the click on the flight map to the landing, and comes
back after a `/reload` in the air. The reader does not change. Not seen in the game. Live check: `plan/01` section 51.

## HelloLink 0.23.1.31 — 2027-01-01 (the aura area is off by default)

**Changed** (`docs/specs/719.md` section 5). The second line below the strip, the aura area, shows only after `/hlink auras on`, which is
saved. An area left on by the old default turns off at the update; type `/hlink auras on` once to keep it. With it off, object 32
says `off` and no cell is made. Live check: `plan/01` section 50.

## The reader — 2027-01-01 (any display scale; no listing beside a live stream)

**Fixed** (`docs/STRIP.md` section 1).
- A row of 1-pixel squares is found at any display scale from 1.1 to under 1.995. Before, a first find at 1.75 took luck.
- The window is never listed while its stream runs: on 1 Jan 2027 the Studio's stream stopped 50 to 70 ms after each such listing
  (3 of 3). Frames that go on for 1 s with no row leave the stream; the window is listed once it is closed.

## The reader — 2026-12-31 (side faults do not stop it)

**Fixed** (`watch`, `docs/STRIP.md` section 10, `reader/README.md`).
- A `--record` that cannot be opened or written (a full disk) is said once and recording stops; the reader reads on. Before, it
  ended, and every local program lost the live state.
- A note that cannot be written to stderr no longer ends the reader, the `--names` one too. An event that cannot be written to stdout still does.
- One capture whose session squares were misread no longer empties the objects held: a newer version in the directory makes the
  held copy `stale` again, and a fight record is not taken twice.
- With no capture tool, the reader tries it again 30 minutes after the end of each try and goes back to the stream. Before, it
  stayed on screenshots until its next start. A build that left a pipe's
  reader thread ends the reader, so that tries leave no more of them.
- A row lost again within a minute of a find says `waiting` again, with its reason.
- `hellolink rows` gives the objects of formats 2 and 3; before, `object` was `null`.
- Streams that stop right after their first frames count as failures in a row, and the third restarts the capture service. Before,
  one frame ended the count, so a service that interrupted each stream after 0.1 s was never restarted.

## HelloForever 0.24.1 — 2026-12-31 (a value the client withholds never replaces a good one)

**Fixed** (`docs/SCHEMA.md`, Snapshot freshness). When the client gives no stat, money, level, XP, gear, talents, skills or
reputation, the saved section keeps its last read and says `stale`. Before, the value was saved as absent or the list as empty,
marked `ok`, and later fights could name a wrong gear or talent id. A part of a talent tree or of the reputation list is no read. A
section that was never read says `unavailable`, with no time. At the level cap, a withheld money no longer stops the refresh of the
rest. A quest log that reads empty after two quests or more, not turned in, keeps the last log until a second empty read, 10 s later at
the latest out of combat; an empty log no longer pushes real entries out of the 40 abandoned quests. A log that the
client counts but does not give stays `stale`. A failed quest is `failed` where
the client has `C_QuestLog.IsFailed`. `profession_loot` takes the player's own loot lines only. `/hello snap` says when nothing was
saved, and `/hello assist mute` keeps the key's case.
**Removed.** The talent and skill calls of older clients, which this client does not have. The saved-data version stays 6.
Found by reading, not seen in the game. Live check: `plan/01` section 48.

## HelloLink 0.23.1.30 — 2026-12-31 (one look after a long time hidden)

**Fixed** (`docs/specs/115.md` section 6). After hours with the strip off or the interface hidden, HelloLink looks at one slot, not at
one for each time that passed: 4 hours took 27 of the 200 slots within a second on the mock client. The strip's format does not
change. Found by reading, not seen in the game. Live check: `plan/01` section 49.

## HelloTrade 0.4.51 — 2026-12-31 (a long search keeps its first rows)

**Fixed** (`docs/specs/414.md` section 15.1). A listing search posts messages for its first 63 rows only. Before, a search with 64
rows or more pushed its own first rows out of the 64 messages kept, and still ended `ok`; a trial on the mock client with 100 rows
kept rows 38 to 100. Every row is still in the log, and a new log line gives the count when rows are not on the strip. The strip's
fields do not change. Not seen in the game. Live check: `plan/06`, L61.

## The reader — 2026-12-31 (a failed slot request does not stop it)

**Fixed** (`watch --addons`, `reader/README.md`). When the request for fewer bits a square cannot be written (a full disk, a lock held
for more than 10 s), the reader says so on stderr, reads on, and asks again after a minute at the earliest. Before, it stopped, and
every local program lost the live state.
**Removed.** `hellolink package` makes no zip and needs `--check`: `git archive` makes the zip (`plan/03-release.md`).

## HelloLink 0.23.1.29 — 2026-12-27 (the ammunition's count at 200 and at 50)

**Fixed** (`docs/STRIP.md` section 6, object 4; #847). The shot that takes the ammunition under 200, and the one that takes it under
50, now sends the bags object with its count. Before, no shot sent it (#44), so in a long fight a reader's "low" came late and its
number was too high. No other shot sends it: 250 shots with no other change of the bags send it at most twice. Objects 14 and 15, the
strip's format and the reader do not change. Found by reading, not seen in the game. Live check: `plan/01` section 47.

## HelloTrade 0.4.50 — 2026-12-23 (`owned` ends at its whole answer)

**Changed** (`docs/specs/414.md` section 14.3; #837). `owned` ends in the frame in which the client holds the whole list that answers
its own query. Before, it always waited its 10 s; on 23 Dec the answers came 0.07 to 0.85 s after the call, and the trading app reads
the list twice for each post. The answer is told by the auction channel: the message sent inside the call, its response, and the list's
update in that response's frame. The list must be full, with no row missing and at least one row. In any doubt the 10 s stays. A house
that closes in the read now gives `noanswer` at the 10 s. The strip's fields do not change. Live check: `plan/06`, L60.

## The reader — 2026-12-23 (a slow capture start gets 30 s)

**Fixed** (the reader, `docs/STRIP.md` section 10; #829). A stream, and a game start's look at the window, now has 30 s for its
first frame, before 15 s. On 23 Dec at 11:16 macOS's capture service opened three new streams 0.4 to 1.6 s after the reader had
given them up; the strip was live 102 s after its first frame. The search and the lists keep 15 s, so a supervisor's limit for
`beatAge` does not change. A capture service that is really dead is restarted after 60 to 90 s, before 30 to 45 s.

## HelloLink 0.23.1.28 — 2026-12-23 (the learnt recipes, saved)

**Added** (`HelloLink/Recipes.lua`, `docs/STRIP.md` section 11; #833). When a profession window of the character is open and its
list is whole, HelloLink saves the learnt and the not learnt recipe ids of that profession in `HelloLinkDB.recipes`, with the time
and the rank. A recipe learnt later (`NEW_RECIPE_LEARNED`) moves to the learnt list. When the client does not answer, or the window is
another player's, a guild's or an NPC's, nothing is written: a profession with no record is unread, not empty. The strip and the
reader do not change. `Recipes.lua` is a new file in the `.toc`: install with the game closed. Not run in the game yet: `plan/01`
section 46.

## HelloTrade 0.4.49 — 2026-12-23 (each message stays 1 s, the newest longer)

**Fixed** (`docs/specs/414-strip.md` section 8, "Messages"; #824). A message shows on the strip in 10 frames (1 s or more), not 3. In
trader mode the newest messages then stay beside the scan's chunk while they fit in 128 bytes. Before, only a command's end stayed: on
23 Dec at 06:22 the reader had no capture for 1.48 s, and the trading app got a price read's "ok" with no price. The frame rate, the
chunk's size and the messages' form do not change. More than 128 bytes of new messages hold the chunk back for 1 s, before 0.3 s. Live
check: `plan/06`, L59.

## The reader — 2026-12-23 (the assistant writes only what the add-on can still read)

**Fixed** (the assistant program and the slot writer, `docs/specs/115.md` section 6; #826). Before, `assist` wrote all 200 slot
files every minute, also with no game open, and macOS's file-event service had to tell of each. Now it writes no file while no
game runs or while the assistant is off in the game. Else it writes the 8 slots that the add-on loads next, about once a minute, and at once for an answer or
after a look. A file whose content stays the same is not written again, by any writer. The add-ons do not change.

## The reader — 2026-12-22 (the window of the game's own process)

**Fixed** (the reader and the capture tool, `docs/STRIP.md` section 10; #823). The reader gives the capture tool the process id
of its last game check (`--pid`), and the tool takes that process's window. Before, it took the largest window with the game's
name, so at a game restart it could take the other process's. When the process has no window, the tool picks by the name, as
before. A tool given with `--capture` must take `--pid`. Not run in the game yet: `docs/plans/651.md`, the open list.

## The reader's capture tool — 2026-12-22 (what a silent stream still gave)

**Added** (the capture tool's `--shots` stream, `tools/diagnostics/README.md`). A stream that the reader leaves after 2 s or more
with no picture gives one line in the reader's log: `the capture tool: quiet: no picture for N s (samples since: idle …, blank …,
suspended …, other …); load …`. macOS can stop a stream's pictures while the stream stays open, and until now nothing told why. No
event, no `/state` field, no wait and no retry changes.

## The reader — 2026-12-22 (after a silence, the stream starts with no look)

**Changed** (the reader, `docs/STRIP.md` section 10; #810). When a running stream of the game's window goes silent, the reader
lists the window and starts the new stream at once. Before, it made a look first, so a slow capture service was paid twice: at
04:16 on 22 Dec the look took 11 s and the stream after it 4 s. No row in the first frame, no frame, another game process or a
window that is not listed: a look comes first again. When the capture service gives nothing at all after a silence, its restart
comes one failure later than before (up to about 17 s).

## The reader — 2026-12-22 (a slow stream is waited for)

**Fixed** (the reader, `docs/STRIP.md` sections 1 and 10; #804). A new stream of the game's window gets 15 s for its first frame,
as each other capture. Before, it got 5 s: when macOS's capture service was slow, the reader stopped streams that were about to
start, and one gap of 22 Dec lasted 78 s. A stream that gives only layout records still fails after 5 s. The restart of the
service keeps its gates. When no stream answers at all, that restart comes 30 s later than before (three waits, 10 s more each).

## HelloTrade 0.4.48 — 2026-12-22 (the last result stays on the strip)

**Fixed** (`docs/specs/414-strip.md` section 8, "Messages"; #811). In trader mode the newest message stays on the strip when it is
a command's end, until a newer message comes. Before, it went after 3 frames (0.3 s): on 22 Dec at 16:20 the reader had no
capture for 1.5 s, and the trading app saw a buy's "ok" with no units and no total. The frame rate, the scan's chunks and the
messages' form do not change. Live check: `plan/06`, L58.

## HelloForever 0.24.0 — 2026-12-22 (the sheet and the auras a fight was pulled with)

**Added** (`HelloForever/Sheet.lua`, `docs/SCHEMA.md` "Fight context"; #489 step 3). Each fight record names the character
sheet and the auras of the player and the pet as they were last read before the fight, with the second of that read. The
sheet has each stat's base and buff apart, in the shape of the strip's object 34, so that a reader can tell a buff from a gear
change. The states are saved once each: at most 200 sheets and 200 aura states a character. Read out of combat only. A record
says when a change may not have been read yet (`pending`), and when only a read after the fight exists (`sheetLate`, `aurasLate`). Gear,
talents and pet do not change, and the saved-data version stays 6. `Sheet.lua` is a new file in the `.toc`: install with the game
closed. Not run in the game yet: `plan/01` section 45.

## The reader — 2026-12-22 (a line when the capture's frames come back)

**Added** (the reader, `docs/STRIP.md` section 10; #792). After a capture failed, the first frame of a stream gives one line
in the reader's log: `the capture stream answers again after N s (last error: …)`. Before, the log said when the stream did
not answer, and not when it came back. No event, no `/state` field and no retry changes.

## HelloTrade 0.4.47 — 2026-12-22 (`mail list`: the hours left; `mail left`: the inbox's total)

**Added** (`docs/specs/414.md` sections 15.21 and 15.22; #797). Each `mail row` (kind 23) ends with the hours until the client
says the mail expires. Each `mail left` (kind 22) ends with the count of all mails in the inbox, so that a reader can tell that
some are out of view. Both values come after the older ones, whose order stays. Read only. Live check: `plan/06`, L57.

## HelloLink 0.23.1.27 and the reader — 2026-12-22 (a waypoint from outside)

**Added** (`HelloLink/Way.lua`, `docs/STRIP.md` section 12; #799). A program outside can ask for one point of the world by its map
id, x, y and a short name: `hellolink write ADDONS --way FILE`. HelloLink sets the game's own waypoint, so the game draws the pin
and the arrow, and shows the name at the top of the screen. A click on the name or the arrival clears it. In a fight, in an
instance and where the client restricts add-ons, the arrow and the name are off. The player's own pin is never replaced. The new
object 37 says what became of the request. Opening the world map makes HelloLink look at a slot, at most once in 20 s, while more
than 60 slots are left. The reader counts thirty-six objects: an object is stale after 129.6 s, not 126 s. `Way.lua` is a new
file in the `.toc`: install with the game closed. Not run in the game yet: `plan/01` section 44.

## HelloLink 0.23.1.26 — 2026-12-22 (a probe of the minimap's marks)

**Added** (`HelloLink/Minimap.lua`, `docs/SECRETS.md` section 4.4; #794). `/hlink probe minimap` asks the client what is at each
point of a grid over the minimap, and keeps the answers in `HelloLinkDB.minimapProbe`. It settles whether HelloLink can read a
mark's name and place with no pixels. The strip does not change. `Minimap.lua` is a new file in the `.toc`: install with the
game closed. Not run in the game yet: `plan/01` section 43.

## HelloLink 0.23.1.25 and the reader — 2026-12-22 (four records for a journey view; each start's time in a replay)

**Fixed** (the reader, `docs/STRIP.md` section 10; #787). `hellolink replay` gives `at` in each run's `record` event: the Unix
time of the run's first capture. A record file can hold more than one start, and `t` begins at 0 at each. Before, the time of a
second start in a file was lost to a reader of the replay.

**Added** (the event ring, `docs/STRIP.md` section 10; #787). Four new events: `quest` (the id of a quest turned in), `loading`
(a loading screen, with the player's last cast, the seconds since it, and whether a summons was accepted), `kill` (an NPC's id,
by the player or the pet, counted) and `killer` (the NPC of the player's death, tied to that death by its time). What the
client does not give is `null`. Kills are counted and go in at most one event a second; they never push another event out of
the ring. The reader's log says the first of each in a run, since no play has proved them yet (`plan/01` section 42). An event
is at most 6 bytes, as before: no more chunks and no new object. A reader before this one refuses a frame with one of the four, so
the reader goes in first.

## HelloForever 0.23.11 — 2026-12-22 (the one-time probe of the auction rows' links goes)

**Removed** (#778). The probe of 0.23.10 has its answer: the replicate list's links do not give the auction house's own item
key. No link has a suffix in this client (a random enchant is a bonus id), and 20 % of the gear rows still had no link at the
third look. So a scan can not price random-enchant gear by its exact kind. `LinkProbe.lua` goes, and
`HelloForeverDB.auctionLinks` is cleared at the load. The numbers: `plan/01`, section 41.

## The reader — 2026-12-22 (the capture service restarted sooner)

**Changed** (the reader, `docs/STRIP.md` section 1; #777). Two looks in a row at the game's window with no frame are now enough
for the reader to restart macOS's capture service. Before, it took three. Each look waits up to 15 s, so the restart comes about
17 to 19 s sooner. Failed streams still need three. `/state` does not change.

## HelloForever 0.23.10 — 2026-12-22 (a one-time probe of the auction rows' links)

**Added** (`docs/SCHEMA.md`, `HelloForeverDB.auctionLinks`; #778). After a saved scan with scan fast on, one read-only pass over
the same list reads the link of each gear row. It counts how many links give the item level and the suffix, the two parts of
the auction house's item key that the list itself does not give. The answer decides whether a scan can price random-enchant gear
by its exact kind. It also compares the link of each search result, own auction and piece in the bags with the house's own key.
It makes no request, does not change the saved scan, and stops for good after one whole pass (at most 3 visits, 3 s of CPU).
A later version removes it.

## HelloTrade 0.4.46 — 2026-12-22 (`mail list`: what each mail holds, before any take; `mail kind K`)

**Added** (`docs/specs/414.md` section 15.22; asked by the trading session; #783). `/ht <seq> mail list` takes nothing.
It posts one `mail row` message, strip kind 23, for each mail the client shows: the mail's number, the sender kind, the
COD amount, the money, whether the mail came back (an expired or a cancelled auction by the client's own subject, else
the client's flag), and each attachment's item id and count. An attachment with no item id is id 0. It posts at most 16
rows each 0.4 s, since the add-on and the reader keep the last 64 messages. No sender name is sent.

**Added** (the same section). `/ht <seq> mail kind K` takes only the mails of one sender kind: 1 the auction house, 2 a
player, 3 another. It passes the others and every COD mail. The other forms of `mail` do not change. The reader needs no
change: it passes an unnamed kind's values on raw. Not checked in the game yet (`plan/06-hellotrade.md`, L56).

## HelloLink 0.23.1.24 and the reader — 2026-12-22 (object 36: the account and its characters; prices of the stored items)

**Added** (`docs/STRIP.md` section 6, object 36; #768). Object 36 holds the account's BattleTag and a register of the
game account's characters: each one's GUID, name, class, race, level, faction and when it was last seen, the latest
first, at most 20. The local program can so tell accounts and characters apart while the game runs. The BattleTag is on
the strip only, never in the saved data. It is `null` until the client has it; the client's own events for it make the
object be read again. The register is `HelloLinkDB.seen` (section 11), which now also keeps the class, the race, the
level and the faction, and is written at a level up too; older entries stay valid. The reader counts thirty-five
objects for the stale time (126 s at the default dwell).

**Changed** (`docs/STRIP.md` section 6, object 22; #769). Object 22, Auctionator's last scanned prices, also covers the
items of object 33: the bank and the mail as Syndicator last saw them, also while they are closed. So the local program
can value them at any time. The items of the bags, the open bank and the gear come first; stored items that do not fit
are left out, the highest ids first. Without Syndicator, or when its record cannot be read, object 22 is as before.

**Added** (the reader, `docs/STRIP.md` section 1; #770). The reader restarts macOS's capture service (`replayd`) by itself
after 3 captures in a row that gave nothing, once for each game process and at least 10 minutes apart. One
`capture service:` line in its log says each. `/state` does not change.

## HelloLink 0.23.1.23 and the reader — 2026-12-21 (object 35: the talent tree's shape)

**Added** (`docs/STRIP.md` section 6, object 35). Object 35 holds the shape of the class's talent tree, every node
bought or not, as the client's `C_Traits` gives it: the tabs with their currency, each node's place, most ranks, the
spell of each entry, its edges out and its conditions, the conditions with their amounts, and the tree's gates. The
ranks bought stay in object 10, by spell. It is read once for each tree in a UI session, and is absent until that read is whole (as objects 31 to 33). The reader counts
thirty-four objects for the stale time (122.4 s at the default dwell). This client gives one spell a node at every
rank, so no later rank's spell is sent. How the places make tiers and columns, which edge types are prerequisites and
which condition is the points-in-tab gate are measured at the live check (`plan/01`, section 38).

## The reader — 2026-12-19 (`/state`'s `started` and `beatAge`: a sign of life for a supervisor)

**Added** (`docs/STRIP.md` section 10). `/state` now ends with `started` (the Unix time of the reader's start) and
`beatAge` (seconds since the reader's loop last read its clock; `null` before the first read). The API answers on
threads of its own, so a reader whose loop stopped still answered `/state`, and a program that runs the reader could
not tell it from a slow start. Its `beatAge` now grows. The snapshot of `/events` is as it was. The section states
the longest waits between two beats, from the code's limits, and a limit for a supervisor.

## HelloLink 0.23.1.22 — 2026-12-17 (object 10 again after a login: the GUID within about 5 s of a capture stall)

**Changed** (`docs/STRIP.md` section 6, row 10). After a login or a reload, object 10 (the character, its GUID)
goes whole once again every 5 s for 60 s, as it is. On 15 to 17 Dec 2026 the reader's capture gave no frame for
about 20 s after the strip's first frame, so it missed the login's new send of object 10 and its send once again, and
had the GUID only at the next round (60 to 100 s): later than the open's wait for it. Each such send costs object 10's
chunks times the dwell: 5 chunks, 0.5 s at the default dwell, at a full-width row; about 5.5 s of the 60 s. An
instance's loading screen opens no new window.

## The reader — 2026-12-14 (`watch --fights DIR`: the fight records of strip object 30, #449 step c)

**Added** (`docs/FIGHTS.md`; `docs/plans/449.md` step (c)). `hellolink watch --fights DIR` appends one JSON line to
`DIR/<YYYY-MM-DD>.jsonl` for each new revision of a fight record that HelloLink sends as strip object 30, with its
index in `DIR/index.jsonl`, then says a `fight` event (`key`, `rev`, `char`, `file`, `line`). The record is written as
the JSON text the strip gave, so its SHA-256 is the game's. The day files are the truth: at its start the reader
reads them whole, so each `(key, rev)` is written once, also across a restart and whatever happened to the index,
which is derived from them and mended. Only a higher `rev` of a key is written. All file work runs on one writer
thread; the capture loop never waits for a file. A failed day line is tried again each 5 s; at most 300 records wait,
and one past them is dropped and said. A failed index line never holds a record back, and is written once; a record's event comes before its index line. The
reader's end waits for the writer 5 s at most.
The reader now takes a format-3 chunk of object 30 with a count up to 64 (every other object stays at 12). A whole
object 30 goes to `--fights` only: no `object` or `stale-object` event, not in `/state`; without `--fights` it is
dropped. Install this reader before HelloLink 0.23.1.21 (#754): an older reader refuses each chunk of object 30 whose
count is over 12 ("bad object part"). Not checked in the game yet (plan 449, step (d)).

## HelloLink 0.23.1.21 — 2026-12-14 (object 30: the fight records on the strip, #449 step b)

**Added** (`docs/specs/449.md`, `docs/plans/449.md` step (b); `docs/STRIP.md` section 6, row 30). HelloLink sends each
record in HelloForever's outbox (`HelloForeverOutbox`, HelloForever 0.23.9) as strip object 30, up to 64 chunks. It
reads the table with `rawget` and calls no HelloForever code. Records never sent go first, then retries; each record
goes three times (at its store, 30 s after that send, 5 min after the second), then leaves the outbox. Object 30 has
its own cursor (`HelloLink/Outbox.lua`, a new file in the `.toc`: install with the game closed): it takes every
decision the carousel leaves empty and at most one in three by force; the carousel's own order and its sends stay as
before. Object 30 is in the directory only while its send runs. Once the outbox exists in the load, `HEAD3` grows by
3 bytes and the row is laid out again; without HelloForever the frames are as before. A `d1:` record goes as format
1, a `j1:` record as format 0; a blob that cannot be decoded goes as format 255 and one over 64 chunks as format 254,
counted in `fightStrip` (`docs/SCHEMA.md`). **Install the reader of #449 step (c) first**: an older reader refuses a
chunk count over 12, so it drops every object 30 send of more than 12 chunks. Not checked in the game yet.

## HelloForever 0.23.9 — 2026-12-14 (the strip's outbox and its counts, #449 step a)

**Added** (`docs/specs/449.md` section 3 B, `docs/plans/449.md` step (a)). Each record HelloForever stores (a fight or
a gap) also goes into `HelloForeverOutbox`, a plain global table that is never saved: key, rev (none for a gap),
the stored blob, `storedAt`, `sends` 0 and `nextAt`. HelloLink sends it on the strip in a later step; nothing reads
it yet. Only a higher `rev` replaces an entry; at most 300 entries, the oldest one sent at least once leaving first.
Saved per character, `fightStrip`: the entries that left unsent, the records stored as a Lua table (never put), the
counts HelloLink will add, and this session's `(key, rev, storedAt)` list (cleared at login, at most 2,000)
(`docs/SCHEMA.md`). `/hello fights test` prints the counts; `on|off` prints each stored record's key, rev and the
SHA-256 of its JSON text in chat; `big` puts a test record of at least 4,010 deflated bytes into the outbox only.
`Outbox.lua` is a new file in the `.toc`: install with the game closed. Not checked in the game yet
(`plan/01-in-game-verification.md` section 36).

## HelloTrade 0.4.45 and the reader — 2026-12-14 (the trade strip's panels byte, format 4; the merchant bound 8 s; a log line at each merchant show)

**Added** (`docs/specs/414-strip.md` section 8, "The panels byte"; agreed with the companion's lead session). HelloTrade
draws format 4 frames: format 3's frame with one byte more at the end of the header, `panels`, after `gossip`. Bit 1
(value 1) is set while the client's game menu (`GameMenuFrame`) shows; the other bits are reserved and 0. HelloTrade
reads `GameMenuFrame:IsShown()` at each frame through `pcall`; a missing frame or a read that raises counts as not
shown. A chunk holds one byte less than in format 3 (4,288 bytes at the default area). The reader reads formats 1 to
4; `/state`'s `trade` block gets one key, `game_menu`: `null` (no frame yet, or a frame of format 1 to 3), else `true`
or `false`. Every other key is as before; `header.format` gives the frame's format, 4. Install the reader before the
add-on: an older reader refuses every format 4 frame. Not checked in the game yet (`plan/06-hellotrade.md`, L54).

**Changed** (`docs/specs/414.md` section 15.19; `docs/specs/414-contract.md` why 25; #748). A `vendor` now waits up to 8 s for the merchant after its select (was 3 s), the companion's own wait for the merchant flag: a show between 3 and 8 s ends `ok`, not why 25. Each `MERCHANT_SHOW` writes one line to `HelloTradeDB.log`: "merchant show: vendor SEQ" while a `vendor` runs, else "merchant show: no vendor running". On 13 Dec 2026 `vendor` seq 11400 ended why 25 (no merchant within 3 s) and the log could not show whether the merchant came later. No message, result or strip change. Not checked in the game yet (`plan/06-hellotrade.md`, L53).

## HelloTrade 0.4.44 — 2026-12-14 (`mail` leaves a mail that does not fit and goes on; the `mail left` message)

**Fixed** (`docs/specs/414.md` section 6, `mail`; asked by the trading session). A mail whose items do not fit the
general bags' free slots now stays in the inbox, with a log line, and the command goes on to the next mail. Before,
the command stopped `ok` at that mail and left every mail below it: live on 14 Dec 2026 one purchase of 9 stacks with
7 free slots stopped each `mail` call, and the sale money below it stayed in the inbox. A mail is never taken in part
(an invoice names all of its units). The `ok` result keeps `stop` "full" when a mail was left for room.

**Added** (section 15.21). A `mail left` message, strip kind 22, before the result of a `mail` that leaves mails in the
inbox: seq, the mails left, why (1 room, 2 the cap of `mail first N`, 3 another cause), and for why 1 the free slots
and the item count of the first mail left for room. The reader needs no change: it passes an unnamed kind's values
on raw. Not checked in the game yet (`plan/06-hellotrade.md`, L55).

## HelloTrade 0.4.43 and the reader — 2026-12-13 (the trade strip's gossip byte, format 3)

**Added** (`docs/specs/414-strip.md` section 8, "The gossip byte"; agreed with the trading session). HelloTrade draws
format 3 frames: format 2's frame with one byte more at the end of the header, `gossip`, after `list chunks`. The byte
is 0 with no gossip window open, and 1 + n with one open while `C_GossipInfo.GetOptions()` lists n options (n at most
254). HelloTrade knows the window from `GOSSIP_SHOW` and `GOSSIP_CLOSED`, reads the options again at each frame while
the window is open, and never reads them while it is closed. A read that raises or gives no table counts as no option.
A chunk holds one byte less than in format 2 (4,289 bytes at the default area). The reader reads formats 1, 2 and 3;
`/state`'s `trade` block gets one key, `gossip`: `null` (no byte, or the byte 0) or `{"options": n}`. Every other key
is as before; `header.format` gives the frame's format, 3. Install the reader before the add-on: an older reader
refuses every format 3 frame. Not checked in the game yet (`plan/06-hellotrade.md`, L52).

## HelloTrade 0.4.42 — 2026-12-13 (every field of each gossip option in the `vendor` log)

**Changed** (`docs/specs/414.md` section 15.19; plan/06 L35). Each `vendor` log line names, for each gossip option, its `overrideIconID`, `flags`, `status` and `orderIndex` as well as its icon, id and name. A `vendor` refused for no vendor option (why 31) writes one line with the count of options read, 0 included. The match is unchanged: the first option whose `icon` is 132060, proved live on this client on 13 Dec 2026 (L35). No message, result or strip change. Not checked in the game yet (`plan/06-hellotrade.md`, L53).

## HelloLink 0.23.1.20 and the reader — 2026-12-13 (object 34: the sheet; the pet in object 26)

**Added** (#489 step 2; `docs/specs/489.md`; `docs/STRIP.md` section 6, objects 26 and 34). Object 34 `sheet`, compact
JSON: the player's five stats, melee and ranged attack power, the six chances (in hundredths of a per cent) and armour,
and the pet's level, stats, attack power and armour while `UnitExists("pet")` is plainly true. Each value is the
getter's own return, rounded; one getter is one value. A failing, missing or not finite getter is `null`. A secret one
is `null` and its path goes into `secret`, so a reader can tell "the client hides it" from "no such value". `at` and
`ms` are the read's time; the version's key leaves them out, so a re-read with the same values makes no new version.
The sheet is marked 1 s after a stats event of the player or the pet (`UNIT_STATS`, `UNIT_ATTACK_POWER`,
`UNIT_RANGED_ATTACK_POWER`, `UNIT_RESISTANCES`), or after `UNIT_PET` for a plain `"player"` only (`UNIT_PET` marks
object 23 for any unit), at most 2 s after the first event not yet marked, and
is not built again while its newest version has not gone whole once. Object 34 is always there, so the head kept before
a chunk is 3 bytes longer (234). Object 26 is in shape revision 2 (object format 4, deflated 5): each aura has a sixth
place, `points` (a list of tenths, or null), and a third list, `pet`, is there only with a pet. A secret `points` table
or value makes the whole object secret (format 253). The reader's `OBJECT_IDS` is 33, so the stale count is
`3 × 33 × 12 × dwell`, 118.8 s at the default (it was 115.2 s). Install the reader before the add-on: an older reader
cannot read object format 4 for object 26. Not checked in the game yet (`plan/01` section 35).

## HelloLink 0.23.1.19 and the reader — 2026-12-13 (the aura area's cells in /state)

**Changed** (HelloLink, `docs/specs/719.md` sections 3 and 5). A re-layout in combat (a window size or UI scale
change), where nothing can move, now shows layout 0 on the aura area's marker at once: its 8 layout squares go grey.
`layout` numbers skip every multiple of 256, so layout 0 matches no manifest. The marker is the only guard against a
stale layout.

**Added** (the reader; `docs/specs/719.md`, part 2 of 2; `docs/plans/719.md`). While the reader holds object 32 (the
aura area's manifest, HelloLink 0.23.1.16 on), `/state` has `auras`: the manifest's `generation`, the capture's time,
and one entry for each cell, in order: `{"there": true, "fill": 0.42}` (a time cell), `{"there": true, "stacks": 2}`,
`{"there": false}` (no aura), or `{"there": null}` (not known). A cell is read only when the manifest is `set` or
`partial`, the cells can be placed (the row's side and place; the window's width exactly for whole pixels) and the
marker in the same capture names its layout, never 0. A frame is read by the manifest it brings; a look's row with no
capture gives every cell `there: null`, at the time the look got it. An object 32 that is not a whole manifest (a `failed` that is not text among them), or a
whole new version that does not unpack, drops the held one (no `auras` until a whole one comes). The band of the game's window
grows to hold the area. The levels are normalised to the finder's
black and white in the same capture; the bar background's level is the spec's 0.5 until the live measure
(`plan/01` section 32), which also sets what `fill` means for a time cell. No manifest (an older HelloLink): no
`auras`, and `/state` is as before.

## HelloLink 0.23.1.18 — 2026-12-13 (object 33: Syndicator's bank and mail)

**Added** (RA16, #735; `docs/specs/735.md`; `docs/STRIP.md` section 6, object 33). The first feed of the add-on
data bus: object 33 `stores`, the current character's bank and mail as the add-on Syndicator last saw them, also
while the bank and the mailbox are closed. Each list is `[item id, count]`, summed by id and sorted. HelloLink reads
only Syndicator's public interface (`Syndicator.API.GetCurrentCharacter`, `GetByCharacterFullName`), every table
with `rawget`, each call through `pcall`, and never calls a Syndicator function that changes data. It asks once to be
told of `BagCacheUpdate` and `MailCacheUpdate`, and builds the object again only for the current character. A failed
call, a secret value or a part not in its shape gives format 255; too large gives 254. Without Syndicator the object
is absent, so the strip is as before (as objects 31 and 32). A new feed from another add-on is one more object from
id 33 on: one text function and one row of the object table. The stale count is now `3 × 32 × 12 × dwell`, 115.2 s at the default: the
reader's `OBJECT_IDS` is 32 (it was 23, 82.8 s). The reader passes object 33 to `/state` as any JSON object. Only
`{}` is an empty slot; a slot with fields but no item id gives format 255. An event whose registration failed is
tried again at the next build. Not checked in the game yet (`plan/01`
section 34).

## HelloTrade 0.4.41 — 2026-12-13 (each listing row and each bid in the log)

**Added** (414 section 6, `bid`; section 15.1, "Each listing in the log"; plan/06 L38 and L51). On 5 Dec 2026 a `bid`
on a row with `quantity` 2 cost the row's buyout and one unit came by mail. Whether the auction stayed listed is not
known: the trading session's later search report left out the rows with `quantity` above 1. The strip already carried
every row, but the saved log held none of them. Now a listing search writes one log line for each row it reports
(auction id, quantity, buyout, every quantity). Every end of a `bid` writes exactly one line: its auction, buyout,
result, the purse at the call (read before `PlaceBid`; `none` when it was refused before the call) and the purse at the
end. A field never read is `none`, never a made-up value. The search, bid and search-again part of a batch can then be
read from the saved log. The mail part cannot: the `mail taken` and `invoice` messages go only to the strip and to
`/state`'s messages (the last 64), and the log holds only the mail command's own take lines. The strip's messages do
not change.

**Install.** `HelloTrade.lua` and the `.toc`'s version line change.

## HelloLink 0.23.1.17 and the reader — 2026-12-13 (the fight section, strip id 15)

**Added** (RA2; `docs/STRIP.md` section 8, "The fight section"; `docs/SECRETS.md` section 3). The fight values that
the paint probe read plain in combat and that the strip did not carry yet: the pet dead (`UnitIsDeadOrGhost("pet")`),
the target in the client's interact distance 4 (`CheckInteractDistance("target", 4)`), and the threat state against
the target (`UnitThreatSituation(unit, "target")`) for the player and the pet. 4 bytes, built with
the threat section, right after it, and trimmed with it. Each bit has a known bit; each state is 0 to 3, 254 for nil
and 255 for not known (secret, failed or another value). The reader gives it as the state's `fast` group `fight`. A
reader that does not know id 15 skips it, so the reader and the add-on can be installed in either order.

The other values of `docs/SECRETS.md` section 3 were on the strip already: the mob's target and the per cent (the
threat section, id 14), the player dead (the state flags, the party section). Not checked in the game yet: the new
section in a fight with a pet (`plan/01` section 33).

## The reader — 2026-12-13 (the trade area in a scaled-up capture)

**Fixed** (`docs/specs/414-strip.md`, "The reader's band"; `docs/STRIP.md` section 1, step 3). The limit that the
2026-12-11 entry named: in a capture that macOS scaled up (the mini's 4K display set to look like 2560 x 1440: the
game draws 3840 pixels in a window of 5120), the reader read the row but never the trade area. On 13 Dec 2026 at
10:18 an auction scan on the mini sent no trade frame to the reader. Two parts did not fit the scale: the band
stopped at 10 capture lines, above the area (8 game pixels under the row are 10.7 capture lines), and the area was
read as squares of whole capture pixels. Now, for a scaled row, the band holds the area at its scale (16 lines on
the mini), and the reader undoes the filter along both axes and reads the area as squares of 1 game pixel. Each row
and area read before reads as before: the scaled read runs only where the old one found no area. Limits: the capture
must start at the window's top-left edge (the band does), as for the scaled row.

## HelloLink 0.23.1.16 — 2026-12-13 (the aura area beside the strip)

**Added** (`docs/specs/719.md`, part 1 of 2: the add-on; the reader's read comes next). Below the trade area's band,
along the top of the game, a row of cells that the client's own aura containers fill:

- One cell for each row of `HelloLink/AuraCells.lua`: your debuff on the target (its time and its stacks), a debuff on
  you of each dispel type, and for a hunter Serpent Sting, Hunter's Mark, Rapid Fire and Mend Pet (your casts only,
  every rank in the book). A cell is a black place; while its aura is there the client shows a grey bar with a white
  fill. HelloLink never reads a cell.
- The cells are made and placed out of combat only. A UI load in combat waits for the end of combat. Any re-layout
  (the row moved, a new side, width or UI scale, `/hlink auras on`) hides the area at once and shows it 0.2 s later,
  with a marker (white, grey, then the layout number in 8 squares) that names the layout.
- Strip object 32 is the manifest: each cell's meaning and the geometry. It is absent until the first manifest, so
  the frames are as before it until then.
- `/hlink strip at` and `/hlink strip size` in a fight are held to the end of combat while the area is on, so that
  the trade area and the aura area move together. `/hlink auras off` hides the area (saved).

The in-game steps are `plan/01` section 32: they measure the bar's direction and the grey and white levels before
the reader relies on them.

## HelloLink 0.23.1.15 — 2026-12-13 (the aura probe: the client's own aura container)

**Added** (`docs/SECRETS.md` section 4.1). `/hlink probe aura on [target spell id] [player spell id] | off` makes
the client's own aura container (`CustomAuraContainerTemplate`) in a window below the minimap:

- A container for the target and one for the player. Each has a slot for the first aura (your debuffs on the target,
  the buffs on the player) and, with a spell id, a slot for that spell. The client chooses and fills the auras.
- Each slot's button gets an icon, a green bar for the time left and a blue bar for the stacks (up to five). The
  bars are the button's own children, as the client requires.
- While the probe is on, a target change refreshes the target's container: the container does not follow the
  target by itself. The green bar counts down (`RemainingTime`; the client's default is the time gone).
- Every 0.2 s the addon asks only whether each button is shown and what kind its duration bar's value is. Each setup
  step and each read is counted by combat state in `HelloLinkDB.auraProbe`. A secret is never compared.

The question for the game: in combat, does the client fill a slot and move its bar? If it does, a reader can measure
auras that the add-on cannot read (`plan/01` section 31). The strip and the reader do not change.

## HelloTrade 0.4.40 — 2026-12-12 (a buy's `ok` carries the copper paid, not the quote's total)

**Fixed** (414 section 6, "The total paid"). Live on 12 Dec 2026 at 23:18, `buy 7068 4 2325 upto` was quoted 9300
(4 x 2325) and confirmed, and the result `ok` said total 9300. The purse fell 8500 (4 x 2125): the server took cheaper
units than its quote said. A reader that books the result's total booked 800 copper too much. A buy now notes the purse
at its confirm and ends `ok` with the purse's first fall, read at the success event and at each `PLAYER_MONEY`. With
no fall in `PAID_WAIT` (10 s), it ends `ok` with the quote's total, and the log says it was not measured. The quote
message keeps the quote's total. The strip's message layout does not change.

**Install.** `HelloTrade.lua` and the `.toc`'s version line change.

## The reader — 2026-12-11 (squares of 1 pixel in a scaled-up capture)

**Fixed** (`docs/STRIP.md` section 1, step 3). On 11 Dec 2026 at about 19:00 the mini's game drew at 3840 x 2160
in a window of 5120 x 2880 pixels (a 4K display set to look like 2560 x 1440). macOS scales the game's picture
up 4/3 with a bilinear filter, so each square of 1 pixel came out 1.33 pixels, and the reader refused the row
("squares of about 1.3 pixels"). The reader now undoes that filter along the row and reads the squares of
1 pixel: nothing in the game, the add-ons or the display changes. A capture of the mini's window at 19:50:56 (`screencapture -l`, one window) gave
its frame's fixed part (session 21812, seq 45069, no refusal) and no chunk: no ratio tried around 4/3 read one, so
whether that frame carried a chunk is not shown by this capture. Limits: the row at the window's top-left (the default place), one lane,
ratios whose finder stays readable and that lie within about 0.004 of the measured side or of a fraction with a denominator up to 6 (4/3, 1.2, 5120 / 3842 and 5120 / 3843 tested, the last two with a chunk; 4112 / 3456 is not read); the trade area is not read in such a capture.

Install: the reader on the mini (`reader-install`); the MacBook Pro at its daily swap (its capture is not
scaled, so nothing changes there).

## HelloForever 0.23.8 — 2026-12-11 (the probe's default item removed)

**Removed.** 0.23.7's default probe item (`ns.PROBE_DEFAULT`, 279938). Its trial ended inconclusive (`plan/01` section
24): two slots on 10 Dec 2026 had a `price 279938` reply on the MacBook Pro. The watch of the visits ran on the mini,
so it did not copy those two visits, and the MacBook Pro's saved visits no longer hold them. With no choice stored (`settings.scanProbe` nil), a visit now
makes no pass. A stored item id still runs the probe, and `/hello scan probe off` still stores `false`.

Install: the `.lua` files at the trading Mac's daily swap; the `.toc` version line at the game's next close.

## HelloLink 0.23.1.14 — 2026-12-13 (the where probe: the client's own map pins and nearest positions)

**Added** (`docs/SECRETS.md` section 4.4). `/hlink probe where on [object id] | off` asks two questions of the game:

- A window of 240 units at the top right holds a map frame that the client fills itself (`UnitPositionFrame`): a pin
  for the player (white), the target (yellow) and each nameplate (red), with its facing. The frame is 16 times the
  window, kept with the player's map point at the window's centre, so a pin's offset is its place around the
  player. Does the client draw a hostile unit's pin, in a fight? If it does, the direction of each nearby enemy
  reaches the screen.
- `ClosestUnitPosition` with the target's creature id (from its GUID while that is plain) and
  `ClosestGameObjectPosition` with the id given at `on`: x, y and distance go straight to font strings in the window.
  Both are marked SecretReturns: do they answer an add-on at all, and in a fight?

Every 0.2 s; the add-on never compares, indexes or does arithmetic on a value that may be secret.
`HelloLinkDB.whereProbe` counts each call by combat state (what came back, the first error). `Paint.lua` shares its
secret-safe helpers (`ns.ProbeKit`).

Not checked in the game yet: `plan/01` section 30. `Where.lua` is a new file in the `.toc`: install with the game
closed.

## HelloLink 0.23.1.13 — 2026-12-10 (the threat section: who the mob attacks)

**Added** (`docs/specs/685.md` A6, `docs/STRIP.md`). The paint probe's first run read these plain in combat for the
player and the pet, so they go into the strip as plain values.

- Strip format 3, section 14, 13 bytes, right after the party section and only with it (trimmed together): `mob`,
  which unit the player's target's target is (0 none, 1 the player, 2 the pet, 3 to 6 party1 to party4, 7 to 10
  their pets, 11 another unit, 255 not known), then for the player, the pet and party1 to party4 the threat state
  (`UnitThreatSituation`) and the threat per cent on the target (`UnitDetailedThreatSituation`), each 254 for nil and
  255 not known.
- The reader refuses a threat section not of 13 bytes and gives it as `fast.aggro` (`fast.threat` stays format 2's
  group). A reader that does not know id 14 skips it.

Not checked in the game yet: `plan/01` section 29. Install with the game closed (a `.toc` change); the reader goes
with it for `fast.aggro`.

## HelloLink 0.23.1.12 — 2026-12-10 (the paint probe: secret combat values to the screen)

**Added** (`docs/specs/685.md` A5, `docs/SECRETS.md`). The client keeps many combat values secret from add-ons, but
lets an add-on hand a secret to a few display functions. `/hlink probe paint on|off` asks which work here.

- While on, a panel 160 units from the top has a row, labelled with its token, for the player, the pet, party1 to
  party4, partypet1 to partypet4, the target and the target's target. Squares: range (`UnitInRange`, two ways),
  whether the range and the distance were checked, the dispel type of the first debuff the player can dispel and of
  the first debuff of any kind (`GetAuraDispelTypeColor` with a step curve, type k as the strip's digit k), whether
  the unit is the mob's target (`UnitIsUnit("targettarget", unit)`), and dead. Bars: distance (40 yards), threat
  state and threat on the target (0 to 3), threat per cent on the target, health and power against their own
  maxima, health missing, heals coming and absorbs (2000 hit points), cast, channel and speed (14 yards a second).
  Two reads have no widget and are only counted: connected, and the 28 yard interaction distance. Every 0.2 s each
  value goes straight from its call to its square or bar; the add-on never compares, indexes or does arithmetic on
  it.
- `HelloLinkDB.paintProbe` counts, for each candidate and combat state, the reads with what came back (a type,
  `secret`, a plain checked flag) and the draws, each with its first error: a read that answers is counted even when
  the client refuses to draw it; the same counts, first errors included, by unit kind (`byUnit`); a widget only cleared (nothing to show) is counted `empty`, not drawn. A unit that is not there (no pet, an empty party slot), or whose presence is secret, is painted empty and not counted.
- `docs/SECRETS.md`: every value the client's documentation marks secret that a fight needs, what was measured here,
  what the strip carries now, and the way to the screen.

Not checked in the game yet: `plan/01` section 28. `Paint.lua` is a new file in the `.toc`: install with the game
closed.

## HelloCast 0.1.0 and HelloLink 0.23.1.11 — 2026-12-10 (keys that cast one spell on one unit)

**Added** (`docs/specs/685.md` part B; `docs/STRIP.md` sections 6 and 8). A program that heals a party it follows
needs keys whose effect it knows: a new add-on, HelloCast, and strip object 31 (object 30 stays `docs/specs/449.md`'s).

- HelloCast is off by default; `/hcast on` and `/hcast off` are saved per character, and `/hcast` prints the state,
  the generation and the keys bound. Its handler and command are in place before it registers its events, each
  through a guarded call, so an event the client does not know cannot stop the load.
- Out of combat it binds each row of B2's key table (the numpad keys; Shift, Ctrl, Alt and Alt-Shift for `party1`
  to `party4`) to a named secure button that casts the highest rank known of the row's spell on the row's unit. A
  spell not known binds nothing; NUMPAD8 is Abolish Disease when known, else Cure Disease. A rank read that gives
  nil, fails or is secret binds nothing; a spell with no rank only when it is the book's one spell of its name.
- Each change of the bindings holds first: the generation (the party section's byte 3) goes to 0; HelloLink tells
  HelloCast each frame it puts up (`HelloCast.frameBuilt`), and 0.5 s after the first frame up with 0 the bindings
  change, then the new generation shows (1 to 255, each once in a load: after the 255th set no set is made until a
  `/reload`, and `/hcast` says so). When no new frame comes, the change goes 1.5 s after the last frame, never
  sooner than 0.5 s after the hold began; a reader presses only after a new frame within its last 0.3 s. In combat
  nothing changes: a change waits for the combat's end.
- HelloLink sends `HelloCast.manifest` as object 31, compact JSON with each unit's modifier and the rows
  (`{"generation":N,"mods":{...},"rows":[{"key","spell","units"}, ...]}`): a whole priest table is about 1.3 KB. It
  is absent until HelloCast's first set of the load (`HelloCast.everSet`), and so are its 3 bytes in the head
  reserved before a chunk: a strip without HelloCast is as before. After that it is null without a set in force.

Not checked in the game yet: which Mac keys the client reads as Ctrl and Alt, the numpad keys from a Mac with no
numpad, one cast for each press, a cast in combat (`plan/01` section 27). HelloCast is a new add-on folder: install
it with the game closed.

**Tests.** `tests/hellocast_test.lua` (the bindings, the ranks, the hold, combat, off, the counter's wrap, the
manifest, events the client has, the hold against a 1 s dwell); object 31's JSON, absence, null, format 255, a
whole priest table, the `frameBuilt` call, and the 424-pixel chunks without HelloCast in `tests/strip1_addon_test.lua`.

## HelloLink 0.23.1.10 — 2026-12-10 (the party section on the strip)

**Added** (`docs/specs/685.md` part A, the contract; `docs/STRIP.md` section 8; `docs/specs/232.md` section 6). A
program that heals a party it follows needs the party's state each frame: section 13 of format 3.

- 4 bytes: follow (the `party1` to `party4` slot followed, 5 another unit, 0 none, 255 not known), roster (one more
  at each `GROUP_ROSTER_UPDATE`), keys (HelloCast's binding generation; 0 until HelloCast exists) and the units byte.
- 3 bytes for each unit there (the player always, then `party1` to `party4`): flags (dead, offline, aggro, heal range,
  follow range, near, magic, disease), the known bits for them (a bit not known is never "no") and auras (the priest
  buffs missing, Weakened Soul and Renew on, and whether the scan was whole).
- The section is right after the directory and before the event ring, so the ring's changes do not move it (rule 4).
- The aura scan is kept until the unit's `UNIT_AURA`, a roster change or combat; in combat it is not made.
- At `GROUP_ROSTER_UPDATE` the party's level triples go black at once and come back at the first level turn after a
  frame with the new roster byte.

A row too short for the frame leaves it out after the soft sections and before the focus section. The reader gives it
as the state's `party` group (`follow`, `roster`, `keys`, `units`). Which reads are secret in combat, the aura reads
on a party member and `AUTOFOLLOW_BEGIN`'s name are not checked in the game yet (`plan/01` section 26).

**Tests.** A hand-written vector (`tests/vectors/strip3.json`), byte for byte from the add-on and read by the reader;
its place and trim order; each flag's known bit, the kept scan and its drops, follow, roster, keys and the black
triples in a stub party (`tests/strip1_addon_test.lua`); sections of a wrong length or units byte refused
(`reader/hellolink-format/tests/strip3.rs`, `reader/hellolink/tests/strip3.rs`).

## HelloLink 0.23.1.9 — 2026-12-09 (speed, pitch and breath on the strip)

**Added** (`docs/STRIP.md` section 8; `docs/specs/232.md` section 6). The walk session asked for what a swim, a ride or
a dive needs: three new sections of format 3, each only when the client can say.

- Section 10, speed: `GetUnitSpeed("player")`'s current speed in hundredths of a yard a second. The client keeps it
  secret in combat, so then there is none.
- Section 11, pitch: `GetUnitPitch("player")` as a 65536th of a turn, modulo 65536, as the facing.
- Section 12, breath: the BREATH mirror timer, its tenths of a second left and at most, and its flags (draining 1,
  paused 2); all zeros when no breath timer runs.

They come after the soft sections and before the rate section. A row too short for the frame leaves them out together
after the rate section and before the soft sections. The reader gives them as the state's `speed` (`ydx100`), `pitch`
(`angle`) and `breath` (`left`, `max`, `flags`) groups. Whether this client has `GetUnitPitch`, and the breath timer's
flags while it refills, are not checked in the game yet (`plan/01` section 25).

**Tests.** A hand-written vector with the three sections (`tests/vectors/strip3.json`), byte for byte from the add-on
and read by the reader; their place and trim order; each one missing, failing or secret left out alone
(`tests/strip1_addon_test.lua`); sections of a wrong length refused (`reader/hellolink-format/tests/strip3.rs`).

## HelloForever 0.23.7 — 2026-12-09 (the probe's default item; no key typed)

**Changed.** The probe of 0.23.6 runs on item 279938 when no choice is stored (`settings.scanProbe` nil). The trading
character takes no typed command: its keys go only through the trading session's tools. So an install alone starts the
probe. The default is a constant of the build (`ns.PROBE_DEFAULT`), never written into the settings: a later build
without it ends the probe. `/hello scan probe off` now stores `false`, so the default does not apply over it. In
0.23.6, `off` cleared the setting (nil). So an account that turned the probe off in 0.23.6 runs it on 279938 after this
upgrade: type `/hello scan probe off` again to keep it off.

## HelloForever 0.23.6 — 2026-12-09 (the replicate list's count at the save and the close; `/hello scan probe`)

**Added** (`docs/SCHEMA.md`, "Each visit's steps"). Live on 9 Dec 2026, the server's commodity search for item 279938
(HelloTrade's `price`) showed a 2-unit lot that the saved replicate scan did not have. HelloForever reads the list at
its first event after the request, and no code of ours drops a row there (`skipped` was 0). Two causes are possible:
the list is not whole at that first event, or the replicate list does not have that lot. This release adds a read-only
probe to tell them apart:

- Each visit records the list's count at the save (`nSave`) and at the close (`nEnd`). Before, `nEnd` was kept only
  for a request that was never read.
- `/hello scan probe ITEM|off` (`settings.scanProbe`) names one item. With it set, a pass over the whole list after
  the save (`probe`) and one at the close (`probeEnd`) keep that item's rows: count, buyout, owner, time left and
  `hasAllInfo`, at most 20 a pass. A pass reads as many listings a frame as the scan's read. It ends with `cut` when
  the list's count changes, a newer pass or visit starts, or the client's auction API is gone. It counts the list
  events during it (`lists`): a lot missing from such a pass is not proof that the list lacks it (`plan/01` section 24
  says what each record supports).

No new request to the server. The saved scan, the strip and every trade behaviour do not change.

**Install.** `Snapshot.lua`, `Commands.lua`, `Core.lua` (the version constants) and the `.toc`'s version line change.

## HelloTrade 0.4.39 — 2026-12-09 (`mail` takes the next mail only once the bags show all of the last take's units)

**Fixed** (414 section 15.18). A live trading slot on 9 Dec 2026 took one purchase of 117 units of one item, and it
came as two `mail taken` rows: 40 with sender kind 1 and 77 with sender kind 3. The 77 were not a return. The bags
showed the 40 first, which was an effect, so the next take (an expired auction's mail) started at once; the 77 showed
after it and got its kind. A bag rise names no mail, so no guess is made. Now the next take waits until the bags show
all of the last take's units, within the effect's bounds (`MAIL_SETTLE` after the client was last busy,
`MAIL_TAKE_MAX` in all). A partial show is still an effect (no why 39). At the bound the command logs "mail SEQ: mail
I's take is incomplete: ..." and goes on. A row still carries the kind of the last take before the bag read: units
that show after the bound, or after a rise of the same id from another source filled the count, carry the next
take's kind. 414 section 15.18 states this case.

**Tests.** `tests/hellotrade_mailsplit_test.lua`: one take's units in two counts, then a returned-auction mail; the
bound when the rest never show. The test double's `rest` field. Live check `plan/06` L49.

## HelloTrade 0.4.38 — 2026-12-07 (`mail` asks the client to check the inbox until it may; the Accept hook's inputs logged)

**Changed** (414 section 15.18). The trading session's 04:18 slot: the first `mail` (seq 3177) read
`C_Mail.CanCheckInbox()` once, got "not now, in 0.0 s", did not ask, and ended `noanswer` with why 35 after 15 s with
the inbox at 0; after a close and a reopen the next `mail` took the one mail. The same first answer was seen on 6 Dec
(L45). Now `mail` reads it at each tick while no inbox update has come, until it says yes, and then calls `CheckInbox()`
once (the reads stop there, also when the call raises). An answer the same as the one before it is not logged again.

**Logged.** When the client refuses the Accept button's hook, the log line now names what the hook was given:
`C_SecureTransfer`'s type and its `TakeMailMoney`'s type (L19: the error is `Usage: hooksecurefunc(...)`; its cause is
not measured).

**Tests.** `tests/hellotrade_checkinbox_test.lua`: a first "not now" that turns to yes after 2 s, and after 5 s; one
answer at every tick logged once. `tests/hellotrade_mail3_test.lua`: the types in the log, and a missing
`C_SecureTransfer`. Live check `plan/06` L48.

## HelloLink 0.23.1.8 — 2026-12-07 (a lost target goes at once)

**Changed** (`docs/STRIP.md` section 6, object 2). The walk session saw object 2 keep the last target (the
auctioneer) 4.5 s after one Escape, while the fast block's has-target flag went off at once. Object 2 was rebuilt only
at its turn in the scan, up to about 5 s. Now a lost target marks it: it is built at the next decision, also while
another object's chunks go, and its `null` goes before any other waiting version once that send ends (up to 1.2 s;
one decision more when the refresh round's chunk is due). A new target still waits for its turn: a build at every target change paints
over rule 4's bars in `tests/strip_perf_test.lua`'s play (761 and 1026 squares a second against 759 and 1020); the
fast block's `target` group tells a reader whether object 2 is current. The perf test's picture is unchanged.

**Tests.** Five losses at different places in the scan, each with object 2's new version in the directory within 1 s
and its `null` with the reader within 1.5 s; and `S2.nextSend` with a loss during another object's send of 12 chunks:
built during it, sent first after it (`tests/strip1_addon_test.lua`).

**Install.** `Strip.lua` and the `.toc`; no reader change. In-game check `plan/01` section 23.

## HelloLink 0.23.1.7 and the reader — 2026-12-07 (the soft target's name hash in the strip)

**Added** (`docs/STRIP.md` section 8, "The soft name section"; `docs/specs/232.md` section 6). The walk session asked
for it. Live, the client answers `UnitGUID("softinteract")`: at a mailbox in Stormwind, kind 1 and entry 696264. The
data's object id is 32349, and the owner notes that each mailbox has its own entry (one measured), so the entry cannot
find a new mailbox. When the soft target is a game object and the client gives its name or none, each frame now also
carries the hash of `UnitName("softinteract")` as section 9, right
after the soft section: the target's name hash (the check of section 3 over the UTF-8 bytes; "Mailbox" is 52900), 0
for no name. The reader adds it to the `soft` group, `{"entry": 696264, "kind": 1, "nameHash": 52900}`, and refuses
a soft name section not of 2 bytes or not right after the soft section. Other kinds send no name: a creature's entry
is its NPC id, and their frames stay as long as before (rule 4's bars hold; `tests/strip_perf_test.lua`'s picture
is unchanged). A frame too long for its row leaves the soft name section out with the soft section.

**Tests.** A hand-written vector, its read in both reader crates, the refusals, the frame's order and trims, and the
addon's read of a name, UTF-8 bytes, no name, a failing call, a secret name and a creature
(`tests/strip1_addon_test.lua`).

**Install.** Either order: a reader before this one skips section 9. In-game check `plan/01` section 22.

## HelloLink 0.23.1.6 and the reader — 2026-12-07 (the soft interact target in the strip)

**Added** (`docs/STRIP.md` section 8, "The soft section"; `docs/specs/232.md` section 6). The walk session asked for
it: a walk to an object (a mailbox) must end facing it and interact, and today it turns to a data point 1 to 2 yards
off, so the key misses. Each frame now carries the client's soft interact target, `UnitGUID("softinteract")`, as
section 8: its kind (0 none, 1 game object, 2 creature, 3 pet, 4 vehicle, 5 player, 255 another) and its entry id.
The reader gives it as the state's `soft` group, `{"entry": 32349, "kind": 1}`, and refuses a soft section not of 4
bytes. No section when the client cannot say. A frame too long for its row leaves out the rate section, then this one.

**Tests.** A hand-written vector (`tests/vectors/strip3.json`), its read in both reader crates, the frame's order and
trims, and the addon's read of each kind, none, a failing call and a secret answer (`tests/strip1_addon_test.lua`).
`tests/strip_perf_test.lua`'s picture sum is new (the stub's soft target is in every frame; without the section the
sum is the old one).

**Install.** The reader first, then HelloLink's `Strip.lua` and the `.toc`'s version line. An older reader skips
section 8. In-game check `plan/01` section 21.

## HelloTrade 0.4.37 — 2026-12-06 (a `mail` ends at the first take with no effect; the mailbox open and close in the log)

**Changed** (414 section 15.18, "A take with no effect"). Live on 6 Dec 2026 a `mail`'s takes moved nothing, and the
command went on through the inbox. Now the ticker takes the next mail only once the last take showed an effect: an
item of its own in the bags, its money settled, or its Accept dialog cancelled or accepted (a mail with items and
money needs one). At the first take with no effect within 5 s after the client was last busy (75 s after the take at
most), the command posts a `not done` (verb 10, why 39) and ends `noanswer`, with a log line that names the mail.

**Logged.** Each mailbox open and close: `mailbox open t=...` and `mailbox closed t=...`, with `GetTime()`.

**Tests.** `tests/hellotrade_mailstop_test.lua` (new). Older checks that expected the ticker to go on after a mail that
kept its money, or `ok` after an item the bags never showed, now expect `noanswer` (one wait-line check is gone)
(`tests/hellotrade_test.lua`, `tests/hellotrade_mail_test.lua`, `tests/hellotrade_mail_rows_test.lua`). The test
double gains `inert`: a take that does nothing.

**Install.** Only `HelloTrade.lua` and the `.toc`'s version line change.

## HelloTrade 0.4.36 — 2026-12-06 (the house open and the channel's events after it in the log)

**Logged** (414 section 15.1, "The house-open log"). Live on 6 Dec 2026 on the mini, two `owned` commands ended
`noanswer` (`owned sent` at 21:51:54 and 21:52:06); the saved log holds no owned update in that visit, which opened at
21:51:51. Whether the client sent either query, and why no update came, are not known: the channel's events went to
the log only inside a search's probe window. Now each house open writes `house open t=...` and each close
`house closed t=...`. For 30 s after an open, four channel events (SENT, QUEUED, DROPPED, RESPONSE_RECEIVED) go to the
log as `open` lines with `GetTime()`; not SYSTEM_READY (about twice a second), the search events or a show error. An
event gives at most one tagged line: `L1` with gear on, `probe` in a probe window, else `open`. The lines give times
only; the events name no request.

**Tests.** Two older checks said no line at all for a channel event right after an open with gear off and no window;
they now check that no `L1` or `probe` line comes (`tests/hellotrade_test.lua`, `tests/hellotrade_searchlog_test.lua`).

**Install.** Only `HelloTrade.lua` and the `.toc`'s version line change.

## The capture tool — 2026-12-06 (an order no longer stops the stream, #409)

**Fixed** (`docs/specs/409.md`, section 6). Live on the mini, an order at `every` 20 stopped the window stream after
3 saved frames in each tool (the JPEGs were made by Core Image from the stream's samples; a hypothesis, not measured: the
stream had no surface left). The strip fell to 1.2 new frames a second, and the reader replaced the tool every 9 to 10 s.
The capture handler now copies a selected sample's pixels, only when the saver takes it, and the saver encodes the
copy with Core Graphics and ImageIO, in an autorelease pool of its own.

## The reader — 2026-12-06 (frames of the game's window from the strip's own stream, #409)

**Changed** (`docs/specs/409.md`; `docs/STRIP.md`, "Frames of the game's window on demand"). The second stream of
#377 is gone: the reader never sends `frames` or `stop`. `watch --frames` (off by default) gives the game window's
capture tool `--shots`; an order of `POST /frames/start` (`every`, `scale`, `seconds`, `cap`, `dir`) then goes to that
tool by `shots`, `shots go` and `shots off`, each with the order's identity. `fps` is refused (400). An order to a
reader without `--frames` answers 409, and so does a folder that holds a recording. The start makes `shots.jsonl`
and `strip.jsonl` in the folder; the reader writes a line in `strip.jsonl` for each strip frame of the order, from a
thread of its own. `GET /frames` gives `capability`, `order`, `saving`, `strip_dropped` and `reason`. New:
`GET /band`, the last strip frame as received (a stream keeps raw bytes only within 5 s of a `GET /band`). The reader reads `HLC1` and `HLC2` frames, and counts a layout
record as a failed read (`layout`); a layout record never starts an order. A tool that refuses `--shots` turns the
capability off for the run, and the reader runs band-only on the same rectangle. A start while the game does not run
answers 409 before it makes any manifest. The folder is opened once, and its real path, its identity and the
manifests all come from that descriptor (a new dependency: `rustix` 1.1.6, MIT or Apache-2.0). No new tool starts
until the old `--shots` tool is reaped; a band-only tool restarts as before. From the tool's first `shots` line, every
end of its stream (a close, Ctrl-C, a bad record) ends its input first, so that it can end its saving.

**Install.** The reader only. Pair it with a capture tool that takes `--shots` before a run with `--frames`; without
`--frames` the reader runs the band-only tool as before.

## HelloLink 0.23.1.5 and the reader — 2026-12-06 (the game's frame rate for a reader)

**Added** (`docs/STRIP.md` section 8, `docs/specs/232.md` section 6). Spec #409's live baseline (`docs/specs/409.md`
section 11) needs the game's frame rate from the strip, never from saved data. Format 3 now has a rate section (id 7,
1 byte): the game's frame rate as `GetFramerate()` gave it at the back-off's read, once a second, floored, at most
255. It is the latest read, so it can be up to 1 s old. With no read yet, or with the call missing, failing or secret,
the frame has no rate section: not known, never 0. A frame too long for its row leaves the rate section out first,
before the focus section. The reader gives it as the state's `"rate": {"fps": 58}` and refuses a rate section not of
1 byte. A reader before this one skips the section; an addon before this one sends none.

**Install.** The addon's `.toc` changes only its version line, so `Strip.lua` can go in while the game runs. The
reader needs a new build on each Mac, by the written procedure.

## HelloForever 0.23.5 — 2026-12-06 (the auction request sent once more when no list came)

**Fixed** (`docs/SCHEMA.md`, "Auction-house depth"). The trading session reports three of its last eight slots lost
(5 Dec 23:18; 6 Dec 06:18 and 08:48). At each, the client logged `AUCTION_HOUSE_SHOW_ERROR` 10 (`DatabaseError`):
at 23:18 in an earlier save of `auctionVisits`, at 06:18:04 in HelloTrade's log, at 08:48:07 in `HelloForeverDB.auctionVisits` (saved 08:51:37). The 23:18 and 08:48 visits record no list. At 08:48 the request and the error have the same
time, 08:48:07, so the save cannot order them. Now, with no list 30 s after the request and the house still open, the request is sent once more, once a visit,
and its time is recorded (`retried`). The error names no request, so the retry looks only at whether a list came.

**Install.** `Snapshot.lua`, `Core.lua` (the version constants) and the `.toc`'s version line change.

## HelloTrade 0.4.35 — 2026-12-06 (`mail` asks the client to check the inbox when no update came)

**Added** (414 section 15.18). Live on 6 Dec 2026 the first `mail` after the addon loaded saw 0 mails and no inbox
update in 15 s (seqs 1824, 1843 and 1913, each `noanswer` with why 35); a retry after the trading session's batch
opened the mailbox again counted the mails. Why the first open sent no update is not measured. The client's own mail
UI (`Blizzard_MailFrame/MailFrame.lua`) calls `CheckInbox` at each open when `C_Mail.CanCheckInbox()` allows and no
request of its own is queued or in progress. Now a
`mail` whose first tick finds no update since the mailbox opened reads `C_Mail.CanCheckInbox()` once and logs it; when
the client says it can, it calls `CheckInbox()` once. A read or a call that raises is logged and changes nothing else.

**Logged.** Right after "waits for an inbox update": "the client can check the inbox: asks it", "the client can check
the inbox in S s: does not ask", "the client's inbox check is unreadable" or "the client can check the inbox: the call
was refused".

**Install.** Only `HelloTrade.lua` and the `.toc`'s version line change.

## HelloTrade 0.4.34 — 2026-12-06 (`mail item` finds a purchase's mail with no header link)

**Fixed** (414 section 6, `mail`). The trading session reports four `mail item ID` commands on 6 Dec 2026 (seqs 1826,
1827, 1828, 1838), each `ok` with nothing taken, for items it had bought. No log of those seqs was saved (the last save
came before them), so their cause is inferred, not measured. `mail item` matched only the header's first-item link,
and live on 5 Dec 2026 a purchase's header gave none; whether those mails were in view is not known. Now a header
with no link at all is matched by any attachment's id (`GetInboxItem`). A header link still decides alone, also one
of another kind than an item. An attachment read that raises or gives a secret value is unreadable, never an error
of a mail command, at the match and at the take (which read the attachments again).

**Logged.** The mails `mail item` passes in a tick (one line), then the mail it matches, each with the link and the
first attachment as read; the match's take logs "takes mail I" as the next line. The inbox count line gives the
client's total too. "auction channel ready" only after something waited on the channel: the saved log at 04:18:58
held 270 such lines of its 500.

**Install.** Only `HelloTrade.lua` and the `.toc`'s version line change.

## HelloLink 0.23.1.4 and the reader — 2026-12-06 (keyboard focus gains for an app reader)

**Added** (`docs/STRIP.md` section 8, `docs/specs/232.md` section 6). The focus bit is read once a frame, so a box
opened and closed between two frames is not seen, and a key typed into it could be taken for a game key. Format 3
now has a gains section (id 6, 1 byte) after the focus section: how many times an edit box gained the keyboard,
counted at every update of the game, modulo 256, from 0 at each load. A span the addon cannot watch counts one: an
update the client cannot answer, the strip turned on again, more than 0.5 s with no update. The focus byte now comes
from the same update's read. The reader gives the count as the `focus` group's `gains`, and refuses a gains section
not of 1 byte or not right after the focus section. A box opened and closed inside one update is not seen.

**Install.** The addon's `.toc` changes only its version line, so `Strip.lua` can go in while the game runs. The
reader needs a new build on each Mac, by the written procedure. A reader before this one skips the section.

## HelloTrade 0.4.33 — 2026-12-06 (`destroy` reads the vendor value as `sell` does)

**Changed** (414 section 15.20). The trading session reports that `sell 5530` ended with why 2 and `destroy 5530 34 0 1`
with why 37. Why 2 is `sell`'s own skip of a slot the client marks `hasNoValue`; `destroy` read `GetItemInfo`'s sell
price instead, which the trading session reports as 125 c. Now `destroy` reads the found slot's `hasNoValue`, as
`sell` does: a stack `sell` skips is one `destroy` takes, and one `sell` tries to sell is refused with why 37. Why 36 is no
longer used by `destroy`. Every other check and the proof at 1 s stand.

**Install.** The `.toc` changes only its version line, so the `.lua` can go in while the game runs.

## HelloLink 0.23.1.3 and the reader — 2026-12-06 (keyboard focus for an app reader)

**Added** (`docs/STRIP.md` section 8, `docs/specs/232.md` section 6). An app reader that records the player's own
movement keys must know when a key goes into an edit box instead. The state's chat bit (8192) covers the chat only.
Format 3 now has a focus section (id 5, 1 byte): 1 while any edit box has the keyboard
(`GetCurrentKeyBoardFocus()`), else 0. With no answer from the client the frame has no focus section: not known.
The reader gives it as the state's `"focus": {"box": 0 or 1}` and refuses a focus section not of 1 byte. A reader
before this one skips the section; an addon before this one sends none.

**Install.** The addon's `.toc` changes only its version line, so `Strip.lua` can go in while the game runs. The
reader needs a new build on each Mac, by the written procedure.

## HelloTrade 0.4.32 — 2026-12-06 (`destroy` one whole stack by item key)

**Added** (414 section 15.20). The trading session asked for a way to destroy an item the vendor will not buy (its
`sell 5530` was refused with why 2). `destroy ITEM LEVEL SUFFIX COUNT` destroys one whole stack of exactly that item
key and count, by the stack's GUID (`C_Item.DeleteItem`), only for an item with no vendor value; a larger stack is
never split. Its result comes at 1 s, from the bags: the GUID gone and the count fallen by COUNT. Whether the client
lets an addon's slash command make that call is live check L43.

**Install.** The `.toc` changes only its version line, so the `.lua` can go in while the game runs.

## HelloTrade 0.4.31 — 2026-12-06 (each owned update logged with its times)

**Changed** (414 section 14.3). `owned` is held 10 s by design: `OWNED_AUCTIONS_UPDATED` names no request. The trading session
reports two `owned` in each post row of its 00:18 batch of 6 Dec 2026, each `ok` 10 s after it was sent (seq 1564,
00:21:45 to 00:21:55; seq 1567, 00:22:05 to 00:22:15). Each update now goes to `HelloTradeDB.log` with
its time since the last `owned` call, the last `post` call and the last throttled message response. One slot's log
shows when the updates come, so a shorter end can be designed on evidence (live check L42). Nothing else changes.

**Install.** The `.toc` changes only its version line, so the `.lua` can go in while the game runs.

## HelloForever 0.23.4 — 2026-12-06 (the auction list read cheaper, and its cost recorded)

**Changed** (`docs/SCHEMA.md`, "Auction-house depth"). The owner asked for the scan saved about 1 s after the server's
list. In the 00:18 slot of 6 Dec 2026 the read of 401,563 listings took 6 s. Each listing is now read straight, with
no table a listing. With scan fast on, the list is read for 200 ms of CPU a frame (10,000 listings a frame when the
client gives no CPU clock). A complete scan records the read's CPU time and frames, so the next scan shows where the time goes (`plan/01` section 18).

**Install.** The `.toc` changes only its version line, so the `.lua` files can go in while the game runs.

## HelloTrade 0.4.30 — 2026-12-05 (`search` and `price`: their item's results update wakes their look)

**Changed** (414 sections 15.1 and 15.7). The owner asked for a decision cycle of under 0.3 s a search. In the one
logged case (seq 1509) the item's results update came 0.16 s after the call, but `search ITEM` and `price ITEM` looked
at the client's state only every 0.2 s, which added up to 0.2 s. Now, while one runs, it also looks at once at each of
its item's `COMMODITY_SEARCH_RESULTS_UPDATED`. The update only wakes the same look: the client's state decides, as before. Inside the 10 s
deadline, an update wakes the look at once: when the client's state then ends the command (for `price`, an update
in a frame after the call's, and the results held), it ends there; else the next look decides (live check L41).

**Install.** The `.toc` changes only its version line, so the `.lua` can go in while the game runs.

## HelloForever 0.23.3 — 2026-12-05 (scan fast on the trading machine without a typed line)

**Changed** (`docs/SCHEMA.md`, "Auction-house depth"). With `/hello scan fast` never typed, scan fast is on while
HelloTrade's `strip scan on` is, the trading machine's setting. The trading session's app sends only HelloTrade's
commands, so it cannot type a `/hello` line. `/hello scan fast on|off` still sets it either way.

**Install.** The `.toc` changes only its version line, so the `.lua` files can go in while the game runs.

## HelloTrade 0.4.29 — 2026-12-05 (`search` and `price`: no query while the item's data is not held)

**Changed** (414 section 15.1). The trading session's records: 59 of 158 searches since 3 Dec ended `noanswer` at
10 s. One logged case (seq 1508): the bare key had item level 0, and no throttled message was recorded after the
query; the retry with item level 1 had a throttled message and the item's results update 0.16 s after its call. How
many of the 59 this explains is not known (live check L40). Now, when the bare key has item level 0 and `C_Item.GetItemInfo`
gives nothing (which asks the client for the data), `search ITEM` and `price ITEM` send nothing and end at once with
a `not done` (why 36) and `refused`, so the app can try again within a second. The query stays in the slash command's
own key press. With item level 0 and the data held, the query goes as before; each such query logs a line (live check L40).

**Install.** The `.toc` changes only its version line, so the `.lua` can go in while the game runs.

## HelloForever 0.23.2 — 2026-12-05 (`/hello scan fast`: the auction scan asked at the open)

**Added** (`docs/SCHEMA.md`, "Auction-house depth"). The setting `/hello scan fast on|off`, off by default. On: the
replicate request goes 2 s after the house opens, with no wait for 10 quiet seconds of browse results, and the list is
read 10,000 listings a frame. Why: on the MacBook Pro, 5 Dec 2026, the request came 64 to 71 s after the open, the
server's list 53 to 95 s after the request, and the read took 8 to 10 s. The trading machine has no Auctionator browse
to protect (the trading session). The server's time is not ours to change. Off, nothing changes.

**Install.** The `.toc` changes only its version line, so the `.lua` files can go in while the game runs.

## HelloTrade 0.4.28 — 2026-12-05 (`mail money`: only the money mails)

**Added** (414 section 6, `mail`). The trading session asked for it: the bag slots are the trade's binding limit, and
an expired auction's items can wait in the mailbox until they are posted again. `/ht <seq> mail money` takes only the
mails whose header shows money and no item, one at a time, with the same money messages as `mail`. It passes every
mail with an item (an expired or cancelled auction, a purchase, an item with money, a COD mail) and a mail with
neither; they stay in the inbox. Its takes need no bag room, so it never stops "full".

**Changed: two code comments.** The 0.4.27 wait's comment now says that no update and 0 mails at 5 s is inferred, not
measured; the `not done` helper's comment lists verb 10 `mail` and why 35 (#578's review).

**Install.** The `.toc` changes only its version line, so the `.lua` can go in while the game runs.

## HelloLink 0.23.1.2 — 2026-12-05 (object 28 tells a gossip, the bank and a flight map; the probe asks the interact key)

**Added to object 28 (`window`)** (#571, `docs/STRIP.md` section 6): `gossip`, `bank` and `taxi`, each `{"npc",
"at"}` while its window is open: the NPC's creature id, and the client's clock of the first frame update after the
open event. A walk that ends at an NPC can now see that the NPC's window opened. The other keys do not change.

**Added to `/hlink probe api`** (the format-2 line `hunter`): the keys bound to "interact with target" and the
`SoftTargetInteract` setting, to learn whether this client can interact with an NPC that is not targeted.

## HelloTrade 0.4.27 — 2026-12-05 (`mail` with no inbox: `noanswer`, why 35)

**Changed** (414 section 15.18). The trading session's records, 5 Dec 2026: two `mail` commands sent soon after the
mailbox opened after a long idle (14:20:58, 14:51:05) ended `ok` at 5.5 s with nothing taken. The inbox held mails
(the analysis lane's ledger). 0.4.26 waited at most 5 s for an inbox update, then went on with what the inbox showed.
Now, when no update came by 5 s and the inbox shows 0 mails, `mail` waits on. An update by 15 s after the command:
it counts and takes as before. No update by then: a `not done` message (verb 10 `mail`, id 0, why 35), then
`noanswer`; nothing is taken. The app can tell this `noanswer` from a pending call's (10 s), where a take can be in
flight. An inbox that shows 1 mail or more at 5 s goes on as before.

**Install.** The `.toc` changes only its version line, so the `.lua` can go in while the game runs.

## HelloTrade 0.4.26 — 2026-12-05 (send, vendor and sell by item key)

**Install: the `.toc`'s Notes line stays as in 0.4.25.** The version line is then the `.toc`'s only change. So the
`.lua` files can go in while the game runs (`docs/code-standards.md`, This machine).

**The owner's correction (5 Dec 2026).** Items sent to another account's character go with no confirmation. Money
gets the client's confirmation. A send with money then waits for a person. The 5 s limit is for the proof too. When a person
accepts and the proof comes before the 5 s end, the result is `sent`, then `ok`. When the 5 s end comes first, the send
ends `noanswer`, why 32. The draft stays as it is.

**Added: `send NAME COPPER [ITEM LEVEL SUFFIX]...` (414 section 15.19).** Mails up to 12 whole stacks, each found by
its item key, and money to another character, all in the slash command. A draft the player made in the send form
(an item, money or COD) is refused (why 33); HelloTrade never sends or clears it. After the attaches each attachment
slot must show its piece (else `failed`, why 34, and the mail is cleared), and the client's postage
(`GetSendMailPrice()`) must fit the purse (else `refused`, why 30, and the mail is cleared); COD is set to 0. The
result `sent` (a new kind 21) comes once the purse fell by exactly the money and that postage and the pieces left
their slots. `sent` proves the send, not the delivery. Once `SendMail` was called, an end with no proof (5 s, the
mailbox closed, or the client asked a person to confirm, why 32) is `noanswer`, and the draft is left as it is: the
mail may have gone. `failed` with the mail cleared comes only before `SendMail`. `MAIL_SEND_SUCCESS` and
`MAIL_FAILED` name no mail: they are only logged. New `refused` whys 28 to 30 and 33, `not done` verb 8 and whys 32
and 34. The first gate's postage (30 copper a piece) is a guess: live check L34.

**Added: `vendor` (414 section 15.19).** Selects the open gossip window's vendor option (icon 132060, a guess: live
check L35) and ends `ok` once the merchant shows (also inside the select call: one result only), else `failed` at
3 s. Every option goes to the log. No such option: `refused`, why 31.

**Added: `sell ITEM LEVEL SUFFIX` (414 section 15.19).** Sells only the unlocked pieces of that item key; the read
before each sale checks the key again. A key read that raises skips its slot with a log line. `sell ITEM` and
`sell list` do not change.

## HelloTrade 0.4.25 — 2026-12-05 (a commodity in the gear form refused)

**Fixed: a gear-form `search` of a commodity waited 10 s for results that never come (414 section 15.1).** Live on 5
Dec 2026 `search 10308 60 0` (a commodity) got only the item's commodity results, ended `noanswer` at 10 s, and its
retry was `busy`. A gear-form search of an item the client knows as a commodity is now `refused` at once (`not done`,
verb 5, why 27), nothing sent; one whose item the client learns is a commodity while it waits ends `refused` at that
item's commodity results.

## HelloTrade 0.4.24 — 2026-12-05 (the inbox wait in the log)

**Changed: `mail` logs its wait for a mailbox update and its count (414 section 15.18).** Live on 5 Dec 2026
`mail` seq 1084 went `pending` at 06:21:39 and took its mail at 06:21:40 with no fall-back line, but 0.4.23 logged
no wait, so its log could not tell live check L32 whether the inbox was empty at the first tick. `mail` now logs
once "waits for an inbox update (the inbox shows N)" and, when it counts, "counts the inbox: N mails, T s after the
command".

## HelloTrade 0.4.23 — 2026-12-05 (the inbox counted after a mailbox update)

**Fixed: `mail` could end `ok` before a mailbox update (414 section 15.18).** Live on 5 Dec 2026 a `mail` ended `ok`
0.63 s after it was sent, with no mail taken; a sale mail came later (the cause is not measured). `mail` read the
inbox's count when it started, and a count of 0 then ended it at the first tick. It now counts the inbox at its first
tick after a `MAIL_INBOX_UPDATE` since the mailbox opened; with no update, at its first tick 5 s or more after the
command it goes on with what the inbox shows, with a log line.

## HelloTrade 0.4.22 — 2026-12-05 (a taken item's row before the mail command ends)

**Fixed: a last mail's item could get no `mail taken` row (414 section 15.17).** Live on 5 Dec 2026 a `mail` run
took 13 items and gave 12 rows. The trading session infers, and the code allows, that the bags showed the last item
after the command had ended, so the next run counted it as already held. Before each take of a mail with items,
`mail` now reads its attachments (`GetInboxItem`). Its two normal ends (no mail left; `first N` reached) end `ok` only
once the bags have shown them, or at the item deadline (the first tick that passes the command's waits 5 s or more
after the last take); its other stops (COD, full bags, closed, a cancel) do not wait. Log lines name the items it
waits for and those still not shown.

## HelloTrade 0.4.21 — 2026-12-05 (an invoice's item id from the mail's attachment)

**Fixed: a purchase invoice gave item id 0 (414 section 15.16).** Live on 5 Dec 2026 (seq 1045) a purchase's header
gave no first-item link and its name gave no id, so its `invoice` message gave item 0. The
item id now comes from the header's link, else the mail's first attachment (`GetInboxItem`), else the name, else 0.
For a purchase, bid is the amount paid; the client's mail frame shows no buyout for it (live: buyout equalled the count).

## HelloTrade 0.4.20 — 2026-12-05 (the invoice of an auction-house mail)

**Added: an `invoice` message for each auction-house mail `mail` takes (414 section 15.16, kind 20).** A sale mail's
`mail taken` gives the money only, so the app could not tell which lot it paid for. At the take of a mail with an
invoice, HelloTrade now posts its type (buyer, seller, seller_temp_invoice), item id (by the header's link, else by
name, else 0), count, bid, buyout, deposit, cut and the item name, before that mail's `mail taken` messages. The
reader passes kind 20 on raw.

## HelloTrade 0.4.19 — 2026-12-04 (`bag ... bind`: a bag that binds when equipped)

**Added: `bag ITEM [SLOT] bind` (414 section 15.15).** A bag that binds when equipped does not go in at once: the
client asks first (`EQUIP_BIND_CONFIRM`) and holds it on the cursor, and HelloTrade's put-back cancelled that. Live on
4 Dec 2026 a reagent bag gave `failed` with why 24 and no client error. Now, with no `bind` word, the end says why 26
(the client asks to bind it). With `bind`, HelloTrade accepts in the same hardware event, as the client's own
`EQUIP_BIND` dialog does (`EquipPendingItem`); the bag is then bound to the character.

## HelloTrade 0.4.18 — 2026-12-04 (a failed `bag` or `empty` says why in the strip)

**Changed: a `bag` or `empty` that ends `failed` sends a `not done` message first (414 section 15.14).** Its why
names the step where the calls stopped (22 the place filled, 23 the client raised, 24 the put-down did not take, 25 the
calls ran and the end did not see the move; 14 the cursor did not get it) and its error is the last client error
(`UI_ERROR_MESSAGE`'s error type) seen while it ran, as information only. Before, the why was only in the log, which
reaches the disk only at a `/reload`; the app needs no `/reload` now.

## HelloTrade 0.4.17 — 2026-12-04 (`ownkeys ITEM`: the item keys of the own auctions)

**Added: `ownkeys ITEM` (414 section 15.12, kind 19; #533).** The owned list gives each auction's item id only, and
gear of one id comes with several suffixes. `ownkeys ITEM` reads the client's owned list and answers each own auction
of that id with its auction id, level and suffix. The suffix of mail taken is not added: a known kind cannot gain a
field without breaking the reader, and `keys ITEM` after a `mail` gives the pieces in the bags by key. Live check L29
(`plan/06`).

**Added: `cached ITEM` (414 section 15.13).** It answers `ok` when the client holds the item's data and `none` when it
does not, for L27's uncached trial: the trading session has no free chat line for a `/dump`.

## HelloTrade 0.4.16 — 2026-12-04 (the search probe log marks every bare query)

**Fixed: a retry had no `probe query` marker (414 section 15.1).** Live on 4 Dec 2026 (L24) each retry after a
`noanswer` sent its query with no marker: the client fills a bare key's item level once it holds the item's info, and
HelloTrade took a key with a level for a gear key. A one-number `search` and a `price` now mark their query by the
command. The `SendSearchQuery called` line gives the key's real level and suffix in place of a written 0.

## HelloTrade 0.4.15 — 2026-12-04 (`mail` stops when the bags fill; `mail item ITEM`, `mail first N`)

**Changed: `mail` stops cleanly when the bags fill (#531).** Before each take of a mail with items it reads the free
slots of the general bags (not a profession bag or the reagent bag); when they cannot hold the mail's items it stops
`ok` and leaves the rest, with `stop` "full" on the result in HelloTrade's own messages. A take within that room is
never refused for room, so the client's inventory-full error is only logged.

**Added: `mail item ITEM` and `mail first N` (#532).** The first takes only the mails whose first item is that id;
the second stops after N takes. `mail` with no word is unchanged. Live check L28 (`plan/06`).

## HelloTrade 0.4.14 — 2026-12-04 (`keys ITEM`: the item keys of the pieces in the bags)

**Added: `keys ITEM` (414 section 15.11, kind 18).** A `post` of a piece that is not a commodity names the piece's
level and suffix (15.10), and the trading session has no other source for a piece's suffix. `keys ITEM` reads the bags
and answers a `keys` message: each distinct level and suffix of that id's pieces with its count and its locked count,
by level then suffix, at most 12 of them (fewer when they would not fit the strip's message reserve), and how many there are. It is a read only: no house needed, and a running
command does not stop it. The reader needs no change: it shows kind 18 as raw values in this order. Live check L27
(`plan/06`).

## HelloTrade 0.4.13 — 2026-12-04 (`post` of a piece that is not a commodity)

**Added: posting gear and other pieces (414 section 15.10).** `post ITEM 1 BUYOUT DURATION LEVEL SUFFIX` lists a piece
that is not a commodity with `PostItem`: one piece a command, the price as its buyout, no bid. The app names the
piece it priced by its level and suffix, as the gear `search` does, so it never sells another piece of the same id. It
is refused (`not done` why 20) below the vendor's price or when the client does not know that price yet, and (why 21)
when no unlocked piece of the id has that key. The deposit,
`posted` message and answers are a commodity post's. Why 3 now means only that the client does not know what the piece
is. A commodity posts as before. The reader needs no change. Live check L26 (`plan/06`).

## HelloTrade 0.4.12 — 2026-12-04 (`empty SLOT` and `bag ITEM SLOT`: replacing a bag)

**Added: replacing a bag (414 section 15.9, kind 17).** The trading session replaces small bags with larger ones, but
every bag slot already holds a bag, so `bag ITEM` had no empty slot to fill. A bag is now replaced with no swap.
`empty SLOT` moves one thing out of the bag in that bag slot: its first item, else the bag itself, into the first empty
slot of another general bag (never a profession bag or the reagent bag), in the command's own hardware event. It answers
an `emptied` message (the item id moved, the items left, the bag now in the slot) before its result: `ok` once the
thing is in its place and the server has taken the move, else `failed`. The app sends it again until the slot is
empty. `bag ITEM SLOT` puts a bag into that empty bag slot; slot 5 takes a reagent bag. A bag in the slot gives
`not done` why 16.

**Changed: `bag ITEM` (414 section 15.2) runs as `empty` does.** Both forms of `bag` read the bag slot again just before
`PutItemInBag` (a bag there: no put, never a swap), put their own bag back from the cursor only in their own hardware
event, and end `ok` only when that slot holds this very bag (its GUID). A read that raises before any call gives one
`failed` with nothing called. Each command touches the cursor only in its own hardware event, and only to put back
its own thing. The reader needs no change: it shows kind 17 as raw values in this order.
Live check L25 (`plan/06`).

## HelloTrade 0.4.11 — 2026-12-04 (a log to time a search's results)

**Added: the search probe log (414 section 15.1).** A one-number search sent 2 to 3 s after a buy or a `price` often
ended `noanswer`, and its retry ended `ok` at once; whether the first query's answer came late or the retry loaded the
results is open. Each query of a bare key (a one-number `search`, a `price`) writes a marker line (item, seq) before
its call and opens a 30 s window in which the auction channel's events and each `COMMODITY_SEARCH_RESULTS_UPDATED` go to
the log as `probe` lines with their time, closed by a `probe end` line with its cutoff; a one-number search's `noanswer` logs whether
the client had the item's info and its results. Facts only: the log's reader times them, as no event names a request. No behaviour change. Live check L24 (`plan/06`).

## HelloTrade 0.4.10 — 2026-12-04 (`bags`: the bag slots and their bags)

**Added: `bags` (414 section 15.8, kind 16).** The trading session needs to know which bag is in each bag slot before
it buys or equips a bag; the header gives only the free bag slots. `bags` reads the bag slots 1 to 5 (the reagent bag
last) and answers a `bags` message, then `ok`: each slot's number, the item id of its bag (0: empty) and its slots. A
read only: it needs no open house or mailbox, and a running command goes on. The reader needs no change: it shows
kind 16 as raw values in this order. Live check L23 (`plan/06`).

## HelloTrade 0.4.9 — 2026-12-04 (`strip scan on`: the scan's chunks with trader mode off)

**Added: the scan with mode off (414-strip section 8, "The scan with mode off").** The market store takes the scan
from the strip (`/trade/scan`), so the scan must reach the reader soon after it ends, with no typed command. With mode
off the strip's ticker stopped, so a new scan waited for the next `mode on`. With the saved setting `strip scan on`
(off by default) and mode off, a hidden strip looks for a new HelloForever scan every 0.2 s, then draws only to send
it: frames with flag 128, the header, the messages and the scan's chunks only, 2 rounds; then it hides again, and the
scan goes one more round 300 s after its last chunk, for a reader that started after it. While a newer
scan builds, no chunk of the older one is drawn. After a load the saved scan goes again the
same way. The reader needs no change. Meant for the trading machine: its squares
cover the game's UI while it draws, as in trader mode. Live check L22 (`plan/06`). HelloTrade 0.4.8 was never released
(#521, closed: its consumer was cancelled).

## HelloTrade 0.4.7 — 2026-12-04 (`price ITEM`: a commodity's lowest price from fresh rows)

**Added: `price ITEM` (414 section 15.7, kind 15).** The trading session posts unattended at the lowest unit price
less 1 copper; `search ITEM` answers only `ok`. `price ITEM` always sends the commodity search (rows the client
already holds may be old) and ends `ok` at the first look (each 0.2 s) after a `COMMODITY_SEARCH_RESULTS_UPDATED` for
the item in a later frame than the command's, with the client holding its results. A `price` message comes first:
the lowest unit price over the rows held (0 when none), the units at it, the character's own units at it, and every
unit listed (`GetCommoditySearchResultsQuantity`). A non-commodity the client knows: `refused` with `not done` verb 6,
why 3, nothing sent. `noanswer` at 10 s; `cancel` and mode off: `cancelled` with no `price` message. The rows stay
with the client, so `buy ... upto` next counts them once the client also knows the item (else why 9, as before). The reader needs no change: it shows kind 15 as raw values in
this order. `search ITEM` is unchanged. Live check L20 (`plan/06`).

## HelloTrade 0.4.6 — 2026-12-03 (`hover`: what the mouse is over; the reader keeps it as state)

**Added: `hover` (414 section 15.3, kind 14).** While trader mode is on, HelloTrade looks at what the mouse is over
every 0.1 s: `what` 1 a unit (`UnitExists("mouseover")`); else, with `GameTooltip` shown, 2 a world object under the
mouse now (the tooltip's primary info from the world cursor: a mailbox, a chair, a herb; a tooltip that fades after
the mouse left the object is 0) or 3 the interface (a frame other than `UIParent` owns the tooltip); else 0 nothing.
`text` is the tooltip's first line, at most 48 bytes and whole UTF-8 characters only, empty when `what` is 0, in
combat or when the client marks the text secret (`issecretvalue`, asked before any string call). A look that raises
counts as nothing, with one log line a load. A change posts a `hover` message, at most one each 200 ms (whole milliseconds); a
change within 200 ms waits, and the newest state goes at the first look after. An unchanged state goes again each
1 s, so a reader that missed it has it back within about 1 s. Only the newest `hover` is kept, in
`HelloTrade.messages` and in the strip's queue, so hover changes push out no other message. Mode on posts the state at
its first look 200 ms or more after the last message; mode off stops the looks. The app moves the mouse and waits for
`hover` 2 `Mailbox` before its click (15.4). On the strip the body is seq 0, what, the text's byte count, then each
byte as a varint (414-strip section 8); a new shared vector, `tests/vectors/trade/format2/hover_message.json`.

**Reader: `trade.hover`.** The reader keeps the newest `hover` apart from its 64 messages: `/state`'s `trade.hover`
has `number`, `what`, `text` (UTF-8), `at` and `age`, `null` before one and after a new session; a body outside the
wire contract (what over 3, seq not 0, a byte count that does not match, over 48 bytes, not UTF-8) is dropped, and
the hover's `age` is on the reader's monotonic clock, since a frame first carried it (it goes on while no frame
comes, and a wall clock that moves changes nothing). Hover changes push out no `mail taken` or result. Replaces #515, whose hover was a
one-off message a reader could miss for good. Live check L15 (plan/06). `HelloTrade.lua`, `Strip.lua`, the `.toc`'s
version line and the reader (`trade_state.rs`) change.

## HelloTrade 0.4.5 — 2026-12-03 (`mail` runs when the client refuses the Accept button's hook)

**Fixed: 0.4.3's `mail` answered `unsupported` at once** (414 section 6, `mail`; the trading session, 3 Dec 2026
20:25: `/ht 375 mail` gave `unsupported` in 0.7 s, where 0.3.3 took the mail at 18:23). `mail` ran only once six
post-hooks were set: five plain mail calls and the Accept button's `C_SecureTransfer.TakeMailMoney`. Which one the
client refused is not yet known (live check L19); the hypothesis is the Accept's, since Blizzard_SecureTransferUI's
`.toc` says `UseSecureEnvironment: 1`. Now only the five plain calls' hooks are needed. When the Accept's hook is
refused, HelloTrade cannot see when an Accept dialog ends, so `mail` opens none: a player's mail with money is left for
a person, with a log line, and a dialog a person opens gets no flag. Sale and other mails are taken, and their money is
reported by the mail's header as in 0.4.3. With the hook set, 0.4.3's behaviour is unchanged. Replaces #512 (its
fallback could not tell when the dialog ended). `hover` (15.3) moves to 0.4.6. Only `HelloTrade.lua` and the `.toc`'s
version line change.

## HelloTrade 0.4.4 — 2026-12-03 (`buy ID QTY MAX upto` buys what is listed at or below MAX)

**New: `buy ... upto`** (414 section 6; #506, asked by the trading session: "19 buy tries in 3 windows, 1 fill").
`buy ID QTY MAX` is all or nothing: it answers `over` when the cheap level holds fewer than QTY units. With a fourth
word `upto`, HelloTrade counts the units the client's commodity results list at or below MAX (less the character's own
units), at most QTY, and buys that many: one `StartCommoditiesPurchase`, then the confirm in the price event. The
quote's guard is unit ≤ MAX, total ≤ n × MAX and total ≤ the purse; a quote across two levels need not be unit × n.
No unit at or below MAX gives `ok` with 0 units at once, with nothing sent. An item the client holds no results for
gives `bad`, `not done` verb 3, why 15 (`search ITEM` first). `search ITEM` of a commodity the client knows now also loads its commodity results when the client holds none, and answers `ok` once it holds them (the review of #510). Live check L18. `hover` (15.3) moves to 0.4.5. Only
`HelloTrade.lua` and the `.toc`'s version line change.

## HelloTrade 0.4.3 — 2026-12-03 (`mail` reports each mail's money by the mail's header)

**Fixed: `mail` missed the money of an auction-house sale** (414 section 6, `mail`; 414-strip section 8). Live on 3
Dec 2026 a `mail` took its mails, and the purse rose by 13,114 copper, but no `mail taken` with money came. The purse
rise came outside the command's looks at `GetMoney()`, so the purse-based report missed it. A mail's money is now
reported by the mail's own header, not by the purse. A mail is known by its header's sender, subject and money, not by
its row or the inbox's count. After a mail with money, the ticker takes the next mail only once one fewer mail like it
shows money. Then a `mail taken` (item 0) gives the header's money with that mail's sender kind. A mail that still
shows its money 5 s after the take, or after the first tick that sees the client free when it was busy, kept it: no money message, a log line. A close ends the
command `closed`, also when the mailbox opens again before the next tick or a cancel comes first, and the mail taken
last has no money message. No money message comes, with a log line, when another cause can explain the drop: a
cancelled Accept dialog for that take, or one shown with no Accept seen; a mail alike an earlier take left unsettled in
the last 10 minutes (each take's key is saved before the client's call, so a `/reload` keeps it); a mail call this
addon did not make; another player's mail alike; a mail alike whose days left ran out (it can have expired); or a full inbox (a mail alike can have moved out of view). HelloTrade sees the client's mail calls and the Accept button's
`C_SecureTransfer.TakeMailMoney` by post-hooks; only that Accept or the dialog's cancel ends its wait, and money
arriving no longer does. The dialog is the take's only when it opens inside HelloTrade's own call (a person's dialog shows `seq` 0), and a drop first seen over 5 s after the client is free gives no money message. A dialog a person opens before the first `mail` is followed: its hooks are set as it shows. A hook the client refuses makes `mail` answer `unsupported`. The result's `money` stays the
purse's change. `hover` (15.3) moves to 0.4.4. Only `HelloTrade.lua` and the `.toc`'s version line change. Replaces
#499, #500 and #501 (each redesigned after two review rounds: a rise of one purse cannot say which mail paid; a
fallback for a client with no hook, and a take's key saved only once it settled, let other money stand for a mail's). #505 closed after its round 1 because its test double had to fire the Accept dialog inside the take, as the client does. #507 closed after its design was accepted because a merge of main changed its locked test files; this PR carries the same files with the tests committed first.

## HelloTrade 0.4.2 — 2026-12-03 (`search ITEM` lists a non-commodity's auctions with `gear on`)

**Fixed: 0.4.0 had no search for a bag or a recipe** (414 section 15.1; asked by the trading session). Such an item is
not a commodity, and its key has item level 0. 0.4.0 made the gear form need level 1 or more, and `search ITEM` refused
a non-commodity, so no line listed its auctions. With `gear on`, `search ITEM` now lists them: `SendSearchQuery` for the
bare key with a `search` request in flight, then `listing` messages and `ok` with the listings when that key's results
come (before or after the client's item info), or `noanswer` after 10 s. A commodity still ends `ok` by the client's
state. With `gear off` nothing changes: a non-commodity is `refused` (why 3). The bare key stays with this one form, so
the gear form keeps level 1 or more. A listing search is `busy` while its key has a query not proven answered (HelloTrade's own, or the house
frame's, seen by post-hooks), kept across a `/reload` and cleared when the house closes: results name no query. The post-hooks are set when the addon loads; a visit that began without them answers `unsupported`. A listing search of a key also waits 10 s after its last query and after an update no counted query explains. An update is a search's answer only once its query left the client's queue, and a cancelled search's request goes only with its own answer. Only `HelloTrade.lua` and the `.toc`'s version line change.

## HelloLink 0.23.1.1 — 2026-12-03 (the probe asks the character sheet and the pet's auras)

**Added to `/hlink probe api`** (#489, `docs/STRIP.md` section 11): a `sheet` line (the player's and the pet's
`UnitStat` 1 to 5, attack power, armour, damage, attack speed, and the player's crit, hit, dodge, parry and block
chances, each getter alone with every value it returns) and the pet's auras (`auras pet HELPFUL`, `auras pet
HARMFUL`). They run at the login and a second into the first fight, so the answers say whether this client gives the
pet's buff split and which values are secret in combat. The event counts add the stat events and `UNIT_AURA`, by unit.
This is step 1 of #489: the sheet object's design waits for these answers. Only `Probe.lua` and the `.toc`'s version
line change.

## HelloForever 0.23.1, HelloLink 0.23.1 and the reader — 2026-12-03 (each merchant's whole list, live)

**Added: object 29, `merchant`** (#481, `docs/STRIP.md` section 6): while a merchant window is open, the newest whole
read HelloForever makes goes over the strip as it is, with a `read` id and the `npc`; a read replaced before it
begins to go is not sent, and the read ids show the gap. HelloForever 0.23.1 states the read
and its visit in memory (`HelloForeverLive`, never saved); HelloLink sends a read only while its visit is the open
one, and HelloForever never keeps a part. Estimate: a list of 20 rows with two costs each comes within about 2 s of
the window opening. A list over 12 chunks (about 80 rows, deflated) goes as "too large"; the saved data still gets
it. The frame's directory has 3 bytes more (`HEAD3` 231).

**Added: `GET /merchant`** in the reader (`docs/STRIP.md` section 10): the last whole read, with `whole`, `session`
and `age`; 404 before one. It stays after the window closes. `/state` has `merchant` (`session`, `read`, `npc`) once one is held, so a client fetches `/merchant` only when it changes.

Install the reader first: an older reader keeps object 29 in `/state` but has no `/merchant`. HelloLink 0.23.1 sends object 29 only with HelloForever 0.23.1 or later (`null` with 0.23.0).

## The reader — 2026-12-02 (the trade block says why it is not read)

**Added: `trade.why` in `/state`** (#475, `docs/STRIP.md` section 10): on a display's stream, where the reader reads
no trade area, the reason, at the stream's start; `null` on the window's stream. A block handed on for a new `why`
keeps the last frame's `at` and `age`. Before, `/state` kept the
last trade frame with a growing `age` and no word.

**Changed: the first look at the game's window comes sooner.** On a display's stream while the window comes first,
the reader looks at the window after 10 s, then 20 and 40 s, then every 60 s as before; a frame from the window starts
the sequence again. After a game restart on 2 Dec 2026 the trade strip waited the full 60 s.

## HelloTrade 0.4.0 — 2026-12-03 (search a commodity, bag)

**Added: `/ht <seq> search ITEM` for a commodity** (`docs/specs/414.md`, section 15.1): one item id makes the
client know the item, as the browse a person does before a buy, so a `buy` of it no longer meets why 9. When the
client already has the item's key info, it ends at once and sends nothing; else it sends `SendSearchQuery` of the bare
item key, sorted by price, in the command's own hardware event, and looks at `GetItemKeyInfo` every 0.2 s. It ends by
that state, never by an event (its 10 s deadline first): `ok` a commodity; `refused` with `not done` (verb 5, why 3) not one; `noanswer` after
10 s with nothing. Search results and the auction channel's events name an item, never a request, so nothing is
credited to the command (the review of #498); it sends no price of its own (the buy's quote is the live price). The
three-number gear form stays behind `gear on`, and now needs an item level of 1 or more: the bare key (level 0) is
`search ITEM`'s alone, so its results, however late, are never a gear search's. The trading session asked for it on 3 Dec 2026 (live check L13).

**Added: `/ht <seq> bag ITEM`** (section 15.2): the first bag of that item id in the bags goes into the first empty bag
slot, as the client's own bag slot button does it (`C_Container.PickupContainerItem`, then `PutItemInBag`); the house
need not be open. A `bagged` message (kind 13: item id, inventory id, bag slots before and after), then `ok` when the
slot holds it (at the first `BAG_UPDATE_DELAYED` that shows it, else at 1 s), else `failed`. The cursor item is
proved by its item GUID (`C_Item.GetItemGUID` of `C_Cursor.GetCursorItem()`, against the one read before the pickup): only its
own bag is put back, never what the player holds. Before any equip: `refused` with `not done` verb 4, why 1 not in the
bags, 10 no empty bag slot, 11 in combat, 12 not a bag, 13 the cursor already holds an item, 14 the pickup did not
give the cursor the bag (the cursor then left as it is).

The trade strip's header and the reader do not change: a reader keeps a message kind it does not know with its raw
values. Section 15.3 (`hover`, kind 14, for the app's mouse) comes in 0.4.1. Only `HelloTrade.lua`, `Strip.lua` and
the `.toc`'s version line change in the addon.

## HelloTrade 0.3.3 — 2026-12-03 (a buy's bad says why)

**Changed: a `buy` that answers `bad` after it parsed now sends a `not done` message first** (`docs/specs/414.md`,
the `buy` row and message 11): verb 3 (`buy`), the item id, and why: 9 the client gave no item key info for the item
(`GetItemKeyInfo` returned nothing; the client does not say why), 3 not a commodity. A commodity whose info the client
keeps but with no listing still goes on to the quote and ends `failed`. An item id over 15 digits is now a plain `bad`
(as `post`), so the message's id always fits the strip's varint. A line that does not parse stays a
plain `bad` with no message. The trading session asked for it on 3 Dec 2026: two `bad` answers at 13:23:59 and
13:24:19, for items whose cheap rows were gone, could not be told apart without a screenshot. The strip format and the
reader do not change (message 11's fields are as before). Only `HelloTrade.lua` and the `.toc`'s version line change.

## HelloTrade 0.3.2 — 2026-12-03 (an owned row's time left from its seconds)

**Fixed** (#485, 414 section 14.3): an owned row with no `timeLeft` band now takes the band of its
`timeLeftSeconds`: 0 under 30 minutes, 1 under 2 hours, 2 to 12 hours, 3 above. This client gives the seconds and no
band (L10 on 0.3.1: "band nil, seconds 7180"), so every row had `time left` 255 and the reader served `null`. The
strip format and the reader do not change. 255 only when both are nil.

## HelloTrade 0.3.1 — 2026-12-03 (an unpost ends on the client's cancel event)

**Fixed** (#483, 414 section 14): an `unpost` now ends `ok` on the first `AUCTION_CANCELED` while it is in flight, whatever its id. This client sends an id that is not the owned list's auction id (111 for auction 410303281 on 3 Dec 2026), so 0.3.0 gave `noanswer` after a cancel that worked (L11). The event's id goes to the log. An `AUCTION_CANCELED` with no unpost in flight is still reported raw and ends nothing. Accepted limit: a cancel by hand in Blizzard's Auctions tab within the unpost's 10 s answers it too; `owned` shows the truth.

**Added**: each owned snapshot logs row 1's `timeLeft` band and `timeLeftSeconds`, so the next live post shows which one the client fills (L10: `time left` was null). The strip format does not change.

## HelloTrade 0.3.0 — 2026-12-02 (post, owned and unpost; format 2 frames)

**Added: `post`, `owned` and `unpost`** (plan/06 task 8, `docs/specs/414.md` section 14, Amendment 1):
- `/ht <seq> post ITEM QTY UNIT_PRICE DURATION` posts a commodity from one bag slot with `PostCommodity`, at exactly
  the price named, inside the slash command. The checks of 14.3 run in order; a failed one answers `refused` (new
  result 16) with a `not done` message. HelloTrade never calls `ConfirmPostCommodity`: a post that asks for a
  confirmation ends `refused` (why 4).
- `/ht <seq> owned [ITEM]` calls `QueryOwnedAuctions` and ends at its 10 s: `ok` with the command's snapshot when an
  update came after the call, else `noanswer`. Every `OWNED_AUCTIONS_UPDATED` makes a passive snapshot (seq 0).
- `/ht <seq> unpost AUCTION` cancels one own active auction of the newest snapshot with `CancelAuction`, matched by
  `AUCTION_CANCELED` with its id.
- New messages: `deposit` (8), `posted` (9), `unposted` (10), `not done` (11), `expired` (12). Each post or unpost
  whose call was made ends with `posted` or `unposted`, with the window's `sends` and `own calls` (14.6).
- An answer that comes during the restricted call is held and settled when the call returns. Numbers over 15 digits
  are `bad`. Without copper values, a price that is not whole silver is `bad`, and the deposit is rounded up to silver.
- At load, HelloTrade logs `AUCTION_DURATION_ONE`, `_TWO` and `_THREE` to `HelloTradeDB.log` (plan/06 L8).

**Changed: the trade strip draws format 2 frames** (`docs/specs/414-strip.md` section 8, "The owned list", #461): the
header has the active list id and its chunk count; each chunk has a stream byte (0 the scan, 1 the owned list); the
owned list shares the chunk slot with the scan. **Install it only after a reader that reads format 2** (414-strip
section 8, "Order of release"). The format 2 vectors are in `tests/vectors/trade/format2/`.

The owned list's snapshots wait in two places (414-strip section 8, helloforever#465): one for a command's snapshot,
one for the newest passive one. The active one gives way only at the end of a whole round (a command's not before
its third); the waiting command snapshot goes first, and a waiting passive one made before it is dropped. While a
command's snapshot waits, `owned` answers `busy`.

**Changed: the auction channel monitor** (414 sections 9 and 12): HelloTrade counts the messages queued and not yet
sent or dropped. A response ends only the sent-without-response wait; while queued messages wait, `post`, `owned` and
`unpost` answer `busy`, and the queue shows `wedged` after 20 s with none sent.
An empty queue (the last one dropped, or the channel ready) never shows `wedged`.

**Fixed: state belongs to the call or snapshot that owns it.** Each post or unpost call holds the answers that come
during it in its own buffer, dropped as soon as the call unwinds (by a return or an error): a call that raises
leaves nothing for the next one, and an event after it takes the normal path; its `posted` or `unposted` reports
the window it opened. The owned list's id goes up when a snapshot becomes active, not when it is made (414 section
14.3, amended).

**Tests:** the API fixture `tests/fixtures/auction_api_16001.lua` gains the calls, events and tables of 414 section 14.1,
generated by `tests/fixtures/auction_api_16001.jq` from the client's dump and checked against the mirror at `d9c22e3`.

## HelloForever 0.23.0 — 2026-12-02 (each merchant's whole list)

**Added: `HelloForeverDB.merchants`** (#478, `docs/SCHEMA.md`): when a merchant window opens, the vendor's whole list
(every page), by its creature id: each row's item id, price in copper, stack, stock and other costs (an item, a
currency or a name, with a count), with the read's time, realm, faction, class and merchant filter. The last whole
read per vendor is kept. Read only; the merchant filter is never changed. For the trading app's vendor prices: the
game's own list outranks the item dump.

## HelloForever 0.22.0 — 2026-12-02 (the realm's calendar)

**Added: `HelloForeverDB.calendar`** (#466, `docs/SCHEMA.md`): the holidays and system events of today and the next
60 days from the client's calendar, each with its title, type, start and end (realm time), and the block's `at`. Read
only; player, guild and community events are never kept. For the trading app's event-driven trade.

## HelloTrade 0.2.3 — 2026-12-02 (the L1 test switch)

**Added: `/ht <seq> gear on|off`** (#457, plan/06 task L1, `docs/specs/414.md` section 6): turns `search` and `bid` on
for this session only (never saved; off after a reload). While it is on, HelloTrade logs the auction channel's events
(throttled message sent, response, queued, dropped; search results added and updated; show errors) and each
`SendSearchQuery` call to `HelloTradeDB.log`, each with `GetTime()`.

## HelloTrade 0.2.2 — 2026-12-02 (a repeated mode on keeps the frame-rate minute)

**Fixed** (#451): `/ht mode on` while mode is already on no longer restarts the frame-rate minute; a new minute starts
only when mode turns on from off.

## HelloTrade 0.2.1 — 2026-12-02 (the frame-rate log)

**Added** (#447, `docs/specs/414-strip.md` section 9): while mode is on, the client's frame rate once a second
(`GetFramerate()`); each full minute's min (rounded down), mean and the samples with the house open go to
`HelloTradeDB.fps` (240 kept). No ticker runs while mode is off.

## HelloTrade 0.2.0 — 2026-12-01 (the trade strip)

**Added: the trade strip** (#414, `docs/specs/414-strip.md` section 8, plan task 2): `HelloTrade/Strip.lua` draws the
area below the live-state strip (x 0, the strip's y + 8, the strip's square side): a frame every 0.1 s with the
header, the messages and the scan's chunks (HelloForever's scan with the vendor price and the commodity flag), only
the squares whose colour changes written. 9 bits a square by default; `/ht strip bits 6` and `/ht strip squares
1000` to `4000` (4,000 by default) are its settings. After mode off it draws the header and the messages (flag 128)
until no command runs, the last result is 2 s old and every message has shown in 3 frames; then it hides. Answers
given while it is hidden are kept, the 16 newest, and drawn first at mode on. The hand-built vectors are
`tests/vectors/trade/`.

**Changed: what mail and sell report.** `mail taken`: one message for each item by the bag change and one for the
money by the rise in `GetMoney()`, with the sender kind (1 the auction house, 2 a player, 3 another). `sold`: only
once the merchant took it (the slot changed and the money rose). `refused`: an item not sold, with why (1 the vendor
refused it, 2 it has no value, 3 the slot changed before the sale). A bid's outcome and each gear listing are
messages too (still behind live check L1). Not yet seen in the game: plan task L.

## HelloForever 0.21.2 — 2026-12-01 (what the client saw after a depth request)

**Added to `HelloForeverDB.auctionVisits`** (#424, `docs/SCHEMA.md`): the throttle events after the request by kind, the
house's errors with their numbers, the list's count when a request ends unread, and `ended` for a visit that a reload or
logout ended. Diagnostics only. Four slots in a row had a request and no list on 1 Dec 2026; the next one says more.

## HelloForever 0.21.1 — 2026-12-01 (each auction-house visit's steps)

**Added: `HelloForeverDB.auctionVisits`** (#424, `docs/SCHEMA.md`): the last 8 visits to the house, each
with its open, its depth request or why there was none, the list events, the read, the save and the close.
A slot with a request but no saved scan now says which step failed. When the depth is asked and saved does
not change.

## HelloLink 0.21.0.3 and the reader — 2026-12-01 (the actions used and the UI errors of each pull)

**Added: ring kind 8, an action** (#406, `docs/specs/406.md`): each call of `UseAction` (an action bar's
button) goes in the strip's event ring with its slot, type and id (a macro's spell). An action leaves the ring
after 3 s, the other events after 10 s, always from the oldest. **Install the reader first**: a reader before
this one refuses every frame that carries an action.

- The reader says it as a `ring` event `"what": "action"`, and the pull line (`docs/PULLS.md`) gets `acts`,
  `errs` and `lost`, with the 3 s before `t0`. A frame is taken whole: the events of the frame that ends a pull
  are that pull's.
- The probe keeps each UI error number it sees with the client's constant name and a count (`uiErrors` in
  the saved data at logout), never the error's text.

## HelloTrade 0.1.0 — 2026-12-01 (a new addon: the trading app's commands in the game)

**Added: HelloTrade** (#414, `docs/specs/414.md`, plan task 1): a separate addon that runs the commands a
trading app types (`/ht <seq> <verb> <args>`) and keeps the live state for the trade strip. It decides
nothing itself, and it is off until `/ht mode on` (or its binding).

- Verbs: `mode`, `buy` (one commodity price level, confirmed in the price event only when the unit price,
  the total and the purse allow it), `cancel`, `mail` (take all), `sell` (an item, or the list in
  `HelloTradeDB.settings.sellList`), `ping`. `search` and `bid` answer `unsupported` until live check L1.
- Each command gets one result in section 7's words; a repeated `seq` among the last 1 024 is answered with
  its recorded result, not run again, also after a `/reload`. `mode` and `cancel` also work with no `seq`.
- One auction request in flight; the auction channel's health (`wedged`); the client's mail-money dialog.
- Mail and sell report the money that truly arrived (the purse at the end minus at the start).
- The state is in `HelloTrade.state` and `HelloTrade.messages`; the trade strip that draws it is plan
  task 2. Not yet seen in the game: plan task L.

## The reader — 2026-11-30 (`--plates` format 2; object 24 in shape revision 3)

**Added: object formats 6 and 7** (#401, `docs/specs/401.md`): object 24 in shape revision 3. Each nameplate
has its six range answers, and the record has a new field, `range`. Formats 2 to 5 still read. Install this
reader before HelloLink 0.21.0.2.

**Changed: `--plates` writes format 2** (`docs/PLATES.md`):

- `band`: each plate's six answers. `bands`: the nominal edges in yards.
- `seen`: where the answers were asked.
- `asked`: when this reader observed the build's frame, by its `seq` and `clock`.
- The plates sort with `band` too. A change of an answer or an edge makes a line.
- From an older addon the four are `null`, and a line is format 1's with `"v": 2`. Over all the records
  of this Mac, the lines equal format 1's in every other key.

## The reader — 2026-11-30 (a record's time anchor; `hellolink health`)

**Added: `at` on each run's first capture line of `--record`** (#398): the Unix time of that capture, so a line's Unix time is `at + t`. Before, `started` (when the record was opened) was the only Unix time, and the reader may wait before its first capture.

**Added: `hellolink health RECORD FROM TO [--clock unix|t]`** (#398, `docs/specs/398.md`): the strip's health over a span, as the reader judged it (the record replayed through its own `Watcher`): new frames, seq missed within a session, gaps, failed reads, and each object's reads and stale spans, cut at the span, the run's last capture and a new session; a `secret` object does not end a stale span. It counts no chunks. A run with no `at` is taken by `--clock t` only. On #395's record it gives object 10 stale for 277 s, as the reader said live.

## The reader — 2026-11-29 (back to the game's window)

**Changed: after 60 s on a display the reader looks at the game's window again** (#395, 29 Nov 2026: on
the MacBook Pro the window stream gave no frame for 14 to 28 s at 22:21, 22:46 and 22:56; the search
took display 0 and the reader stayed there until a restart, though the owner wants the window read.
The 22:46 and 22:56 stops came during the companion's builds there, the 22:21 one just after this
lane's suite runs ended; the cause is not known.)

- After 60 s on a display while the window comes first, the reader says `waiting` ("looking at the
  game's window again") and looks at the window once (one frame). The row there is streamed; else
  the same display again, with no search. While the window cannot be read, each look leaves a gap of
  a few seconds. `--display` and the window itself are not changed.

## The reader — 2026-11-29 (the stream rectangle in whole points)

**Fixed: a row of 2.38-pixel squares lost in the game's window** (#392, 29 Nov 2026, the MacBook Pro
in a scaled display mode: 4112 pixels captured, 3456 drawn)

- The reader streamed a band 5 pixels high: 2.5 points in the game's window. ScreenCaptureKit took
  3 points and kept their shape in the 5-pixel frame, so the window filled 3426 of 4112 pixels, the
  squares read 2.0 pixels, and every frame was "the row runs off the image". Measured with one-frame
  captures: bands of 5, 7, 9 and 11 pixels failed (the window in h/(h+1) of the width); 4, 6, 8 to
  64, 400 and 2658 pixels read.
- A rectangle in the game's window, found or remembered, now grows to even pixels before it is
  streamed; a found one is kept so, a remembered one is grown when it is read (the file is written
  again at the next search). A display's rectangle does not change: a display's 5-pixel band read.

## The reader — 2026-11-29 (a game window that is a thumbnail)

**Changed: the waiting reason** (29 Nov 2026: after an app restart, Stage Manager moved the game into
its side strip; the reader said only "no row on any display" for 8 minutes)

- When a search finds no row and the game's window is smaller than 640 x 400 pixels, the reason
  says so: "the game's window is a thumbnail (W x H), as in Stage Manager's side strip or
  minimised; bring the game back on the screen". Where the search looks does not change.

## HelloLink 0.21.0.2 — 2026-11-30 (range answers per hostile plate, #401)

**Added: object 24 in shape revision 3, object formats 6 and 7** (`docs/specs/401.md`, `docs/STRIP.md`)

- Each hostile creature nameplate (can attack, not dead) is asked six range checks:
  `CheckInteractDistance` 3, 2, 1 and 4, Auto Shot's `C_Spell.IsSpellInRange`, and
  `C_Item.IsItemInRange(18904)`. Each answer is true, false or null. Any other plate costs no call.
- The record's new field `range` holds Auto Shot's range and the cvar `nameplateMaxDistance`; the
  `seq` and `clock` of the build's frame; and the position of the last frame before the build.
- A change of `seq`, `clock` or that position alone makes no new version. A version is never older
  than 30 minutes.
- Install the reader of #401 first: an older reader drops object formats 6 and 7.

## HelloLink 0.21.0.1 — 2026-11-29 (the auction house frame open; back to the 0.x line)

**Version**: HelloLink leaves its 2.x numbers and takes HelloForever's version with a fourth
number (owner decision of 2026-11-29). 0.21.0.1 comes after 2.9.0; the 2.x entries below stay as
history.

**Added: the auction house frame open, state flag 32768** (for the bank character: to see that its
interact key opened the auction house, and to see the owner open it by hand)

- Set at `AUCTION_HOUSE_SHOW`, cleared at `AUCTION_HOUSE_CLOSED`, clear when the UI loads.
- It is the top bit of the state flags' two bytes; they are now full (`docs/STRIP.md`, section 5).
- No reader change: `/state` and `/events` carry it in `fast.state.flags`, read unsigned.

## The reader — 2026-11-29 (a record of the hostile nameplates)

**Added: `hellolink watch --plates DIR`** (#378; for the combat simulator: how near a creature must
be before it joins a fight)

- The reader appends a JSON line to `DIR/<date>.jsonl` each time the hostile nameplates change: a
  plate came or went, or its flags changed. Each line has the player's position and state flags,
  and each hostile, living creature's `g`, npc id, level, classification and flags. A reorder alone
  gives no line. The format is `docs/PLATES.md`.
- `hellolink replay RECORD --plates DIR` builds the same lines from a `--record` file, timed as
  `--pulls` is. `--pulls` and `--plates` can be given together.
- Off unless asked. A failed write is said on stderr once and does not stop the reader.

## HelloLink 2.9.0 — 2026-11-29 (the probe asks range, nameplate position and camera)

**Added, in the API probe** (#375; for the combat simulator and the map pins; nothing is built on
the answers yet)

- A `range` line: for the first 5 hostile nameplate units (`UnitCanAttack`), `CheckInteractDistance`
  1 to 5; `C_Spell.IsSpellInRange` and the global `IsSpellInRange` (by the spell's name) for Auto
  Shot, Arcane Shot, Serpent Sting, Wing Clip and Scatter Shot, each with `C_Spell.GetSpellInfo`'s
  range; `C_Item.IsItemInRange` and the global `IsItemInRange` for six items of 5 to 40 yd (from
  LibRangeCheck-3.0's era list); and the plate's frame (`C_NamePlate.GetNamePlateForUnit`, its
  `GetCenter` and `GetEffectiveScale`). The line says how many hostile plates there were and how many
  were asked.
- A `camera` line: `UIParent`'s width, height and effective scale, `GetCameraZoom`, the cvars
  `cameraDistanceMaxZoomFactor`, `cameraPitchMoveSpeed`, `test_cameraDynamicPitch` and
  `cameraPivot`, and `GetPlayerFacing`.
- Both run at the login, on the command, at the first target, in the first fight and in the first
  raid. Each answer is a value, `<secret>`, `absent` or `refused <text>` (a call that raised). The
  probe only reads: no key, cast, move or target change.

## HelloLink 2.8.0 — 2026-11-29 (g and the pet's threat per unit, falling, the client's ms time)

**Added, on the strip** (#372; for the per-pull record, the combat simulator and the movement lane)

- Object 24's units have two more fields at their end: `g`, the check of `docs/STRIP.md` section 3
  over the unit's GUID, and the pet's threat on the unit (`UnitThreatSituation("pet", unit)`). Each
  is `null` when it cannot be read. The longer units go as object format 4 (binary, shape revision
  2), and 5 when deflated; formats 2 and 3 stay as they are for every object.
- The state flags have `falling` = 16384 (`IsFalling()`). A missing, failing or secret answer
  leaves the bit 0: the state group stays known.
- Each format-3 frame has section 4, "time": the client's `GetTime()` in milliseconds, modulo
  65536, when the frame was built. The frame now changes each time it is built.

**The reader** reads object formats 4 and 5 (object 24 with 11 values a unit) and gives section 4
as the state's `time` group, `{"ms": n}`. `--pulls` takes `g` and the pet's threat from them.

**Install the reader first, then the addon.** A reader older than this one drops object 24 of
format 4 as unknown (`bad-object`); it skips section 4.

## HelloForever 0.21.0 — 2026-11-29 (the auction-house depth)

**Added: the depth of the auction house, saved at each visit** (#368; for the companion's prices)

- When the auction house opens, HelloForever waits until the browse results stop (Auctionator's
  summary scan), then asks the server for the whole list once (at most every 15 min). It saves, for
  each item, the units listed now, the lowest price a unit, the units at that price and up to four
  more price levels. Only the newest complete scan is kept. Not on the strip.
- Nothing is pressed, bought or posted: the request is a query, and the player opens the house.

## HelloLink 2.7.0 — 2026-11-28 (the probe asks what a per-pull record needs)

- The API probe also asks the pet's threat on a unit and the scaled threat per cent of the player
  and the pet (`UnitThreatSituation("pet", unit)`, `UnitDetailedThreatSituation`), `IsFalling`, and
  the keys bound to three action buttons; and counts `UNIT_SPELLCAST_SENT`, `_FAILED` and
  `_SUCCEEDED`, and the calls of `UseAction` and four pet commands (#359). The hooks only count and keep
  the last arguments: they call nothing. A record of each pull, for the offline combat simulator,
  waits for these answers. Nothing on the strip changes.

## The reader — 2026-11-28 (a record of each pull)

**Added: `hellolink watch --pulls DIR`** (#361; for the offline combat simulator)

- The reader appends one JSON line for each pull to `DIR/<date>.jsonl`: five samples a second of
  the position, facing, state flags, health and power per cent, the target's threat and the cast;
  each hostile nameplate in the fight with its threat and target changes; a count of hostile
  nameplates near but not yet in the fight; and the reader's gaps. The format is `docs/PULLS.md`.
- `hellolink replay RECORD --pulls DIR` builds the same lines from a `--record` file, timed by the
  client's clock in the frames.
- Off unless asked. A failed write is said on stderr and does not stop the reader.

## HelloForever 0.20.1 — 2026-11-28 (Advanced Combat Logging with the log)

**Changed: the combat log is written with Advanced Combat Logging** (#356; the combat-simulator
lane, for the owner's "always on" log)

- When HelloForever starts the client's combat log ("on", or "auto" in an instance), it first sets
  the client setting `advancedCombatLogging` to 1, so each line holds unit health, power and
  position, and the file's header says `ADVANCED_LOG_ENABLED,1`. The setting stays in the
  client's `Config.wtf`. `"off"` leaves it alone.

## HelloForever 0.20.0 — 2026-11-27 (the combat log on by default)

**Changed: the client's combat log is on at every login by default** (#354; the owner, 27 Nov
2026: "幫我將 combatlog 設做 on by default")

- `settings.combatLog` defaults to `"on"`: each login calls `LoggingCombat(true)`, so solo fights
  reach `WoWCombatLog-*.txt` too (before, `"auto"` logged only in party and raid instances).
- A stored `"off"` or `"auto"` is switched to `"on"` once, since earlier versions wrote `"off"` as
  the default. `/hello combatlog off` or `auto` after that stands.
- Nothing rotates or deletes the combat log files.

## The reader — 2026-11-24 (no picture without the game)

**Changed: the reader takes no picture while the game is not running** (#348; the owner, 24 Nov
2026: "if game is not on don't bother to read the screen. it's privacy issue")

- Before 2026-11-24, with the game closed, `hellolink watch` looked for the row every 2 s: the
  game's window was not there, so it took one frame of every display each time. Now it asks
  `pgrep` for the game's process first (and again before it would read a display), and while there
  is none it takes no picture at all (no search, no stream, no `screencapture`) and says `waiting`
  with "the game is not running". A stream is left usually 2 to 3 s after the game's end (at most about 5 s). A check
  that fails counts as no game. `docs/STRIP.md`, section 10.
- The check is the game's own program: `pgrep '^World of Warcra'` gives the candidates by name, and
  one counts when its executable, as `lsof` gives it, is the installed game's program (from
  `--addons`; with none, a path that ends in `/World of Warcraft.app/Contents/MacOS/World of
  Warcraft`). The whole check has one limit of 2 s. Not the command line: with `pgrep -f` and the
  game's path, a shell whose arguments named that path counted as the game, and on 24 Nov 2026 at
  11:33 the first install took one capture with the game closed. Not the name alone: the game's
  launcher has the same first 15 characters.

## The reader — 2026-11-23 (history)

**New: the companion knows the character's saved history** (#331, `docs/specs/331.md`)

- `hellolink history <HelloForever.lua>` reads the addon's saved data file: the Lua the client
  writes and the fight log's blobs. It prints each character's fights and, for each enemy at one
  player level, its usual fight time over every saved fight, by the addon's own rule. A part it
  cannot read is an error with its place, never skipped. This machine's file (4.4 MB, 1,697
  fights) reads in 0.25 s.
- `hellolink assist --history <file>`: the `session` card's slowest enemy uses that usual time
  when the history has one (at least 3 saved fights), and its ground says how many saved fights
  it stands on. Without the flag nothing changes.

## HelloLink 2.6.1 — 2026-11-24

- The API probe keeps the event counts of the last 6 UI sessions (`HelloLinkDB.eventsSessions`),
  each with when it loaded and when it ended, beside `eventsAtLogout`. A `/reload` ends a session
  too, and on 23 Nov 2026 a 2.5-minute session after a reload replaced the counts of three hours of
  play, the measure that a cheaper quest read (object 5) waits for. Nothing on the strip changes.

## HelloLink 2.6.0 — 2026-11-23

- Object 10 (the character) gains `spells`, each spellbook line with its items `[spell id, type,
  passive]`, on the getters 2.5.1's probe saw answer on the owner's hunter. In object 10, not an
  object of its own, so no frame grows; when object 10 with it would not fit the row, it goes without
  the `spells` key, as before 2.6.0, so the name and talents always arrive. Read again only after a spell event (object 10
  is built every 30 s, and the spellbook is about a hundred calls). The professions are object 6's
  already; recipes wait for their timing.

## HelloLink 2.5.1 — 2026-11-23

- The API probe asks what a spell list and the professions need (spec 232 part D item 5, before
  object 29 is built): `spellbook` gains the book's first line and first item
  (`C_SpellBook.GetSpellBookSkillLineInfo`, `C_SpellBook.GetSpellBookItemInfo`); a new
  `professions` line gives `GetProfessions` and each `GetProfessionInfo`; and the trade skill
  window is sampled once more when its recipe list fills (`TRADE_SKILL_LIST_UPDATE`), as both
  recipe lists were empty when it opened. Nothing on the strip changes.

## HelloLink 2.5.0 — 2026-11-23

- New object 28, the open windows: a merchant's items (id, price, stack, available, extended cost),
  a loot window's slots (type, id, quantity, quality) and a quest window (its page: detail, progress or complete; id, title,
  XP, money, rewards, choices), each `null` while its window is closed; the whole object `null` while none is
  open. Sent at the windows' events, read with the getters the 1.15.0 probe saw answer in the game.
  One object for the three: every object costs 3 bytes of each frame's directory, so the frame
  without a chunk is 216 bytes (213 before) and a narrow row's chunk is 3 bytes shorter.

## HelloLink 2.4.0 — 2026-11-23

- Object 10's `talents` gains `nodes`: the bought talent nodes, each `[spell, rank, most]`, by spell
  id, so a gear score can weigh a node's own effect (the local program's request). Read again only
  after a talent event (a spec switch included) or a change of the config or the tabs' points;
  `null` when a value is secret or the ranks do not add up to the points spent, read again at the
  next build.

## HelloLink 2.3.1 — 2026-11-23

- The names (object 25) are not built again while the refresh round sends them: a new version during
  the send made the reader drop the rest of it and wait a round more (up to 184 s in the hour of
  22 Nov 2026). The change waits for the names' next turn in the scan (one decision in 54, about 6 s;
  a long send can let one or two turns pass).

## The reader — 2026-11-23

**New: the reader captures the game's window, not the display** (the owner's decision of 23 Nov 2026)

- Another window over the game no longer hides the row: the capture tool takes the game's own
  window (`strip_capture --window Wow`), and the search looks there first; the displays stay the
  fall-back when the game has no window. `watch --display` takes the displays only.
- A window that shows no row (a loading screen at a `/reload`) is looked at again, not left for a
  display; a start does not take a remembered display's place (#317).

## HelloForever 0.19.0 — 2026-11-22

**New: each character's record holds its GUID** (spec 276, #280)

- Two characters with one first name no longer share a record. A record is found by the
  character's GUID first. An older record is taken only when nothing says it is another
  character's; else the character starts its own record.

## HelloForever 0.18.4 — 2026-11-22

**Fixed: a character's history goes on in one record** (#275)

- Since 20 Nov 2026 the game client gives no realm name. Each character then went on in a
  second record, under `Name-`. The character now keeps its earlier record when one realm is
  saved for its name. The records of 20 to 22 Nov stay apart, as they were written.

## The reader — 2026-11-20

**New: the reader keeps format 2's names** (#213)

- `hellolink watch --names FILE` keeps the names the strip sends in format 2 (object 25) in
  FILE, from one run to the next, and gives them in `/state` as `names`. A name whose hash
  changed replaces the one held. A names object that is not all `[name, hash]` changes nothing.

**New: the reader reads strip format 2** (#213, step 6; `docs/specs/213.md`)

- A row whose depth square is 6 or 3 is format 2: 1-pixel squares, the further level
  triples, keyframes and deltas, objects joined from chunks with frames between them, and
  object format 253 ("secret now": `/state` keeps the copy and marks it `stale` and
  `secret`). Format 1 reads as before.
- Hand-written vectors in `tests/vectors/strip2.json`. HelloLink 0.9.0 draws format 2.

**New: `hellolink depth`, the colour depth probe read again** (#213, step 4)

- `hellolink depth <image>...` reads the rows of `/hlink probe depth <levels> [pixels]` from
  screenshots, as the Python reader did before #210. One JSON line an image: the levels a
  channel, the pixels a square, the pattern squares named wrong (of 240), and how far apart
  the nearest two palette colours came back. It fails when no image holds the rows.

**New: `hellolink replay`, a record read back** (#213, step 5)

- `hellolink replay <record>` reads a file of `watch --record` and feeds it through the same
  Watcher as `watch`. It prints the events `watch --json` said, one JSON line each, with the
  capture's time `t`. Each run's header becomes `{"kind": "record", "started": ...}`.
- It measures a record offline: which fast-block groups and objects change, and how often.
  A record of an hour of play replays in about a second.

## The reader — 2026-11-19

**New: the strip reader in Rust, used by the tests** (#195, step 1; CI under a minute, #193)

- `reader/` holds a Rust crate, `hellolink`: the format-1 codec and the row reader of
  `tools/strip1.py`, and the bitmap, `render` and `rows` parts of `tools/hellolink_strip.py`.
  Its commands are `rows`, `render`, `render-rows` and `serve`, as the Python ones.
- On the cells files of the addon test it prints the same lines as the Python reader, byte
  for byte, and draws the same images. The addon test reads its frames through it (`render-rows`); the live reader is still the Python one.
- Step 2a: the Watcher (the reader that follows the row), its request to fall back and the
  record of `--record` are in Rust too, with the same events and lines as the Python ones.
- Step 2b: `hellolink watch` follows the row in Rust: the capture stream and its time limits,
  the look at every display, the slow fall-back, `--json`, `--record`, `--remember`. On the
  same capture stream it writes what `hellolink_strip.py watch` writes, byte for byte.
- Step 2c: `watch --serve PORT` serves the local HTTP API (`/state`, `/events`) and
  `watch --addons DIR` asks the strip to fall back through the slots, in Rust. `hellolink
  write` writes the slots as `tools/hellolink.py write` does: the same slot files, byte for
  byte, and the two tools can take turns on the same slots.
- Step 3a: `hellolink assist` is the assistant program in Rust: on the same events and clock
  it writes the same sets as `tools/assistant.py`.
- Step 3b: `hellolink install` (the slots), `install-reader` (this program and the capture
  source, outside any checkout) and `package` (the release checks and zip) are in Rust. The
  slot install is the same files as `tools/hellolink.py install`; the release zip holds the
  same entries as `tools/package.py`'s. Checked with `rust-anything app replay` too. The
  Python tools are still the ones in use.
- Step 3c: the Python tools and tests are gone; `hellolink` is the only reader, and
  `install-reader` is guarded by the lock beside the folder, not by `ps` and `lsof`.

## HelloLink 2.3.0 — 2026-11-23

- Object 11's current step gains `lines`: RestedXP's patrol lines and loops for that step (`.line`,
  `.loop`), at most 2, each at most 24 points, in the units of the step's place: the local program can
  draw them for a guide it cannot read offline (the local program's request of 23 Nov 2026).
  A steps object too large with its lines goes without them, not as format 254 (unreadable).
  It chooses again when the game's window changes size, and takes its lines back when they fit again.

## HelloLink 2.2.1 — 2026-11-23

- The API probe also counts the quest log's events (`QUEST_LOG_UPDATE`, `QUEST_ACCEPTED`,
  `QUEST_REMOVED`, `QUEST_TURNED_IN`, `UNIT_QUEST_LOG_CHANGED`, `QUEST_WATCH_UPDATE`) and the talent
  events, and writes the counts of a whole play at the logout (`HelloLinkDB.eventsAtLogout`): a
  faster quest object needs to know how often its event comes, and whether the narrower ones come
  in this client (spec 232, rule 1).
- Object 10's `talents` is `null` when the tabs' points do not add up to the points spent (the client
  gave part of the tabs only; review of #323).

## HelloLink 2.2.0 — 2026-11-23

- Object 10 (who) gains `talents`: the points spent and unspent, and each tab's points (for the
  local program's gear score: a hunter's melee share comes from the talents). Read as HelloForever
  reads them on this client (the old talent calls are absent here), at the login and at the talent
  events.

## HelloLink 2.1.1 — 2026-11-23

- The guide's waypoint (object 7) is asked for every 5th decision besides its turn in the round
  (about 5 s), as the unit table is; it is built when marked (each second) and a second has passed.
  The local program had seen it a step behind the steps (object 11). The steps and the quests stay
  on their turn: built that often, they ask for more memory than rule 4 allows (the quests when the
  quest log's event comes each second). How soon a change reaches a reader is the check of `plan/05`.

## HelloLink 2.1.0 — 2026-11-23

- The strip's state flags (group 5) say "on a flight path" (4096, `UnitOnTaxi("player")`): a
  reader can hold its route planner for the whole ride (the local program's request). `flying`
  (2048) is false on a flight path. A client with no `UnitOnTaxi` gives 0.

## HelloLink 2.0.2 — 2026-11-23

- A line HelloLink writes in the chat keeps its "|", its own lines and the text of a slot
  (`/hlink`): the client read "|" and the next letter as an escape, so the usage line of
  `/hlink strip` was cut after "size <1" (seen in the game on 23 Nov 2026; older than 2.0.0).

## HelloLink 2.0.1 — 2026-11-22

- The JSON encoders of the eleven binary objects (2, 3, 4, 8, 9, 12, 13, 14, 24, 26 and 27)
  leave the addon; no behaviour change. The tests check those objects in binary only: their
  bytes against `tests/vectors/objects3.json`, and the values those bytes read as.

## HelloLink 2.0.0 — 2026-11-22

- The strip draws format 3 only. Formats 1 and 2 are legacy (the owner, 22 Nov 2026): their
  code leaves the addon, with `/hlink strip format`. A saved format 1 or 2 loads as format 3.
  The reader still reads all three formats, for the records of earlier play.
- `/hlink strip size 1` to `4` sets format 3's square size; its reply no longer names a format.
- The tests test format 3 only, against fixed bars (the last measures of format 2) in place of
  a format 2 run beside it.

## HelloLink 1.26.0 — 2026-11-22

- The strip's refresh round is faster in format 3: a refresh chunk on every 6th decision, not
  every 8th. In the owner's play of 22 Nov 2026 a round took 66 to 79 s, and the names (object
  25) went only by it; a round of the same 75 chunks now takes about 51 s (estimate). Every 5th
  would paint more squares than format 2 in the perf test's raid of 40; format 2 keeps every
  8th (spec 232, section 4 A). The perf test now also holds rule 4's bar of 759 squares a second.

## HelloLink 1.25.1 — 2026-11-22

- The settings window's settings line wraps inside the window; it ran past the window's right
  edge (seen in the game on 22 Nov 2026). The window is 16 pixels taller for it.

## HelloLink 1.25.0 — 2026-11-22

- The strip says when its row has no room for a chunk (no object would reach a reader): in the
  reply to `/hlink strip <setting>` and in the settings window. Seen in the game: a row moved far
  to the right failed every frame and said nothing.

## HelloLink 1.24.0 — 2026-11-22

- Lanes in format 3's frame: `/hlink strip lanes 1-4` (1 by default) lets a frame go on under
  the row in up to 4 lanes, at 1 pixel a square (spec 232, part C, #299).

## HelloLink 1.23.0 — 2026-11-22

- An empty GUID counts as no GUID; `seen` gets the full name when the GUID comes back (#201, #298).

## HelloLink 1.22.0 — 2026-11-22

- Ramp rows and 9-bit rows behind switches: `/hlink strip ramp on|off` and `/hlink strip bits 9|6`,
  both off by default (spec 232, part C, #294).

## HelloLink 1.21.0 — 2026-11-22

- The strip's fall-back by bits: a reader can ask for fewer bits in the same session
  (spec 232, part C, #290).

## HelloLink 1.20.0 — 2026-11-22

- `/hlink probe depth` takes a floor in per cent (spec 232, the computed palette, #288).

## HelloLink 1.19.0 — 2026-11-22

- Object 10 gains `realmSaved`; the probe asks `GetAutoCompleteRealms` (#285).

## HelloLink 1.18.0 — 2026-11-22

- Object 10 gains `guid`; `seen` and `looks` are kept under the GUID (spec 276, step 2, #281).

## HelloLink 1.17.0 — 2026-11-22

- The probe's `account` line: the BattleTag's shape (never the tag), the GUID's form and the
  game account's realm (#278).

## HelloLink 1.16.0 — 2026-11-22

- Object 10 takes the client's empty realm; an empty ammunition slot is left out of object 14 (#273).

## HelloLink 1.15.0 — 2026-11-21

- The window and spellbook probes (spec 232, part D, #268).

## HelloLink 1.14.0 — 2026-11-21

- The lanes probe, `/hlink probe lanes` (spec 232, part C, #267).

## HelloLink 1.13.0 — 2026-11-21

- Objects 4 (bags) and 14 (gear) in binary in format 3 (#266).

## HelloLink 1.12.0 — 2026-11-21

- Object 12 (baseline) in binary in format 3 (#265).

## HelloLink 1.11.0 — 2026-11-21

- Objects 3 (place) and 8 (rest) in binary in format 3 (#264).

## HelloLink 1.10.0 — 2026-11-21

- Object 13 (assist) in binary in format 3 (#262).

## HelloLink 1.9.0 — 2026-11-21

- Object 2 (target) in binary in format 3 (#261).

## HelloLink 1.8.0 — 2026-11-21

- Object 9 (route) in binary in format 3 (#260).

## HelloLink 1.7.0 — 2026-11-21

- The API probe counts the action bar's and the casts' events (#259).

## HelloLink 1.6.0 — 2026-11-21

- The back-off in format 3 (#257).

## HelloLink 1.5.0 — 2026-11-21

- The event ring in format 3 (#255).

## HelloLink 1.4.0 — 2026-11-21

- Object 27 (cooldowns) in binary in format 3, its slots packed (#253).

## HelloLink 1.3.0 — 2026-11-21

- Object 24 (units) in binary in format 3 (#251).

## HelloLink 1.2.0 — 2026-11-21

- Object 26 (auras) in binary in format 3 (#248).

## HelloLink 1.1.0 — 2026-11-21

**Format 3 is the strip's format** (`docs/specs/232.md`, #246)

- The strip draws format 3 by default. `/hlink strip format 2` goes back to format 2.

## HelloLink 1.0.0 — 2026-11-21

**Format 2 is the strip's format** (#213, `docs/specs/213.md`)

- The strip draws format 2 by default: a row of about 155 pixels in place of 822, with units,
  names, auras and cooldowns. An earlier saved setting moves to format 2 once.
  `/hlink strip format 1` goes back to format 1, and stays your choice.
- Measured in a first play (20 Nov 2026, 36 minutes): no frame failed its check; 51 bytes a
  frame on average, against 240 in format 1.
- The saved data keeps when each of the last 512 frames went up. A reader's record set beside
  it tells why some frames were never captured (1.9 % in the first play).

## HelloLink 0.10.0 — 2026-11-20

**Format 2 carries units, names, auras and cooldowns** (#213, `docs/specs/213.md`, section 7)

- Object 24, units: focus, mouseover, party, party pets, raid, bosses and nameplates, each with
  its level, class, flags, its target, the threat on you, its raid mark and its cast. Another
  player has no name, only a hash of its GUID.
- Object 25, names: the names of the creatures and spells the other objects named in the last
  5 minutes, with their hashes; the objects name them by id and hash.
- Object 26, auras: yours and your target's, out of combat. In combat the game refuses the read,
  and the object says "secret now" (format 253): the reader keeps the last copy, marked old.
- Object 27, cooldowns: the first 48 spells on your action bars, active and on the global
  cooldown; the times out of combat only.
- Format 1 is unchanged and sends none of these. In the test's play with an action bar of 51
  spells, format 2 still asks for less memory a second than format 1 (11.0 KB against 12.1).

## HelloLink 0.9.0 — 2026-11-20

**Strip format 2, by setting** (#213, `docs/specs/213.md`)

- `/hlink strip format 2` draws the strip in format 2: squares of 1 pixel, the fast state as a
  keyframe each second and changes between, objects sent when they change and refreshed
  slowly. In a recorded hour of play that is a frame of about 44 bytes in place of 240, and a
  row of about 155 pixels in place of 822.
- New in the fast state: the target of target and the pet's target. New level squares: the
  target of target's health and party1 to party4's.
- `/hlink strip format 1` goes back. Format 1 stays the default until a record of play with
  format 2 has no failed frame.
- In the test's play, format 2 asks for 8.6 KB of memory a second, format 1 for 12.1.

## HelloLink 0.8.3 — 2026-11-20

**The probe no longer stalls a fight** (#213)

- In 0.8.2 the probe's run a second into your first fight also measured HelloLink's memory. That
  asks the game to measure every addon, and took 55 to 78 ms: one frame that long. The runs at
  the first target, in a fight and in a raid now skip it; the login run and `/hlink probe api`
  still measure it.
- In the new format-2 lines, a call that fails now keeps the error's text, so the next play
  shows why the auras could not be read.

## HelloLink 0.8.2 — 2026-11-20

**The probe for strip format 2** (#213)

- `/hlink probe api` also asks what a denser strip would carry: each unit (you, your pet,
  your target and its target, your pet's target, the mouseover, the focus, the first party and
  raid member, the first boss and the first nameplate), your and your target's auras, a few
  cooldowns, your first three action buttons, the group, the hunter's fields, the breath and
  fatigue timers, and HelloLink's own memory. Each value is written as it came back: a value,
  `<secret>`, `absent` or `ERROR`.
- These lines also run once when you first target something, once a second into your first
  fight, and once in your first raid, since the client may keep more secret in a fight.
- Nothing on the strip changes. The results stay in your saved data on this computer.

## HelloLink 0.8.1 — 2026-11-19

**The character's full name, and each guide step's elements** (#199)

- The character's name with the family name (`FakeHunter Family`), taken from your own loot
  message, is on the strip (object 10, `fullName`) and in the saved data, per character. It
  stays across a `/reload`. Another player's loot never sets it.
- The saved list of characters that logged in has the full name too, so a program can match
  the game's own folders (`Name-Surname`).
- Each guide step lists its first 20 elements in order, as tag and quest id pairs (at most 40
  pairs a step, so the object stays small enough to send).
- `/hlink probe api` has a new line, `fullName`: what five client getters answer for the name.
  HelloLink 0.8.2 uses the one that answers.

## HelloLink 0.8.0 — 2026-11-18

**New on the strip: what the probe of 18 Nov 2026 saw answer** (#191)

- Five new objects: the quests you have completed (`done`, read only at login and when you
  turn one in), where your corpse lies (`corpse`), your reputations (`rep`), the price Auctionator
  last scanned for your items (a listing, not a sale; `ah`, with Auctionator installed), and your pet's experience
  (`pet`).
- The guide's steps now start at the current step and show four after it, each with its tags,
  quests and whether it is done, and RXP's orphaned quests and the names it looks for.
- The gear shows your ammunition and its count (a shot sends nothing new); each bag says what
  it may hold (a quiver).
- The saved data notes which characters logged in, so a program finds the live account.
- Twenty-three objects: a reader calls an object old after 82.8 s without it (64.8 s before).
- Not sent: repair cost, flight points, talents, pet happiness (this client has none) and
  crafting. Not yet seen in the game: a corpse while dead.

## HelloLink 0.7.2 — 2026-11-18

**The probe also asks for the realm's number** (#188)

- `/hlink probe api` asks the client for the realm's id and name, to learn which number names
  the realm's folder in the game's saved data (`WTF/Account/<account>/<number>/`). The
  account's own name is not asked: it is private.

## HelloLink 0.7.1 — 2026-11-18

**New: `/hlink probe api`** (#185)

- Asks this client, once, each call that HelloLink 0.8.0 would read: bag family, repair cost,
  completed quests, corpse, flight points, reputation, hearthstone, rested XP, talents, pet,
  ammo slot, and the guide, route, auction and profession addons that are installed. Read only:
  a function of another addon that would write or build (the guide's orphan list, the
  profession plan) is only looked at, not called, and a value the client keeps secret is only
  named.
- The answers are kept in the saved data (`HelloLinkDB.probe`, the last 8 runs), for the
  program outside to read after a `/reload` or a logout. It also runs 10 s after login; a
  flight master's map runs the flight-point probe once, a merchant window the repair probes.

## HelloLink 0.7.0 — 2026-11-18

**New: the hearthstone on the strip** (#180)

- Object 18 `hearth` says where your hearthstone is bound and when it is ready: the end of its
  cooldown as a time, so a program counts down by itself and the strip sends nothing new while
  the cooldown runs. `null` when your bags hold no hearthstone.
- The global cooldown is not taken for the hearthstone's. A count or a cooldown that the client
  does not give, fails or keeps secret makes the object unreadable, never "ready" or "none";
  a bind it does not give is sent as `null` with the rest.
- Eighteen objects: a reader calls an object old after 64.8 s without it (61.2 s before).
- Not yet seen in the game: whether this client answers these calls.

## The reader — 2026-11-18

**New: a record of a play session** (#178)

- `tools/hellolink_strip.py watch --record <file>` appends one line for each capture: the
  frame's bytes when they change, the reason and the bytes of a read that failed, and the
  palette as read when it moves. It is the ground for measuring a denser strip (format 2)
  offline, with real play in place of estimates.
- The addon and the strip do not change. The record holds the character's state: keep it on
  this computer.

## HelloLink 0.6.1 — 2026-11-18

**Lighter: the strip asks for almost no memory while you play** (#175)

- The strip read the game's state ten times a second and made new tables, texts and names for
  every read, then threw them away: 133 KB a second in the test client (LuaJIT with the JIT off; 449 KB
  in Lua 5.5). It now keeps and reuses them: 5 to 7 KB a second there, and about a third less CPU
  time in that client.
- An object's bytes are not made again while its newest version was made from the same text by
  the same compressor (a question typed again is still a new version), and its chunks are kept
  while it is sent again and again.
- Nothing on the strip changes: a test holds every square's colour over thirty seconds of play
  against what 0.6.0 drew, and the Python reader reads the row as before.
- Not yet measured in the game.

## HelloLink 0.6.0 — 2026-11-16

**New: the character's looks, taken at a barber** (#168)

- When you sit in a barber's chair, and when you accept a new appearance there, HelloLink keeps
  your character's appearance choices (skin, face, hair and the rest) in its saved data,
  `HelloLinkDB.looks`. A program outside reads them after a logout or a `/reload`
  (`docs/STRIP.md`, section 11). The game gives these choices nowhere else.
- Nothing on the strip changes.
- Not yet seen in the game: nobody has sat in the chair with this version.

## HelloLink 0.5.1 — 2026-11-16

**Fixed: the trainer object's step** (#160)

- Once, most likely after a service was bought, the client gave a step past the end of the list it shows; object
  17 passed it on, and a reader would take it as an index. `step` is now `null` unless it is in
  `services`.

## HelloForever 0.18.3 — 2026-11-16

**Fixed: a subject taken back from mute shows its card at once** (#166)

- After `/hello assist unmute ammo` (or the window's Take back) the ammo or bags card came back
  only when the bags or the gear next changed, though its condition held all along. It now
  comes back at once; in a fight, when the fight ends.

## HelloForever 0.18.2 — 2026-11-16

**Fixed: no false skill maximum in the saved data** (#157)

- When the game cannot give a skill line in full, the skills in the snapshot keep their last
  good read, marked stale; a missing maximum was written as 0, and a line that failed was left
  out. A skill-up after such a moment is still found.

## HelloForever 0.18.1 — 2026-11-16

**Fixed: no false numbers in the saved data** (#154)

- When the game cannot give a bag's size or an item's count, the bags in the snapshot keep
  their last good read, marked stale; they had a count of 1 or an empty bag.
- When it cannot give your XP or level, that timeline tick is left out; it was written as 0,
  which the offline reports took as XP gained.

## HelloLink 0.5.0 — 2026-11-16

**New: the strip's settings window** (#152)

- `/hlink settings`, or the game's AddOns options (HelloLink): the strip on or off, its size
  (2, 3 or 4 pixels a square), its depth (auto, 2 or 4), how long a chunk stays (5 to 100
  hundredths of a second), and its place (from the left, from the top, or back to 0, 0),
  without typing. The `/hlink strip` commands stay.
- A change of place moves the strip: the reader looks for it again.

## HelloForever 0.18.0 — 2026-11-16

**New: a settings window** (#150)

- Every setting that could only be typed has a control: the panel (shown, locked, scale,
  position), the line after each fight, the baseline line, the combat log file, the fight
  log's size budget, and the assistant. Emptying the baseline and dropping fights over 30 or
  90 days ask for a second click.
- Open it from the panel's right-click menu (Settings), from the game's AddOns options, or
  with `/hello settings`. The commands stay.

## HelloForever 0.17.0 — 2026-11-15

**New: the assistant's `bags` card** (`docs/specs/115.md`, section 5, #148)

- With 2 bag slots or fewer free, the bar says so: `Bags: 2 free`; more urgent with none.
  The count is the game's own. In English or Cantonese.

## HelloForever 0.16.0 — 2026-11-15

**New: the assistant's `ammo` card** (`docs/specs/115.md`, section 5, #146)

- When your bags hold fewer than 200 of the ammunition you have on, the bar says how many are
  left: `Rough Arrow: 140 left`; more urgent under 50. In English or Cantonese.
- In a fight the count waits for the fight's end. When a bag slot cannot be read there is no
  card, rather than a count that is too low.

## HelloForever 0.15.0 — 2026-11-15

**New: the assistant's `gold` card** (`docs/specs/115.md`, section 5, #144)

- After each hour of play, the bar shows what the last hour brought against your usual hour:
  `This hour: 1 g 20 s, usual 2 g`, the median of up to 20 earlier hours. It needs 3 earlier
  hours, and hours played before this login give no card. In English or Cantonese.
- An hour of play is an hour in the game, and may span two logins. Time logged out does not
  count, except a logout shorter than 6 minutes, which counts as play. The money is net: what
  you spent counts against what you gained.
- A timeline tick whose money the client cannot give is skipped; it was written as 0.
- Read from the character's timeline, which HelloForever already keeps: saved data does not
  change.

## HelloLink 0.4.0 — 2026-11-15

**New: the strip carries the trainer window** (`docs/STRIP.md`, section 6, #141)

- Object 17 `trainer`: while a trainer window is open, the trainer's creature id, the
  profession it trains, the stage it teaches, the window's filter, and each service it lists
  (name, rank, state, required level and skill, cost). `null` while no trainer window is open.
- The window's filter decides what the client lists; HelloLink does not change it, and says
  which states are shown.
- Seventeen objects take turns on the row: an object is stale after 61.2 s (57.6 s before).
  Reinstall the reader (`tools/strip1.py`) with the addon.
- Read from the client's own trainer UI, not probed in the game; the game check follows
  (`plan/05-assistant-link.md`, section 14).

## HelloLink 0.3.0 — 2026-11-15

**New: the strip carries the character's gear, bags and bank** (`docs/STRIP.md`, section 6, #138)

- Object 14 `gear`: each equipped slot, with its item, enchant, random suffix and durability.
- Object 15 `bagslots`: the bags slot by slot (the keyring, the backpack, bags 1 to 4 and the
  reagent bag). A change in the ammunition's count alone sends nothing new.
- Object 16 `bank`: the bank's tabs, slot by slot, while the bank is open; `null` while it is
  closed.
- Object 10 `who` gains the character's `class` and `race`.
- Sixteen objects take turns on the row, so an object is stale after 57.6 s (46.8 s before).
  The reader (`tools/strip1.py`) knows the new objects; reinstall it with the addon.
- A read that fails, or a value the client keeps secret, makes the object unreadable (format
  255), never a part of it: a bank without the account's tabs, gear without an enchant, a
  character without a class. This holds now for the ammunition in object 4 too.
- Read from the client's own UI source and the item link's documented fields, not probed in
  the game; the game check follows (`plan/05-assistant-link.md`, section 13).

## HelloForever 0.14.0 — 2026-11-15

**New: the assistant's `target` card** (`docs/specs/115.md`, section 5, #136)

- Out of combat, target a creature you have fought at least 3 times at your level: the bar
  shows what those fights usually were. `Defias Thug: usual 15 s, taken 340, died 2 of 8`.
  Prio 2 when one of them was a death. In English or Cantonese.
- The card goes when the target goes, or is not a creature. It does not change in a fight;
  a target picked in a fight gets its card when the fight ends.
- Saved data does not change.

## HelloForever 0.13.1 and HelloLink 0.2.1 — 2026-11-15

- HelloLink: the live-state strip's state flags gain bit 8192, a chat input is open (#131), so a
  program that types into the game can refuse while one is open. The client's active chat edit
  box tells it (seen in the game); when the client cannot say, the whole state group is
  unknown. `docs/STRIP.md`, section 5.
- HelloForever: the assistant's window says what HelloLink says also while the assistant is
  off; it said `HelloLink is not loaded` (seen in the game check of 15 Nov 2026).
- The game check of the assistant's steps 1 and 2 is recorded in `plan/05-assistant-link.md`,
  sections 10 and 11.

## HelloForever 0.13.0 and HelloLink 0.2.0 — 2026-11-15

**New: cards from outside the game, and a question** (step 2 of `docs/specs/115.md`, #127)

- A program on your computer (the companion, step 3) can put cards on the assistant's bar:
  `tools/hellolink.py write <AddOns> --assist <json>` writes a set of cards into the slot
  files; HelloLink 0.2.0 checks the set strictly and takes it only for this UI session and
  when it was written a moment ago; HelloForever shows its cards beside its own. Every `|` of
  a text from outside is doubled, so it draws no colour, icon or link.
- `/hello ask <topic>`, or the topic's button in the assistant's window, asks the companion.
  The bar says `asked: session` until the answer comes, or `no answer: is the companion
  running?` after 30 s. The one topic is `session` (the companion is step 3).
- The window's state line: the slots left and when the last set came, or that the strip is
  off. The setting `Take cards from the companion` now does what it says.
- HelloLink looks at a slot also for the assistant, while the assistant is on: at the fixed
  times at any depth, when a rest starts, at a level up, and 3, 8 and 20 s after a question.
  Never in combat; with 20 slots left only after a question.
- The live-state strip gains object 13, `assist`: what the game took from the companion and
  the last question (`docs/STRIP.md`). With thirteen objects an object is stale after 46.8 s
  (it was 43.2 s). `null` while the assistant is off.
- The slot file says `slots`, and a write of a part keeps the others: a reader's request no
  longer replaces a text.
- Saved data does not change.

## HelloForever 0.12.0 — 2026-11-15

**New: the assistant** (step 1 of `docs/specs/115.md`, #125). Off by default.

- Turn it on in its window (`/hello assist`, the panel's right-click menu, the button in the
  fight window, or the game's settings page) or with `/hello assist on`.
- A bar under the XP panel shows one card at a time: a line of advice that says what it
  stands on. Hover for the detail, who made it and its age; right-click to send it away;
  left-click for the window.
- The first card, `fight`: after a fight against one enemy, this fight against the usual
  fight with that enemy at your level. `Defias Thug: 12 s, usual 15 s · taken 210, usual 340`.
  It stays 120 s or until the next fight.
- The window lists the cards and has a control for every setting: on or off, the language
  (English or Cantonese), cards from the companion, the muted subjects, and a sample card.
  The commands are a second way: `/hello assist on|off|list|test|lang <code>|mute <key>|unmute <key>|outside on|off`.
- Nothing on the bar changes in a fight. A rule that fails three times is off for the session,
  and the fight is saved as before.
- Saved data: `settings.assist`, `assistOutside`, `assistLang`, `assistMuted`, and
  `characters[key].assist` (how often each card was shown and sent away) (`docs/SCHEMA.md`).
  Fight records do not change.

## HelloForever 0.11.0 and HelloLink — 2026-11-15

**New: the fight baseline on the live-state strip** (step 3 of the fight baseline, #109)

- HelloLink's strip carries object 12, `baseline`: after a counted fight, this fight's
  length, damage per second, damage taken and death against the usual fight with that enemy
  at your level, for a program on your computer (`docs/STRIP.md`, section 6). A later
  revision of that fight sends it again. `null` before the first counted fight after a login
  or reload, and after `/hello baseline reset`.
- HelloForever 0.11.0 hands the numbers to HelloLink in a plain table that is not saved.
  Without HelloForever the object is `null` and the strip runs as before.
- For a reader: with twelve objects an object is stale after 43.2 s without a whole copy (it
  was 39.6 s). Nothing else in the format changed.
- Saved data does not change.

## HelloForever 0.10.0 — 2026-11-15

**New: after a fight, how it went against the usual fight** (step 2 of the fight baseline, #104)

- Type `/hello baseline on`. After a fight against one enemy, one chat line compares this
  fight with the earlier fights against that enemy at your level:
  `Defias Thug (lvl 14): 12 s, usual 15 s · 38 dps, usual 31 · taken 210, usual 340 (8 fights)`.
- The usual value is the median of up to 10 earlier fights. A number gets its usual value
  only when at least 3 earlier fights know it. Before that the line says
  `first fights, 2 so far`. A death adds `DIED (usual: 0 of 8 died)`.
- No line for a fight against two or more enemies, or for a later revision of a fight.
- `/hello baseline off` turns the line off (off is the default). `/hello baseline reset`
  forgets the kept fights; fights that started before the reset are not kept again.
- Saved data: the setting `settings.baseline`, and `baselineResetAt` after a reset
  (`docs/SCHEMA.md`). Fight records do not change.

## HelloForever 0.9.0 — 2026-11-14

**New: the addon keeps the usual fights against each enemy** (step 1 of a fight baseline, #99)

- After a fight against one enemy, the addon keeps its length, damage per second, damage
  taken and death under that enemy and your level at the pull. It keeps the last 10 fights
  of each enemy and level, for at most 200 of them. Fights against two or more enemies, and
  fights where your level changed in the pull, are not kept.
- Nothing is shown yet. The next release compares a fight with the usual one, in one chat
  line that you turn on (`docs/specs/93.md`).
- Saved data: `characters[key].baseline` (`docs/SCHEMA.md`, "Fight baseline"). Fight records
  do not change.

## HelloLink: the live-state strip grows — 2026-11-14

**New on the strip: where the guide's arrow points, and the rested XP** (format 1, objects 7 and 8)

- Object 7, `waypoint`: the map and place that the arrow of RestedXP Guides points at, with
  the step's number and text, or `null`. Object 8, `rest`: the rested XP. `docs/STRIP.md`, section 6.
- For a reader: there are more objects now, so an object is stale after 28.8 s without a
  whole copy (it was 21.6 s), and after 32.4 s since object 9. A reader with the old time may call an object stale too early
  when many objects are large. Nothing else in the format changed.
- Object 7 also names the guide (`guide`). Object 9, `route` (#64): the journey that Shortest
  Path Forever has planned, as its public interface gives it: the goal, the time left and
  the legs (what to do, by what means, how many seconds). A leg has no place. With nine
  objects an object is stale after 32.4 s.
- Object 10, `who` (#68): the character's name and realm, so that a reader can tell which
  character's saved files belong to the one in the game. With ten objects an object is
  stale after 36 s.
- Object 11, `steps` (#74): the three steps of the guide after the current one, each with
  its number, text and place. With eleven objects an object is stale after 39.6 s.
- Object 12, `baseline` (#109): see HelloForever 0.11.0 above. With twelve objects an object
  is stale after 43.2 s.
- A guide text over its limit (object 7: 600 bytes; object 11: 400 bytes a step) is cut and
  ends with `…` (#78). It was `null` before. The cut is not inside a character, a texture
  code or a colour code.
- Object 2, `target`, has two more keys (#82): `id`, the creature's id, and `reaction`, the
  target's reaction to the player (1 to 3 hostile, 4 neutral, 5 to 8 friendly).
- Removed (#45): format 0, the text strip that `/hlink send` drew, and its reader
  (`hellolink_strip.py read`); `/hlink reloadtest`; the probes `squares`, `secrets`, `bars`,
  `curves` and `probe --rate`. `/hlink send` gives the question to the strip (object 1) only.
  `/hlink probe depth` stays.
- Object 3, `place`, says whether the player is in an instance, and which (#91):
  `instance`, `instanceType`, `instanceMap`, `instanceName`.
- The fast block's state flags say indoors (512), swimming (1024) and flying (2048) (#101).
  The client gives no height: `UnitPosition`'s z was 0 on 15 Nov 2026.
- The reader streams only (#103): it waits 15 s for a capture's first frame (4.5 to 10 s
  were seen under load) and tries a failed stream again after 2 to 30 s, saying `waiting`;
  it no longer falls back to `screencapture` while it has a capture program.
- The addon's version stays 0.1.0: `Strip.lua` and `HelloLink.lua` changed, no file was
  added or removed.
- The reader (#80): `waiting` is its first event, said at the start; `--remember <file>`
  keeps the row's place for the next start.

## HelloForever 0.8.1 — 2026-11-12

**Removed: the reload when AFK** (`/hello afkreload`, new in 0.8.0)

- Seen in the game on 12 Nov 2026: Forever refuses `ReloadUI` when it is not called from a
  key press or a click ("Interface action failed because of an AddOn"). The feature
  printed its warning and then nothing happened. It is gone; `/hello afkreload` now says so.
- Your data is still written at `/reload`, logout and exit, as before 0.8.0.
- The setting `afkReload` and the key `afkReloadAt` are no longer read or written. A file
  that has them keeps them; they mean nothing.

## HelloForever 0.8.0 — 2026-11-12

**New: save the data when you go AFK** (`/hello afkreload on|off`, off by default)

- The client writes the addon's data to disk only at `/reload`, logout and exit. An addon
  cannot write a file, and `/hello snap` only changes memory. So data collected before a
  long AFK stayed in the game until you came back.
- With the setting on, the addon reloads the UI once when you go AFK: after a 5 s warning in
  chat (move and it is cancelled), never in combat, and at most once in 10 minutes.
- Not yet seen in the game: that this client fires `PLAYER_FLAGS_CHANGED` for AFK and lets an
  addon reload without a key press. If either is not so, nothing happens and nothing breaks
  (`plan/01-in-game-verification.md`, section 9).

## HelloForever 0.7.1 — 2026-11-12

**Fix: fights were filed again at every login**

- The client announces a meter reset when it starts and still lists the fights of the last
  session, with the same ids. The addon threw its "already read" markers away on that
  reset, so it read all of them again and stored each as a new fight with an estimated
  start time. Seen in real data: about 30 copies at each login, and at least 98 copies
  among 724 collected fight files. The fault is in 0.5.0 and 0.6.0 as well.
- The markers are now kept across a reset (and across a restart of the session numbering)
  and marked as having left the list. A session that is listed afterwards is read and
  compared: the same content stores nothing, a session that grew is a new revision, other
  content is another fight under its own key. A marker whose session never returns is
  forgotten after an hour, as before.
- "The same content" is now proven, not assumed: the marker keeps a fingerprint of the whole
  meter content (everything but the rates, in any row order). Another fight on the same id with the same
  name, length and totals is stored under its own key. A marker written before 0.7.1 has no
  fingerprint, so **the first login after the update files the last session once more**;
  after that, never again.
- A reset also lets a session that had stopped changing be read again, and a marker whose
  session is gone expires after the hour by a timer, not only at the next read.
- Copies already stored are not removed. The offline pipeline's report counts a fight once.

## HelloForever 0.7.0 — 2026-11-12

**What a pull cost and used** (`record.pull`, new on every fight)

The damage meter gives totals only. Each fight record now also has:

- **Before and after:** XP, level, health, mana and pet health when combat started and
  when it ended. XP per fight and the cost of a fight no longer need a guess.
- **Target:** the name, level, classification and creature type of the target when combat
  started.
- **Cast counts:** per spell, for the player and for the pet, from
  `UNIT_SPELLCAST_SUCCEEDED`. A cast that landed up to 3 seconds before combat counts as the
  opener (`lead`). At most 40 different spells a pull; the rest are counted in `castsDropped`.
- **Spell names** (`record.spellNames`): id to name for the casts and for the player's
  damage and damage-taken rows, so a report needs no spell database.

A value the client keeps secret is left out, never guessed. The in-combat handler only
writes into a table. A different fight found on a reused session id gets the latest pull's
block marked `approx`, never the earlier fight's. Additive: `schemaVersion` stays 6.

Only run against the mock client. `plan/01-in-game-verification.md` lists what the game
must confirm (are health, mana and the target's level readable at the two combat events;
has the kill's XP arrived by then; does Auto Shot fire the cast event).

## HelloForever 0.6.0 — 2026-11-11

**Version alignment**

- TOC, `VERSION_FALLBACK`, README and docs all report **0.6.0** (the v0.5.0
  fallback could previously lag the TOC, so a metadata miss stamped `0.4.0`
  while the game showed `0.5.0`).
- Every export (SavedVariables root, character snapshot, fight record, gap
  record) carries `addonVersion`, `sourceRevision`, `schemaVersion` (6),
  `gameBuild` (the build string from `GetBuildInfo`) and `client`
  `{ version, build, date, toc }`.
- A per-install `installId` (8 hex chars) is generated once per SavedVariables
  file so later fight IDs can be unique across machines.

See [`docs/SCHEMA.md`](docs/SCHEMA.md).

**Fight IDs**

- New keys: `hf1-<installId>-<unixStart>-<sessionId>-<seq>` (PCRE
  `^hf1-[0-9a-f]{8}-\d+-\d+-\d+$`). Unique across two machines via `installId`.
- `seq` is always present so uniqueness is not an optional suffix on
  `{unix}-{sid}` (the form the wow-data importer previously rejected).
- Existing `{unix}-{sid}` and `{unix}-{sid}-{n}` keys are never rewritten;
  `ns.ParseFightKey` accepts all three. Combined importer PCRE is in SCHEMA.md.

**Freshness and quests**

- Each snapshot section has its own `observedAt` + `status` (`ok` /
  `unavailable` / `stale`). Money/gear patches no longer make talents or
  quests look fresh.
- Quest log states: `accepted`, `in_progress`, `ready`, `failed`, `completed`
  (history), `abandoned`, `unknown`. `C_QuestLog.GetInfo` has no `isComplete`
  on Forever; that missing field is no longer treated as false.
- Bags (backpack + equipped bags, occupied slots only) as their own section.

**Hunter pet**

- Permanent hunter pet: name, family, level, abilities with ranks, Growl
  autocast, happiness, training points, XP. Temporary summons (`UnitExists`
  without `HasPetUI`) are stored as `kind = "temporary"`, not mixed with the
  stable pet. Missing API values are `"unknown"`, never guessed. Classic-era
  APIs only (`HasPetUI`, `GetPetHappiness`, `GetPetTrainingPoints`,
  `GetPetActionInfo`, `HasPetSpells` / `C_SpellBook.HasPetSpells`).

**Fight context, professions, Matty Hunter**

- Each fight references pre-pull gear/talent/pet hashes (`contextBlobs`), not
  a full copy. Context ids are an O(1) copy at combat start (no snapshot APIs).
- Profession events: skill-ups, OOC gathering/fishing/craft casts and the
  following loot/tradeskill line.
- Read-only observe of Matty7500Hunter `lastDecision` / scores when the
  global exists. MH is never modified. If it is not loaded or not readable,
  the fight record says why.

**Self-test, smaller saves, release packaging**

- `/hello selftest` lists the client events the addon asked for that this
  client does not know or has not fired yet, the APIs it did not find, and the
  snapshot sections that could not be read. The result is also saved
  (`HelloForeverDB.selftest`). Run it after playing a few minutes on a new
  client build.
- Smaller SavedVariables: fight records no longer repeat the client table
  (`gameBuild` stays; the rest is on the root), and skill rows keep `id` and
  `cat` instead of the whole 16-field API table (`_raw`).
- `tools/package.py` checks that the TOC version, `VERSION_FALLBACK`,
  `SOURCE_REVISION` and this changelog agree, runs the tests and builds a zip
  with SHA-256 sums.
- `plan/` lists what still needs the game client or more GitHub access:
  in-game verification, the CI workflow, release tags, the Matty Hunter contract.

**Review fixes before release**

- Quests: `abandoned` is recorded only when the client says the quest was not
  turned in, and an entry goes away again if the quest returns to the log or
  its completed flag arrives late. Finished objectives are counted instead of
  summing kill counts, so `10/10` plus an unfinished objective is no longer
  `ready`. The turned-in history (thousands of ids) is copied on a full
  snapshot or when a quest leaves the log, not on every `QUEST_LOG_UPDATE`;
  `completedTotal` shows when the list was capped (cap raised to 4000).
- Fight context is stamped per session, so a fight read late (chain pull,
  secret values, `/reload`) keeps the gear / talents / pet it was pulled with.
  Talent changes now refresh the talents hash between snapshots.
- Profession casts match skill names exactly. A substring match filed class
  spells such as Arcane Shot under the `Arcane` skill line.
- Matty Hunter is read with `rawget` under `pcall`: its metamethods never run
  and a surprise in its tables cannot break the combat-start handler. The
  "not installed" stamp on each fight is two fields instead of a paragraph.
- `installId` no longer reseeds the RNG other addons share, and no longer
  needs `math.randomseed` to exist.
- Freshness: a section that was never read has no `observedAt`; logout and
  time-played values carried over from an earlier read are `stale`, not `ok`.
- Skill-up chat lines parse through the client's `SKILL_RANK_UP` format, and
  the same rank is not logged twice.
- Bags refresh on `BAG_UPDATE_DELAYED` where the client has it.
- A later revision of a fight keeps the start its key was made with. After
  the session list had been empty for a moment, 0.5.0 re-estimated the start,
  so the key and the record disagreed.
- A repeatable quest (never flagged completed by the client) handed in this
  session is recognised from `QUEST_TURNED_IN` and not listed as abandoned.
- A session the meter announces just before `PLAYER_REGEN_DISABLED` gets that
  pull's Matty Hunter sample, and a different fight found on a recycled session
  id gets the latest pull's context (marked `approx`) instead of inheriting the
  earlier fight's.

## HelloForever 0.5.0 — 2026-11-09

**New**

- XP panel redesign: XP bar with rested overlay, XP/hour, time to level, last fight;
  gold/hour at the level cap; tooltip with session totals; lock, scale, hide; right-click menu.
- Fight history window (`/hello ui`): newest 50 fights with a per-fight breakdown.
- Session counters (XP, gold, fights, best fight, deaths) and a level-up log (`/hello levels`).
- Optional one-line chat announcement per fight (`/hello announce on`).
- `/hello budget <MB>`, `/hello purge <days>` (inside the 7-day keep window it asks for
  `force`), `/hello fights <n>`, `/hello help`.
- Addon compartment entry and addon-list icon.

**Fixed**

- Equipment, money and zone changes arriving within 10 s of the previous one were
  dropped; a second gear swap could stay out of the snapshot until relog.
- A fight reusing a session id (same name) could overwrite or be skipped as the earlier
  fight; it now gets its own record when the player's own totals went down. A session
  that merely got shorter is treated as a correction of the same fight.
- A session list that was empty for a moment made every fight look new when it came back.
- After a relog that restarted numbering at the same id, a fight against the same mob
  could be skipped or stored over the previous login's record.
- A re-read in which one meter type failed replaced the good record with the error.
- Fight data that arrived after the instant post-combat read was never picked up
  unless the session also got longer.
- A secret death-recap flag threw instead of waiting; an unexpected reader error stalled
  the queue until the next fight.
- Level-capped characters (XP 0 / 0) were treated as a logout wipe: no snapshots or
  timeline entries.
- Snapshot work could run in combat and store blanked (secret) stats.
- Combat-log mode `off` no longer switches off logging started elsewhere at every login.
- Timeline trim could leave delta entries with no keyframe before them.
- `fightTrack.done` and the trimmed-day receipts grew without bound.

**Cheaper**

- Per-value secret checks no longer go through `pcall`; the character key and addon
  version are resolved once instead of on every access; fight-log size is tracked
  incrementally; repeated in-combat meter events for the same session return immediately.
- The panel only ticks while shown and only rewrites text that changed.
- Fight records are deflated with the size-optimised level.

SavedVariables stay compatible with 0.4.0 (additive fields only).

## HelloForever 0.4.0 — 2026-11-09

- Lossless fight log from `C_DamageMeter` + `C_DeathRecap`.
- Instant post-combat read; chain-pull / gap handling; compressed day buckets.
- Slash: `/hello fights [read]`, `/hello export`.

## HelloForever 0.3.0

- First fights module (per-fight summaries from `C_DamageMeter`).

## HelloForever 0.2.3

- Stamp `addonVersion` + client build into DB and snapshots.

## HelloForever 0.2.2

- Forever Camelot talent / trait-tree collector.

## HelloForever 0.2.1

- Multi-branch collectors, `/hello debug`, live money/gear patches.

## HelloForever 0.2.0

- Character snapshot + delta timeline + combatlog setting.

## HelloForever 0.1.0

- `/hello` + XP/hour learning stub.

## HelloAim

- Proposal only (`HelloAim/PLAN.md`). Not implemented.
- Plan revision 2: reviewed against the 1.60.1 UI source; open decisions, in-game
  checks and the Matty7500Hunter contract checklist added.
- Plan revision 3: Matty7500Hunter v.41 source read locally. MH already glows the
  action-bar button to press, so the plan now starts with a trial of MH alone
  (phase v0.0, no code); MH contract filled in; follow log proposed for HelloForever.
- Plan revision 4: MH is now v.42 and has run on this client; the phase v0.0 trial
  is under way. The MH names HelloForever 0.6.0 reads are confirmed in the MH source
  (`docs/SCHEMA.md`); the in-game confirmation is in `plan/04-matty-hunter-contract.md`.
