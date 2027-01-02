# HelloForever version history

Precise per-version account derived from the shipped sources (and the tagged
commits in this repository). Client target throughout: **WoW Forever**
build **1.60.1** / TOC **16001**. SavedVariables file: `HelloForever.lua`
(`## SavedVariables: HelloForeverDB`).

## Forever platform limits (all versions)

These are client facts, not HelloForever bugs:

- Addons **never** receive `COMBAT_LOG_EVENT_UNFILTERED` on Forever.
- Many combat-related API values are **secret** while in combat
  (`issecretvalue` / `issecrettable`); readable after combat / restriction lift.
- Details on Forever only skins Blizzard's `C_DamageMeter` UI; its own
  `addSegment` path is disabled (`do return end`), so Details' saved segments
  are empty shells. HelloForever therefore reads `C_DamageMeter` directly
  from v0.3.0 onward.

---

## v0.1.0 — learning stub

**What it does**

- Slash `/hello`: prints player level and zone.
- Small draggable XP/hour frame; session XP tracking on `PLAYER_XP_UPDATE`.
- Resets the XP session counter from the frame / reset path.
- Persists frame position in `HelloForeverDB.pos`.

**Events:** `ADDON_LOADED`, `PLAYER_LOGIN`, `PLAYER_XP_UPDATE`.

**SavedVariables schema:** `{ pos = { point, relativePoint, x, y } }` (plus
runtime XP session state held in memory).

**Limitations**

- No character snapshot, no timeline, no fight data, no combat-log helpers.
- Teaching / UI experiment only.

**Why next version:** Need offline analysis of character state over time, not
just an on-screen XP counter.

---

## v0.2.0 — snapshot + timeline + combatlog toggle

**What it does**

- Keeps the XP/hour UI.
- Per-character store under `HelloForeverDB.characters["Name-Realm"]`.
- Full **snapshot** collectors: stats (incl. `UnitArmor`), equipped gear,
  talents, skills, reputations, quests, money, XP, zone, time played.
- **Timeline** with idle dedupe + delta encoding + periodic keyframes
  (fields: zone, subzone, level, xp, money; cap 2000 entries).
- Settings: `HelloForeverDB.settings.combatLog = "off"|"on"|"auto"` with
  `/hello combatlog …`.
- Slash: `/hello`, `/hello snap`, `/hello reset`, `/hello combatlog …`.

**Events added:** `PLAYER_ENTERING_WORLD`, `PLAYER_LOGOUT`, `PLAYER_LEVEL_UP`,
`ZONE_CHANGED_NEW_AREA`, `TIME_PLAYED_MSG`.

**SavedVariables schema (additions)**

```text
HelloForeverDB = {
  pos, settings = { combatLog },
  characters = {
    ["Name-Realm"] = {
      snapshot = { t, reason, name, realm, class, level, xp, xpMax, money,
                   zone, subzone, stats, equipped, talents, skills,
                   reputations, quests, timePlayed, ... },
      timeline = { {t,last,n,k?,zone?,subzone?,level?,xp?,money?}, ... },
      _tlCount, ...
    }
  }
}
```

**Limitations / known issues**

- Talent collector still assumed classic `GetTalentInfo` / tabs — weak on Forever.
- No `/hello debug` to see which API branch ran.
- No money/equipment live patches (only full snaps / timeline ticks).
- Bag contents are **not** snapshotted (equipped slots only).
- Armour via `UnitArmor` may read **0** on some characters / timings
  (**partially observed; root cause unverified**).
- `/combatlog` behaviour on Forever is **unverified** (no evidence this host
  wrote `WoWCombatLog.txt` during development).

**Why next version:** Need richer collectors, live money/gear patches, and a
debug surface for which Forever APIs actually return data.

---

## v0.2.1 — richer collectors + `/hello debug` + live patches

**What it does (delta from 0.2.0)**

- Multi-branch collectors with `lastApiUsed` tracing (talents / skills /
  reputations / quests try modern `C_*` APIs then classic fallbacks).
- `/hello debug` prints `_apiUsed` so a screenshot shows which branch worked.
- `PLAYER_MONEY` / `PLAYER_EQUIPMENT_CHANGED` → throttled `PatchMoney` /
  `PatchEquipped` without a full snapshot.
- Snapshot validity guard: money==0 AND xp==0 AND xpMax==0 treated as
  invalid (logout wipe / not-yet-ready reads).
- Logout touch + refresh of live fields.

**Events added:** `PLAYER_MONEY`, `PLAYER_EQUIPMENT_CHANGED`.

**Limitations**

- Forever still has **no** classic talent tabs; Branch A (`C_Traits`) was
  incomplete until 0.2.2.
- Same armour / bags / combatlog caveats as 0.2.0.

**Why next version:** Talent snapshots on Forever were empty / wrong without
the Camelot trait-tree walk.

---

## v0.2.2 — Forever Camelot talent / trait tree

**What it does (delta from 0.2.1)**

- Rewrote `collectTalents` for Forever:
  - Config via `C_SpecializationInfo.GetCombatConfigIDForSpecGroup`,
  - Tree / groups via `C_Traits` (`Enum.TraitConfigType.CamelotCombat`),
  - Compact snapshot: tabs (trait groups) + purchased nodes only.
- Kept classic `GetTalentTabInfo` path as Branch B for other flavours.

**Limitations**

- Still no stamp of which addon build produced a SavedVariables file.
- Fight damage still unavailable (Details empty; no CLEU).

**Why next version:** The addon should write its **own version** (and client
build) into the save so offline review does not need a debug screenshot.

---

## v0.2.3 — `addonVersion` + client build stamps

**What it does (delta from 0.2.2)**

- `getAddonVersion()` from TOC metadata (fallback string).
- `getClientInfo()` from `GetBuildInfo` → `{ version, build, date, toc }`.
- `stampVersions(snap)` on every snapshot; also
  `HelloForeverDB.addonVersion` at load.

**Limitations**

- Still no per-fight damage / healing capture.
- Stamps appear in SV only after the next in-game `/reload` with 0.2.3 loaded.

**Why next version:** Need fight metrics. Details cannot provide them on
Forever; Blizzard's `C_DamageMeter` can, after combat when values are not secret.

---

## v0.3.0 — first fights module (`C_DamageMeter`)

**What it does**

- New fights module reading Blizzard meter APIs after combat:
  - `C_DamageMeter.GetAvailableCombatSessions`
  - `GetCombatSessionFromID` / `GetCombatSessionSourceFromID`
  - Respects `issecretvalue` / restriction; wait loop inspired by Details'
    secret-drop wait (no work while in combat).
- Stores compact per-fight records (player damage, duration, DPS, top spells,
  pet damage heuristic, death flag) under `characters[key].fights` (cap 200)
  with duplicate / grow-in-place handling for chained sessions.
- Slash: `/hello fights`.
- Events: `PLAYER_REGEN_ENABLED`, `PLAYER_REGEN_DISABLED` (plus existing).

**SavedVariables additions**

```text
characters[key].fights = {
  { t, name, dur, dmg, dps, spells = {...}, petDmg?, died?, deaths?,
    approx?, mapID?, spellsCut?, ... }, ...
}
-- plus small rolled-up day summaries when trimmed
```

**Limitations / known issues**

- Only a **summary** per fight (not all meter types / all sources / all spells).
- Post-combat delay (wait-for-secret) could miss back-to-back pulls if a new
  fight starts before the previous read finishes.
- Hard cap 200 detailed fights — oldest drop without an external export ack.
- Death recaps not captured.
- Interaction with Details' meter resets → possible gaps (**unverified in
  long sessions**).

**Why next version:** Need **lossless** fight detail, **instant** capture at
combat end, and safe handling of chain pulls / export when full.

---

## v0.4.0 — lossless fight log

**What it does**

- Fight log v4 (`FL_VERSION = 4`):
  - All meter types, all sources, all spells; death recaps via `C_DeathRecap`.
  - Read the **same frame** combat ends when readable; else ≤10 s poll at 0.25 s.
  - Chain-pull safe: session grow → re-read with `rev`; vanished unread → gap record.
  - Work spread across frames (`FL_CALLS_PER_STEP`) to limit hitches.
  - Per-day compressed buckets via `C_EncodingUtil` (JSON → Deflate → Base64),
    ~3 MB/character budget, never trim days newer than `FL_KEEP_DAYS` (7).
  - Compact `fightSummary` ring (~50) for `/hello fights` without decoding all days.
- Slash: `/hello fights [read]`, `/hello export`.
- Also listens for meter events when present:
  `DAMAGE_METER_COMBAT_SESSION_UPDATED`,
  `DAMAGE_METER_CURRENT_SESSION_UPDATED`,
  `DAMAGE_METER_RESET`,
  `ADDON_RESTRICTION_STATE_CHANGED`.

**SavedVariables additions (conceptual)**

```text
characters[key].fightLog = {
  v = 4,
  days = { ["YYYY-MM-DD"] = { enc = "<base64 deflate>", n = N, bytes = B }, ... },
  index = { [fightKey] = day, ... },
  trimmedDays, ...
}
characters[key].fightTrack = { sessions, done, maxDone, resets }
characters[key].fightSummary = { {key,name,dur,dmg,...}, ... }
```

**Unverified in-game (as of publish — needs a real combat + export pass)**

- `C_EncodingUtil` round-trip on real SavedVariables after `/reload`.
- Whether meter sessions survive `/reload` and logout.
- How chain pulls split into sessions on this build.
- Whether pets appear as separate `combatSources`.
- Exact death-recap field shapes returned by Forever.
- Whether Details-initiated `DAMAGE_METER_RESET` causes gaps in practice.
- That 0.2.3 stamps remain present alongside the fight log after mixed play.

**Still open from earlier versions**

- Armour reading 0 on some characters.
- Characters that never logged in this session may have zeroed snapshot fields.
- `/combatlog` usefulness on Forever.

**Why next version:** The capture brief was met, but the addon was one 1,900-line file
with a bare XP box, did avoidable work on hot paths, and had several edge cases that
could lose or duplicate data.

---

## v0.6.0 — schema envelope, fight IDs, freshness, pet, fight context

**Version / export envelope**

- `## Version: 0.6.0` in the TOC; `ns.VERSION_FALLBACK`, `ns.SOURCE_REVISION`
  (`"0.6.0"`) and `ns.SCHEMA_VERSION` (6) live in `Core.lua` and **must** match
  at release. Runtime version still comes from `GetAddOnMetadata`.
- `ns.ExportMeta` stamps every snapshot, fight/gap record and the SV root with
  `addonVersion`, `sourceRevision`, `schemaVersion`, `gameBuild` (`GetBuildInfo`
  return 2) and `client` `{ version, build, date, toc }`.
- `HelloForeverDB.installId`: 8 lowercase hex chars, created once.

See [`docs/SCHEMA.md`](../docs/SCHEMA.md) for the canonical export schema.

**Fight IDs**

- Generator: `ns.MakeFightKey` → `hf1-<installId>-<unixStart>-<sid>-<seq>`.
- Parser: `ns.ParseFightKey` also accepts legacy `unix-sid` and `unix-sid-n`.
- Gap records use the same generator. Old keys already in `fightLog.index`
  are left as they are.

**Freshness / quests**

- `snapshot.freshness.<section> = { observedAt, status }`.
- `quests` is now `{ log, completed, abandoned }` (breaking vs 0.5.0 array;
  importers must branch on `schemaVersion`).
- Verified against warcraft.wiki.gg: Forever `C_QuestLog.GetInfo` has no
  `isComplete`; turn-in uses `IsQuestComplete` / objectives; history uses
  `C_QuestLog.IsQuestFlaggedCompleted` / `GetAllCompletedQuestIDs`.

**Hunter pet**

- `collectPet`: `kind` hunter / temporary / minion / none from `HasPetUI` +
  `UnitExists("pet")`. Abilities from `C_SpellBook.HasPetSpells` (Forever) or
  `HasPetSpells` (Classic); autocast from `GetPetActionInfo`. Happiness /
  training points / XP from the Classic globals; `"unknown"` if absent.
- Not used: `C_StableInfo`, `C_PetJournal` (not Classic-era).

**Fight context / professions / MH**

- `RememberContext` stores up to 40 hashed gear/talent/pet blobs; a patch
  re-hashes only the part that changed (`RememberContext("gear")`).
  `FightsCombatStart` copies the three ids (O(1), no snapshot APIs) and
  samples MH read-only (`IsAddOnLoaded` + `lastDecision` copy; no MH methods).
  `FightsSeen` hangs that stamp on the tracked session (`fightTrack.sessions[sid]
  .ctx` / `.mh`), so the record built later uses the stamp of its own pull.
- `PatchTalents` on `TRAIT_CONFIG_UPDATED` / `PLAYER_TALENT_UPDATE` /
  `CHARACTER_POINTS_CHANGED` keeps the talents hash current between snapshots.
- Events: `skill_up`, `profession_cast`, `profession_loot` on the existing
  `events` ring. Cast/loot handlers no-op in combat. Spell names are matched
  exactly against the skill lines (plus four gathering aliases).
- `SampleMH`: read-only globals / SV through `rawget`, under `pcall`; never
  calls MH methods or runs its metamethods.

**Self-test and save size**

- `ns.eventLog[event]`: `false` when `RegisterEvent` refused the event, else the
  number of times it fired. `/hello selftest` (Commands.lua) prints it with a
  list of API probes and the per-section freshness of a fresh snapshot, and
  stores the result in `HelloForeverDB.selftest`.
- `ns.ExportMeta(dest, slim)`: fight and gap records pass `slim` and carry no
  `client` table. `collectSkills` rows are `{ name, rank, max, id?, cat? }`.

**Quest bookkeeping**

- `collectQuests(prevQ, full)`: the turned-in history is copied on a full
  snapshot, when a quest leaves the log, or when a late completed flag is seen;
  otherwise the previous list is reused. `questWatch` holds the log of the last
  read; a quest missing from the log is `abandoned` only if `turnedIn(id)` is
  exactly `false`.

---

## v0.5.0 — UI, modules, cheaper capture, edge-case fixes

**Platform note.** Forever is the modern (12.x) UI architecture under game type
`camelot` (community documentation reports `WOW_PROJECT_ID` 18): secret values, no
combat log for addons, `C_Traits` talents. Per the 12.x secret-value rules, tainted code
may store and pass a secret but arithmetic, comparison, indexing, using it as a key, or
testing a secret boolean throws. API signatures were checked against Blizzard's
generated documentation on the `forever` branch of Gethe/wow-ui-source.

**Structure**

- Split into `Core.lua`, `Snapshot.lua`, `Fights.lua`, `UI.lua`, `Commands.lua`
  (load order in the TOC). One event frame with a handler table replaces the
  `if / elseif` chain; the UI is isolated so a widget failure cannot stop capture.

**What changed in behaviour**

- *Secrets:* every guarded API call drops secret returns, so collectors cannot do
  arithmetic on one. Snapshot work requested in combat (periodic refresh, level-up,
  `/hello snap`) runs about 2 s after combat ends.
- *Bursts:* `PLAYER_MONEY`, `PLAYER_EQUIPMENT_CHANGED` and `ZONE_CHANGED_NEW_AREA`
  keep the leading read and add one trailing read at the end of the 10 s window.
- *Validity guard:* `xp == 0 and xpMax == 0` with money is accepted when the client
  reports a level-capped character; all-zero is still the logout wipe.
- *Time played:* snapshots and the logout touch store the login value plus elapsed
  time instead of the login value.
- *Combat log:* mode `off` leaves logging alone at login and logout; `/hello combatlog
  off` still switches it off.
- *Timeline:* trimming cuts forward to the next keyframe. Lists are trimmed in batches.

**Fight log (record format v4 unchanged)**

- Re-read rules. A stored session is read again when its length changed by more than
  0.5 s (longer as before; shorter is new) or when `DAMAGE_METER_COMBAT_SESSION_UPDATED`
  named it after the read. The re-read is stored as the next `rev` only if its
  fingerprint or length changed; three empty re-reads stop the retries for that session.
- Recycled ids. A re-read is a different fight, stored under a new key (`rekeyOf` names
  the key it did not overwrite), when either
  - the **player's own** damage done, healing done or damage taken went *down*
    (session-wide totals are not used, since another source's row can go away, and a
    meter type that failed on this read is not compared), or
  - the id had left the client's session list and came back with other content
    (numbering restarted at a relog, including a restart at the very same id).
  A shorter length alone is a correction of the same fight. A different name is a
  different fight, as before. If the meter announced a new session
  (`DAMAGE_METER_CURRENT_SESSION_UPDATED`) the old marker is dropped at once and the new
  fight keeps its event-stamped start; otherwise `startApprox = true`.
- An empty session list no longer counts as "numbering restarted" on its own: the
  markers survive it, and every session that comes back is read once and compared
  (identical: nothing stored; different: a new fight).
- A re-read in which a meter type failed that the stored record has is not written over
  the good record. It is retried after 5 s, and stored as it is only on the third such
  read, so a type that keeps failing cannot hold the queue.
- A half-read record is dropped when combat starts again and planned afresh afterwards.
- Reader errors are retried on the next frame (three strikes per record, as before).
- `HasRecapEvents` returning a secret boolean now waits like any other secret.
- Deflate uses `Enum.CompressionLevel.OptimizeForSize`, falling back to the default
  level if the client rejects the argument. Blobs stay `d1:` / `j1:` / table.
- `fightLog.bytes` is kept by deltas; `fightTrack.done` entries are forgotten an hour
  after their session leaves the client list; `fightLog.trimmed` keeps the newest 120 days.
- Budget is `settings.budgetMB` (1–20, default 3); `/hello purge <days>` drops old days
  on request (receipt in `trimmed` with `how = "purge"`); under 7 days it needs `force`.

**UI**

- XP panel (`HelloForeverFrame`): see README. Position still in `HelloForeverDB.pos`.
- Fight history window (`HelloForeverFights`), built on first use; records are decoded
  only for the fight being viewed.
- Right-click menu via `MenuUtil.CreateContextMenu` when present.

**SavedVariables additions**

```text
HelloForeverDB.settings += { shown, locked, scale, announce, budgetMB }
characters[key].levels = { { level, t, played, took }, ... }        -- cap 100
characters[key].fightTrack.done[sid] += { sig, mono = { d?, h?, t? }, errs?, stale?, gone?, back?, bad?, badAt? }
characters[key].fightTrack.sessions[sid] += { dirty?, re? }
characters[key].fightLog.trimmed[day] += { how? }
characters[key].fightLog += { trimmedDropped? }
record += { rekeyOf? }
```

**Measured on the mock client** (same eight-fight scenario, `tests/`): `pcall` calls
11,977 → 567, `UnitName` calls 50 → 5; stored records identical to v0.4.0 field for
field apart from `addonVersion`.

**Known limitations of the re-read rules (from review, left as they are)**

- After a relog, if combat starts before the first read (the 3 s catch-up) and the
  client sends no `DAMAGE_METER_CURRENT_SESSION_UPDATED` for the new fight, a fight on
  a reused id with the same name is taken for an update of the old session and can be
  stored over the earlier record. Same as v0.4.0.
- A session that left the list, came back, and then fails to read three times is filed
  a second time (tagged `rekeyOf`) with the error in it.
- A marker written by v0.4.0 has no fingerprint; if that very session left the list and
  came back unchanged it would be filed again. It needs the session to survive the
  client restart that installing the new files requires.
- Sessions cooling off after a failed re-read share one retry timer; a second one may
  wait for the next trigger. Its good record is kept meanwhile.

**Unverified in-game (in addition to the v0.4.0 list)**

- Every widget call in `UI.lua` (checked only against strict mocks).
- `MenuUtil`, the addon compartment TOC hooks and `IconTexture` / `Category` on Forever.
- Whether `DAMAGE_METER_COMBAT_SESSION_UPDATED` fires for a session after combat ends
  (the late-update re-read depends on it; harmless if it never does).
- Whether the client ever revises a finished session's own-player totals downward, or
  changes a finished session while it is briefly missing from the list. If it does,
  that fight would be filed a second time under a new key (tagged `rekeyOf`).
- `Enum.CompressionLevel.OptimizeForSize`: there is a fallback if the call throws, none
  if the client silently ignores the level; its size / time effect on real records.
- `IsPlayerAtEffectiveMaxLevel` / `GetMaxLevelForPlayerExpansion` on Forever (if neither
  works, a capped character is rejected as in v0.4.0).
- Addon compartment callback signatures and `MenuUtil` radio / checkbox callbacks.

## v0.7.0 — what a pull cost and used

- `Fights.lua`: one pull-stats table per pull (`PLAYER_REGEN_DISABLED` to
  `PLAYER_REGEN_ENABLED`), shared by every session that starts in it, the same way as the
  context stamp. `vitals()` reads `UnitXP`, `UnitXPMax`, `UnitLevel`, `UnitHealth(Max)`,
  `UnitPower(Max)` for the player and `UnitHealth(Max)` for the pet at both events.
  `targetNow()` reads the target at the first. `UNIT_SPELLCAST_SUCCEEDED` (player and pet)
  increments a counter; out of combat the last 8 player casts are remembered so that a cast
  within 3 s before combat is counted as the opener.
- The read marker of a stored fight keeps the block, so a later revision read after the
  tracked session was forgotten still has it.
- `record.spellNames` is filled when the record is read, through `ns.SpellName`.
- Format: [`../docs/SCHEMA.md`](../docs/SCHEMA.md), "Pull stats".

**Untested in the game (0.7.0):**

- Whether `UnitHealth`, `UnitPower` and `UnitLevel("target")` return plain numbers at
  `PLAYER_REGEN_DISABLED` and `PLAYER_REGEN_ENABLED`. If they are secret, those fields are
  absent and nothing else changes.
- Whether the XP of the kill has arrived by `PLAYER_REGEN_ENABLED`. If it arrives later,
  `stop.xp` is short by that kill and the next pull's `start.xp` shows it.
- Whether Auto Shot and pet abilities fire `UNIT_SPELLCAST_SUCCEEDED` on this client.
- Whether the mob that was pulled is still the target when combat starts (a pet pull or a
  mob that attacks first gives another target, or none).

## v0.7.1 — a reset no longer makes read fights look new

- `Fights.lua`: `markDoneGone` replaces the two places that emptied `fightTrack.done`
  (`FightsMeterReset`, and the "ids went backwards" branch of `plan`). Markers get `gone`
  and so take the existing "left the list and came back" path: re-read, compare by
  signature, store only what differs.
- `fingerprint(rec)` (a djb2 hash over the whole meter content in canonical order, rates left
  out) is stored on the read marker as `fp`. On the "came back" path a record is "nothing
  new" only when its fingerprint equals the marker's; without one it is stored under its own
  key. `markDoneGone` also clears `stale` and schedules `expireDone`.
- `tests/fights_harness_more.lua` splices extra sections (16f to 16h) into the harness, which
  holds the fix's failing test and stays as committed.
- The mock client used to empty its session list together with `DAMAGE_METER_RESET`. The
  real client does not: harness section 16e models a reset with the list intact.

**Untested in the game (0.7.1):** which of the two branches fires at login was not
observed directly (`fightTrack.resets` was 8, which points at the reset event). Both now
keep the markers. The check is in `plan/01-in-game-verification.md`, section 2.

## v0.8.0 — opt-in reload when AFK (did not work; removed in 0.8.1)

- New setting `afkReload` (`/hello afkreload on|off`, default off). On `PLAYER_FLAGS_CHANGED`
  for `"player"` with `UnitIsAFK("player")` true, the addon prints a warning, waits 5 s, checks
  again that the player is AFK and out of combat, and calls `ReloadUI` (or `C_UI.Reload`)
  inside `pcall`. The reload makes the client write SavedVariables; the usual `PLAYER_LOGOUT`
  snapshot runs first.
- At most one reload in 600 s (`HelloForeverDB.afkReloadAt`, Unix time of the last one), so
  a client that reports AFK again after loading cannot loop.

**SavedVariables additions**

```text
HelloForeverDB.settings += { afkReload }
HelloForeverDB.afkReloadAt = <unix time>      -- absent until the first AFK reload
```

**Untested in the game (0.8.0):** whether this client fires `PLAYER_FLAGS_CHANGED` for AFK
and whether it lets an addon reload from a timer (no key press). Harness section 29b
assumes both. The check is in `plan/01-in-game-verification.md`, section 9.

## v0.8.1 — the reload when AFK is removed

- Forever refuses `ReloadUI` outside a hardware event: the call from the `C_Timer` callback
  raised "Interface action failed because of an AddOn" and `pcall` returned without an error
  (seen with `/hlink reloadtest`, 12 Nov 2026). The 0.8.0 handler, the `afkReload` default
  and the help line are deleted. `/hello afkreload` prints why.
- `HelloForeverDB.settings.afkReload` and `HelloForeverDB.afkReloadAt` are legacy keys: not
  read, not written, not removed from a file that has them.

## v0.9.0 — the fight baseline is recorded

- `Fights.lua`: `summarize` calls `updateBaseline(c, rec)` for every record that is not a
  gap (`docs/specs/93.md`, step 1). It reads the raw record: the pull block's start and stop
  levels, `rec.lvl`, the one row of `EnemyDamageTaken`, and the player's rows of
  `DamageDone`, `DamageTaken` and `Deaths`. It calls no client function, so it never meets a
  secret value.
- The stored fight is first removed from every key (found by the fight's `key`), then put in
  where its last revision says. The fights of a key are sorted by the start in their keys
  (`ns.ParseFightKey`), then the session id and `seq`.
- `ns.FightsBaseline` is the same function, for the harness.
- Format: [`../docs/SCHEMA.md`](../docs/SCHEMA.md), "Fight baseline".

**SavedVariables additions**

```text
characters[key].baseline = { ["<creatureId>:<level>"] = { name, t, fights = { { key, dur, dps, taken, died } } } }
characters[key].baselineResetAt   -- read only; set by /hello baseline reset (next release)
```

**Untested in the game (0.9.0):** that a real fight against one enemy is stored under its
key (`plan/05-assistant-link.md`, section 6).

## v0.10.0 — the fight baseline is shown

- `Fights.lua`: `updateBaseline` now returns the baseline key, the enemy's name, the stored
  fight and the key's earlier fights: a copy of the key's list taken before this fight goes
  in, without this fight. So an eleventh fight is compared with the ten before it
  (`docs/specs/93.md`, step 2). `nil` when the fight does not count, or started before
  `baselineResetAt` (it is left out, so it gets no line).
- `ns.BaselineLine(bkey, name, fight, earlier)` builds the chat line from those plain
  numbers: per number, the median of the earlier fights that know it (an even count: the
  mean of the two middle values), shown only when 3 or more know it; `first fights, N so far`
  when nothing can be compared (`N` counts this fight); `DIED`, with
  `(usual: K of M died)` when 3 or more earlier fights know `died`. It calls no client
  function.
- `summarize` prints the line for a new fight (`isNew`) that counts, when
  `settings.baseline` is on, inside `pcall`: a display line never stops the record path.
- `/hello baseline on|off|reset` (`Commands.lua`). `reset` calls `ns.FightsBaselineReset`:
  `baseline = {}`, `baselineResetAt = time()`.

**SavedVariables additions**

```text
HelloForeverDB.settings.baseline = false   -- default; /hello baseline on|off
characters[key].baselineResetAt            -- now written by /hello baseline reset
```

**Untested in the game (0.10.0):** the line after a real fight (`plan/05-assistant-link.md`,
section 7).

## v0.21.2 — what the client saw after a request

- `Snapshot.lua`, section 7 (#424): each visit in `HelloForeverDB.auctionVisits` also keeps the throttle events after
  its request (`throttle`: counts of `sent`, `queued`, `dropped`, `response`, `ready`), every
  `AUCTION_HOUSE_SHOW_ERROR` of the visit (`errors`, at most 5, each with its time and number), and the list's count
  when a request ends unread (`nEnd`); a visit that ends by a reload or logout with the house open has `ended` in place
  of `closed`. Diagnostics only: when the depth is asked, read and saved is unchanged. Why: on 1 Dec 2026 four slots in a
  row had a request and no list event, and the record could not say what the client saw.

## v0.21.1 — each auction-house visit's steps

- `Snapshot.lua`, section 7 (#424): `HelloForeverDB.auctionVisits` keeps the last 8 visits to the house:
  the open, the request or why there was none (`gate`, `busy`), the list events, the read's start and the
  list's count, the save and the close (`docs/SCHEMA.md`, "Each visit's steps"). When a request is made,
  read and saved is unchanged. Why: on 1 Dec 2026 two slots had a request but no saved scan, and the
  saved data could not say whether no list came or the house closed during the read.

## v0.21.0 — the auction-house depth

- `Snapshot.lua`, section 7 (#368): at `AUCTION_HOUSE_SHOW`, one `C_AuctionHouse.ReplicateItems` request
  when the browse results have stopped for 10 s (20 s after the open at the soonest, 150 s at the latest,
  15 min after the last request at the soonest). On `REPLICATE_ITEM_LIST_UPDATE` the list is read 2,000
  listings a frame and saved as `HelloForeverDB.auction` (`docs/SCHEMA.md`, "Auction-house depth"); the
  request time is `HelloForeverDB.auctionAsked`. A visit that ends while the list is read keeps the
  scan before. Only `Snapshot.lua` changes, with the version.

## v0.20.1 — Advanced Combat Logging with the log

- `Snapshot.lua`, section 3 (#356): before `LoggingCombat(true)`, `C_CVar.SetCVar` (or `SetCVar`)
  sets `advancedCombatLogging` to `"1"`, in a `pcall`. The header of the log file records the
  setting when the log starts, so the order matters. Turning the log off leaves the setting alone.

## v0.20.0 — the combat log on by default

- `Core.lua`, `ns.InitDB` (#354): `settings.combatLog` defaults to `"on"`, so `PLAYER_LOGIN` calls
  `LoggingCombat(true)` and the client writes `WoWCombatLog-*.txt` for every fight, solo ones too.
  Earlier versions wrote the old default `"off"` into the settings, so a stored `"off"` or `"auto"`
  is switched to `"on"` once (marker `settings.combatLogOnce = true`); a choice made after stands.
  Addons never get `COMBAT_LOG_EVENT_UNFILTERED` on Forever: the client's file is the only
  per-event combat record. Nothing rotates the file.

**SavedVariables additions:** `settings.combatLogOnce`.

## v0.19.0 — each record holds its character's GUID

- `Core.lua`, `ns.Char` (spec 276, step 2): the record of a character holds `guid`
  (`UnitGUID("player")`, `Player-<server id>-<hex>`) and `guidBy`. A record is found by its `guid`
  first. With none, the name key's record is claimed (`guidBy = "name"`) when it holds no `guid`
  and this install saw no other GUID with the name (`HelloForeverDB.guids`, and HelloLink's
  `fullNames`). Else the character gets a new record (`guidBy = "new"`): under the name key when
  it is free, else under the GUID. A record that holds another `guid` is never taken.
- The `Name-` record that 0.18.4 split off gets the same `guid`, `guidBy = "split"` and
  `split = true`; it is never written again.
- No key is kept while the client gives no GUID yet (early in the load): the next call asks again.

**SavedVariables additions:** `characters[key].guid`, `.guidBy`, `.split`; `HelloForeverDB.guids`.

## v0.18.4 — one key for a character when the client gives no realm

- `Core.lua`, `ns.Char`: since 20 Nov 2026 this client gives `""` for the realm (`GetRealmName`; seen
  22 Nov). The key was then `Name-`, so each character went on in a second record. Now, when the
  realm is `""`, the key keeps the one realm already saved for that name (`Name-<realm>`). With no
  saved realm, or more than one, the key is `Name-`. A realm the client gives is used as before.
- The records written as `Name-` from 20 to 22 Nov 2026 stay as they are: they are not merged
  (their fight ids, context blobs and timeline keyframes link inside one record).
- A realm of `""` now counts as known, so the key is kept for the session.
- At the first load, the `Name-` record's `fightTrack` moves to the kept record, once, so the
  fights the client still lists are not filed again. `Name-Unknown` and the client's placeholder
  name (`UNKNOWNOBJECT`) take no saved realm.
- Not changed: the key has no family name, so two characters with one first name share it.

**SavedVariables additions:** none. Snapshots keep the realm the client gives (`""`).

## v0.18.3 — an unmuted subject shows its standing card

- `Assistant.lua`, `setMuted`: an unmute runs the supply rules (`ammo`, `bags`) again, out of
  combat, as turning the assistant on does; it only drew the bar again, so a card whose
  condition held came back at the next `BAG_UPDATE_DELAYED`, `PLAYER_EQUIPMENT_CHANGED` or
  `PLAYER_ENTERING_WORLD` (seen in the game on 16 Nov 2026, #166). The cards that come with an
  event (`fight`, `gold`, `target`) are not made again by an unmute.

**SavedVariables additions:** none.

## v0.18.2 — no maximum of 0 for an unknown skill line

- `Snapshot.lua`, `collectSkills`, the `C_SkillInfo` branch (this client's): a count of lines, a
  line, a rank or a maximum that cannot be read (missing, failed or secret) returns nil, so the
  professions section keeps its last read and says `stale`; it wrote a maximum of 0, left a
  line out, or made an empty list. `diffSkills` keeps the list and the ranks it knew when the
  read is unknown; it wrote no skills, marked `ok`, and lost the next skill-up. `TakeSnapshot`
  moves the ranks known for skill-ups only with a fresh read (or when none are known yet), so a
  kept list does not take a rank back and count a skill-up twice (#157).

**SavedVariables additions:** none. The shape does not change.

## v0.18.1 — no number for an unknown value

- `Snapshot.lua`: `collectBags` returns nil (unknown) when a bag's size or an item's count
  cannot be read (missing, failed or secret), so the bags section keeps its last read and says
  `stale`; it wrote a count of 1 and read a bag of no slots. `PatchBags` marks the kept read
  `stale`. `currentTLState` skips a tick whose XP or level cannot be read; it wrote 0, which the
  pipeline took as XP gained (#154).

**SavedVariables additions:** none. The shape does not change.

## v0.18.0 — the settings window

- `UI.lua`: `UI.OpenSettings()`, a window with a control for each setting and action that has
  a `/hello` command: the panel (shown, locked, scale, position), the fight line, the baseline
  line and emptying the baseline, the combat log file, the fight log's budget, dropping fights
  over 30 or 90 days, the assistant. Emptying and dropping ask for a second click within 5 s.
  `UI.Button`, the flat button the assistant's window had, now shared. The panel's menu gets
  "Settings" (#150).
- `Assistant.lua`: the AddOns options page gets a Settings button.
- `Commands.lua`: `/hello settings`.

**SavedVariables additions:** none.

## v0.17.0 — the bags card

- `Assistant.lua`: the `bags` rule, run with the ammo rule (one `suppliesChanged`, out of
  combat, on the same events and when the assistant is turned on): the client's own count,
  `C_Container.CalculateTotalNumberOfFreeBagSlots()`; a `state` card at 2 free or fewer (prio
  2), none free prio 1; a count that cannot be read gives no card (#148).

**SavedVariables additions:** none.

## v0.16.0 — the ammo card

- `Assistant.lua`: the `ammo` rule on `BAG_UPDATE_DELAYED` and `PLAYER_EQUIPMENT_CHANGED`, out
  of combat: the item in inventory slot 0 and its count in bags 0 to `NUM_BAG_SLOTS`; a `state`
  card under 200 (prio 2) and under 50 (prio 1). A strict `read` (missing, failed or secret is
  not "nothing"): a slot that cannot be read gives no card, not a lower count (#146). It also
  runs when the assistant is turned on and on `PLAYER_ENTERING_WORLD`, so a state that held
  before shows without waiting for an event.

**SavedVariables additions:** none.

## v0.15.0 — the gold card

- `Snapshot.lua`: `ns.PlayHours(timeline, maxHours)`: the hours of play read from the
  character's timeline (play while its entries follow each other within 360 s; an hour may
  span two logins), counted back from its last moment so a trim of its head moves no recent
  hour; each hour's net money, newest first, a function giving the play after a moment, and
  the last moment. `ns.TimelineTick` sends a `TIMELINE` notice after each tick, and skips a
  tick whose money the client cannot give (it was written as 0).
- `Assistant.lua`: the `gold` rule on that notice, out of combat: after each 3600 s of play,
  an `event` card with the last hour's money against the median of the last 20 earlier hours,
  when there are 3 or more. The first look in a login (the `SESSION` notice) only notes the
  moment (#144).

**SavedVariables additions:** none.

## v0.14.0 — the target card

- `Fights.lua`: `ns.BaselineUsual(bkey)`: the medians of length and damage taken (when 3 or
  more fights know each) and the deaths of a key, or nil under 3 fights.
- `Assistant.lua`: the `target` rule on `PLAYER_TARGET_CHANGED`, a level up, a saved fight and
  the end of a fight: the creature id from `UnitGUID("target")` (through `ns.Call`: a secret or
  missing value gives no card), the key `<id>:<player level>`, a `state` card. It does not run
  in combat.

**SavedVariables additions:** none.

## v0.13.1 — the state line while off

- `Assistant.lua`: the tick reads HelloLink's table (rawget, out of combat) also while the
  assistant is off, so the window's state line is right; it takes no card while off.

## v0.13.0 — the assistant, step 2: the way in

- `Assistant.lua`: once a second, out of combat, reads HelloLink's plain table
  `HelloLinkAssist` (rawget) and holds its cards as cards from outside (`out:<id>`), each
  checked again by `Put`; a card no longer in the set is dropped (its condition ended). An
  unchanged card is not put again. `/hello ask <topic>` (`Assist.Ask`): the question's number
  counts from 1 in a UI session; the `ask` card; the answer is a set whose `re` is the
  number; no answer in 30 s and no slot left each give a card. `HelloForeverAssist` is now
  `{on, lang, ask = {n, topic, t}, shown}`. The window has a topic's button and a state line.
- `Commands.lua`: `/hello ask`.

**SavedVariables additions:** none.

**Untested in the game (0.13.0):** a set written by hand on the bar; a question through the
window into object 13 (`plan/05-assistant-link.md`, section 11).

## v0.12.0 — the assistant, step 1

- `Assistant.lua` (new, after `UI.lua` in the TOC): the card store of `docs/specs/115.md`,
  section 3 (the key, the bar's order, sent away, muted, at most 20 cards); the bar
  `HelloForeverAssistBar` under the panel; the window `HelloForeverAssistWindow`, built from
  frames and buttons; a page in the game's settings (`Settings.RegisterCanvasLayoutCategory`,
  seen on 15 Nov 2026); the language tables `en` and `yue`; `/hello assist`. The plain global
  `HelloForeverAssist = { on }` is for HelloLink (step 2).
- The bar is drawn through `ns.AfterCombat`, so it does not change in a fight. A rule runs
  under `pcall`; three failures switch it off for the session (`/hello debug` names it).
- `Fights.lua`: `ns.BaselineCompare(fight, earlier)` gives the numbers of the comparison;
  `ns.BaselineLine` (its output unchanged) and the `fight` card are made from it. After a new
  fight is saved, `summarize` calls `ns.AssistFight` under `pcall`.
- `UI.lua`: the menu has `Assistant` and `Assistant on`; the fight window has an `Assistant`
  button; `UI.SetShown` and `UI.SetScale` notify `PANEL`, which places the bar.

**SavedVariables additions:** `settings.assist`, `assistOutside`, `assistLang`,
`assistMuted`; `characters[key].assist`.

**Untested in the game (0.12.0):** the window's widgets, the bar, the settings page, and
Chinese text on the bar's font (`plan/05-assistant-link.md`, section 10).

## v0.11.0 — the fight baseline goes to the strip

- `Fights.lua`: `summarize` sets the plain global `HelloForeverBaseline` for HelloLink's
  object 12 (`docs/specs/93.md`, section 4 and step 3): after a counted new fight, and after
  every later revision of the fight it was last set for. A counted fight gives
  `{fight, rev, counted = true, id, level, name, dur, dps, taken, died}`, each triple
  `{this fight, usual or nil, how many earlier fights know it}` (for `died`, the count of
  earlier deaths in the middle); usual and the count are `nil` under 3. A revision that no
  longer counts gives `{fight, rev, counted = false}`. Inside `pcall`: it never stops the
  record path. The medians are those of the chat line; the death count moved into
  `deaths(earlier)`, used by both.
- `ns.FightsBaselineReset` sets the global to `nil` and forgets the fight it was set for.
- The global is not in `SavedVariables`: a reload leaves it `nil`. HelloLink reads it with
  `rawget` and calls no HelloForever code.

**SavedVariables additions:** none.

**Untested in the game (0.11.0):** object 12 after a real fight (`plan/05-assistant-link.md`,
section 8).

## v0.22.0 — the realm's calendar

- `Snapshot.lua`, the calendar (#466): at the first `PLAYER_ENTERING_WORLD` of a session `C_Calendar.OpenCalendar()`;
  at each `CALENDAR_UPDATE_EVENT_LIST` (at most once in 10 s) the events of today and the next 60 days go to
  `HelloForeverDB.calendar` (`docs/SCHEMA.md`, "The realm's calendar"): holidays and system events only, each once,
  with its title, type, start and end in realm time. Read only: the month the calendar shows is never moved (the reads
  take a month offset). Why: the trading app needs this realm's event dates, and no other source holds them.

## v0.23.0 — each merchant's whole list

- `Snapshot.lua`, the merchants (#478): at `MERCHANT_SHOW`, and at each `MERCHANT_UPDATE` and `GET_ITEM_INFO_RECEIVED`
  while the window is open (at most once a second), the vendor's whole list goes to `HelloForeverDB.merchants.npcs`
  by its creature id (`docs/SCHEMA.md`, "Each merchant's whole list"): item id, price, stack, stock and other costs
  of every row, with the read's time, realm, faction, class and merchant filter. A part read is never saved. Read
  only: the merchant filter is never changed. Why: the trading app's vendor prices came from an item dump, which can
  be wrong for this realm (2 Dec 2026: a vendor's honour item shown with a gold price).

## v0.23.1 — the merchant read, live for HelloLink

- `Snapshot.lua` (#481): the global `HelloForeverLive`, never saved (not in the `.toc`'s SavedVariables), states what
  HelloForever knows now: `merchantVisit`, one more at each `MERCHANT_SHOW` before its first read, and `merchant` =
  `{ seq, visit, npc, block }`, the last whole read it saved (`block` is the same table as
  `HelloForeverDB.merchants.npcs[npc]`; `seq` is one more at each save, from 1 at each UI load). HelloLink sends it as
  object 29 only while `visit` is the open visit (`docs/STRIP.md`). Why: HelloLink had to infer the visit and the
  read from the saved data's times, which the review of #482 found unsound twice.

## v0.23.2 — the auction scan asked at the open on a trading machine

- `Snapshot.lua`, `Commands.lua`: the setting `/hello scan fast on|off` (`HelloForeverDB.settings.scanFast`, off by
  default). On: the replicate request goes at the first look, 2 s after `AUCTION_HOUSE_SHOW`, with no wait for the
  browse results to stop for 10 s; the list is read 10,000 listings a frame, not 2,000. The 15-minute gate does not
  change. Why: on the MacBook Pro (5 Dec 2026, the last 4 visits in `auctionVisits`) the request came 64 to 71 s after
  the open, the server's list 53 to 95 s after the request, and the read took 8 to 10 s. The quiet wait protects
  Auctionator's summary browse (#368), which the trading machine does not need (the trading session, 5 Dec 2026).
  Off, nothing changes. Not measured: what the request in flight does to Auctionator's browse, and the game's frame
  time during a 10,000-listing frame (`plan/01` section 18). Until those are measured, a person's machine keeps it off.

## v0.24.5 — fights in a group: their pull, and one record each (current)

- `Fights.lua` `FightsCombatStart`: the newest session, when it is older than 2 s, keeps the new pull as `joined`. `finishRecord` makes it the
  record's `pull` when the player has a total above 0 in the session and the session was not over when that pull began (`joinedPull`). So a
  nearby fight still gets none. The first read or look after the pull that tells clears it. Another pull before that, also
  when the session was announced again, or a length that says that the session can have started after the pull: the block is `approx`.
  After a restart of the ids, such a pull also tells a new fight with the same damage from the old one.
- `prove`, called by `plan` for each session with an earlier read: when a session's length reaches back to before that read (`at` in the
  read marker), it is the same session: another fight on that id can only have started after the read. The proof is for that length, until
  the id is updated (`proof`), so a retry still has it. It is not asked once the id left the list or the numbering restarted.
- `finishRecord`: with that proof, the same name and none of the player's totals smaller, a session announced again is the next revision of its
  record, with its own start and pull. Without it, the fight is filed apart as before, and `rekeyOf` names the earlier record. When its
  length says that it started after its pull was over, its start is approximate, and the pull is a guess (`approx`) or left out.
- `FightsMeterUpdated`: an update of an id drops the read of it that was planned before. Before, another fight announced while a re-read
  waited for a hidden value was stored under the earlier fight's key.

## v0.24.4 — a fight that starts just before its pull, on an id used again

- `Fights.lua` `FightsCombatStart`: a session seen again under a kept marker (`re`) at most 2 s before the pull takes the pull's stamps too.
  Before, the marker shut it out, so `finishRecord` could not tell it from the earlier fight with the same damage.

## v0.24.3 — 200 gear, talents and pet records each

- `Snapshot.lua` `putBlob`: one cap, `CONTEXT_CAP` = 200, for each kind of context blob on its own. Before: 40 of gear, talents and pet
  together. Why: the reader copies the blobs (`builds.jsonl`, `docs/FIGHTS.md`) only when the client writes the saved file, so more than
  40 in one session lost some.

## v0.24.2 — a fight's record has all its parts, once

- `Fights.lua`: nothing is read while the pull is open. The client lifts its restriction before `PLAYER_REGEN_ENABLED`, so
  a first revision often had no `stop`, `pull.t1` or `pull.stop`. With no end of combat 3 s after the restriction, it is read without.
- A session with no meter event, read at most 1 s after the pull ended, whose estimated start is within 2 s of the pull's and with no later
  session started in it, takes the pull's stamps (`pull`, `context`, `mh`). `startApprox` stays.
- The same damage (`done[sid].hit`, a fingerprint of `DamageDone`, `DamageTaken` and `EnemyDamageTaken`) under a session announced again
  after its read, or back in the list, is the fight already read: its next revision, with the stored record's own stamps. The marker of
  a session announced again waits in `sessions[sid].was`. A marker from before 0.24.2 has no `hit`, and is compared as before.
- Such a session, announced outside a pull, that goes before it is read gives its marker back and no gap record.

## v0.24.1 — a value the client withholds never replaces a good one

- `Snapshot.lua`: a collector returns nil when the client withheld a value, so the section keeps its last read, `stale`:
  `stats` (a value the last read has and whose getter exists), `level`, `gold`, `gear`, `talents`, `professions` and
  `reputation`, on the full snapshot and on the refreshes. Rested XP may be nil. A tab's `points` is absent when not read.
- Talents: each node must give a rank, and the ranks must add up to the points spent, as HelloLink reads them. A respec to
  0 points is still taken. Reputation: a list with headers only, or a faction row that is not whole, is no read.
- `level`, `gold` and `zone` are `stale` only when they were read before; else `unavailable` with no `observedAt`.
  `PLAYER_MONEY` with no money given marks `gold` stale. XP and its maximum of 0 with no money given is the level cap, not
  the log-out wipe (all three 0), which is still refused.
- A quest log with a count but no line, or with no count, is no read: the last log stays, `stale`, until it can be read.
- An empty quest log after two quests or more that are not turned in keeps the last log and its watch once. A later
  empty read is taken, and the addon makes one after 10 s. An empty log does not cut the abandoned list to 40: before, a log
  that had not loaded pushed real entries out. `C_QuestLog.IsFailed` gives the state `failed`.
- `profession_loot` takes only a line that is, whole, one of the client's own-loot texts with an item link (either colour
  form) in the item's place; with none of these texts, no line.
- `Commands.lua`, `Assistant.lua`: `/hello snap` says when nothing was saved; `mute` and `unmute` keep the key's case; the
  help of `scan fast` says 200 ms a frame (0.23.4); `/hello selftest` names `C_QuestLog.IsFailed`.
- Removed: the talent tabs and skill lines of older clients, absent here (`plan/05`), and the names nothing read
  (`ns.AtLevelCap`, `ns.PlayedNow`, `ns.FIGHT_KEY_FORMAT`, `ns.FRESH_*`, `UI.ShowTooltip`). Kept, their absence not proved:
  `GetFactionInfo`, `GetQuestsCompleted`, the old container calls, `GetProfessions`.
- Found by reading. Not seen in the game: that the client withholds any of these (`plan/01` section 48).

## v0.24.0 — the sheet and the auras a fight was pulled with

- `Sheet.lua` (new), `Fights.lua`, `Snapshot.lua`, `Commands.lua`: context blobs of kind `sheet` and `auras`, and in each
  record's `context` their ids, the Unix second of each read, and `pending`, `sheetLate`, `aurasLate` (`docs/SCHEMA.md`, #489
  step 3, `docs/plans/489.md`). The sheet's text is that of the strip's object 34 without its times; each add-on has its own code,
  and `tests/sheet_context_test.lua` holds the two equal. Read out of combat on the client's change events, at most about once a
  second. A blob is saved only when a fight names it; the strip's copy of a record goes without the new keys where
  they alone make it too large (`docs/specs/449.md`, Size). 200 of each kind, apart from the 40 of gear, talents and pet.
  `/hello debug` has a line with the newest ids and their age. Why: one number a stat for each export cannot tell a buff from a
  gear change, and has no pet.

## v0.23.11 — the one-time link probe goes

- `LinkProbe.lua` (removed), `Snapshot.lua`, `Core.lua`: the probe of 0.23.10 is answered (#778, `plan/01` section 41), so the file
  and its call go, and `InitDB` clears `HelloForeverDB.auctionLinks`. Nothing else changes.

## v0.23.10 — a one-time probe of the auction rows' links

- `LinkProbe.lua` (new), `Snapshot.lua`: after a saved scan with scan fast on, one pass reads `GetReplicateItemLink` of each
  gear row and `GetDetailedItemLevelInfo` of each kind of link, and keeps counts and samples in
  `HelloForeverDB.auctionLinks` (`docs/SCHEMA.md`, #778). Rows with no link are looked at twice more. Each search result, own
  auction and piece in the bags is compared with the house's own item key. Why: the replicate list gives no level and no
  suffix, so pieces of one item id with different random enchants share one price. It needs no typed line, makes no request,
  and runs until one pass is done. The file and its call go when `plan/01` section 41 is answered.

## v0.23.9 — the strip's outbox and its counts

- `Outbox.lua` (new), `Fights.lua`, `Commands.lua`: `storeRecord`, the one store of every record, hands each record
  (key, rev, blob, how, JSON text) to `HelloForeverOutbox`, a global table that is never saved, for HelloLink's
  object 30 (#449). Saved per character: `fightStrip` (counts and this session's list, `docs/SCHEMA.md`).
  `/hello fights test [on|off|big]`. The SHA-256 is pure Lua with the client's `bit` library. Why: a record saved
  only in SavedVariables is lost when the game is killed (`docs/specs/449.md` section 1).

## v0.23.8 — the probe's default item removed

- `Snapshot.lua`, `Commands.lua`: `ns.PROBE_DEFAULT` is gone. With `settings.scanProbe` nil, a visit makes no pass;
  a stored item id still runs the probe, and `off` still stores `false`. Why: the trial of 0.23.7's default ended
  inconclusive (`plan/01` section 24).

## v0.23.7 — the probe's default item, with no typed line

- `Snapshot.lua`, `Commands.lua`: with `settings.scanProbe` not set (nil), the probe runs on the build's default item
  `ns.PROBE_DEFAULT` (279938). The default is never written into the settings, so a later build without it ends the
  probe. `/hello scan probe off` stores `false`, and the default does not apply over it. Why: the trading character
  takes no typed command; its keys go only through the trading session's tools (9 Dec 2026), as for scan fast in
  0.23.3. So an install alone starts the probe.

## v0.23.6 — the replicate list's count at the save and the close; one item's rows

- `Snapshot.lua`, `Commands.lua`: each visit in `auctionVisits` records `GetNumReplicateItems()` at the save
  (`nSave`) and at the close or the end (`nEnd`, now for every visit). The setting `/hello scan probe ITEM|off`
  (`HelloForeverDB.settings.scanProbe`, not set by default) names one item. With it set, one pass over the whole
  replicate list after the save (`probe`) and one at the close of a visit with a request (`probeEnd`) keep that
  item's rows (at most 20 a pass), with the frame budget of the scan's read. A pass ends with `cut` when the list's
  count changes, a newer pass or visit starts, or the client's auction API is gone; it counts the list events during
  it (`lists`). Read only: no request, and the saved scan does not change. Why: on 9 Dec 2026
  the server's commodity search for item 279938 showed a 2-unit lot that the saved scan, read at the list's first
  event, did not have. Not known: whether the list is not whole at that event, or the replicate list does not have
  the lot. Not known either: whether the client keeps the list after the close; `probe` covers that case.

## v0.23.5 — the auction request sent once more when no list came

- `Snapshot.lua`: when no list event has come 30 s after the request and the house is still open, HelloForever calls
  `C_AuctionHouse.ReplicateItems()` once more, once a visit, and records its time (`retried` in `auctionVisits`). The
  15-minute gate then counts from the retry. Why: the trading session reports its slots of 5 Dec 23:18 and 6 Dec 06:18 and 08:48
  lost on the MacBook Pro. At each, the client logged `AUCTION_HOUSE_SHOW_ERROR` 10 (`DatabaseError` in the client's
  `Enum.AuctionHouseError`): at 23:18 in an earlier save of `auctionVisits`, at 06:18:04 in HelloTrade's log, at 08:48:07 in `HelloForeverDB.auctionVisits` (saved 08:51:37). The 23:18 and 08:48 visits record no list. At 08:48 the request and
  the error have the same time, 08:48:07, 2 s after the open; the save cannot order them. The visits of 6 Dec from
  06:48 to 08:18 got their list 15 to 16 s after the request (35 s at 00:18, `plan/01` section 18). The error names no request, so the retry looks only at whether a list came, never at the error. Not
  known: whether the server's own gate counts a refused request. A list or an error after `retried` does not tell
  which request it answers.

## v0.23.4 — the auction list read cheaper, and its cost recorded

- `Snapshot.lua`: each listing is read straight (only its count, buyout and item id), with one `pcall` a frame, not
  a `pcall` and a table of 19 slots a listing. A listing that raises is skipped, as before. With scan fast on, the
  list is read for 200 ms of the client's CPU clock (`debugprofilestop`) a frame, looked at every 500 listings, not
  10,000 listings a frame (still 10,000 when the client gives no `debugprofilestop`). A complete scan records the
  read's frames (`frames`) and CPU time (`ms`, none without that clock). Why: the owner
  asked for the scan saved about 1 s after the server's list. On 6 Dec 2026 (00:18 slot, scan fast on) the read of
  401,563 listings took 6 s (`read` 00:18:37, `saved` 00:18:43); before it, 8 s at 2,000 a frame. With the JIT off, a
  stub list of 405,000 took 0.196 s the old way and 0.048 s the new way; the client's own call is not in that
  figure, so `ms` and `frames` measure the game.

## v0.23.3 — scan fast on the trading machine without a typed line

- `Snapshot.lua`, `Commands.lua`: with `settings.scanFast` not set (nil), scan fast is on when HelloTrade's
  `strip scan on` is (`HelloTradeDB.settings.scan`, the trading machine's setting). `/hello scan fast on|off` sets it
  either way. Why: the trading session's app sends only HelloTrade's commands and cannot type a `/hello` line (5 Dec
  2026). The mini keeps HelloTrade's `strip scan` off, so nothing changes there.
