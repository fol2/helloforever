# HelloForever export schema

Canonical contract for the offline pipeline (`fol2/wow-data`) and for this
addon. **schemaVersion 6** ships with addon **0.6.0**.

Client: WoW Forever 1.60.1 / TOC 16001. Fight-log *encoding* is still
`fightLog.v = 4` (`FL_VERSION`: JSON → Deflate → Base64). `schemaVersion` is
the *data* envelope and field meanings.

This repository is public: examples use fake names (`FakeHunter` / `TestRealm`)
only.

---

## Character key

`HelloForeverDB.characters` is keyed `<name>-<realm>`: `UnitName("player")`, a hyphen and
`GetRealmName()`. Since 20 Nov 2026 this client gives `""` for the realm. From 0.18.4 the key
then keeps the one realm already saved for that name; with no saved realm, or more than one, the
key is `<name>-`. 0.18.3 and earlier wrote `<name>-` from 20 Nov 2026, so one character can have a
`<name>-` record (20 to 22 Nov 2026) beside its `<name>-<realm>` record. The two are not merged:
an importer joins them by name. A snapshot's `realm` is the client's answer (`""`).

- `<name>-Unknown` (a realm not read yet) does not count as a saved realm.
- At the first load of 0.18.4, the `<name>-` record's `fightTrack` (the read state of the
  client's fight list) moves to the `<name>-<realm>` record, once. So the fights the client still
  lists are not filed again. The `<name>-` record then has no `fightTrack`.
- After that move, a fight the client still lists can get a new revision (a longer fight, a re-read):
  it goes to the `<name>-<realm>` record, while its earlier revision stays in the `<name>-` record.
  Its context id can then name a blob of the `<name>-` record. So, once at the upgrade, one fight
  key can be in both records: join them, take the higher `rev`, and look up a context id in both.
- The key has no family name. Two characters with one first name on one realm share a key, as
  they did before 20 Nov 2026. Neither the key nor a join by name can tell them apart.
  From 0.19.0 a record holds its character's GUID (below), and that tells them apart.

From 0.19.0 (`docs/specs/276.md`, step 2):

```text
characters[key].guid    = "Player-<server id>-<hex>"  -- UnitGUID("player"): the character's identity
characters[key].guidBy  = "new" | "name" | "split"   -- how the guid came: made for it; claimed by name; split off
characters[key].split   = true                       -- the Name- record 0.18.4 split off; never written again
HelloForeverDB.guids[<name>][<guid>] = true            -- the GUIDs this install saw with each first name
```

- A key is `<name>-<realm>` (as before) or, for a character whose name key another record
  holds, the GUID itself. Take a record's `guid` as the character, not its key; a record with no
  `guid` (not logged in since 0.19.0) stays grouped by name.
- `guidBy = "name"` is a claim without proof: an importer that needs proof checks the record's
  fights one by one (the source with `isLocalPlayer` has this `sourceGUID`). A `"split"` record
  has no fight of its own behind its `guid`.
- A fight's `char` is the key of the record that stored it.

---

## Export envelope (every snapshot, fight, gap, and the SV root)

Required fields, set by `ns.ExportMeta`:

| Field | Type | Source |
|-------|------|--------|
| `addonVersion` | string | TOC `## Version` (fallback `ns.VERSION_FALLBACK`, must equal the TOC at release) |
| `sourceRevision` | string | `ns.SOURCE_REVISION` — constant bumped at each release (may equal `addonVersion`) |
| `schemaVersion` | number | `ns.SCHEMA_VERSION` — **6** for this document |
| `gameBuild` | string | `select(2, GetBuildInfo())` (the client build, e.g. `"70862"`) |
| `client` | table | `{ version, build, date, toc }` from `GetBuildInfo` (all four returns). On the SV root and on snapshots only: a fight or gap record keeps `gameBuild` and leaves the rest to the root |
| `installId` | string | 8 lowercase hex chars, unique per SavedVariables file / machine |

`HelloForeverDB` carries the same envelope at the root so a pipeline that only
reads the file header still sees the version.

`HelloForeverDB.selftest` is the result of the last `/hello selftest`:
`{ t, missingEvents, silentEvents, missingApis, sections, mh, fights }` (which
client events and APIs the addon did not find, and the status of each snapshot
section at that moment). Absent until the command has been run.

`HelloForeverDB.settings.combatLog` (`"on"`, `"off"` or `"auto"`; default `"on"` from 0.20.0, `"off"` before): the client's
combat log file at login. `settings.combatLogOnce` (boolean, 0.20.0): a stored value was switched to
`"on"` once (#354). Settings only; a reader needs nothing from them.

`HelloForeverDB.settings.baseline` (boolean, 0.10.0, default `false`): `/hello baseline
on|off`, the chat line after a counted fight ("Fight baseline", below). A setting only; a
reader needs nothing from it.

The assistant's settings (0.12.0, `docs/specs/115.md`, section 9), settings only:
`settings.assist` (boolean, default `false`), `settings.assistOutside` (boolean, default
`true`), `settings.assistLang` (`"en"` or `"yue"`, default `"en"`), `settings.assistMuted`
(a table of card keys, each `true`: subjects kept away for good).

`HelloForeverDB.characters[key].assist` (0.12.0, optional): for each card key (`fight`, or
`out:<id>` for a card from outside), `{ shown, away, t }`: how often a card of that key was
shown on the bar and sent away, and the last time either changed (Unix seconds). At most 50
keys: a new key removes the key with the oldest `t`. Cards themselves are not saved.

`HelloForeverDB.settings.afkReload` (boolean) and `HelloForeverDB.afkReloadAt` (number,
Unix seconds) were written by 0.8.0 only, for a reload when AFK that the client refused.
From 0.8.1 the addon neither reads nor writes them; a file may still have them. A reader
ignores both.

Pattern for `installId`: `^[0-9a-f]{8}$`.

---

## schemaVersion history

| schemaVersion | Addon | Notes |
|---------------|-------|--------|
| (none / implicit 4–5) | 0.4.0–0.5.0 | `addonVersion` + `client` on snapshots; fight key `{unix}-{sid}` optionally `-{n}` |
| **6** | **0.6.0** | Envelope above on every export. Fight ID format below. Per-section freshness. Quest states. Hunter pet. Fight context hashes. Profession events. MH observe. |

| 6 (additive) | 0.7.0 | Optional `pull` and `spellNames` on fight records (below). No other change; a 0.6.0 record is still valid. |
| 6 (additive) | 0.9.0 | Optional `characters[key].baseline` and `baselineResetAt` ("Fight baseline", below). Fight records do not change. |
| 6 (additive) | 0.10.0 | `/hello baseline reset` writes `baselineResetAt`. New setting `settings.baseline` (boolean). Nothing else changes. |
| 6 (additive) | 0.12.0 | The assistant's settings and `characters[key].assist` (above). Nothing else changes. |
| 6 (additive) | 0.23.9 | Optional `characters[key].fightStrip`, the strip outbox's counts ("The strip's outbox and its counts", below). Fight records do not change. |
| 6 (additive) | 0.24.0 | Optional `sheet`, `sheetAt`, `sheetLate`, `auras`, `aurasAt`, `aurasLate` and `pending` in a fight's `context`, and context blobs of kind `sheet` and `auras`, whose `data` is a string ("The sheet and the auras before the pull", below). Nothing else changes. |

Importers **must** branch on `schemaVersion` (and still accept records that
only have `addonVersion`, as 0.5.0 files do).

---

## Fight ID

Field: `key` on each fight / gap record (also `fightLog.index` keys and
`fightSummary[].key`).

### Current format (`schemaVersion` ≥ 6, all newly written keys)

```
hf1-<installId>-<unixStart>-<sessionId>-<seq>
```

| Part | Meaning |
|------|---------|
| `hf1` | Format version. Not a suffix on the old two-part id. |
| `installId` | 8 lowercase hex chars from `HelloForeverDB.installId` (one random id per SavedVariables file, so two Macs / two WTF folders never collide) |
| `unixStart` | Fight start, unix seconds (`record.start`) |
| `sessionId` | `C_DamageMeter` session id (`record.sid`) |
| `seq` | Collision counter, **always present**, starting at `1`. A second fight that would share the other three fields gets `2`, `3`, … |

**PCRE (new keys only):**

```
^hf1-[0-9a-f]{8}-\d+-\d+-\d+$
```

Examples (fake data):

```
hf1-a1b2c3d4-1794211200-1-1
hf1-a1b2c3d4-1794211200-1-2
```

`seq` is a required fifth field, not an optional dash-suffix on
`{unix}-{sid}`. That old suffix form (`1794211200-1-2`) is what the
wow-data importer previously rejected.

Addon constant: `ns.FIGHT_KEY_PCRE` is the combined importer pattern below.

### Legacy keys (already stored by 0.4.0 / 0.5.0 — never rewritten)

```
<unixStart>-<sessionId>          e.g. 1794211200-1
<unixStart>-<sessionId>-<n>      e.g. 1794211200-1-2   (old collision suffix)
```

**PCRE (legacy only):**

```
^\d+-\d+(?:-\d+)?$
```

### Combined importer pattern (accept both)

```
^(?:hf1-[0-9a-f]{8}-\d+-\d+-\d+|\d+-\d+(?:-\d+)?)$
```

Lua: `ns.ParseFightKey(key)` returns:

```text
{ format = "hf1"|"legacy"|"legacy_suffix",
  installId? = "<8 hex>",   -- hf1 only
  start = number, sid = number, seq = number }
```

or `nil` if the string is not a fight id.

Gap records use the same `hf1-…` generator (`uniqueKey`). A record's `rev`
is a revision of the **same** key (same fight grown / corrected), not a new
id. A recycled session id that is a different fight gets a new key
(`rekeyOf` names the one it did not overwrite), still in `hf1-…` form. So does one that may be: the
same damage, seen in a pull after the numbering restarted (0.24.2), or an id
announced again with more in it and no proof that the session went on (0.24.5).

Lua 5.1 does not have a CSPRNG; `installId` is a 32-bit hash of `time()`,
`GetTime()`, the profiler clock, two `math.random` draws and the address of a
fresh table. The shared RNG is never reseeded. Collision across independent
installs is the 32-bit birthday bound (about 2^16 installs for a 50% chance;
two Macs are fine).

A SavedVariables file that is synchronised between machines carries its
`installId` with it: the id names the file, not the hardware. Fights still
cannot collide, because the key also holds the start second and session id.

### Integrity rules for importers

- A stored record carries its own `key`; it must equal the key it is filed
  under in `fightLog.days[day].keys`. A mismatch means the two lists are out of
  step: do not export that record under either name.
- `sid` inside the key equals `record.sid`.
- `start` inside the key is the start the fight was **first** stored with.
  From 0.6.0 every revision of a key keeps that start. 0.4.0 / 0.5.0 could
  re-estimate it on a later revision (the session left the client's list for a
  moment, came back unchanged, then grew), so `record.start` of a `rev > 1`
  record from those versions may differ from the key. That is the same fight:
  importers must store it as the newer revision, not refuse it.
- Blob prefixes are `d1:` (Base64 of raw Deflate of JSON) and `j1:` (JSON
  text). Anything else is not a fight blob of this fight-log version.

---

## Snapshot freshness

Each section has `snapshot.freshness.<name> = { observedAt, status }`.
`status` is `ok` | `unavailable` | `stale`. `observedAt` is unix seconds of
the last **successful** read of that section. Patching gold does not bump
gear / quests / talents / pet.

- `ok`: read just now.
- `stale`: the value is carried over from an earlier read; `observedAt` is
  that earlier time (for a section carried over from a pre-0.6.0 snapshot, the
  old snapshot's `t`).
- `unavailable`: the client has no API for it, or it was never read. A section
  that was never read has **no** `observedAt`.

From 0.24.1 a value the client withholds (nil, failed or secret) never replaces a good
one: the whole section keeps its last read and is `stale`. In `stats` this is a value that
the last read has and whose getter the client still has. The same holds for:

- `gear`: no slot with an item.
- `talents`: no config, points spent or node, a node with no rank, or ranks that do not
  add up to the points spent. A respec to 0 points is a good read.
- `professions`: no skill line.
- `reputation`: no faction row (headers only), or a row that is not a header and lacks
  its name, standing or values. While the player keeps every header closed, the client
  lists headers only and the section stays `stale`.
- `quests`: the first empty log after a log with two quests or more that the client does
  not call turned in ("Quests", below), and a log with no count, or with a count and no
  line that can be read.

Before, these were saved as `ok`, with the value absent or the list empty. A `level` or
`gold` that was never read had a time and said `stale`; now it is `unavailable`.

| Section | Snapshot fields | Notes |
|---------|-----------------|--------|
| `level` | `level`, `xp`, `xpMax`, `rested` | |
| `gold` | `money` | `PLAYER_MONEY` → `PatchMoney` |
| `gear` | `equipped` | slot name → item link. One slot with no link cannot be told from an empty slot |
| `bags` | `bags` | occupied slots `{ bag, slot, id, count, link }`; bags 0–NUM_BAG_SLOTS; not bank. Refreshed on `BAG_UPDATE_DELAYED` (`BAG_UPDATE` where that event does not exist) |
| `stats` | `stats` | |
| `talents` | `talents` | re-read on `TRAIT_CONFIG_UPDATED` / `PLAYER_TALENT_UPDATE` / `CHARACTER_POINTS_CHANGED` as well as on full snapshots. A tab's `points` is absent when it was not read (0.24.1; 0 before) |
| `professions` | `skills` | rows `{ name, rank, max, id?, cat? }`: `id` is the skill line id and `cat` its category id where the client gives them (they tell a profession from a class or weapon line). 0.5.0 rows carried the whole API table as `_raw`; it is no longer stored |
| `reputation` | `reputations` | |
| `quests` | `quests` | object, see below (was an array in 0.5.0) |
| `pet` | `pet` | hunter pet; `unavailable` until collected |
| `zone` | `zone`, `subzone` | |
| `timePlayed` | `timePlayed` | `ok` only once `TIME_PLAYED_MSG` has arrived this session; values kept from the previous snapshot are `stale` |

`snapshot.t` is the last write to **any** section (UI / logout). Importers
must use `freshness.*.observedAt`, not `t`, to decide if a section is current.

---

## Quests (`schemaVersion` 6)

`C_QuestLog.GetInfo` on Forever 1.60.1 **does not include `isComplete`**
(warcraft.wiki.gg). v0.5.0 treated the missing field as `complete = false`.
v0.6.0 never guesses that.

```text
quests = {
  log = {
    { id, title, level, state, objectives = { { text, type, finished, have?, need? } } },
    ...
  },
  completed = { questID, ... } | nil,   -- turned-in history, ascending; nil = no history API
  completedTotal = number | nil,        -- ids the client reported; > #completed when capped (4000)
  abandoned = { { id, title, observedAt }, ... },  -- cap 40, put back when the log has a quest
}
```

`have` / `need` come from `numFulfilled` / `numRequired`, or from the `3/8` in
the objective text when the API gives no counts.

The 0.5.0 shape, which importers still meet in older files, is a plain array
of `{ questID, title, level, complete }`. On Forever `complete` was always
`false` there (the missing `isComplete` field), so a 0.5.0 `complete = false`
says nothing: the quest is in the log, state `unknown`.

`state` (string):

| Value | Meaning | How it is decided |
|-------|---------|-------------------|
| `accepted` | In the log, no objective progress | objectives exist, none finished and none moved; or `isComplete == false` |
| `in_progress` | In the log, some progress | an objective is finished or has `have > 0`, but not all are finished |
| `ready` | In the log, ready to turn in | `IsQuestComplete` / `C_QuestLog.IsComplete` true, or `GetQuestLogTitle` isComplete `1`, or all objectives finished |
| `failed` | In the log, failed | `C_QuestLog.IsFailed` true (0.24.1, where the client has it), or isComplete `-1` |
| `completed` | Turned in (history, not in log) | `C_QuestLog.IsQuestFlaggedCompleted` / `GetAllCompletedQuestIDs` / `GetQuestsCompleted` |
| `abandoned` | Was in the log at the last read, is not now, and the client says it was **not** turned in | `questWatch` diff + `IsQuestFlaggedCompleted` / history list |
| `unknown` | In the log but complete flag and objectives are missing | **not guessed** |

Objectives are counted as finished / not finished. Kill counts are never
summed across objectives (`10/10` boars plus an unfinished "speak with X" is
`in_progress`, not `ready`).

`abandoned` rules:

- An entry is written only when the client answers "not completed" for that
  quest id. A quest with no id, or a client with no history API, is left out
  rather than guessed.
- An entry is removed again when the quest is back in the log or later shows
  up as turned in (the completed flag can arrive after the quest has left the
  log). The list therefore means "left the log without a turn-in and has not
  come back", newest last.
- An empty log (0.24.1). When two quests or more are gone, not turned in, and none is
  left, the first such read is not taken: the log may not have loaded. A later empty read
  is, and the addon makes one itself after 10 s. An empty log never cuts the list to 40,
  so the list can be longer until the log has a quest again. If the log was only slow to
  load, its quests leave the list at the next read and no older entry is lost.

- A repeatable quest is never flagged completed by the client. A quest id seen
  in `QUEST_TURNED_IN` counts as turned in until the quest is in the log again,
  so handing one in is not recorded as an abandon, and abandoning it on a later
  run still is. (If that event does not exist on the client, a
  repeatable turn-in is still listed as abandoned.)

The turned-in history is copied on a full snapshot and whenever a quest leaves
the log, not on every `QUEST_LOG_UPDATE`.

`GetQuestsCompleted` is Classic-era (1.13.2). Forever documents
`C_QuestLog.GetAllCompletedQuestIDs` and `C_QuestLog.IsQuestFlaggedCompleted`.
`C_QuestLog.IsComplete` is **not** listed for Forever; `IsQuestComplete` is
Classic-era. Both are tried; if neither exists, progress comes from
`GetQuestLogLeaderBoard` / `C_QuestLog.GetQuestObjectives`.

---

## Hunter pet

`snapshot.pet`. Only Classic-era APIs (and Forever's documented replacements
of those APIs: `C_SpellBook.HasPetSpells` for `HasPetSpells`).
**Not used:** `C_PetJournal`, `C_StableInfo` (not Classic-era).

```text
pet = {
  kind = "hunter" | "temporary" | "minion" | "none",
  name, family, familyId, level,          -- or "unknown"
  happiness, happinessDamagePct, loyaltyRate,  -- GetPetHappiness; or "unknown"
  training = { total, spent } | "unknown",     -- GetPetTrainingPoints
  xp = { curr, next } | "unknown",             -- GetPetExperience
  hasUI, isHunterPet,                          -- HasPetUI
  abilities = { { name, rank, spellID, autocast, slot, sub? } },
  icon,
}
```

| `kind` | Rule (not guessed) |
|--------|-------------------|
| `hunter` | `HasPetUI()` second return is true (permanent hunter pet) |
| `minion` | pet UI present, not a hunter pet (e.g. warlock) |
| `temporary` | `UnitExists("pet")` and no pet UI (e.g. Summon Hawk) |
| `none` | no pet |
| section `unavailable` | `HasPetUI` and `UnitExists` both missing |

`rank` and `autocast` are `"unknown"` when the spellbook / `GetPetActionInfo`
does not provide them. Growl autocast comes from `GetPetActionInfo` (Forever
+ Classic).

---

## Fight context (pre-pull gear / talents / pet)

Fights do **not** copy full gear. They store hashes captured at
`PLAYER_REGEN_DISABLED` (table copies of ids only; no snapshot APIs in combat):

```text
record.context = { gear = "g-<8 hex>", talents = "t-<8 hex>", pet = "p-<8 hex>", approx? }
characters[key].contextBlobs[id] = { kind, t, data }   -- cap 200 of each kind, LRU (0.24.3; before: gear, talents, pet 40 together)
characters[key].contextIds = { gear, talents, pet }    -- latest
characters[key].fightTrack.sessions[sid].ctx / .mh     -- the stamp of a session not read yet
```

`data` is the compact snapshot (equipped slots, purchased talent nodes, pet
summary). Two fights with the same gear share one blob. If a blob was trimmed,
the fight still has the hash. A hash is 32-bit djb2 with a `g-` / `t-` / `p-`
prefix: an identifier, not a checksum to trust across characters.

The stamp is kept per session, taken when the session is first seen (the pull
that starts it). A fight that is read late (a chain pull, a read blocked by
secret values, a `/reload` before the read) therefore still carries the
context it was pulled with, not the latest one.

A session the meter announces just before `PLAYER_REGEN_DISABLED` (within two
seconds) takes the hashes of that moment and the MH sample of the pull that
follows. A session that had been open for longer is not that pull's: its MH
sample is taken when it is read and marked `approx`.

`context.approx = true` (and `mh.approx = true`) in two cases only:

- the addon never saw the session start (a catch-up read): the hashes and the
  MH sample are those at read time;
- the record is a different fight found on a recycled session id that the
  client never announced (`rekeyOf` is set and `startApprox` is true): it gets
  the stamp of the latest pull, which is most likely its own.

### The sheet and the auras before the pull (0.24.0, optional)

```text
record.context.sheet  = "s-<8 hex>",  .sheetAt = <unix s>,  .sheetLate?  = true
record.context.auras  = "a-<8 hex>",  .aurasAt = <unix s>,  .aurasLate?  = true
record.context.pending? = true
characters[key].contextBlobs[id] = { kind = "sheet" | "auras", t, data = "<JSON text>" }
```

Both are read out of combat only: at a change, at most about once a second, and 2 s after each fight. The fight names the
newest read before it, and only then is that state saved.

- `sheetAt`, `aurasAt`: the second of the read. The state's age at the pull is `record.start - sheetAt`. A state that did not
  change keeps its id, and the time is that of its newest read.
- `pending`: a change event came after that read (a fight that starts within the wait), the read after the last fight had not
  come yet (a chain pull), or the newest aura read failed. The pull can then differ from the state. Absent: no change was seen
  after the read.
- `sheetLate`, `aurasLate`: the read is from after this record's own `start` (the add-on had no read before it, or never saw the
  fight start). It is not the pre-pull state. A fight found on a reused session id has the latest pull's state, and its flags
  go by its own estimated `start`.
- A key is absent when nothing could be read. Absent means not known.
- The strip's copy of a record (object 30) goes without all of these keys where they alone would make it too large
  (`docs/specs/449.md` section 3 A, Size). The saved record has them.

**`data` of a sheet** is the text of the strip's object 34 without `at` and `ms` (`docs/specs/489.md` section 2 has each field;
line breaks here for reading only):

```json
{"secret":[],
 "player":{"stat":[[21,26,5,0],[95,118,23,0],[60,75,15,0],[40,44,4,0],[45,50,5,0]],
  "ap":[300,40,-5],"rap":[400,30,0],"crit":1250,"rcrit":1421,"hit":300,"dodge":512,"parry":0,"block":0,"armor":[900,1000]},
 "pet":{"level":40,"stat":[[10,12,2,0],[50,60,10,0],[30,36,6,0],[40,48,8,0],[50,60,10,0]],"ap":[150,20,0],"armor":[1200,1300]}}
```

A `null` is a value that could not be read; its path is in `secret` when the client kept it secret. `"pet":null`: no pet, unless
`"pet"` is in `secret` (the client kept secret whether there is one). A failing call gives `null` with no mark, as in object 34.

**`data` of the auras**, for each unit the first 40 helpful and the first 40 harmful together, sorted by spell id. An aura past
the 40th of its filter is left out with no mark, as in the strip's object 26:

```json
{"secret":[],"player":[[13165,0,"player",[20]],[19506,0,"party",[50,50]]],"pet":[[19506,0,"party",[50,50]]]}
```

Each aura is `[spell id, stacks, source, points]`. `stacks` is the client's own number (0 for an aura that does not stack).
`source`: `"player"`, `"pet"`, `"party"` (a party or raid member, or a pet of one), or `null` (another unit, or not known).
`points`: the aura's values to one decimal, `[]` when it has none, `null` when not readable. No duration is saved. `"pet":null`:
no pet, or not known when `secret` is `["pet"]`.

**The id** is the prefix and the 32-bit djb2 of `data`. So a reader that holds object 34 can compute a sheet's id from the
object's text without `"at":…,"ms":…,`, and find a strip record's sheet without the saved file.

**Caps**: 200 sheets and 200 aura states a character, each kind on its own, the least recently pulled with first out. They
evict no gear, talents or pet blob. A record whose blob is gone keeps the id: the reader's `builds.jsonl` may have it
(`docs/FIGHTS.md`); else treat the state as not known.

---

## Pull stats (0.7.0, optional)

What the damage meter does not have. One block per pull: `PLAYER_REGEN_DISABLED` to
`PLAYER_REGEN_ENABLED`.

```text
record.pull = {
  t0, t1,                     -- unix seconds of the two combat events (t1 absent if combat never ended while loaded)
  start = { xp, xpMax, level, hp, hpMax, mp, mpMax, petHp, petHpMax },
  stop  = { same fields },
  target = { name, level, classification, creatureType },   -- the target when combat started; absent without one
  casts    = { ["<spellID>"] = count },   -- the player's UNIT_SPELLCAST_SUCCEEDED, per spell
  petCasts = { ["<spellID>"] = count },   -- the pet's
  lead,                       -- how many of `casts` landed in the 3 s before combat started (the opener)
  nSpells,                    -- different spells counted (player and pet together, at most 40)
  castsDropped,               -- casts of further spells, not counted per spell
  approx,                     -- true: not this fight's own pull, see below
}
record.spellNames = { ["<spellID>"] = "name" }   -- casts, and the player's DamageDone / DamageTaken rows; at most 60
```

Rules for readers:

- **Every field is optional.** A value the client keeps secret, or an API it does not have,
  leaves its field out. Absent means unknown, never zero. `casts` and `petCasts` are absent
  when nothing was counted.
- **XP of a fight** is `stop.xp - start.xp` when `stop.level == start.level`; across a
  level-up it is `(start.xpMax - start.xp) + stop.xp`. Quest XP handed in during combat is in
  it too.
- **`mp` is the unit's primary power** (`UnitPower`): mana for a hunter on this client.
- **One pull, several fights.** Sessions that start in the same pull share the block, so two
  fight records can carry the same `pull`. Sum it once per `t0`.
- **One fight, several pulls.** A session that goes on across a short break keeps the block
  of the pull it started in.
- **A fight in a group** can start before the player's own combat: another player began it. From 0.24.5 its `pull` is the player's
  first pull in it, so `pull.t0` can be many seconds after `start`. Before, it had no block. When the next pull
  started before the fight could be read, the block is the first of the two pulls, with `approx = true`.
- **`approx = true`**: the block is the best guess. Either the record is a different fight found on a reused session id that the
  client never announced (`rekeyOf` is set, and the block is the latest pull's), or it is the group fight above.
- **No block at all**: the session was outside the player's own combat (a fight nearby), the addon never
  saw it start (a catch-up read after login), or the record was written by 0.6.0 or earlier. From 0.24.2
  a session that the client never announced, read as the pull ends, has that pull's block; its start stays
  an estimate (`startApprox`). Before, it had none.
- **No `casts`** in a block: no cast of the player succeeded in that pull (a ride through enemies).
- **No `stop` or `t1`**: before 0.24.2 the first revision was often read just before the end of combat was
  stamped. From 0.24.2 the read waits for it, at most 3 s; without `t1`, the end never came.
- **The same fight twice**: before 0.24.2 a fight that the client announced or listed again after its read
  (a heal after the fight, a login) could be filed under a second key. The two have the same damage. Before 0.24.5
  a fight in a group that went on over the player's next pull could be too: the two have one `sid`, and the later one
  holds all the damage of the first. Use the later one; its `start` and `pull` are those of its last part.
- Cast counts are successful casts, not hits: a miss still counts, and a channel counts once.

---

## Fight baseline (0.9.0, optional)

The last fights against one enemy at one player level, kept by the addon for advice in the
game (`docs/specs/93.md`). Built from the fight records; a reader that has the records needs
nothing from it.

```text
characters[key].baselineResetAt = <unix seconds of the last /hello baseline reset; absent until one>
characters[key].baseline = {
  ["<creatureId>:<level>"] = {
    name = "<enemy name>",     -- from the record's EnemyDamageTaken row (else the session name)
    t = <unix seconds>,        -- the start of the key's latest fight
    fights = {                 -- at most 10, oldest start first
      { key, dur, dps, taken, died },
    },
  },
}
```

- **Which fights count.** A fight record (not a gap) with exactly one row in
  `types.EnemyDamageTaken.combatSources`, and that row has a `sourceCreatureID` above 0.
  `pull.start.level` is a number, `pull.approx` is not set, and the level did not change:
  `pull.stop.level` equals it, or, with no stop level, the record's `lvl` equals it.
- **The key** is `<creatureId>:<pull.start.level>`. The record's `lvl` is never the key's
  level.
- **Fields of a stored fight.** `key` is the fight's key (`fightSummary[].key`). Each number
  is absent (`nil`) when it is not known, never 0:
  - `dur`: the record's `dur`, when above 0;
  - `dps`: the player's `DamageDone` `totalAmount` (0 or more) divided by `dur`;
  - `taken`: the player's `DamageTaken` `totalAmount` (0 or more); absent when the player has
    no row;
  - `died`: present when `types.Deaths` has a `combatSources` list: `true` when the player's
    row has a `deathRecapID` other than 0, `false` when it is 0 or there is no row. Absent
    when the type is missing or was not read (`{err = ...}`, `{none = true}`).
- **Revisions.** A fight is in the table at most once, as its last revision says. A revision
  replaces the stored fight, removes it when it no longer counts, or puts it in when it
  counts. A fight that started before `baselineResetAt` is not put in.
- **Reset** (0.10.0). `/hello baseline reset` sets `baseline` to an empty table and
  `baselineResetAt` to the time of the command (Unix seconds, compared with the start in a
  fight's key).
- **Limits.** A key keeps the 10 fights that started last; an older fight is not kept. A key
  with no fight is removed. At most 200 keys: a new key removes the key with the oldest `t`.
- **Size.** A full table (200 keys of 10 fights, every number known) is about 330 KB in the
  SavedVariables file and about 700 KB in the client's Lua memory (measured in the harness,
  `tests/fights_harness_more.lua`, section 16i).

---

## Profession events

Appended to `characters[key].events` (existing cap 500):

| `kind` | When | Fields |
|--------|------|--------|
| `skill_up` | `CHAT_MSG_SKILL` or `SKILL_LINES_CHANGED` rank diff (the same rank is logged once) | `skill`, `rank`, `from?` (or `raw` if the chat line matched neither the client's `SKILL_RANK_UP` format nor the English text) |
| `profession_cast` | `UNIT_SPELLCAST_SUCCEEDED` by the player, **out of combat**, whose spell name **equals** a skill line the character has (`Fishing`, `Mining`, `Skinning`) or is one of `Herb Gathering` → `Herbalism`, `Smelting` → `Mining`, `Disenchant` → `Enchanting`, `Pick Lock` → `Lockpicking` | `skill`, `spellID`, `spell` |
| `profession_loot` | `CHAT_MSG_LOOT` / `CHAT_MSG_TRADESKILLS` within 3 s of a profession cast, **out of combat**, the player's own line: the whole line is one of the client's own texts (`LOOT_ITEM_SELF` and its kin) with an item link in the item's place (0.24.1). A line that cannot be told is not recorded. Before, another player's line could be taken | `skill`, `item`, `spellID` |

In-combat `UNIT_SPELLCAST_SUCCEEDED` / loot are ignored (Auto Shot would
otherwise flood). Spell names are matched exactly, never as substrings: the
skill list also holds class lines (`Arcane`, `Fire`, `Beast Mastery`), and a
substring match would log every `Arcane Shot`. Crafts whose spell is named
after the item made are not recognised as profession casts.

---

## Auction-house depth (0.21.0, #368)

At the SV root, not per character: the auction house belongs to the realm. Only the newest
complete scan is kept, so the key does not grow.

```lua
HelloForeverDB.auctionAsked = 1795900042 -- GetServerTime() of the last request (the 15 min gate)
HelloForeverDB.auction = {
  v = 1,                 -- this layout
  asked = 1795900042,    -- GetServerTime() of the request
  at = 1795900051,       -- GetServerTime() when the whole list had been read
  npc = 8719,            -- the auctioneer's creature id, from UnitGUID("npc") at the open (nil if unknown)
  faction = "Alliance",  -- UnitFactionGroup("player")
  realm = "TestRealm",   -- GetRealmName(); "" on this client at the time of the save (29 Nov 2026)
  listings = 30812,      -- listings in the list
  bidOnly = 12,          -- listings with no buyout: in no level and not in the units
  skipped = 0,           -- listings with a secret or missing item id, count or buyout
  done = true,
  items = { [2589] = "45,100,25;120:10;150:1;200:3;250:2", ... },
}
```

`items[itemID]` is one string: `units,min,unitsAtMin` and then up to four `;price:units` levels,
in rising price. `units` counts every unit with a buyout, the levels past the fifth included.
A price is copper a unit: the listing's buyout divided by its count, rounded down (the house
sells part of a listing). Items are keyed by item id only: two items with one id (gear with
another suffix or item level) share an entry.

When: at `AUCTION_HOUSE_SHOW`, one `C_AuctionHouse.ReplicateItems` request when no browse result
has come for 10 s, 20 s after the open at the soonest and 150 s at the latest, and 15 min after
the last request at the soonest. The 150 s limit is the first request's: from 0.23.5 a second request can follow
30 s after it (`retried` below): with scan fast off its timer is set for as late as 180 s after the open, and it can
run later. A visit with no request, or one that ends while the list is read, leaves the stored scan as it is. A house with no listings saves a complete scan with
`listings = 0` and no items. HelloForever reads the list on the first
`REPLICATE_ITEM_LIST_UPDATE` after its own request, 2,000 listings a frame. With `settings.scanFast` true (0.23.2, `/hello scan fast on`; 0.23.3: when not set, true while HelloTrade's `strip scan on`, `HelloTradeDB.settings.scan`), the request goes 2 s after the open with no wait for the browse to stop, and the list is read for 200 ms of the client's CPU clock (`debugprofilestop`) a frame, looked at every 500 listings (0.23.4; 0.23.2 read 10,000 listings a frame, as 0.23.4 does when the client gives no `debugprofilestop`); the 15-minute gate is the same. Each listing is read straight: its count, buyout and item id, with one `pcall` a frame (0.23.4).

### Each visit's steps (0.21.1, #424)

The last 8 visits, oldest first, so a missing scan says which step failed. All times are
`GetServerTime()` (`time()` when the client gives none); a step that did not happen has no key.

```lua
HelloForeverDB.auctionVisits = {
  { opened = 1795900000, asked = 1795900062, lists = 2, listed = 1795900069, read = 1795900070, n = 30812,
    saved = 1795900074, closed = 1795900180 },
  { opened = 1795900600, skip = "gate", closed = 1795900660 },
}
```

- `skip`: why there was no request: `"gate"` (15 min after the last request are not over) or `"busy"`
  (no 10 quiet seconds of browse results within 150 s of the open).
- `lists`: the `REPLICATE_ITEM_LIST_UPDATE` events in the visit, before the request too.
- `listed`: the first of those events HelloForever saw after the request. No `listed`: it saw no list event after
  its request.
- `read`, `n`: when the read began and the list's count then.
- `ms`, `frames` (0.23.4): written only when a complete scan is saved. `frames`: the frames the read took. `ms`: the
  sum of each frame's read time in ms (`debugprofilestop`: HelloForever's read and the client's calls in it); none
  when the client gives no `debugprofilestop` (then scan fast reads 10,000 listings a frame).
- `saved`: the scan's `at`. `closed`: `AUCTION_HOUSE_CLOSED`. `ended` (0.21.2): the visit ended by a reload or a
  logout with the house open (`PLAYER_LOGOUT`). A visit with neither ended before 0.21.2 could record it.
- `throttle` (0.21.2): after the request, the counts of the client's `AUCTION_HOUSE_THROTTLED_*` events by kind:
  `sent` (`MESSAGE_SENT`), `queued`, `dropped`, `response` (`MESSAGE_RESPONSE_RECEIVED`), `ready` (`SYSTEM_READY`); a
  kind that did not come has no key.
- `retried` (0.23.5): the time the second request's call returned without raising (whether the server took it is
  not known), sent when no list event had come 30 s after the first and the
  house was still open; once a visit. `asked` keeps the first request's time; the 15-minute gate
  (`HelloForeverDB.auctionAsked`) counts from the second. No `retried`: a list came in time, the house closed, a reload or logout ended the visit, or the
  client refused the call. `listed` and `throttle` do not tell which request they answer.
- `errors` (0.21.2): each `AUCTION_HOUSE_SHOW_ERROR` of the visit, before the request too, at most 5:
  `{ at = <server time>, n = <the error's number> }`.
- `nEnd` (0.21.2): the count `GetNumReplicateItems()` returned when the visit ended. 0.21.2 to 0.23.5 kept it only
  for a request that was never read; from 0.23.6 every visit keeps it. It does not tell which request filled the list.
- `nSave` (0.23.6): the count `GetNumReplicateItems()` returned at the save. A count that grows from `n` to `nSave` or
  `nEnd` shows only that the list had more listings later, not which ones.
- `probe`, `probeEnd` (0.23.6): only with a probe item: `settings.scanProbe` (`/hello scan probe ITEM|off`, an item
  id; `off` stores `false`). 0.23.7 only: when it was nil, the build's default item 279938 (`ns.PROBE_DEFAULT`,
  never written into the settings); 0.23.8 removed the default, so nil makes no pass. One
  pass over the whole list: `probe`'s record is made at the save and its first frame is read the frame after;
  `probeEnd` starts at the close of a visit with a request (not at a reload or logout) and reads its first frame at
  once. Each pass reads as many listings a frame as the scan's read. Read only: no request, and the saved scan does
  not change.

  ```lua
  probeEnd = { item = 279938, n = 401396, at = 1796680205, done = 1796680206, found = 2, lists = 3,
    rows = { { count = 17, buyout = ..., owner = "...", timeLeft = 4, hasAllInfo = true }, ... } }
  ```

  - `item`: the probe item. `n`: the list's count at the pass's start. `at`: the start's time.
  - `done`: the time the pass read the whole list. `cut` instead: the listing it reached when it ended early: the
    list's count changed, a newer pass started (a close before the save's pass read its first frame gives that pass
    `cut` 0), a new visit opened, or the client's auction API was gone. Neither: the visit ended by a reload or
    logout during the pass.
  - `lists`: the `REPLICATE_ITEM_LIST_UPDATE` events during the pass. They do not end it (live, a visit sees
    thousands), but the client may have changed listings under it: a lot missing from such a pass is not proof that
    the list lacks it.
  - `found`: the item's listings in the pass. `rows`: the first 20 of them, each with `count`, `buyout`, `owner`
    (`ownerFullName`, else `owner`), `timeLeft` (`GetReplicateItemTimeLeft`, when the client has it) and
    `hasAllInfo`; a value that is secret or missing has no key. A listing past the 20th, or one whose read raised, is
    not in `rows`.
  - `raised`: the listings whose read raised; they are passed over.
- A saved value that is not a list of visits (a gap, or a value that is not a table) starts again empty.

HelloForever 0.23.10 also wrote `HelloForeverDB.auctionLinks`, the record of a one-time probe (#778). 0.23.11 removes it at the
load. What it found: `plan/01`, section 41.

---

## The realm's calendar (0.22.0, #466)

At the SV root: the calendar belongs to the realm. Each read replaces the block, so the key does not grow.

```lua
HelloForeverDB.calendar = {
  v = 1,                       -- this layout
  at = 1797300000,             -- GetServerTime() of the read
  today = "2026-12-15 10:05",  -- C_DateAndTime.GetCurrentCalendarTime() just before `at`: realm time
  days = 60,                   -- today and the next 60 days were read
  skipped = 0,                 -- events with a missing, secret or locked field (their type unknown, or a kept one's id, title or time)
  hidden = {},                 -- the player's calendar filters that hide kept events, when off: e.g. { "calendarShowDarkmoon" }
  events = {
    { id = 141, title = "Feast of Winter Veil", type = "HOLIDAY",
      starts = "2026-12-16 10:00", ends = "2027-01-02 06:00" },
    { id = 479, title = "Darkmoon Faire", key = "CALENDAR_EVENTNAME_DARKMOON", type = "HOLIDAY",
      starts = "2027-02-07 00:01", ends = "2027-02-13 23:59" },
    ...
  },
}
```

`title` is the name the calendar shows: a custom title as the client gives it; else the client gives a global string's
key, which is kept in `key` (the same in every language), and `title` is that string (the key itself when the client
has no such string).

`starts` and `ends` are realm time (as the calendar shows them), not UTC. `today` (the realm's clock, to the minute)
and `at` are read one after the other before the walk. `at` is `GetServerTime()`, or the computer's `time()` when that
cannot be read: so the realm's offset from UTC, `today` minus `at`, holds to within a minute plus the error of that
clock (the computer's own error when `time()` was used).

`type` is the calendar's `calendarType`: only `HOLIDAY` and `SYSTEM` are kept; player, guild and community events
(they name other players) and raid lockouts never are. An event that runs over several days is kept once (its id and
start), in the order of its first day in the window; one that began before today is kept when it still shows on a day
of the window.

The day reads leave out what the player's calendar filters hide (`calendarShowHolidays`, `calendarShowDarkmoon`,
`calendarShowWeeklyHolidays`, `calendarShowBattlegrounds`; `Blizzard_Calendar`'s filter list). Each one that is not on
when the block is read is named in `hidden`: a block with `hidden` not empty may lack those events. HelloForever never
changes a filter.

When: `C_Calendar.OpenCalendar()` at the first `PLAYER_ENTERING_WORLD` of a session; the read at each
`CALENDAR_UPDATE_EVENT_LIST`, at most once in 10 s (the first of a burst at once, the rest in one read 10 s after it).
The month the calendar shows is never moved: the reads take a month offset from it. When a month, a day's count or one
of its events cannot be read (an error, or a secret or locked value), the previous block stays: a part read is never
saved.

## Each merchant's whole list (0.23.0, #478)

At the SV root, by the vendor's creature id: a vendor's list belongs to the realm and the vendor. Each whole read
replaces that vendor's block; other vendors stay.
HelloForever 0.23.1 also keeps its last whole read in memory, never saved (`HelloForeverLive.merchant`, with its visit and a read id); HelloLink 0.23.1 sends it live as the strip's object 29 while that visit is open (`docs/STRIP.md`, section 6; #481); the reference reader serves the last one at `GET /merchant`. The saved data still gets every read.

```lua
HelloForeverDB.merchants = {
  v = 1,                         -- this layout
  npcs = {
    [12777] = {                  -- the creature id from UnitGUID("npc")
      at = 1797300000,           -- GetServerTime() of the read
      realm = "",                -- GetRealmName(): "" on this client since 20 Nov 2026 ("Character key")
      faction = "Alliance",      -- UnitFactionGroup("player")
      class = "HUNTER",          -- the player's class file name, select(2, UnitClass("player"))
      name = "Captain Dirgehammer", -- UnitName("npc"), for people only
      filter = 2,                -- GetMerchantFilter() at the read; nil when the client has none
      count = 4,                 -- GetMerchantNumItems(): the rows below, every page
      items = {                  -- in the client's order
        { id = 2901, price = 81, stack = 1, stock = -1 },
        { id = 220822, price = 0, stack = 1, stock = -1,
          costs = { { currency = 1901, count = 2000 }, { item = 20558, count = 30 } } },
        { id = 220900, price = 0, stack = 1, stock = -1, costs = { { name = "Old Coin", count = 5 } } },
        { id = 4470, price = 38, stack = 5, stock = 3 },
      },
    },
  },
}
```

This block is what `tests/merchant_test.lua` saves at its first read (`at` aside); a reader may use it as a fixture.

Each row: `id`, the item id from `GetMerchantItemLink(i)`; `price`, copper, from `C_MerchantFrame.GetItemInfo(i)`
(0 when the item costs no gold); `stack`, the number of items one purchase gives (`stackCount`); `stock`, how many
the vendor has (`numAvailable`, -1 for no limit). `costs` (absent when there are none) holds the other costs, from
`GetMerchantItemCostInfo(i)` and `GetMerchantItemCostItem(i, j)`, each with `count` and one of: `item` (an item id,
from an item link), `currency` (a currency id, from a currency link), or `name` (the cost's text, when the client
gives no link).

`realm` is the client's answer, as in a snapshot: `""` while this client gives no realm name; the trading app
knows its own realm.

A row with an extended cost (`hasExtendedCost`) is whole only with every cost: the client's cost count, and that many
occupied cost slots (up to `MAX_ITEM_COST`, 3; a slot is occupied when it has a texture, as the merchant frame
shows it: an empty slot, which the client may give a quantity of 0, is skipped). A cost whose
value, link or name is secret makes the read a part read: a secret link never falls back to `name`.

`filter` is the player's merchant filter, the client's `LE_LOOT_FILTER_*` value: 1 all (`LE_LOOT_FILTER_ALL`), 2 the
player's class (`LE_LOOT_FILTER_CLASS`), 3 to 6 a specialisation, 7 bind on equip. With any filter but all, the
client lists only what it shows: `items` is whole for that filter and that `class`, not for the vendor. HelloForever
never changes the filter.

When: at `MERCHANT_SHOW`, and again at each `MERCHANT_UPDATE` and `GET_ITEM_INFO_RECEIVED` while the window is open,
at most once a second within a visit (the first at once, the rest in one read a second after it; a new visit is read
at once, whatever the last one left waiting). A read is saved only when every
row is whole: when a row's info, link, number or cost is missing, fails or is secret, the previous block stays. A
window with no creature id (a player's or an object's) is not saved. Read only: nothing is bought.

## The strip's outbox and its counts (0.23.9, #449)

From 0.23.9 HelloForever also hands each record it stores (a fight or a gap) to an outbox, for HelloLink to send on
the strip as object 30 (`docs/specs/449.md`, `docs/plans/449.md`). The record in `fightLog` does not change. The
outbox is a plain global table, never saved: `HelloForeverOutbox`. One entry a key, in the order of its first store:

```lua
HelloForeverOutbox = {
  { key = "hf1-7f3a9c21-1797260000-12-1", rev = 2,  -- rev nil for a gap record (it has none)
    data = "d1:...",                                -- the blob as `fightLog` stores it: "d1:" or "j1:"
    storedAt = 1797260031, nextAt = 1797260031,     -- time() of the store; HelloLink moves nextAt
    sends = 0 },                                    -- HelloLink counts its sends
  counts = <characters[key].fightStrip>,            -- the same table as the saved counts below
}
```

- Only a higher `rev` (none counts as 1) replaces the entry of its key, in place: `data`, `rev`, `storedAt` and
  `nextAt` new, `sends` 0. An equal or a lower `rev` changes nothing.
- A record stored as a Lua table (no JSON encoder in the client) is not put; it is counted in `table`.
- At most 300 entries. Past that, the oldest entry (by `storedAt`) that has been sent at least once leaves; if none
  has, the oldest leaves and is counted in `left`.
- `/hello fights test big` puts a test record of at least 4,010 deflated bytes (`test = "big"`, a padding field
  `pad`, its own key with session id 0, `rev` 1). It goes to the outbox only, never to `fightLog`.

Saved, per character:

```lua
characters[key].fightStrip = {
  left = 0,       -- entries that left the full outbox unsent
  table = 0,      -- records stored as a Lua table: never put
  tooLarge = 0,   -- HelloLink: records too large for object 30 (format 254)
  bad = 0,        -- HelloLink: records whose bytes failed to decode (format 255)
  stored = {      -- this session's puts, oldest first: cleared at each login, the newest 2,000 kept
    { key = "hf1-7f3a9c21-1797260000-12-1", rev = 2, storedAt = 1797260031 },
  },
}
```

The counts add up over sessions. `stored` is for the live check of `docs/specs/449.md` section 5: after a `/reload`,
each `(key, rev, storedAt)` in it should have its line in the reader's `--fights` files. `/hello fights test` prints
the counts.

## Matty Hunter (MH) observe

HelloForever **never writes** to Matty7500Hunter / MHP-Hunter-Helper.

At combat start (and on catch-up read) it samples, if present:

- Addon loaded: `Matty7500Hunter`, `MHP-Hunter-Helper`, `Matty7500HunterClassic`, `Matty7500HunterForever`
- Globals: `Matty7500Hunter`, `MHPHunterHelper`, `MHP_Hunter_Helper` — **reads** `lastDecision` / `lastScores` / `scores` with `rawget` (so MH's metamethods never run) when they are tables of strings (clipped to 200 bytes on a character boundary), finite numbers and booleans (max 20 keys, two levels). Secret values are skipped. **Does not call** MH functions.
- SV globals: `Matty7500HunterDB`, `MHPHunterHelperDB`, `Matty7500Hunter_lastDecision`

```text
record.mh = {
  status = "ok" | "unknown" | "unavailable",
  observedAt, addon?, version?, global?, decision?, scores?, sv?, note?, approx?
}
```

If MH is not installed, the record is just `{ status = "unavailable",
observedAt }`: it is stored on every fight, so it carries no note. That status
means none of the addon names above was loaded and none of the globals or
SavedVariables tables existed. The addon's source is All Rights Reserved;
it was read (not copied) in the installed copy, v.41 and v.42. It confirms the
addon name `Matty7500Hunter`, the global `Matty7500Hunter` and its plain field
`lastDecision` (fields in HelloAim/PLAN.md, "MH contract"). MH has no
`lastScores` or `scores`, so `scores` is always absent, and `Matty7500HunterDB`
holds no decision, so `sv` only says the table exists. The other names above
match nothing in MH. **Seen in the game** (saved data of 12 Nov 2026, 0.6.0 and
0.7.0, MH v.42): 63 fights carry `status = "ok"` with `version = "v.42"`; the
three that were pulled under 0.6.0 have `decision.key = "SERPENT_STING"` and no
`approx`, the catch-up reads have `IDLE` and `approx = true`. The keys kept in
`decision` were `baseState`, `key`, `phase`, `profile`, `reason`, `state` on all
of them; the three pulled fights also had `list`, and one also `flags` and
`outOfRange`. Not checked: whether the key was the hint MH showed on screen at
the pull, the two `/hello` commands, and that MH is never written to
(plan/04-matty-hunter-contract.md). If MH is loaded but exposes no readable table,
or the read fails, `status = "unknown"` with a `note` and HelloForever does
not guess scores. `approx = true` marks a sample taken when the fight was
read rather than at the pull.
