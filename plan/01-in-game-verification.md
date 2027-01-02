# Verify 0.6.0 in the WoW Forever client

**Why.** Everything in 0.6.0 has only run against the mock client in `tests/`. Event names
and API shapes on Forever 1.60.1 are assumptions until the game confirms them. The addon
treats every client API as optional, so a wrong assumption does not break it: it shows up
as a missing section or event. `/hello selftest` lists exactly those.

**Install.** `git archive --format=zip -o dist/HelloForever-0.6.0.zip <0.6.0's commit> HelloForever` (`mkdir -p dist` first); unzip it into
`Interface/AddOns/`, `/reload`. Do this on every machine that
plays, with the same build (the offline pipeline reports it when they differ).

**State on 12 Nov 2026.** 0.6.0 was installed on the development Mac (a real folder now,
not a symbolic link; the SavedVariables of before are in `dist/sv-backup-before-0.6.0/`).
0.7.0 was installed the same day. Seen in the saved data since then: spell names are real
(section 8), Matty Hunter is recorded with `status = "ok"`, and fights were filed again at
every login (fixed in 0.7.1, section 2). No fight has been pulled under 0.7.0 yet, so the
rest of section 8 is open.

## 1. Selftest first

Play normally for a few minutes: a couple of fights, loot something, hand in a quest. Then:

```
/hello selftest
```

| Line | Healthy | If not |
|------|---------|--------|
| events unknown to this client | `PLAYER_TALENT_UPDATE` and/or `CHARACTER_POINTS_CHANGED` may be listed (Classic-era fallbacks). `BAG_UPDATE_DELAYED` listed is fine too: the addon falls back to `BAG_UPDATE`. | `QUEST_TURNED_IN` listed: repeatable-quest turn-ins will be recorded as abandoned (see 3). `TRAIT_CONFIG_UPDATED` listed **and** both talent fallbacks listed: talents only refresh on login / level-up. `DAMAGE_METER_*` listed: fight capture cannot work; stop and report. |
| events registered but not fired yet | Only events whose trigger you have not done yet. | An event still silent after you did its trigger (looted → `BAG_UPDATE_DELAYED`, handed in a quest → `QUEST_TURNED_IN`, spent a talent point → `TRAIT_CONFIG_UPDATED`) does not work the way the addon expects: note which. |
| APIs present | Most of 24. `C_QuestLog.IsComplete` and one of the pet APIs may be missing. | Missing `C_DamageMeter.*` or `C_EncodingUtil.*`: fights are not captured or not compressed. Missing `C_QuestLog.GetQuestObjectives` **and** no quest states other than `unknown`: see 3. |
| snapshot sections not ok | `none`, or `timePlayed=stale` right after login. | A section `unavailable` means its API did not answer: note which. |
| Matty Hunter | `unavailable` without MH; with MH see `04-matty-hunter-contract.md`. | |

The result is also saved as `HelloForeverDB.selftest`, so after a `/reload` the offline
pipeline's copy of the SavedVariables has it. Paste the chat output into the pull request
or issue that tracks this.

## 2. Identity and fight keys

- [ ] `/hello debug` shows the installed version twice (`addon=` and `sourceRevision=`), `schemaVersion=6` and an 8-hex
      `installId` that is the same after a second `/reload`. Seen on 16 Nov 2026 on the bank
      character (0.18.1): the panel's menu is titled `HelloForever 0.18.1`; the chat's trade lines
      pushed the first lines of `/hello debug` out of sight, so the values were read where the
      addon writes them: after `/reload`, `addonVersion` and `sourceRevision` are `0.18.1` (twice
      each), `schemaVersion` 6, and `installId` `2a713bc6`, as before the reload. Seen on 16 Nov
      2026 on the owner's hunter, in `/hello debug`'s own output (the owner's screenshots, after
      the `.lua` files of 0.18.3 were copied in and one `/reload`): `addon=0.18.2
      sourceRevision=0.18.3`, `schemaVersion=6 installId=2a713bc6`. The two versions differ there
      as `docs/code-standards.md` says they do between the copy and the next close. Still to see
      in that output: the same version twice (after the folder is replaced), and the
      `installId` after a second `/reload`.
- [ ] A new fight's key (SavedVariables, `fightLog.days[...].keys`) looks like
      `hf1-<installId>-<unix>-<sid>-1`. Keys written by 0.5.0 are unchanged.
- [ ] A few pulls, a chain pull, and a `/reload` in between: every fight is there once, and
      `/hello fights` lists them.
- [ ] Note the number of fights (`/hello debug`, or the fight window). Quit the game, start
      it again and log in: the number is the same. Before 0.7.1 every login filed the last
      session's fights again (about 30 copies each time).

## 3. Quests

- [ ] A quest with partial progress is `in_progress`; one with everything done is `ready`;
      a fresh one is `accepted`. `unknown` only for quests with no objectives.
- [ ] Abandon a quest: it appears in `snapshot.quests.abandoned`.
- [ ] Hand one in: it does **not** appear in `abandoned`, and its id is in `completed`.
- [ ] Hand in a **repeatable** quest: not in `abandoned` (this is what `QUEST_TURNED_IN` is for).
- [ ] Take an abandoned quest again: its `abandoned` entry goes away.

## 4. Fight context

- [ ] Swap a piece of gear, pull: the fight's `context.gear` is the hash `/hello debug`
      showed before the pull. A second pull in the same gear has the same hash.
- [ ] Two pulls back to back with a gear swap between them: each has its own `context.gear`.
- [ ] Spend a talent point (or respec), pull: `context.talents` changed.
- [ ] No hitch at the start of combat.

## 5. Pet (hunter)

- [ ] `snapshot.pet`: `kind = "hunter"`, name, family, level, Growl with its rank and
      autocast state, happiness, training points.
- [ ] A temporary summon is `kind = "temporary"`; no pet is `kind = "none"`.

## 6. Professions and bags

- [ ] Out of combat, cast a class spell whose name contains a skill-line name (for a
      hunter, Arcane Shot): **no** `profession_cast` event.
- [ ] Fish, mine, skin or pick a herb: one `profession_cast`, then `profession_loot`.
- [ ] A skill-up appears once in `events` as `skill_up` with `skill` and `rank`.
- [ ] Loot several items at once: `snapshot.bags` is up to date after about ten seconds.

## 7. Must not regress

- [ ] `/hello export`: the fight log stays within its budget. Seen on 16 Nov 2026 on the bank
      character: `0 fights, 0 day(s) since -, 0 KB of 3072 KB budget, 0 day(s) trimmed` (it has
      never fought). Still to see: a character with fights, against its budget.
- [ ] Logging out and in keeps the last good snapshot (no zeroed money / level). Seen on
      16 Nov 2026, the logging out half: after a `/reload` and a quit, the bank character's
      snapshot has its money and level 1, every section `ok`. The logging in half is open.

## 8. Pull stats (0.7.0)

Fight a few mobs, `/reload`, and look at a fight's `pull` block in the SavedVariables (or in
the offline pipeline's fight file).

- [ ] `pull.start` and `pull.stop` have `hp`, `mp` and (with a pet out) `petHp`. If they are
      missing, the client keeps them secret at the combat events: note which.
- [ ] `pull.stop.xp - pull.start.xp` is the XP the kill gave (compare with the chat line). If
      it is 0 and the next fight's `start.xp` has it, the XP arrives after combat ends: note it.
- [ ] `pull.target` is the mob you pulled, with its level. Try a pet pull and a mob that
      attacks first: note what the target is then.
- [ ] `pull.casts` has Auto Shot (spell 75) with a plausible count, and the shot that opened
      the fight (`lead` is 1 for an Aimed Shot opener).
- [ ] `pull.petCasts` has the pet's abilities (Growl, Bite or Claw).
- [ ] `spellNames` gives real names.
- [ ] No hitch at the start or end of combat.

## 9. AFK reload (0.8.0): checked, does not work, removed in 0.8.1

Seen on 12 Nov 2026 with `/hlink reloadtest` (HelloLink): `ReloadUI` called from a timer
gave "Interface action failed because of an AddOn" and the UI stayed. A reload needs a key
press or a click on this client.

Still to check, with 0.8.1 installed (a file from 0.8.0 may have the switch on):

- [ ] `/afk` out of combat: no "reloading in 5 s" line, no reload, no error.
- [ ] `/hello afkreload on`: one line saying the reload when AFK is gone and why.
- [ ] `/hello` (the help list) has no `afkreload` line.


## 10. The combat log on by default (0.20.0, #354; 0.20.1, #356)

With 0.20.0 installed (the account held `"auto"` before). Boxes 1 and 3 on the level 1 test character; box 2 in the owner's play (no combat on the test character):

- [ ] `/hello combatlog` says `combatlog = on` after the first load (the one-time switch).
      Not yet seen as output. The saved data of 18:12 holds `combatLog = "on"` and `combatLogOnce = true`.
- [x] The owner's next solo fight in the open world makes the newest `Logs/WoWCombatLog-*.txt` grow.
      Seen on 28 Nov 2026: `WoWCombatLog-112826_144558.txt` began at 14:45:58 and was 14.3 MB at 18:51, after the
      owner's play with 77 pulls.
- [ ] `/hello combatlog off`, then `/reload`: it still says `off`. Then `/hello combatlog on` again.
- [x] With 0.20.1: the first line of the newest `Logs/WoWCombatLog-*.txt` says `ADVANCED_LOG_ENABLED,1` (#356).
      Seen on 28 Nov 2026: `COMBAT_LOG_VERSION,22,ADVANCED_LOG_ENABLED,1,BUILD_VERSION,1.60.1,PROJECT_ID,18`.

**Done when.** The selftest output is recorded, every box above is ticked or has a note
saying what the client did instead, and any event or API that turned out different has an
issue describing it.

## 11. The auction-house depth (0.21.0, #368)

One visit on the companion's character, with 0.21.0 loaded and at least 15 min since the last
request (`HelloForeverDB.auctionAsked`). Read the saved data after the companion's `/reload`.

- [ ] `HelloForeverDB.auction` has `done = true`, `listings` near Auctionator's own count of the
      list (about 30,800 on 28 Nov 2026), and `npc` the auctioneer's creature id.
      Seen on 29 Nov 2026 (the visit of 02:30, the saved data of 02:34): `done = true`, `npc = 15659`,
      `faction = "Alliance"`, 7,260 items, `listings = 342,182`, `bidOnly = 10`, `skipped = 0`;
      every item's levels rise. Not seen: Auctionator's own count of the list to compare with (here
      it sends no replicate request, so it keeps none); where the 30,800 came from is not known.
      The companion compared each item's minimum with Auctionator's newest summary minimum:
      equal for 7,092 of 7,260 items (97.7 %; 96 lower, 72 higher, the two scans being at different
      moments). `realm` was `""`: `GetRealmName()` gave an empty name at that point.
      Not observable (lead decision, 29 Nov 2026): with `replicate_scan_3 = false` Auctionator keeps no
      count of the list, so this box stays open as a note. The minimums above are the cross-check.
- [x] `at` minus the time the house opened is under 240 s (the request may go out up to 150 s
      after the open; the reply and the read must fit in the rest).
      Seen on 29 Nov 2026: Auctionator started its summary scan at 02:30:08 (2 s after the open,
      its `TimeOfLastBrowseScan`); the request went out at 02:31:02 (`asked`, from the timer: the
      client accepts `ReplicateItems` outside an event) and `at` was 02:31:34, about 88 s after the
      open.
- [ ] Auctionator's summary scan finished in the same visit: its saved `TimeOfLastBrowseScan` is
      the visit's, and its database holds that day's prices for items seen in the export.
      Seen on 29 Nov 2026: `TimeOfLastBrowseScan` 02:30:08, which Auctionator writes when the scan
      starts. Its price database of 02:34 holds entries for that day (day 2524 since 1 Jan 2020),
      but earlier visits that day write the same day, so this does not show that this visit's scan
      finished. Still to see: Auctionator's own signal that this visit's scan completed (its "scan
      complete" chat line).
      Not observable (lead decision, 29 Nov 2026): the chat line is saved nowhere, and no screen capture
      runs during the companion's cycles. What does show: HelloForever sends its request only after
      10 s with no browse result, so Auctionator's browse results had stopped by 02:31:02.
- [ ] `/hello debug` or the selftest shows no Lua error from `Snapshot.lua`.
      Not observable (lead decision, 29 Nov 2026): the companion's character runs no error addon, and
      nobody reads `/hello debug` in a cycle. What does show: `done = true` with `skipped = 0`: the scan
      reached its save, and no listing's read failed. Calls made through `pcall` (the request, each
      listing, the realm) hide an error by design, so this does not prove there was none. No error
      counter is added for this.

## 12. Each auction-house visit's steps (0.21.1, #424)

With 0.21.1 loaded on the MacBook Pro's companion character. Read the saved data after the
companion's `/reload` at the slots, and after a hand visit.

- [ ] A slot with a saved scan: its visit in `HelloForeverDB.auctionVisits` has `opened`, `asked`,
      `listed`, `read`, `n` and `saved`, with `asked` and `saved` equal to the `asked` and `at` of
      `HelloForeverDB.auction`, and `n` equal to its `listings`.
- [ ] A hand visit within 15 min of a request: its visit has `skip = "gate"` and `closed`.
- [ ] A slot with a request and no saved scan (if one comes): note which of `listed`, `read`,
      `saved` and `closed` it has, and write the cause on #424.

## 13. What the client saw after a depth request (0.21.2, #424)

With 0.21.2 loaded on the MacBook Pro's companion character. Read `HelloForeverDB.auctionVisits` after the slots'
`/reload`.

- [ ] A slot with a saved scan: its visit has `throttle` counts (at least one `sent` and one `response` are expected
      after the request) and no `nEnd` (the list was read).
- [ ] A slot with a request and no list (if one comes): note its `throttle` counts, its `errors` (numbers and times
      against `asked`) and its `nEnd`, and write them on #424.
- [ ] A visit ended by the slot's `/reload` with the house open has `ended` and no `closed`; one closed first has
      `closed`.

## 14. Each merchant's whole list (0.23.0, #478)

With 0.23.0 loaded. Read `HelloForeverDB.merchants.npcs` after a `/reload`.

- [ ] A vendor with gold prices only (any general goods vendor): its block's `count` equals the rows the window shows
      over all its pages, and three rows' prices match the window (gold, silver, copper as copper).
- [ ] A vendor with honour or mark costs (Captain Dirgehammer, creature 12777, Stormwind): its block exists, and
      for three rows each cost's `count` and kind (honour, a mark) match the window's; note whether the honour cost is
      `currency` (and its id) or `name` only, and write it on #478. If the block is absent,
      the cost getters failed: write that on #478.
- [ ] `filter` and `class` are saved; with the class filter on, the rows are the ones the window shows.
- [ ] Nothing was bought, and the merchant filter is as the player left it.

## 15. Each merchant's whole list, live (HelloForever and HelloLink 0.23.1, and the reader, #481)

With HelloForever and HelloLink 0.23.1 and the reader of #481 running. No `/reload` for these checks. First check
the dwell is 0.1 s: HelloLink keeps it across sessions, and its settings window says "A chunk stays 0.10 s"; if
not, `/hlink strip dwell 10`. At a long dwell an earlier visit's send can still end after the 5 s below and look
like a new read (review of #482).

- [ ] With no vendor open for at least 5 s (so that no earlier read is still going), note
      `curl -s localhost:8787/state | jq -c .merchant` (absent or a key). Open the
      vendor and note the time. Read it again until the pair (`session`, `read`) differs from the noted pair (one field is enough) and its `npc`
      is this vendor (a vendor already named there is no new read); note the time. Write the seconds from the open to it on #481 (the estimate is about 2 s for
      20 rows with two costs each).
- [ ] `curl -s localhost:8787/merchant`: `whole` is `true`, `npc` is the vendor, `count` equals the rows the window
      shows, and three rows' prices and costs match the window.
- [ ] Close the vendor and open another: `/merchant` keeps the first vendor's read until the second one's read
      comes, then names the second vendor. Open the first vendor again: its earlier read is not sent again as new
      (`read` goes up only with a new read of this visit).
- [ ] After the next `/reload`, the saved block of the last vendor has the same rows and costs as its `/merchant`
      read (the saved data is the backfill).
- [ ] Nothing was bought, and the merchant filter is as the player left it.

## 16. The probe's sheet and pet auras (HelloLink 0.23.1.1, #489 step 1)

On the mini, with a hunter and its pet, by the owner's play (the MacBook Pro's character has no pet and fights
nothing: the trading session, 3 Dec 2026), with HelloLink 0.23.1.1's `Probe.lua` installed (both Macs since 3 Dec
2026, 12:35). A plain login, a first fight and the next logout give the two runs; the steps below make them clean. The mock client checked each line's form, a secret named and an error kept in its place; only the game
says which values this client gives, keeps secret, or lacks.

- [ ] Before the `/reload`: the hunter's pet is summoned and alive, and has exactly one helpful aura the player can
      name (for example a buff from the hunter or the party): the probe gives the fields of the first aura only
      (review of #490). Note the aura and the time.
- [ ] `/reload`; wait at least 10 s out of combat (the `login` run). Then pull one mob with the pet out and fight
      for at least 2 s (the `combat` run, a second into the first fight of the UI session).
- [ ] `/reload` again (or log out), so the saved data is written.
- [ ] This lane reads `HelloLinkDB.probe` (read only) and posts on #489: from the `login` and the `combat` runs, the
      `sheet` line (does `UnitStat("pet", i)` give four values; does `UnitAttackPower("pet")` give base, pos and
      neg; which values are `<secret>` in combat) and the `auras pet` lines whole (the noted aura's `spellId` and
      `n` at the login; in combat `n`, and `aura <i> <secret>` when a secret aura ended the scan); from
      `eventsSessions` of the session between the two reloads, the counts of `UNIT_AURA` and the stat
      events by unit, with the session's length.
- [ ] No other change: the strip, HelloForever's saved data and the fight records are as before.

## 17. Object 28's gossip, bank and flight map; the interact key (HelloLink 0.23.1.2, #571)

With HelloLink 0.23.1.2's `.lua` loaded (the game's next start, or a `/reload` the owner or a lane makes for its own
reason; never a step made for this check). Read the reader's `/state` objects while the walker's walks, the trading
session's cycles or the owner's play open these windows; no step here makes one open. The mock client checked the
form; only the game says that the events come and that `UnitGUID("npc")` names the NPC.

- [ ] A gossip window (an innkeeper, a guard): object 28's `gossip` gives that NPC's creature id and an `at`; it is
      `null` again when the window closes.
- [ ] The bank: `bank` with the bank NPC's creature id; `null` when it closes. The bank objects 16 and 22 as before.
- [ ] A flight master's map: `taxi` with its creature id; a gossip before it may close at the map's open.
- [ ] `at` is not after the time section of the first frame that carries this version of object 28 (a sanity
      check only: the strip dates its frames, not the open event, so "within one update of the event" is shown
      by the mock client's test, not here). Compare `at` × 1000 modulo 65536 with the time section, which wraps
      every 65.536 s, and allow 1 ms for the rounding of each.
- [ ] The probe's `hunter` line (`HelloLinkDB.probe`, read only, after the next logout): `GetBindingKey("INTERACTTARGET")`
      and `GetCVar("SoftTargetInteract")`; post both on #571 and send them to the walker session.

## 18. The auction scan asked at the open (HelloForever 0.23.2, `/hello scan fast`; 0.23.4)

On the MacBook Pro only, with 0.23.3's `.lua` loaded (the trading session's slot `/reload`): scan fast is on there by
HelloTrade's `strip scan on` (no line to type). One slot, the trading session's batch as usual. Read `HelloForeverDB.auctionVisits` after
the slot's `/reload`; the trading session sends its F8 time, its scan time, the strip's place row time and any search
`noanswer` or `busy` of that slot. The mock client checked the logic; only the game shows the times and the costs.

- [x] The visit with a request: `asked` 2 to 4 s after `opened` (server time). 6 Dec 2026, the 00:18 slot (0.23.3,
      the MacBook Pro's `auctionVisits`, saved at the trading session's F9, which its report gives as 00:18:55): `opened`
      00:18:00, `asked` 00:18:02. The visit before it in the same `auctionVisits` (scan fast not yet loaded): `opened`
      23:48:03, `asked` 23:49:02, 59 s later.
- [x] `listed` − `asked`: 35 s (00:18:02 to 00:18:37), shorter than the 53 to 95 s of the 4 visits before it. `saved` − `read`: 6 s
      (00:18:37 to 00:18:43) against their 8 to 10 s. `n` 401,563. The read is now the part after the server's list:
      0.23.4 reads it cheaper and records its CPU time and frames (`ms`, `frames`); the next scan with it shows them.
- [x] The scan is saved whole: `HelloForeverDB.auction.done` true, `at` 00:18:43 = `saved`, 401,563 listings, 0
      skipped. The trading session's report: the strip's place row at 00:18:43 (7,352 items), its scan time 53.8 s
      from its F8 at 00:18:01 (140 s before).
- [ ] 0.23.4, the next scan with it: `ms` and `frames`, and `saved` − `read` against the 6 s above. The owner's target:
      the scan saved about 1 s after the server's list.
- [ ] The cost of a frame of 10,000 reads: not measured by these steps. Before the setting goes on a machine a person
      plays, measure the game's frame time during the read (the client's own frame rate; the reader's captures are
      not it).
- [ ] Auctionator's browse in that slot: `TimeOfLastBrowseScan` (its save) still moves or not. The trading session
      accepts a smaller or missing browse row.
- [x] No search of the batch ends `noanswer` or `busy` where the slots before it had none. The trading session's
      report: 13 `price` and 1 `search` in the 00:18 batch, all `ok`; 0 `noanswer`, 0 `busy`.
- [ ] 0.23.5, the first visit with `retried` (no list 30 s after the request): `retried` − `asked` (30 s), then
      whether `listed`, `read` and `saved` follow and when, or more `errors` after `retried`, and `nEnd`. A list after
      `retried` does not tell which request it answers. Also the first visit after it within 15 minutes of `retried`:
      `skip` "gate" is HelloForever's own gate, not the server's.
- [ ] 0.23.5, a visit with `retried` and a list (scan fast on, and one with it off): whether the client replaces the
      list while it is read. The read takes the count at its start and reads on, so a list replaced between frames
      could mix two lists in one saved scan (a mock client does). The visit log cannot show it: `lists` counts the
      whole visit and `listed` is the first event only. A check needs each list event's time against `read` and
      `saved`, which is not recorded yet; decide on a guard only after that is measured.

## 19. Keyboard focus for an app reader (HelloLink 0.23.1.4 and the reader 44212bf, `docs/STRIP.md` section 8)

With HelloLink 0.23.1.4's `Strip.lua` loaded and reader 44212bf (or a later main) on that Mac, on the reader's state
(`fast`). Each check reads `focus.box` and `focus.gains` together; both must be there (a frame with no gains section
has no `gains`). Seen so far: the MacBook Pro's `/state`, about 04:00 on 6 Dec 2026, `"focus": {"box": 0, "gains": 9}`
(`plan/README.md`, Installed now).

- [x] With no edit box focused, `focus.box` 0 and `focus.gains` present (the MacBook Pro, about 04:00 on 6 Dec 2026).
- [ ] With the chat's box open, `focus.box` 1, `focus.gains` one more than before it opened, and the state's chat bit
      8192 set.
- [ ] With the mailbox's recipient box focused (or the auction search box), `focus.box` 1, `focus.gains` one more, and
      the chat bit clear.
- [ ] After the box loses focus (Escape or a click on the world), `focus.box` 0 again in the next frames, and
      `focus.gains` unchanged.
- [ ] Press Enter, type a letter, press Enter, faster than a frame if the hands allow: `focus.gains` is one more after
      it, and `focus.box` is 0 before and after.

## 20. The game's frame rate on the strip (HelloLink 0.23.1.5 and the reader, `docs/STRIP.md` section 8)

With HelloLink 0.23.1.5's `Strip.lua` loaded and the reader built from the same main on that Mac, on the reader's
state (`fast`). Spec #409's live baseline (`docs/specs/409.md` section 11) reads the game's frame rate here.

- [ ] `"rate": {"fps": n}` is there, and `n` is within 1 of the game's own frame-rate display (Ctrl+R) at the same time.
- [ ] The rate group moves with the game's frame rate: lower the game's foreground frame-rate limit (System, Advanced), and `fps`
      falls to the cap within 2 s; set it back, and `fps` rises again.

These checks prove delivery only: the value reaches the reader and moves with the game. How often the addon calls
`GetFramerate()` (once a second) is proven by the mock's call count in `tests/strip1_addon_test.lua` ("GetFramerate is
read once a second"), not here: two calls can give the same value, so `/state` cannot count them.

## 21. The soft interact target on the strip (HelloLink 0.23.1.6 and the reader, `docs/STRIP.md` section 8)

With HelloLink 0.23.1.6's `Strip.lua` loaded and the reader built from the same main on that Mac, on the reader's
state (`fast`). The walk session reads it to end a walk facing an object.

- [ ] Far from any object or NPC: `"soft": {"entry": 0, "kind": 0}`. A missing `soft` group here means the client
      cannot say; record it and tell the walk session.
- [ ] At a mailbox, facing it within reach: `kind` 1 and the mailbox's
      game-object entry; turned away from it, `kind` 0 again within 1 s.
- [ ] At an NPC: `kind` 2 and the NPC's creature id.
- [ ] Record the first reading's time and the entry ids seen, and send them to the walk session.
- Result (the walk session's report, 7 Dec 2026, the trading session's test at 02:21 on the mini): at a mailbox in
  Stormwind, `kind` 1 and entry 696264, the same in 42 reads through a whole turn of the body (6.48 rad); the interact
  key there opened the mailbox (the owner, 02:25). So the client answers the token. Turned away, `kind` 0 within 1 s
  was not seen: the target stayed through the turn. The NPC and far-away items are still open.

## 22. The soft target's name hash on the strip (HelloLink 0.23.1.7 and the reader, `docs/STRIP.md` section 8)

With HelloLink 0.23.1.7's `Strip.lua` loaded and the reader built from the same main on that Mac, on the reader's
state (`fast`).

- [x] At a mailbox, facing it within reach: `"soft"` has `"nameHash": 52900` (the hash of "Mailbox"). `nameHash` 0
      there means the client gives no name for a game object on the `softinteract` token; record it and tell the
      walk session. No `nameHash` there means the client could not say: the call missing, failing or secret, or no
      string.
- [ ] At an NPC: `kind` 2 and no `nameHash` (by design).
- [ ] Send the result to the walk session.
- Result (the walk session's report, 7 Dec 2026, 03:28:21 on the mini, HelloLink 0.23.1.7 and reader 010000f): at
  the mailbox, `"soft"` gave kind 1, entry 696264 and `"nameHash": 52900`, the hash of "Mailbox". So the client
  names a game object for the `softinteract` token, and the walk's hash of the data's name matched it. The first
  item is done; the NPC item is open.

## 23. A lost target leaves object 2 at once (HelloLink 0.23.1.8, `docs/STRIP.md` section 6)

With HelloLink 0.23.1.8's `Strip.lua` loaded, on the reader's state.

- [x] Target an NPC, wait 10 s, press Escape. Object 2 (`objects.target`) becomes `null` within about 1.5 s of
      the fast block's has-target flag going off (up to 1.2 s more when a large object's send is under way). Record
      the times of both and send them to the walk session.
- Result (the reader's records `2026-12-07-0438.jsonl` and `2026-12-07-0407.jsonl` on the mini, 7 Dec 2026;
  frames about 0.1 s apart; each time is the record's first frame plus the frame's offset): with HelloLink 0.23.1.8 and
  reader 010000f, in the trading session's 04:48 slot (record of 04:38), the has-target flag went
  off at 04:48:28.340 and at 04:50:38.979; object 2's `null` came in the same frame each time. With 0.23.1.7, in the
  04:18 slot (record of 04:07), the flag went off at offset 208.110 s (04:18:29.235) and the `null` came at offset
  212.667 s, 4.557 s later. The trading session reported
  Escape at 04:50:24, 04:50:45 and 04:50:58; the flag stayed on through the first. The walk session's report (its `walk.jsonl`): its row after a soft-interact start at 04:50:38.59 gave target
  15659; it then pressed Escape (key 53) at uptime 1313435.134. The trading session's report of HelloTrade's log:
  "mailbox open" at 04:50:39 (whole seconds) with uptime 1313435.897. So that Escape came between 04:50:38.237 and
  04:50:39.236, and the flag went off at 04:50:38.979, inside that span: the order of the two is not known from these.
  The walk session then gave that Escape's clock time: 04:50:38.936 (Unix 1796619038.936, within 0.01 s; its offset
  from uptime to Unix from 143 key uptimes of its 04:50 ticks in `walk.jsonl`). The reader's frame before, at
  04:50:38.856, had the flag on. So the Escape came between that frame and the flag-off frame, 33 to 53 ms before the
  flag-off frame. Neither report names another input in that span; the flag change itself is known only to lie
  between the two frames. The flag showed a target from 04:49:20.357; object 2 named NPC 15659 (type Humanoid) at
  04:49:24.870, 74.066 s before the Escape.
  What the check measures, the `null` against the flag-off, holds for this loss whatever cleared the target: the same
  frame. The check is done on that measure. The cause of the 04:48:28.340 loss is not recorded. At 04:49:20.357 the flag
  came on, and object 2 came at 04:49:24.870.

## 24. The replicate list's count and one item's rows (HelloForever 0.23.6 and 0.23.7, `/hello scan probe`)

With 0.23.7's `.lua` loaded on the trading machine and no key typed: `settings.scanProbe` absent from the trading
account's `HelloForeverDB.settings` (0.23.7 runs the probe on the build's default item 279938). Read the settings in
the saved file before the slot. One slot with a scan, the trading session's batch as usual. Read
`HelloForeverDB.auctionVisits` after the slot's `/reload`. The mock client checked the logic; only the game shows what
the client's list holds.

- [ ] The visit with a scan: `n`, `nSave` and `nEnd`. A count that grows from `n` to `nEnd` shows only that the list
      had more listings later, not which ones.
- [ ] `probe`: `done` or `cut`, `n`, `lists`, `found`, `raised` and its rows. Then the same for `probeEnd`. A `cut` of
      the close's pass with a changed count suggests that the client empties or changes the list at the close;
      `probe` is then the record.
- [ ] Evidence for "the list lacks the lot" needs a pass with `done`, no `lists`, no `raised` and `found` under 21,
      with the lot in none of its rows. Anything less (`lists`, `raised`, a `cut`, more than 20 found) leaves the
      question open. The lot in a pass's rows but not in the saved scan, with the same lot in the server's search,
      supports "the list was not whole at its first event"; a `bidOnly` listing is not in the saved scan either.
- [ ] Against the trading session's `price 279938` in the same slot (its time, and the 2-unit lot it shows): the lot
      in `probeEnd`'s or `probe`'s rows, or in neither while the counts hold.
- [ ] The game's frame time during the passes: not measured by these steps (the reader's captures are not it).
- [ ] 0.23.7's default: both `probe` and `probeEnd` carry `item` 279938, and `settings.scanProbe` is still absent
      after the slot's `/reload` (the default is not written).
- [ ] To end it: a build without the default (or, on a machine where a person may type, `/hello scan probe off`, which
      then reads `false` in the settings after a `/reload`, and the next visit has no pass).

Results. The first slot: 15:48 on 9 Dec 2026, on the MacBook Pro (0.23.7 since 15:29:07). The trading session read
the saved file of 15:52 and sent the figures. This lane read them by the boxes above. The boxes stay open until the
question is settled.

- The visit: `nSave` 341,164 and `nEnd` 0. The save pass's `n` was 341,164. The close's pass read `n` 0, `found` 0
  and no rows. An observation only: at the close event the client's count was 0. When and why it fell is not
  known, and the close's pass gave no `done` or `cut` in the report. So the save pass is the only pass that
  returned rows.
- Not reported, so not checked: the visit's first `n`, each pass's `item`, and the close pass's `lists` and
  `raised`.
- `probe`: `done` 2 s after the save, `lists` 11,706, `found` 4, no `raised` key (no read raised). Its rows (count
  and buyout): 17 at 141,491; 15 at 124,845; 3 at 24,966 (the trading account's own lot); 1 at 8,322. None has
  `hasAllInfo`. The 2-unit lot at 1,590 a unit is in none of them.
- Not evidence for "the list lacks the lot": `lists` was 11,706, not 0.
- The stopping rule: the probe runs for the visits of 9 and 10 Dec 2026. At the end, apply the evidence box above
  to both passes of each visit (`probe` and `probeEnd`); a pass with no `lists` key had no list events, as one with
  `lists` 0. If no pass meets that box in a slot with a `price 279938` reply, the trial ends inconclusive, and a
  build without the default ends the probe in a later daily swap.
- No `price 279938` came in the same slot. The trading session's batch has no read-only price row. Its gate's price
  takes the first owned item, and a 279938 quote comes only with an order row of the analysis lane for that item. So
  this slot does not show whether the lot was still in the house.
- `settings.scanProbe` was absent in the 15:52 save, after the slot's `/reload`: the default is not written. This
  is one part of the default's box; each pass's `item` is not checked.
- The cause stays open. The trading session reads the next visits with a probe and says when a `price 279938` reply
  falls in the same slot.

The end of the trial (the trading session's report, 11 Dec 2026):

- Two slots on 10 Dec 2026 had a `price 279938` reply on the MacBook Pro: the 08:48 slot (reply at 08:52) and the
  17:48 slot (reply at 17:54).
- The trading session's read-only watch of the visits ran on the mini, the trading machine on 9 Dec 2026. Its log
  ends at the 9 Dec 19:48 slot, so it never copied the MacBook Pro's visits.
- The MacBook Pro's saved file keeps the last 8 visits. On 11 Dec 2026 they start at 10:18, so the visits of those
  two slots are lost.
- So no pass of 9 or 10 Dec 2026 was read in a slot with a `price 279938` reply. By the stopping rule, the trial
  ends inconclusive. The cause of the missing 2-unit lot stays open.
- HelloForever 0.23.8 removes the default item. With no stored choice, a visit makes no pass. A new trial needs a
  stored item id or a new default, a watch on the trading machine, and an end date.
- The boxes above stay unticked: no pass was read against a same-slot price.

The check of 0.23.8 on each Mac, after its install:

- [ ] The game loaded 0.23.8: the saved `sourceRevision` reads `"0.23.8"`.
- [ ] `settings.scanProbe` is absent from the account's `HelloForeverDB.settings` (read in the saved file).
- [ ] One visit with `saved` and `closed`; after the slot's `/reload`, that visit in `auctionVisits` has no `probe`
      and no `probeEnd`.

The boxes stay open until both Macs pass. Results:

- The MacBook Pro passes all three, in the 12:48 slot on 11 Dec 2026 (0.23.8 installed at 12:24). The trading
  session read the save written at 12:51:57 at the game's close and sent the keys. This lane read the same file and
  the trading session's copy of its visits.
  - The save has `sourceRevision` `"0.23.8"` (2 lines) and no `scanProbe` key.
  - The visit opened at 12:48:01 has `saved`, `closed` and `nSave` 317,888, and no `probe` or `probeEnd`. The visit
    opened at 12:50:32 (`skip` `"gate"`) has neither. The visits of 12:18 and earlier (0.23.7) still have both.
- The mini: open. It needs a visit with a scan there.

## 25. Speed, pitch and breath on the strip (HelloLink 0.23.1.9 and the reader, `docs/STRIP.md` section 8)

With HelloLink 0.23.1.9's `Strip.lua` loaded and the reader built from the same main on that Mac, on the reader's
state (`fast`). The walk session asked for them (9 Dec 2026) for swimming, riding and diving.

- [ ] Standing out of combat: `"speed": {"ydx100": 0}`. Running: 700 at the default run speed (the probe gave
      `GetUnitSpeed` 7 as the run speed); on a mount or with an aura, the faster value. No `speed` group out of combat
      means the client could not say: record it.
- [ ] In combat: is there a `speed` group? The probe of 0.8.3 found `GetUnitSpeed` secret in combat, so none is
      expected.
- [ ] Look up and down: does `"pitch"` change (`angle` small up, just under 65536 down)? No `pitch` group means this
      client has no `GetUnitPitch`, or keeps it secret: record which, and tell the walk session.
- [ ] Swim under water: `"breath"` with `max` 600 (60 s), `left` falling, `flags` 1. Come up: what `flags` and `left`
      say while the bar refills (the timer's scale then is not checked), and all zeros once the bar is gone.
- [ ] Send the result to the walk session.

## 26. The party section on the strip (HelloLink 0.23.1.10 and the reader, `docs/STRIP.md` section 8)

With HelloLink 0.23.1.10's `Strip.lua` loaded and the reader built from the same main on that Mac, on the reader's
state (`fast.party`). `docs/specs/685.md`, part A5, asks these questions; the known bits are the probe. Any character
in a party of two or more will do. No key is pressed for the check: the reads only.

On the owner's word of 11 Dec 2026 (no live test before the work goes on; facts from the internet), A5 now has
answers from the sources (`docs/specs/685.md`, A5, "Answers from the sources"). These boxes stay open: the healer's
first real fight in a party confirms them. Nothing waits for them. Limits of these boxes: a clear known bit can come from a nil, a
secret or a failed read, so it does not say which; and `follow` 255 can come from an unreadable GUID as well as from
the event's name.

- [ ] Alone, out of combat: `"party"` with `"follow": 255` (after a load), `"roster": 0`, `"keys": 0` and one unit,
      `player`, with `known` 195, or 199 when `UnitThreatSituation` gives a number (the range bits 8, 16 and 32 are
      never known for the player).
- [ ] Join a party: `roster` goes up by one, and `units` gains `party1` (and more). Right after the change the reader's
      `more` shows the party's triples `null` (black) for a moment, then their health again.
- [ ] Out of combat, in a party: for each party member, record `known`. Bit 128 of `auras` and the known bits 64 and
      128 say whether `C_UnitAuras.GetAuraDataByIndex` gave a whole read with `name` and `dispelName` (A5, question 2).
      Put a buff on the member (Power Word: Fortitude, or the group version): its missing bit (1) clears.
- [ ] Out of combat, in a party: bit 8 (heal range) known only on a character that knows Lesser Heal; bits 16 and 32
      known when `CheckInteractDistance` answers.
- [ ] In combat, in a party: record `known` for each unit. Which of bits 1, 2, 4, 8, 16 and 32 stay known answers A5
      question 1 (dead, aggro, heal range, the interaction distances readable or secret). Expected: `auras` 0 and the
      known bits 64 and 128 at 0 (no scan in combat).
- [ ] Target a party member and type `/follow`: `follow` is that member's slot (1 to 4). Then `/follow` on a unit not
      in the party: 5. Move to stop following: 0. A `follow` of 255 right after `/follow` with a target means
      `AUTOFOLLOW_BEGIN` gave no name, or another one, on this client (A5, question 3): record it.
- [ ] Send the result to the companion's lane (the healer's policy is theirs), and update `docs/specs/685.md` A5.

## 27. HelloCast's keys (HelloCast 0.1.0 and HelloLink 0.23.1.11, `docs/specs/685.md` part B)

With HelloCast 0.1.0 and HelloLink 0.23.1.11 installed (the game closed for the install: HelloCast is a new add-on
folder) and the reader built from the same main on that Mac. A priest in a party of two or more, out of combat
first. `docs/specs/685.md`, B4, asks these questions.

On the owner's word of 11 Dec 2026, B4 now has answers from the sources (`docs/specs/685.md`, B4, "Answers from
the sources"): CTRL is the Control key, ALT the Option key, Command is `META`. One press makes at most one
`CastSpellByID(spell, unit)` call (none for an empty party slot). Whether the cast succeeds, in combat too, and which rank lands are for these
boxes. The manifest names the rank bound, not the rank cast: record the rank the game shows cast
(the combat log) to check it. They stay open for the first real use; nothing waits for them.

- [ ] Before the first `/hcast on` of the load: `/hcast` prints off, generation 0 and no key; the party section's
      `keys` is 0 and the reader's state has no object 31 (absent, not null). Another character on the same account
      stays off (the setting is saved per character). A HelloCast error at the load (an unknown event) is a fail.
- [ ] `/hcast on`: `keys` goes to 0 for about 0.5 s after a frame with 0 is up, then to 1 (or the next generation);
      object 31 then holds the same generation, `mods`, and each bound row with the highest rank the priest knows.
- [ ] At `/hlink strip dwell 100` (a frame a second): `/hcast off`, and record that the keys still cast until a frame
      with `keys` 0 has been up for 0.5 s. Set the dwell back after.
- [ ] Which Mac key the client reads as CTRL and ALT (Control or Command; Option): press `CTRL-NUMPAD1` and
      `ALT-NUMPAD1` and record on whom each casts (B4, question 1).
- [ ] On a Mac with no numpad: the keeper posts a numpad key code (NUMPAD1). Record whether the client takes it as
      NUMPAD1 (B4, question 2).
- [ ] One press of NUMPAD1 casts Lesser Heal once on the player, never twice (both click edges are registered).
- [ ] `SHIFT-NUMPAD2` casts Heal on party1 with no change of target, also while the priest follows someone.
- [ ] In combat: `SHIFT-NUMPAD2` casts on party1 (B4, question 3). `/hcast off` in combat changes nothing until the
      combat ends.
- [ ] `/hcast off`: `keys` goes to 0, and 0.5 s later the keys do nothing (the game's own binding for NUMPAD1, if
      any, comes back); object 31 is now null (not absent). `/hcast on` again gives the next generation, never 1
      again within the load.
- [ ] Send the result to the companion's lane, and update `docs/specs/685.md` B4.

## 28. The paint probe: secret combat values to the screen (HelloLink 0.23.1.12, `/hlink probe paint`)

`docs/SECRETS.md` lists the values the client keeps secret and the ways an add-on may hand a secret to the screen;
`docs/specs/685.md` A5 asks which of them work on this client, and which reads stay plain in a fight. With HelloLink
0.23.1.12 installed on the mini (the game closed: `Paint.lua` is a new file in the `.toc`). Any class can run it:
the owner's hunter with its pet, in a party with at least one other player who has a pet if one can be had. Alone,
only the player, pet, target and target's target rows fill. A unit that is not there (no pet, a pet dismissed or
dead and gone, an empty party slot) has a black, empty row and no count; dismiss and call the pet once to see it. Record the fights with the walk session's recording of
the game's window (the reader's frames), not single screenshots: the panel changes every 0.2 s.

The panel, 160 units from the top: twelve rows, each with its unit token at the left (player, pet, party1 to party4,
partypet1 to partypet4, target, targettarget). Squares, in order: range by vertex colour, range by colour (green in
range, red out), range checked, distance checked (white checked, grey not: then the range and distance beside them
mean nothing), dispel type (a debuff the player can dispel), debuff type (any debuff), the mob's target (green when
the target's target is this unit), dead (green when dead). Bars, in order: distance (full at 40 yards), threat (0
to 3), threat on the target (0 to 3), threat per cent on the target, health (against its own maximum), power
(against its own maximum), health missing and heals coming and absorbs (full at 2000 hit points), cast, channel,
speed (full at 14 yards a second).

- [ ] `/hlink probe paint on`: the panel as above. A Lua error at `on` or at an update is a fail; record its text.
- [ ] Out of combat, beside the game's own party frames: a party member's and a party pet's range squares go green
      in range and red out of it (walk 50 yards away and back); the checked squares white; the distance bar grows
      as they walk away. The health and power bars agree with the game's own bars.
- [ ] A party member below full health: the health missing bar's length, against 2000 hit points, agrees with the
      game's frame (its maximum less its health).
- [ ] A heal cast on a party member by another player: the heals coming bar grows while it is cast. An absorb
      shield, if one is cast: the absorbs bar.
- [ ] A cast and a channel by the target: its cast or channel bar runs.
- [ ] Moving: the player's speed bar half full at a run (7), fuller mounted; the pet's moves with it.
- [ ] In a fight: the unit the mob attacks has the mob's target square green and the full threat bars; with the pet
      holding the mob, the pet's row has them and the hunter's is lower; record when it changes over (Growl off, or
      a Distracting Shot). The threat per cent bars agree with the order.
- [ ] A debuff on the player, the pet or a party member: its debuff square takes the colour of its type (Magic 1,
      blue; Curse 2, green; Disease 3, cyan; Poison 4, red: the strip's digits; these type numbers are this
      client's to confirm). The dispel square does the same only when the player can dispel it (a hunter: never).
- [ ] A unit that dies: its dead square goes green; its other squares and bars stay as the client gives them.
- [ ] `/hlink probe paint off`, `/reload`, then read `HelloLinkDB.paintProbe`: for each candidate and state (`in`,
      `out`, `unknown`), the reads and their kinds (`secret`, `number`, a plain `true` or `false`, `checked` or
      `not checked`, `nil`, …) with the read's first error; the draws (drawn; `empty`, a widget only cleared because there was nothing to show; failed) with the draw's first error (a read can
      answer while the client refuses to draw it); and `byUnit`, the same by unit kind. Record them in
      `docs/SECRETS.md` (the "Measured here" and "The strip now" columns), and tell the companion's lane which
      values can be carried.

Result, 10 Dec 2026 (HelloLink 0.23.1.12 on the mini; the owner's hunter and its pet, solo, so no party rows).
- The counts: `HelloLinkDB.paintProbe`, started at 12:12:18 (its `at`), in the account's SavedVariables file of
  12:38:17 (the file's modification time); 6,585 reads in combat
  and 14,316 out for each candidate. No draw failure counted. The aura ids failed in every read in combat, for every
  unit (the error the probe kept: "Auras cannot be accessed when secret while tainted"); those are the only failed
  reads. Whether an uncaught Lua error showed in the game was not recorded.
- The recording, filed on the NAS as `recordings/2026-12-10-walker/paint-121046/`: its `sync.txt` gives 4,989
  frames, each joined to a strip line. The walk session's message to this lane at about 12:40 on 10 Dec gives the
  start (12:10:46), the span (1,648 s, so about 3 frames a second) and the samples the capture tool dropped when
  busy (7,820).
- Read plain in combat: the mob's target for every unit; dead and connected; the client's answer to
  `CheckInteractDistance(unit, 4)` (true for the target in 1,316 of 1,690 reads, false for the player and the pet in
  every read; no distance measured apart); threat state and threat per cent for the player and the pet (or nil).
  Through `targettarget`, `UnitThreatSituation` alone plain (1,356) or nil (83); both calls against the target secret
  (1,356) or nil (83); distance as a number,
  checked for the player and sometimes the target's target. Secret, and drawn with no draw failure counted: health,
  power, health missing, heals coming, absorbs, range and its checked flag, speed in combat; a cast's and a
  channel's time came as an object and `SetTimerDuration` took it.
- One frame in combat checked by eye against the game's frames: health, power and health missing agree at the
  frame's resolution (the pet's missing health about 1,040 of 2,000 against 1,042; the target's health 57 per cent
  against 57). The pet's three threat bars are full and its mob's-target square green while the game shows the pet
  as the mob's target; the game gives no number to check the pet's threat bars against (the tooltip's 16 per cent threat is the
  player's).
- Still open: whether an uncaught Lua error showed in the game (not recorded; the panel showed); the party rows (a party member and its pet), the range squares' colours, a heal coming and an
  absorb, a cast bar's run, the change-over of threat, a debuff's colour against its type, the dead square on a
  death, and telling the companion's lane which values can be carried (after this record merges).

## 29. The threat section: who the mob attacks (HelloLink 0.23.1.13, strip section 14)

`docs/specs/685.md` A6 and `docs/STRIP.md` (the threat section). With HelloLink 0.23.1.13 and a reader that knows
section 14 installed (the game closed for the add-on: a `.toc` change). The owner's hunter with its pet; later a party
with a member and its pet. Read `/state` (`fast.aggro`) beside the game's own frames, or the walk session's recording
with the strip.

- [x] Out of combat, no target: `mob` 0; each `pct` 254; `state` 254 for a unit on no mob's list, and for each party
      unit with no member (the client gives nil).
- [x] A target with no target of its own: `mob` 0 (whether such a target attacks anyone was not checked).
- [x] In a fight, the pet holding the mob: `mob` 2 and the pet's `state` 3 with `pct` 100.
- [x] The mob turning from the pet to the player: `mob` 1 and the player's `state` 3 (seen in the record; which
      action turned it was not recorded).
- [ ] Growl off or Feign Death until the mob turns to the player, each act's time recorded.
- [ ] Each frame's time against a recording, to see how soon the section follows the game.
- [ ] In a party: a party member or its pet held: `mob` 3 to 10 by the unit; party units' `state` and `pct` plain, 254 (nil) or
      255. Record which, as `docs/SECRETS.md` asks (the party rows of section 28 too).
- [ ] A frame too long for its row leaves the party and threat sections out together, never one without the other.

Result (10 Dec 2026, 21:10:44 to 21:50:44, the mini, reader c195cd47 and HelloLink 0.23.1.13; the owner's hunter and
its pet, solo, a party not possible). The reader's `/events` stream, its lines with `aggro`, `threat` or the target's
target kept with a time stamp (21,517 states; on the NAS with the other recordings, not in the repository). Each
state kept has the `party` and `aggro` groups. `fast.aggro`: an initial reading and 261 changes; over the 262
readings `mob` was 2 151 times, 1 73 times, 0 36 times, 255 twice.

- No target: `mob` 0 in all 3,734 such states; in 3,629 of them each `state` and `pct` was 254 (the rest had a
  state from another mob).
- The pet holding the mob: `mob` 2 with the pet at state 3 and per cent 100, or at state 2 (tanking, not secure)
  while the player was at state 1 with per cents from 76 to 100. The mob on the player: `mob` 1, seen with the player
  at 3/100 and once at 2/43 (21:49:06.832).
- Agreement over 2,328.2 s (from the first reading to the last change; the record goes on 71.6 s more, all `mob`
  0), the rule: the unit `mob` names is at state 2 or 3, and `mob` 0 agrees. Agreement
  2,286.7 s in 21 spans; one `mob` 255 span of 1.5 s; 19 mismatch spans, 40.0 s in all. The four longest (12.6, 12.3,
  5.5 and 4.2 s) are `mob` 2 with the client giving nil (254) for both per cents: the target's target was the pet,
  and the target was attackable throughout; its hostility and why the per cents were nil are open. The
  others last under 0.9 s, at change-overs. So `mob` says whom the target targets, not that a mob attacks: a
  reader needs the per cents too.
- Per cent 255 (not known) in 68 states (15 of the change records), at most 15 states in a row, next to change-overs,
  for a unit at state 1 or 3. The strip does not tell a secret, a failed read or a value outside 0 to 100 apart;
  which it was is open.
- Not done: the party rows (no party possible), Growl or Feign Death timed, how soon the section follows the game
  (no recording), and a frame too long for its row.

## 30. The where probe: the client's map pins and nearest positions (HelloLink 0.23.1.14, `/hlink probe where`)

HelloLink 0.23.1.14 installed with the game closed (`Where.lua` is a new file in the `.toc`). Any class, the open
world, a few hostile mobs near the character. Record the game window by its id (one window), not the display.

- [ ] `/hlink probe where on <id>`, with the object id of a herb or a mineral near the character (a second `on`
  starts the counts afresh, so give the id at the first one), no target: the window at the top right, a white pin at
  its centre (the player).
  A Lua error at `on` or at an update is a fail; record its text. "No UnitPositionFrame" in the reply: record it.
- [ ] Walk and turn: the white pin stays at the centre and its facing turns with the character.
- [ ] Target a hostile mob 10 to 30 yards away, out of combat: a yellow pin, and red pins for the nameplates shown.
  Their offsets from the centre match the mobs' places around the character (16 x zoom of the zone map). Record
  which kinds get a pin: player, target, nameplates.
- [ ] The nearest creature row names the target's creature id; its three texts show x, y and distance, or `-`.
- [ ] Pull the mob (in combat): do the yellow and red pins stay and move with the mobs? Does the row still answer?
- [ ] The nearest object row: x, y and distance of the herb or mineral, or `-`; out of combat and in it.
- [ ] `/hlink probe where off`, `/reload`, then read `HelloLinkDB.whereProbe.results`: for each call and state
  (`in`, `out`), `ok`, `failed` with its first error, `reads` (number, secret, nil), `drawn` and `empty`.

Pass for the direction (the owner's way 2, 13 Dec 2026): red pins for hostile nameplates in combat, at their places.
Then the strip can carry them (the reader finds the pins in the window). A fail leaves the spawn estimate as the
fall-back (way 3).

**Result, 13 Dec 2026, the mini (HelloLink 0.23.1.14, a hunter in Western Plaguelands, the run from 00:37:24, its `at`; the
file written at 00:47:22, its modification time): in the one capture, only the player's pin; in combat the counts
only.** From `HelloLinkDB.whereProbe` and one capture of the game window (window 65305, 00:45, out of combat, a
Skeletal Flayer targeted ahead of the character, its nameplate shown; its distance not measured):

- Updates: 2611 out of combat, 64 in combat (about 13 s, at 0.2 s an update). No call that the
  probe counts failed.
- `AddUnit` took every unit with no error: the player 2611 + 64, the target 1236 + 64, the nameplates 638 + 64
  (out + in). `ClearUnits` and `FinalizeUnits` ran each time.
- The capture showed only the player's white pin at the window's centre: no yellow pin, no red pin. The counts do not
  say which units the update just before the capture added. So, in that capture, the client drew no pin for the
  target or its nameplate; why is not known. In combat no capture was taken: what it draws there is not measured.
- The player's map position: a plain number in every update, in combat too.
- `ClosestUnitPosition` with the target's creature id (1783 in the
  capture; the owner said in chat that a second mob was targeted, its id not recorded): nothing back (`nil`) in all 1869
  calls, out of and in combat, never an error. `ClosestGameObjectPosition`: not tried (no object id given).

The spawn estimate stays the direction's fall-back (way 3). Still open: a capture in combat, and the object call.

## 31. The aura probe: the client's own aura container (HelloLink 0.23.1.15, `/hlink probe aura`)

HelloLink 0.23.1.15 installed with the game closed (`Aura.lua` is a new file in the `.toc`). Any class, the open
world, a hostile mob to fight, a buff on the character (a hunter's aspect will do), and a debuff of the character's own
to put on the mob. Record the game window by its id (one window), not the display.

- [ ] `/hlink probe aura on [target spell id] [player spell id]` at the first `on`: the slots are made once, so a
  later `on` keeps them (`/reload` to change the ids). With no ids, only the two slots for the first aura. The window
  below the minimap: two rows, `target: your debuffs` and `player: buffs`.
  A Lua error at `on` or at an update is a fail; record its text. "No CustomAuraContainerTemplate" in the reply:
  record it.
- [ ] Out of combat, with a buff on: the player row shows the buff's icon, a green bar for its time left and a blue
  bar for its stacks (empty for one stack of five). Watch the green bar fall.
- [ ] Target the mob: the target row is empty until a debuff of yours is on it.
- [ ] Pull the mob and put your debuff on it (in combat): does the target row show its icon, and does the green bar
  fall with its time? Does the player row keep its buff and bars?
- [ ] Change target in combat and back: the target row follows.
- [ ] `/hlink probe aura off`, `/reload`, then read `HelloLinkDB.auraProbe.results`: for each setup step, `ok` or
  `failed` with its first error; for each slot and state (`in`, `out`), `shown` (`drawn` shown, `empty` hidden,
  `reads` boolean or secret, `failed` with its error when the client denies the read) and the duration bar's value
  kind.

Pass for the reader (`docs/SECRETS.md` section 4.1): in combat, the client fills a slot and moves its green bar.
Then a reader can measure an aura's presence and time left from the window, and the strip can carry auras that the
add-on cannot read itself.

**Result, 13 Dec 2026, the mini (HelloLink 0.23.1.15, a hunter in Western Plaguelands): pass for the reader.** From
`HelloLinkDB.auraProbe` (the run from 01:37:11, its `at`; the file written at 01:46:53, its modification time), an
earlier run that the owner started in combat (its `at` 01:28:51, saved at 01:31:56), and captures of the game window
(window 65999) at 01:29:19, 01:38:36, 01:41:52, 01:41:58 and 01:42:04:

- Setup in combat (the earlier run): the containers and both slots were made. Each later setup step failed at its first call
  on the button, with "Attempt to access forbidden object from code tainted by an AddOn": the place step at `SetSize`
  (its `SetPoint` did not run), the icon step at `CreateTexture`, and each bar step (the bar's own creation or its
  `Set...Bar`; the error does not say which).
  The window showed only the two labels (capture at 01:29:19).
- Setup out of combat (the run from 01:37:11): every setup step ran with no error (containers, slots, place, icon, duration bar, stack
  bar). The stack bar was made and given to the button; it was not seen to move (no stacking aura). At 01:38:36, out of combat, the player row showed a buff's icon (one with no time left shown under it in the
  game's buff bar) and two empty bars.
- In combat, with the owner's sting on the target: at 01:41:52 the target row showed the sting's icon and a green bar
  about one fifth long; at 01:41:58 the same bar about three quarters long; at 01:42:04 the row was empty (the mob dead
  or the sting ended; not seen which). So in combat the client fills a slot and moves its bar. HelloLink never sets the bar's value; its calls in
  that time were the target refreshes (`UpdateAllAuras`) and the read attempts, all logged below.
- The bar grew between the two captures (about 22 % to about 76 % of its length, 6 s apart), where the probe asked
  for the time left (`Enum.StatusBarTimerDirection.RemainingTime`). Not measured: whether its length is in proportion
  to the time gone, and why it grew (the enum missing on this client, or the option not taken). A hypothesis to
  check: the time left is one minus the bar's fraction of the aura's whole duration (a fraction, not seconds).
- The add-on's own reads: out of combat each button's `IsShown` and each duration bar's `GetValue` gave a secret
  (1747 each); in combat each was refused with the forbidden-object error (987 each). The target refresh ran 18 times
  out of combat and 16 in combat, with no error.

Next: the aura section for the reader, made out of combat at login, at fixed places beside the strip (roadmap).
Still open: the bar's direction and scale, the stack bar with a stacking aura, a slot with a spell id.

## 32. The aura area beside the strip (HelloLink 0.23.1.16, `docs/specs/719.md`)

The add-on half of #719. The reader does not read the cells yet; these steps measure what the reader's read needs.

1. Install HelloLink 0.23.1.16 with the game closed. Log in out of combat. Expect: below the row (12 pixels below its
   top on the mini, 22 on the MacBook Pro) a black row of cells, with the marker (white, grey, then 8 squares) at its
   left. Capture the game's window by its id and check the marker reads layout 1.
2. Read object 32 in the reader's `/state` `objects`: its `state` is `set`, its `cells` list the 10 hunter cells, and
   its `layout` equals the marker's number.
3. Put Serpent Sting on a target and let it run out, capturing the window by its id about every 3 s. Expect: cells 1
   and 7 grey with a white fill while the sting is on, black after. Record the fill's length against the time since
   the cast, to settle the bar's direction and scale (the probe saw it grow while it asked for the time left).
4. Measure, on the same captures, the grey and the white levels against the strip finder's white and black squares.
   Do it on the mini and, at its daily swap, on the MacBook Pro. These are the levels for `docs/specs/719.md`
   section 7 (`grey`).
5. In combat, type `/hlink strip at 0 4`. Expect: the reply says it is held; the row and the cells do not move. After
   combat both move; the area is hidden for about 0.2 s and comes back with the next marker number.
6. `/reload` in combat. Expect: object 32's `state` is `waiting` and no cell is drawn; at the end of combat the area
   is made and the state is `set`.
7. `/hlink auras off`: the area hides and object 32 says `off`; `/hlink auras on` brings it back with a new layout.
8. With the trade area shown (HelloTrade on), move the row down (`/hlink strip at 0 10`) and up (`/hlink strip at 0 0`),
   out of combat, capturing the window by its id after each. Expect: no capture shows a cell or the marker on a line of
   the trade area, at its old or its new place.
9. In combat, `/hlink auras off`, then `/hlink strip at 0 10`. Expect: the area stays shown until the end of combat and
   the move is held (the reply says so); after combat the area is hidden and the row moves.
10. The reader's half (`docs/plans/719.md`, step 2; a reader with `reader/hellolink/src/auras.rs`). First set
   `level::GREY` and `level::WHITE` there from step 4. During step 3, read `/state`'s `auras` beside each capture.
   Expect: cells 1 and 7 `there: true` while the sting is on, `false` after; each time cell's `fill` within 0.03 of
   the bar measured by hand on the same capture; during the 0.2 s of step 5's re-layout every cell `there: null`.
11. HelloLink 0.23.1.19: in combat, change the window's width by a few pixels. Record the reader's own frames
   frame by frame from a second before the resize to a second after it (a frames order with `every` 1, `docs/STRIP.md`
   section 10, `docs/specs/409.md`; not a screenshot), and for each frame write its size, the marker's number and
   `/state`'s `auras`.
   Expect: the first frame of the new size, and every one after it, shows the marker's squares 2 to 9 all grey
   (layout 0), and every cell is `there: null`, before object 32 says `stale`; at the end of combat a new layout (never
   0 mod 256) and cells again. A frame that decodes with the old marker and the new geometry is a P1: open a follow-up
   (void the marker before the first frame of the new size, or have the reader refuse such a frame).

Result: not run yet as a whole. Read on 21 Dec 2026 from seven saved captures of the mini's game window (13 Dec 2026, 16:02 to
16:27 with HelloLink 0.23.1.16, 21:05 and 21:07 with 0.23.1.18; 2560 x 1440, 1 pixel a game pixel, a class with no cells of its own):

- Step 1, the part on the mini: seen in all seven. The marker is 12 pixels below the row's top at the left (white, grey, then
  layout 1), and six black cells lie from line 18, each 100 pixels long with 4 between.
- Step 4, a part: the marker's grey is 108 of 255 in the file, which has the display's own colours. In sRGB, the
  colours of the reader's window stream, it is 119: 0.47 on the finder's black (0) and white (255). That is a conversion,
  not a frame of the reader's stream. The bar's own grey and white were not seen, so `level::GREY` stays 0.5: a bar's plain grey
  adds nothing to the fill at either value (`reader/hellolink/tests/auras.rs`).
- Step 8, a part: the two captures of 21:05 and 21:07 show the trade area on lines 8 and 9, and the aura area from line 12.
  No cell and no marker is on a line of the trade area. The row stood still; the moves of step 8 are open.
- Not seen: an aura on, a fight, the bar's direction and scale, the 4/3 scale, the MacBook Pro. Steps 2, 3 and 5 to 11 are open.

## 33. The fight section: pet dead, target interact answer, threat against the target (HelloLink 0.23.1.17, strip section 15)

`docs/STRIP.md` (the fight section) and `docs/SECRETS.md` section 3 (RA2). With HelloLink 0.23.1.17 and a reader that
knows section 15 installed (the game closed for the add-on: a `.toc` change). The owner's hunter with its pet. Read `/state` (`fast.fight`) beside the game's own frames, or the reader's record of the fight.

- [ ] Out of combat, the pet alive, no target: `known` has bit 1; bit 2 known with flags bit 2 clear (if the client
      answers false with no target), or not known: record which; both states 254.
- [ ] A target in front, walked from far to near: flags bit 2 goes from 0 to 1 near 28 yards (the client's answer only).
- [ ] In a fight, the pet holding the mob: the pet's state against the target 3 (or 2); the player's 0 or 1; both plain
      (not 255) in most frames. Record the counts of 254 and 255, as section 28 did.
- [ ] The pet killed (or dismissed, then the "has pet" flag clear): flags bit 1 set with known bit 1 while the pet is
      dead. Record what the client answers for a dismissed pet.
- [ ] A frame too long for its row leaves the party, threat and fight sections out together.

Result: not run yet.

## 34. Syndicator's bank and mail on the strip (HelloLink 0.23.1.18, object 33)

`docs/specs/735.md` and `docs/STRIP.md` section 6, object 33 (RA16, #735). With HelloLink 0.23.1.18 and Syndicator
installed (the game closed for the add-on: a `.toc` change). Any reader: object 33 is a JSON object as any other. Read
`/state` (`objects.33`) beside the game.

- [ ] At login, before the bank is opened in this session: object 33 is there with `"source": "Syndicator"`. Record
      `bank` and `mail` as they come (Syndicator's saved data from earlier sessions, or `null`).
- [ ] Open the bank, then close it and walk away: `objects.33.text` still holds the bank's items, summed by id, the
      same ids and counts as object 16 showed while the bank was open. Record which layout gave them: Syndicator's
      bank tabs (`bankTabs`) or its bank bags (`bank`) (open question of #735; `/dump
      Syndicator.API.GetByCharacterFullName(Syndicator.API.GetCurrentCharacter()).bankTabs[1].slots` shows whether
      the tabs hold slots).
- [ ] Open the mailbox, then close it: `mail` holds the attachments as Syndicator saw them. Take one item: `mail`
      changes within about 2 s of Syndicator's next scan.
- [ ] Move an item in the bags with the bank closed: object 33 is built again (a new version) only if its bank or mail
      changed; its text stays the same otherwise.
- [ ] Without Syndicator (disabled, `/reload`): no object 33 in the directory.

Result: not run yet.

## 35. The sheet (object 34) and the pet in object 26 (#489 step 2)

`docs/specs/489.md`. With the code PR's HelloLink and a reader that knows object 26's revision 2 (the reader first,
then the add-on; the game closed for the add-on: a `.toc` change). The owner's hunter with its pet, by the owner's
play: no `/reload` is a step. Read `/state` (`objects."34"`, `objects."26"`) beside the game, or after the session
`hellolink replay` over the reader's `--record` file, the lines with `"id": 34` and `"id": 26`. These answer the
open questions of #489 (its redesign comment of 3 Dec 2026).

- [ ] At login, out of combat, the pet out: object 34 has `player` and `pet`, `secret` `[]`. Record whether each
      `stat` holds four values with the second equal to the first plus the third plus the fourth, for the player and
      for the pet. Record whether `armor`'s second is the effective armour of the character sheet.
- [ ] What each attack power field means (`ap`, `rap`, and the pet's `ap`; the order base, pos, neg is the wiki's,
      not confirmed). Compare each with the character sheet's attack power and its tooltip (base, plus and minus).
      Then take a buff whose tooltip names melee attack power only, and one whose tooltip names ranged attack
      power only: record which of the three values moves in `ap` and in `rap`. A debuff that lowers attack power, if
      one comes, should move the third. Record whether the pet's pos and neg are ever not 0 (a buff on the pet).
- [ ] Take a buff (or Camp Benefits, 1229741): a new version of object 34 within about 2 s (later while its last
      version waits to be sent), with a later `at`; its `pos` values change. Object 26 shows the buff with `points`:
      record the values, `[]`, `null`, or "format 253, cause unknown" out of combat. A 253 has more than one cause (a
      failed getter, a whole secret aura, a secret `spellId`, `name`, `expirationTime` or `points`), and the add-on
      keeps none (`HelloLink/Strip.lua` 493-497, 1089-1091). No read today names `points` alone (`HelloLink/Probe.lua`
      does not read it), so a 253 leaves the question open; name `points` secret only from a later read that names it.
- [ ] Dismiss the pet: object 34's `pet` is `null`; object 26 has no `pet`. Call it again: both come back.
- [ ] In a fight: record the `secret` list of each version made in combat (which getters are secret), and that object
      26 is format 253 (`secret` true in `/state`) with the pet's last auras kept from before the fight.
- [ ] Over the session: the versions of object 34 a minute in the record, out of combat and in combat. After the
      session's own logout, the counts of `UNIT_STATS`, `UNIT_ATTACK_POWER`, `UNIT_RANGED_ATTACK_POWER`,
      `UNIT_RESISTANCES`, `UNIT_PET` and `UNIT_AURA` by unit in `HelloLinkDB.eventsSessions` (read only).
- [ ] Post the results on #489; update `docs/SECRETS.md`'s stats row from them.

Result: not run yet.

## 36. The strip's outbox and its counts (HelloForever 0.23.9, #449 step a)

What the mock client proved: `tests/fights_harness_v4.lua` section 31 (O1 to O8). Nothing reads the outbox until
HelloLink's object 30 (`docs/plans/449.md` step (b)); the whole path's live acceptance is step (d). This check is for
the add-on alone, after the install (`Outbox.lua` is a new file: the game closed for it).

- [ ] `/hello fights test`: one line of counts (`0 waiting` after a login with no fight), and no Lua error.
- [ ] `/hello fights test on`, then one fight: one chat line with the fight's key, `rev 1` and a SHA-256 of 64 hex
      digits. `/hello fights test off`, one fight more: no such line.
- [ ] `/hello fights test big`: "test record ..., N deflated bytes" with N from 4,010 to 4,029 under the client's own
      Deflate (the mock's Deflate stores and does not shrink, so this N is not proved offline). Record N.
- [ ] `/reload`: the saved `fightStrip` has `stored` with the session's records (the big record included) and the
      counts; after the reload, `/hello fights test` shows `stored this session 0`.

Result: not run yet.

## 37. Object 10 again after a login (HelloLink 0.23.1.22)

What the mock client proved: `tests/strip1_addon_test.lua`, the checks "after a login, object 10 goes whole once again
every 5 s for 60 s" and the ones after it (a reload, an unsent version, a stall and a reset). This check is the live
one, on the mini, at the swap that installs it: a game start between slots (`reader-check.sh`).

- [x] After the login: the reader's `/state` has `objects["10"]` with the character's `guid` within the open's wait.
      17 Dec 2026, the 15:48 slot's open: the slot log's "GUID ok" at 15:46:07.
- [ ] In the reader's record of that start (read with `record-chunks 10`, not `hellolink replay`): object 10 comes
      again, about every 5 s, for the first 60 s after the login, and not after. Partly seen, the window not proved:
      the login's time is not measured, so neither the window's start nor its end is. 17 Dec 2026, record
      `2026-12-17-1533.jsonl`: one version (7d42), 3 chunks, sent whole 15 times (each of 1/3, 2/3 and 3/3 read 15
      times). The login's own time is not in the record; the nearest measured time is the strip's first frame,
      15:46:02.5 (the reader's `start:` note in its log). The sends' first chunks, by the record's `t`: 15:46:06,
      15:46:14, :17, :19, :21, then 15:46:26, :31, :36, :41, :46, :51, :57 (5 to 6 s apart), then 15:47:20, 15:48:13 and
      15:49:08 (53 s, then 55 s apart). Which rule began each send is not
      measured; the record holds the times only. No send came at the 5 s pace after 15:46:57, 54.5 s after the strip's first
      frame. Cost: 3 chunks, 0.3 s a send at the default dwell (smaller than the 5-chunk estimate of `docs/STRIP.md`,
      row 10, for a 583-byte object 10).
- [ ] The next stall of the capture after a login, if one comes: the GUID within about 5 s of the stream's first frame
      fed (the reader's `start:` note), not a round later. Not seen yet: this open had no stall. macOS's capture
      service (replayd) was restarted at 15:30:26 (the lead session's record). Its Health lines (`log show`,
      `screenframeCount`, one line about every 5 s) for its one capture session: 1 frame a line to 15:46:03, then 220
      to 287 a line (154 once, at 15:48:28) to 15:49:23; the slot log's "game closed" at 15:49:35.

Result: a 5 to 6 s pace is seen live (17 Dec 2026, 15:46:26 to 15:46:57), then none. The 60 s window needs the
login's own time (not in the record or the reader's log); the stall case stays open until a stall comes after a login.

## 38. The talent tree's shape (object 35, HelloLink 0.23.1.23)

What the mock client proved: `tests/strip1_addon_test.lua`, the checks "object 35: ..." (the text from a double of
the fields of the client's API documentation, a failed or secret read null and not kept, one read a UI session, null
past 200 nodes). The doubles follow the documentation, not this client: what it really gives is this check's. On the
mini, at the swap that installs it: a game start between slots, the reader's `/state` read after the login.

- [ ] `objects["35"]` holds `tree`, the three tabs with their names, and a node for each talent of the class: the
      count of nodes against the class's talent frame.
- [ ] Each bought node of object 10 (`nodes`, by spell) has a node in object 35 with the same spell and `most`.
- [ ] The places: the distinct `y` of the nodes and their step (a tier), and the distinct `x` within a tab (a column).
      Record both steps here; a reader's tier and column come from them.
- [ ] The edges: each node with an edge, its `type`, against the frame's arrows (a prerequisite talent).
- [ ] The gates: which of `conds` (a node's, or `gates`') holds the points needed in the tab (`spent` with the tab's
      `currency`), against the frame's tiers (the points a tier on this client are not measured: record them from the frame).
- [ ] The size: the object's chunk count in the reader's record (`record-chunks 35`), at most 12.
- [ ] The caps: the tabs (at most 8), each node's groups (8), entries (4), edges (8) and condition ids on one list (8),
      the conditions (100) and the gates (20) are under the caps of docs/STRIP.md row 35, so nothing is left out.

Result, 21 Dec 2026 (partly run). The mini, reader 8620fc0f and HelloLink 0.23.1.23 (installed 15:28:03 to
15:28:04), client 1.60.1.71542. No game start between slots: the reader's `/state` was read at 16:18:52, during
the 16:18 slot, right after its scan was proved (16:18:36, `slot-wait.sh`; the game started at 16:15:14, `ps`).
The record `records/2026-12-21-1528.jsonl` was read with `record-chunks 35`. The character is a warrior with no
talent point spent.

- [x] `objects["35"]` (format 1, not stale): `tree` 1117. The tabs are `[11650, "Arms", null]`, `[11657, "Fury",
      null]` and `[11670, "Protection", null]`: no tab gives a currency. Nodes: 53 (tab 1 17, tab 2 18, tab 3 18).
      Each node has one spell, and no spell is `null`. The sum of `most` is 143. Not compared with the class's
      talent frame: no look at the frame in this check.
- [ ] The join with object 10 is not tested: object 10's `talents` gave `spent` 0 and no `nodes`. It needs a
      character with talents bought.
- [x] The places. `y` has 7 values in each tab, 2130 to 5730, a step of 600 (a tier). `x` has 4 values in each
      tab, a step of 600 (a column): tab 1 1020 to 2820, tab 2 5020 to 6820, tab 3 9080 to 10880. A tab's columns
      start at a new offset, so the column in a tab is `(x − the tab's least x) / 600`. The least x is measured
      only on this class.
- [x] The edges: 8 (tab 1 four, tab 2 two, tab 3 two), each of `type` 2. Each goes from a node to a lower node
      in the same column: 2 edges go 1 tier down, 6 go 2 tiers down. Not compared with the frame's arrows. That
      `type` 2 is a prerequisite is shown by this layout only.
- [x] The gates: `gates` is `[]`. Each node of tiers 2 to 7 names one condition, and tier 1 nodes name none (8
      nodes: 3, 2 and 3 a tab). Each tab has its own 6 conditions, all `[id, 0, 3820, spent, null, false]`, with
      `spent` 5, 10, 15, 20, 25 and 30 for tiers 2 to 7: 5 points a tier, from the client's data, not from the
      frame. All 18 conditions name currency 3820, the same in each tab. Whether that `spent` counts the tab's
      points or the whole tree's is not shown by these data.
- [x] The size: 7 chunks (six of 128 bytes and one of 54), at most 12. Three versions in this record, no
      chunk dropped.
- [x] The caps: tabs 3 (cap 8); each node one tab, at most 1 spell, 1 edge and 1 condition id (caps 8, 4, 8, 8);
      conditions 18 (cap 100); gates 0 (cap 20); nodes 53 (cap 200). Nothing is left out.

## 39. The account and its characters (object 36, HelloLink 0.23.1.24)

What the mock client proved: `tests/strip1_addon_test.lua`, the checks "object 36: ..." (the BattleTag null, then read
again at the client's events and the safety net; the register from old and new entries; a level up; a secret or failing
read; a long register cut to fit). `BNGetInfo` and its two events are from the client's own friends window (the
forever-branch mirror `Ketho/wow-ui-source-forever` at 28a0b34); `BNGetInfo` answered in the game on 22 Nov 2026
(`plan/05`, section 28). When it first answers after a login is this check's. On the mini, at the swap that installs
it: a game start between slots, the reader's `/state` read after the login.

Never write the BattleTag, a character's name or a GUID here: write "as the account's" or "not", and counts.

- [ ] `objects["36"]` is there and not stale; `tag` equals the account's BattleTag. Record how long after the login
      the first `tag` that is not `null` came, and whether a version with `null` came before it.
- [ ] `characters[0]` is the character in the game: its `guid` equals object 10's, and `class`, `race`, `level` and
      `faction` are right; `at` is this login's time.
- [x] The other characters: the count against the game account's entries under a GUID in `HelloLinkDB.seen`. One not
      logged in since 0.23.1.24 has `null` for its class, race, level and faction.
- [ ] A second character of the account logged in: it comes first, and the one before it keeps its values.
- [ ] A level up, when one happens: `level` and `at` change, without a `/reload`.
- [x] The saved `HelloLinkDB` after a `/reload` or a logout does not have the BattleTag (search the file for it).
- [x] The size: the object's chunk count in the reader's record (`record-chunks 36`), at most 12.

Result (22 Dec 2026, the 01:18 slot on the mini, the reader's record and `/state`; times in London): object 36 came
whole at 01:16:24, 27 s after the login (its `at`, 01:15:57) and 22 s after the strip's first frame, with the tag set;
the reader saw no earlier version with `null`. `characters[0]` has object 10's GUID, class and race, and `at` is the
login's time. Two characters, as many as the account's entries under a GUID in the saved register; the one not logged in
since 0.23.1.24 has `null` for its class, race, level and faction. The saved file of 01:22:55, after the logout, does not
have the tag. 2 chunks. Not checked: the tag against a second source; `stale` was not recorded; `level` and `faction`
against the game. Open: the first box (the tag, `stale`); the second (`level`, `faction`); a second character's
login; a level up.

## 40. Prices of the stored bank and mail (object 22, HelloLink 0.23.1.24)

What the mock client proved: `tests/strip1_addon_test.lua`, the checks "object 22: ..." of #769 (the stored items
priced at Syndicator's update; a fault in its record or no Syndicator gives the prices of the bags and the gear; too
many stored items are cut, never the bags' or the gear's). On the mini, at the same swap as section 39, with
Auctionator and Syndicator loaded and the bank closed.

Never write a character's name or the stock here: write counts.

- [ ] Each item id of `objects["33"]` (bank and mail) has a row in `objects["22"]`. Record both counts. If some are
      left out, they are the highest ids, and no id of object 4 or object 14 is among them.
- [x] `objects["22"]` is format 1, not 254. Record its chunk count (`record-chunks 22`), at most 12.
- [ ] After the bank or the mail changed (a move at the bank, a mail taken), object 22 has a new version with the new
      item within about 10 s.

Result (22 Dec 2026, the 01:18 slot on the mini, the reader's record; times in London): proved for the mail. The
character's stored bank was empty. At first the stored mail was empty too, and object 22 had 44 rows. A new mail item
reached object 33 at 01:22:03; 1.9 s later object 22 had 45 rows, the new one that item, with a price. The item was not
in the bags. Format 1, 3 chunks. Open: the stored bank's items; a cut of the highest ids; a change at the bank.

## 41. The auction rows' links: level and suffix (HelloForever 0.23.10, a one-time probe, #778)

What the mock client proved: `tests/linkprobe_test.lua`, removed in 0.23.11 (the counts, the looks, the budget, one pass and at most 3 tries, no
request, the saved scan the same). What the game's links hold is open. On the mini, after its swap. No typed line is needed.
Read `HelloForeverDB.auctionLinks` when the first slot with a saved scan has ended and the game is closed. Then the trading
session searches each key of `samples` in its next slot, and the record is read again (`house`).

Never write a character's name or its own stock here: write counts. The limits below are the trading session's (22 Dec 2026).

- [ ] The record has `done`. With `cut`: write where, and wait for the next visit (at most 3). With `over`: no go as it is.
- [ ] The time: `ms` at most 3,000 and `maxMs` at most 50. No command of the trading session was answered late because of it, by
      its own record of that slot.
- [ ] Equal keys: in `house`, at least 20 pieces of at least 5 item ids, with 2 or more suffixes on at least 3 of them, all
      `same`. One `differ` is a no go until it is explained.
- [ ] Missing links: `suffixed` of the second look at most 2 % of (`suffixRows` + the last look's `suffixed`). Write every look's counts. Above
      2 %: no go for prices; write whether the third look helped.
- [ ] The size: `keys`. At the model on #778 (7 bytes a key, about 4,260 bytes a chunk) 80 chunks hold about 48,000 keys. Above that,
      only the ids of a list are sent.
- [ ] Write `n`, `rows`, `frames`, `suffixKeys`, `suffixIds`, `mostKeys`, `mixedIds`, `levelIds`.

The end of the trial: HelloForever 0.23.11 removes `LinkProbe.lua`, its test, its call and `HelloForeverDB.auctionLinks`.
The answer goes to #778: a scan by key, or why not.

Result (22 Dec 2026, the 05:18 slot on the mini, the saved record read with the game closed at 05:23): no go, by the limits above.
The first pass ended by itself (`done`, `tries` 1).

- **Equal keys: no.** No link had a suffix (`suffixKeys` 0, `suffixRows` 0), so `samples` was empty and no search was made; `house`
  was empty too. The parser read the right place: in the 3,088 links of this Mac's saved files the 7th field is empty as well.
  Where the enchant is (counted 22 Dec, 05:31, in the links that the add-ons saved on this Mac, each different link once): 54
  links have a name that ends in a random enchant, of 8 kinds. Each link has one bonus id, the same for each piece of a kind, and
  no two kinds share one: Agility 12728 (41 links), the Falcon 12724 (4), Spirit 12730 (2), Stamina 12731 (2), the Eagle
  12718 (2), Healing 12919, the Monkey 12721 and the Owl 12720 (1 each). A link of a kind with another bonus id would
  contradict this. The house's own suffix numbers, in the trading session's log, are others (14300 to 14337). Whether each
  bonus id has one suffix number is not proved.
- **Missing links: not answered as asked.** The limit is for the random-enchant rows, and none could be told. Of all 106,035 gear
  rows (`rows`), with no link: look 1 57,374 (54 %), look 2 30,443 (29 %), look 3 21,648 (20 %). The third look helped.
- **Time: inside the limits**, with no room for a fourth look: `ms` 2,915, `maxMs` 21.6, `frames` 171. Whether a command
  of that slot was answered late: the trading session's record, not read here.
- **The size: not known.** `keys` 4,347 and `ids` 4,347 are without the enchants (`mostKeys` 1, `levelIds` 0). `n` 247,109, `lists` 96,522
  (the client's list events during the pass).

A scan gives no price by key. The price of one piece's own key stays with a `search ID LEVEL SUFFIX`. HelloForever 0.23.11 takes the
probe and its record out.

## 42. Four records for a journey view (the event ring, HelloLink 0.23.1.25, #787)

What the mock client proved: `tests/strip1_addon_test.lua` (the values, the burst of kills, the record that comes late, two
deaths). What the game sends is open. Needs live play by the owner; a trade slot can show only `loading`. No typed line is
needed: read the reader's log for `the first ring event`, which gives the Unix time and the event. Never write a character's
name here.

- [ ] `quest`: a quest turned in gives one event with that quest's id.
- [ ] `loading`: a loading screen gives one event. Write what came for a hearthstone, a portal or an instance's door, and a
      summons (`summon` is `true`). Write also whether a login gives one.
- [ ] `kill`: a kill gives `npc` and `by`. Write whether `by` or `npc` is `null` (the client kept it secret), and whether a kill
      by another of the party gives none.
- [ ] `killer`: a death by an NPC gives `death`, then `killer` with the NPC's id. `clock` is within 1 s of the fast block's `clock` at the
      `death`. Write the seconds between the two.

Result: not run yet.

## 43. The minimap's marks by point (HelloLink 0.23.1.26, `/hlink probe minimap`, #794)

`Minimap.lua` is a new file in the `.toc`: install with the game closed. What the mock client proved:
`tests/hellolink_minimap_test.lua` (the grid, the four units, an answer at once or a frame late, secrets, a refusal). What the
client answers is open. The outcomes: names and places in plain text, and HelloLink can give the marks with no pixels; or
nothing, a refusal or secrets, and the reader's finder on the minimap's pixels is the way (roadmap line 25).

The scan asks 1,396 points, one a frame (about 23 s at 60 frames a second), and ends by itself. Stand still, with a mark on the
minimap: a tracked herb or mineral, or in a town a mailbox or another service with its tracking on. Keep the mouse off the
minimap.

- [ ] `/hlink probe minimap`, and one picture of the game's window by its id during the scan. A Lua error is a fail: record its text.
- [ ] After "done": `/reload`, then read `HelloLinkDB.minimapProbe`. For each unit and read (`centre, now, out`): `asked`, `data`,
      `nothing`, `secret`, `failed` with its first error.
- [ ] The right unit is the one whose `hits` lie at the marks of the picture: a hit is `{right, up, text}` as parts of the
      minimap's radius. Data in every unit at the same points, or at all points, is the mouse's own answer: no pass.
- [ ] `now` against `after`: with the same hits in both, the client answers at once. When only `after` fits the picture, it
      answers a frame later.
- [ ] `radius` (yards) times a hit's distance, against a mark whose distance is known (walk to it, by the map point `x`, `y`).
- [ ] The same in combat (`in`).

Write counts and the marks' kinds here, never a player's name: a hit's text can hold one.

Result: not run yet.

## 44. A waypoint from outside (HelloLink 0.23.1.27, `hellolink write --way`, #799)

`Way.lua` is a new file in the `.toc`: install with the game closed. What the mock client proved: `tests/hellolink_way_test.lua`
(the fields, the refusals, a click, the arrival, a fight, an instance, a `/reload`). The mock follows the client's own code; what
the game does is open. The request and the answers: `docs/STRIP.md` section 12.

- [ ] Write a request for a point about 100 yards away, on the map where the character stands, with the session of now. Open the
      world map. Object 37 says `shown`, the pin stands on the right place, the name is at the top of the screen. A Lua error is a
      fail: record its text.
- [ ] Close the map. Write whether the game draws its arrow with the distance.
- [ ] A fight: the arrow and the name go, object 37 says `paused`. After it both come back.
- [ ] Walk to the point. Object 37 says `arrived`, and the pin and the name go. If it stays `shown`, the client gives no arrival
      for a user waypoint: the click is then the only way, and `docs/STRIP.md` section 12 must say so.
- [ ] A second request, then a click on the name: `cleared`, and the pin goes.
- [ ] A pin set by hand, then a request: `refused`, `own`, and the pin by hand stays.
- [ ] A request, taken, then a `/reload`: the pin, the name and `shown` are back.
- [ ] In an instance: a request is `refused`, `restricted`.

Result: not run yet.

## 45. The sheet and the auras a fight was pulled with (HelloForever 0.24.0, #489 step 3)

`Sheet.lua` is a new file in the `.toc`: install with the game closed. What the mock client proved:
`tests/sheet_context_test.lua`. The mock's events and getters follow the client's documentation, not a measurement: which
events this client fires, and what it keeps secret, is open. The owner's hunter with its pet, by the owner's play. A `/reload` is
no step: read the ids on the strip (object 30's records, `context`), and the blobs after the session's own logout.

- [ ] `/hello selftest`: `C_UnitAuras.GetAuraDataByIndex` is there. No Lua error at login: record the text of any.
- [ ] Out of combat, 5 s after login: `/hello debug` has `context sheet=s-… auras=a-…` with an age, and `pending=no`. An
      `auras=-` or a `pending=yes` that stays is a fail: a read fails out of combat.
- [ ] Take a buff, then `/hello debug` 2 s later: both ids changed when the buff changes a stat, only the auras' id when not.
- [ ] Two fights with nothing changed between them: the same two ids, a later `sheetAt` and `aurasAt`, no `pending`. A new auras
      id: compare the two texts, and record what differs (`points` or `source` that changes by itself makes blobs grow).
- [ ] A fight right after a buff on the pet (more than 2 s): the record's sheet has the pet's attack power with the buff in its
      own place, and the auras have the buff under `pet`. Compare it with the character sheet and the pet's tab.
- [ ] A chain pull (the next fight less than 2 s after the last): `pending` is true.
- [ ] A fight with the pet dismissed: `"pet":null` in both texts.
- [ ] Join: for one fight, take the version of object 34 that the reader held at `sheetAt`, take `at` and `ms` out, and compute
      the djb2. It equals `context.sheet`.
- [ ] After the session's logout: the count of `sheet` and `auras` blobs beside the count of fights, and the saved file's size
      beside the day before. Record both.
- [ ] In a fight: no Lua error, and no drop in the game's frame rate that was not there on 0.23.11.

Result: not run yet.

## 46. The learnt recipes, saved (HelloLink 0.23.1.28, #833)

`Recipes.lua` is a new file in the `.toc`: install with the game closed. What the mock client proved:
`tests/hellolink_recipes_test.lua`. When this client fills the list, and which events it fires, is open: the probe saw an empty
list at the window's first two events (`plan/05`, the 2.5.1 box). By the owner's play. Read the saved file after the session's own
logout, and print only counts.

- [ ] The Cooking window opened for a few seconds, then a logout: `HelloLinkDB.recipes` has profession 185 with a time, the rank, and
      learnt and not learnt ids. No Lua error. No record: `HelloLinkDB.recipesUnread` says why.
- [ ] A second profession opened in the same window: its own record, and Cooking's stays.
- [ ] One learnt and one not learnt recipe of the window, each in its own list.
- [ ] A recipe learnt at a trainer with no profession window open: after the logout it is in `learned`, and `at` did not change.
- [ ] Another player's profession link opened: no record changes.

Result: not run yet.

## 47. The ammunition's count at 200 and at 50 (HelloLink 0.23.1.29, #847)

What the mock client proved: `tests/strip1_addon_test.lua`. By the owner's play, on the hunter.

- [ ] A fight in which the arrows of the ammunition slot pass 200, with no loot: `objects.4.text` in `/state` changes once, to 199
      (or the count about 1 s later).
- [ ] The same at 50.
- [ ] A fight away from both marks: `objects.4.text` does not change by a shot.

Result: not run yet.

## 48. Values the client withholds, and failed quests (HelloForever 0.24.1)

What the mock client proved: `tests/fights_harness_more.lua`, sections 16n to 16q. By the owner's play.

- [ ] `/hello selftest`: `C_QuestLog.IsFailed` is among the missing APIs, or not. Not missing: fail a timed or an escort quest, and
      after a `/reload` its saved state is `failed`.
- [ ] `/hello snap` right after a fight, then a `/reload`: `freshness.stats` is `ok`. `stale` says that a getter gave nothing;
      write which one.
- [ ] After a login and 6 minutes of play: `stats`, `level`, `gold`, `gear`, `talents`, `professions`, `reputation` and `quests` are all
      `ok`. A section that stays `stale` has a rule here that is too strict for this client. `reputation` needs one header
      open in the reputation window.
- [ ] A talent point spent, then 10 s: `talents` is `ok` with the new points (the ranks add up to the points spent).
- [ ] The last two quests abandoned within 5 s, then 20 s with no quest taken: after a `/reload` the log is empty, both are in
      `abandoned`, and `quests` is `ok`.
- [ ] Fishing, one catch looted within 3 s of the cast's event: one `profession_loot`. In a group, another player's loot gives none.

Result: not run yet.

## 49. One look after a long time hidden (HelloLink 0.23.1.30)

What the mock client proved: `tests/strip1_addon_test.lua`, its last check.

- [ ] `/hlink strip off`, 30 minutes or more, `/hlink strip on`, with the assistant on: `/dump HelloLinkAssist.left` before
      and a few seconds after differ by one, not by three or more.

Result: not run yet.

## 50. The aura area is off by default (HelloLink 0.23.1.31)

What the mock client proved: `tests/hellolink_auraarea_test.lua`, the checks named "off by default".

- [ ] Log in with no choice saved: no line of cells below the strip, and object 32's `state` is `off`.
- [ ] `/hlink auras on`, then `/reload`: the area shows, and again after the reload. `/hlink auras off` hides it.

Result: not run yet.

## 51. The flight taken (HelloLink 0.23.1.32)

What the mock client proved: `tests/strip1_addon_test.lua`, the checks named "flight:". The client's functions are from its own UI
source (`Blizzard_FlightMap`, the mirror at 28a0b34, 1.60.1 build 71427).

- [ ] Take a flight with a hop. Object 28's `flight` has the departure, each hop and the destination as ids, none of them `null` (this
      proves that the map can still be read right after the click).
- [ ] `/reload` in the air: the same `flight` comes back. At the landing it goes.
- [ ] Click a flight that the client refuses (no money): `flight` goes after 20 s.

Result: not run yet.

## 52. The arrow's step, active or left behind (HelloLink 0.23.1.33)

What the mock client proved: `tests/strip1_addon_test.lua`, the three checks that name "active".

- [ ] With a sticky step shown and the arrow at it: object 7's `active` is `true`, and its `step` is under the current step.
- [ ] That step done: `active` is `false`, or the arrow is at another step with `true`.

Result: not run yet.

## 53. A fight's record has all its parts, once (HelloForever 0.24.2)

What the mock client proved: `tests/fights_harness_more.lua`, the checks named "parts:".

- [ ] After a play with ten fights or more: each new record has `stop`, and each one with a `pull` has `pull.t1` and `pull.stop`.
- [ ] A record with no `pull` is of a session outside the player's combat: the reader's `--pulls` has no pull at its time.
- [ ] Each pull in the reader's `--pulls` in which the player did damage has its record, and no fight has two keys, also after a `/reload` and
      a new login.

Result, 2 January 2027, 00:05 to 00:47, on the Mac Studio with 0.24.4 (38 records, 29 of them alone, 9 in a group): each record has `stop`; each of the
31 with a `pull` has `pull.t1` and `pull.stop`; the session ids have no hole. Alone: no fight has two keys, and no pull is missing. In a group: 7
records had no `pull` although the player fought, and 2 sessions had two keys (mended in 0.24.5, section 55). Not seen: a `/reload`.

## 54. The build records are kept (HelloForever 0.24.3, and the reader)

What the tests proved: `reader/hellolink/tests/builds.rs`; `tests/sheet_context_test.lua`, the checks that name a cap.

- [ ] After a play and a logout: each `context.gear`, `context.talents` and `context.pet` of the new fight records has its line in
      `builds.jsonl` of the fights folder.
- [ ] After a restart of the reader: no `(char, id)` has two lines.

Result, 2 January 2027, on the Mac Studio with 0.24.4 and reader 4a5822b: each gear, talents, pet, sheet and auras id of the 38 new records is
in `builds.jsonl` (137 lines), and no `(char, id)` has two lines. Not seen: a restart of the reader after that.

## 55. Fights in a group (HelloForever 0.24.5)

What the mock client proved: `tests/fights_harness_more.lua`, the checks named "group:".

- [ ] After a play in a group: each record in which the player has damage has a `pull`, also when another player started the fight, and its
      `pull.t0` is that of a pull in the reader's `--pulls`.
- [ ] No session id has two keys in that play, and the later revision of a session that went on over two pulls has the first one's `start`.

Result: not run yet.
