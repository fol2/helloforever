# Feature register

Every capability of the three add-ons and the reader that a peer uses, one row each. A proved capability stays
proved (`docs/handoff.md`, Standing rules): this register is the list that rule applies to.

- **Offline**: the tests that prove the row in CI. A `tests/` file must be a step of `tests/run_all.sh`; a `reader/`
  file must hold a `#[test]`. `-` means no offline test names this capability yet: a known gap, not a pass.
- **Live**: the check that `tools/diagnostics/live-features.pl` runs on the game Mac, read-only.
  - `ht:VERB`: the newest result of that HelloTrade verb in the trading log (its path in `HT_LOG`; the log is the
    app's, outside this repo). GREEN when a proof since `SINCE` is in the log: `ok`, or `none` for `cancel` and `cached` (`docs/specs/414-contract.md`, results reused). RED when the newest result since `SINCE`, in log order, is `null` (no answer, for every verb) or `noanswer`; for `ownkeys`, `send` and `mail` a `noanswer` is a defined outcome, not RED: like any other outcome after the proof (`refused`, `closed`), it is shown on the GREEN line, and with no proof the row is NONE.
  - `strip`: the reader sees the strip now (`/state` age under 2 s).
  - `state:PATH`: that path is in the reader's `/state` while the strip is seen.
  - `route:PATH`: the reader answers `GET PATH` with 200 (a 404 whose body starts "no" is "no data yet"; another 404 is RED); `/band` and the POST orders are never asked; a body whose `at` is older than `SINCE` is NONE.
  - `sv:ADDON:KEY`: the add-on's newest saved file holds `KEY`.
  - `ivm`: `tools/diagnostics/installed-vs-main.sh` is all GREEN.
  - `manual:TEXT`: a check by hand, as TEXT says; the script only lists it.

`tests/features_gate.lua` (CI) keeps this table whole. Every HelloTrade verb (read at run time from the add-on in the
test double), strip section, reader route (GET and POST) and reader command has a row, and every row names one that
exists. Every named test runs as the runner runs it. The ids equal `tests/features.lock`: removing a row needs both
files changed, and the review needs the owner's word quoted (`REVIEW.md`). The gate proves the list, not the work:
the tests a row names prove that the capability works.

| id | part | feature | offline | live |
|---|---|---|---|---|
| T-mode | HelloTrade | `mode on\|off`: trader mode | tests/hellotrade_test.lua tests/hellotrade_scanoff_test.lua | ht:mode |
| T-cancel | HelloTrade | `cancel`: end the running command | tests/hellotrade_test.lua tests/hellotrade_more_test.lua | ht:cancel |
| T-ping | HelloTrade | `ping`: the channel answers | tests/hellotrade_test.lua | ht:ping |
| T-bags | HelloTrade | `bags`: the bag slots and their bags | tests/hellotrade_bags_test.lua | ht:bags |
| T-keys | HelloTrade | `keys ITEM`: item keys in the bags | tests/hellotrade_keys_test.lua | ht:keys |
| T-cached | HelloTrade | `cached ITEM`: whether the client holds an item's data | tests/hellotrade_ownkeys_test.lua | ht:cached |
| T-ownkeys | HelloTrade | `ownkeys ITEM`: item keys of the own auctions | tests/hellotrade_ownkeys_test.lua | ht:ownkeys |
| T-gear | HelloTrade | `gear`: a search in the gear form | tests/hellotrade_test.lua tests/hellotrade_gearcommodity_test.lua | ht:gear |
| T-strip | HelloTrade | `strip bits\|squares\|scan`: the trade strip's settings | tests/hellotrade_test.lua tests/hellotrade_scanoff_test.lua | ht:strip |
| T-buy | HelloTrade | `buy ID QTY MAX [upto]`: buy a commodity | tests/hellotrade_test.lua tests/hellotrade_upto_test.lua | ht:buy |
| T-bid | HelloTrade | `bid`: buy out an item auction (off, the trading lane's T8) | tests/hellotrade_test.lua tests/hellotrade_listlog_test.lua | manual:off by the trading lane's decision; prove before it is used again |
| T-search | HelloTrade | `search ITEM`: an item's rows | tests/hellotrade_040_test.lua tests/hellotrade_searchkey_test.lua tests/hellotrade_searchfast_test.lua tests/hellotrade_listlog_test.lua | ht:search |
| T-price | HelloTrade | `price ITEM`: a commodity's lowest price | tests/hellotrade_price_test.lua | ht:price |
| T-bag | HelloTrade | `bag ITEM SLOT`: put a bag in a slot | tests/hellotrade_040_test.lua tests/hellotrade_swap_test.lua | ht:bag |
| T-destroy | HelloTrade | `destroy ITEM LEVEL SUFFIX COUNT`: destroy one stack with no vendor value | tests/hellotrade_destroy_test.lua | ht:destroy |
| T-empty | HelloTrade | `empty SLOT`: empty a bag slot | tests/hellotrade_swap_test.lua | ht:empty |
| T-mail | HelloTrade | `mail`: take the inbox (all, or one sender kind), list it, invoices, stop rules | tests/hellotrade_mail_test.lua tests/hellotrade_mail4_test.lua tests/hellotrade_mailleft_test.lua tests/hellotrade_maillist_test.lua tests/hellotrade_inbox_test.lua tests/hellotrade_checkinbox_test.lua tests/hellotrade_mailstop_test.lua tests/hellotrade_invoice_test.lua tests/hellotrade_mailitem_test.lua tests/hellotrade_mailsplit_test.lua | ht:mail |
| T-sell | HelloTrade | `sell`: sell to a merchant by item key | tests/hellotrade_send_test.lua tests/hellotrade_test.lua | ht:sell |
| T-send | HelloTrade | `send TO COPPER [ITEM LEVEL SUFFIX]...`: mail money and items | tests/hellotrade_send_test.lua | ht:send |
| T-vendor | HelloTrade | `vendor`: open the merchant from its gossip | tests/hellotrade_send_test.lua | ht:vendor |
| T-post | HelloTrade | `post`: post an auction | tests/hellotrade_post_test.lua tests/hellotrade_test.lua | ht:post |
| T-owned | HelloTrade | `owned`: the own auctions list | tests/hellotrade_test.lua tests/hellotrade_ownedlog_test.lua tests/hellotrade_ownedend_test.lua | ht:owned |
| T-unpost | HelloTrade | `unpost`: cancel an own auction | tests/hellotrade_test.lua | ht:unpost |
| T-hover | HelloTrade | what the mouse is over | tests/hellotrade_hover_test.lua | state:trade.hover |
| T-tradestrip | HelloTrade | the trade strip: header, scan chunks, owned list, gossip byte, panels byte | tests/hellotrade_strip_test.lua tests/hellotrade_gossip_test.lua tests/hellotrade_panels_test.lua reader/hellolink/tests/trade_reader.rs reader/hellolink/tests/trade_scaled.rs reader/hellolink-format/tests/trade.rs reader/hellolink-format/tests/trade_format3.rs reader/hellolink-format/tests/trade_format4.rs | state:trade.header |
| T-contract | HelloTrade | each outcome and limit as the contract tables say | tests/hellotrade_contract_test.lua | manual:docs/specs/414-contract.md read against a slot's results |
| S-fast | strip | section 1: position, health, purse, target, flags | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs reader/hellolink/tests/strip3.rs | state:state.fast.position |
| S-directory | strip | section 2: the objects' directory | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs reader/hellolink/tests/frames.rs | manual:the objects of a format 3 frame in /state (the reader gives `objects` for every format, even empty) |
| S-ring | strip | section 3: the event ring | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | manual:an event of the ring in `/events` during play (the route answers with no ring event too) |
| S-time | strip | section 4: the client's clock | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | state:state.fast.time |
| S-focus | strip | section 5: an edit box has the keyboard | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | state:state.fast.focus.box |
| S-gains | strip | section 6: edit box focus gains | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | state:state.fast.focus.gains |
| S-rate | strip | section 7: the game's frame rate | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | state:state.fast.rate.fps |
| S-soft | strip | section 8: the soft interact target | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | state:state.fast.soft.kind |
| S-softname | strip | section 9: the soft target's name hash | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | manual:a soft target with a name in front; state.fast.soft.nameHash |
| S-speed | strip | section 10: the current speed | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | state:state.fast.speed.ydx100 |
| S-pitch | strip | section 11: the pitch | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | manual:plan/01 section 25; state.fast.pitch.angle, if the client has GetUnitPitch |
| S-breath | strip | section 12: the breath timer | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | manual:plan/01 section 25; state.fast.breath under water |
| S-party | strip | section 13: the party (follow, roster, keys, each unit's flags, known bits and auras) | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs reader/hellolink/tests/strip3.rs | state:state.fast.party.units |
| S-threat | strip | section 14: who the mob attacks, and each unit's threat state and per cent on the target (#685 A6) | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | manual:plan/01 section 29; state.fast.aggro in a fight with a pet |
| S-fight | strip | section 15: the pet dead, the target in interact distance 4, and the player's and the pet's threat state against the target (RA2, `docs/SECRETS.md` section 3) | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs reader/hellolink/tests/strip3.rs | manual:plan/01 section 33; state.fast.fight in a fight with a pet, with known 3 and the player's and the pet's states 0 to 3 |
| R-state | reader | `GET /state` | reader/hellolink/tests/names.rs reader/hellolink/tests/strip2.rs reader/hellolink/tests/processes/api.rs | strip |
| R-beat | reader | `GET /state`'s `started` and `beatAge`: the reader's sign of life for a supervisor (`docs/STRIP.md`, section 10) | reader/hellolink/tests/processes/api.rs | state:beatAge |
| R-events | reader | `GET /events` | reader/hellolink/tests/processes/api.rs | route:/events |
| R-clients | reader | `GET /clients`: the `/events` clients now; each one's join and end noted on stderr | reader/hellolink/tests/processes/api.rs | route:/clients |
| R-band | reader | `GET /band`: the last strip frame | reader/hellolink/tests/bitmap.rs reader/hellolink/tests/frames.rs reader/hellolink/tests/processes/api.rs | manual:GET /band only when a raw frame is wanted: a first request after 5 s with none answers 404 and keeps raw frames for 5 s |
| R-frames | reader | `GET /frames`, `POST /frames/start`, `POST /frames/stop` | reader/hellolink/tests/frames.rs reader/hellolink/tests/processes/api.rs | route:/frames |
| R-merchant | reader | `GET /merchant`: a merchant's whole list | reader/hellolink/tests/processes/api.rs | route:/merchant |
| R-owned | reader | `GET /trade/owned[?seq=N]` | reader/hellolink/tests/processes/api.rs | route:/trade/owned |
| R-scan | reader | `GET /trade/scan` | reader/hellolink/tests/processes/api.rs | route:/trade/scan |
| C-watch | reader | `hellolink watch`: the live reader | reader/hellolink/tests/watch.rs reader/hellolink/tests/watch_parity.rs | strip |
| C-assist | reader | `hellolink assist` | reader/hellolink/tests/install.rs | manual:the assistant answers an ask in game |
| C-replay | reader | `hellolink replay FILE [--pulls] [--plates]` | reader/hellolink/tests/replay.rs | manual:replay the day's record |
| C-rows | reader | `hellolink rows` | reader/hellolink/tests/strip1.rs | manual:rows of a saved frame |
| C-install | reader | `hellolink install`: the slot add-on files | reader/hellolink/tests/install.rs | ivm |
| C-package | reader | `hellolink package --check`: the release checks | reader/hellolink/tests/install.rs | manual:the release check in CI |
| C-health | reader | `hellolink health` | reader/hellolink/tests/health.rs | manual:health over the day's record |
| C-installreader | reader | `hellolink install-reader`: the live reader's install | reader/hellolink/tests/install.rs | ivm |
| C-depth | reader | `hellolink depth`: a record's depth rows | reader/hellolink/tests/depth.rs | manual:depth over the day's record |
| C-history | reader | `hellolink history`: the saved file's summary | reader/hellolink/tests/history.rs | manual:history of the newest saved file |
| C-render | reader | `hellolink render`: rows to a picture | tests/hellolink_strip_test.lua reader/hellolink/tests/fixtures.rs | manual:offline only |
| C-renderrows | reader | `hellolink render-rows` | reader/hellolink/tests/fixtures.rs tests/strip1_addon_test.lua | manual:offline only |
| C-write | reader | `hellolink write`: a tool's text to a slot | tests/hellolink_test.lua | manual:offline only |
| C-builtfrom | reader | `hellolink built-from`: the commit a reader was built from | reader/hellolink/tests/install.rs | ivm |
| O-record | reader | the record of each session (`records/`) | reader/hellolink/tests/record.rs | manual:today's record file grows |
| O-pulls | reader | `--pulls`: each pull | reader/hellolink/tests/pulls.rs | manual:docs/PULLS.md over a day with fights |
| O-plates | reader | `--plates`: the hostile nameplates | reader/hellolink/tests/plates.rs | manual:docs/PLATES.md over a day with hostiles |
| O-fights | reader | `--fights`: a line for each new revision of a fight record (strip object 30), its index and the `fight` event; `builds.jsonl`, each build record of the saved file | reader/hellolink/tests/fights_writer.rs reader/hellolink/tests/builds.rs reader/hellolink/tests/watch.rs | manual:docs/FIGHTS.md over an hour of play (plan 449, step (d)) |
| O-names | reader | the names a hash stands for | reader/hellolink/tests/names.rs | state:names |
| O-start | reader | the start: looks at the listed game's window back to back until one sees the row, then one stream of the window to live, narrowed by `band` lines (#651); after a silence, one stream with no look first (#810) | reader/hellolink/tests/processes/follow.rs | manual:the `start:` note, the first decided state under 1 s after the strip's first frame |
| O-service | reader | the restart of macOS's capture service (replayd) by the reader itself, gated: 3 captures in a row that failed (a failed stream, also one that stopped right after its first frames, or a look with no frame), or 2 looks in a row with no frame, the game running, once for each game process, 10 minutes apart (#770, #777); one line when the frames come back, with the seconds and the last error (#792) | reader/hellolink/tests/processes/follow.rs reader/hellolink/tests/processes/cli.rs | manual:the reader's log after a blind capture: one `capture service: restarted` line, then one `the capture stream answers again` line, and `/state` live |
| F-snapshot | HelloForever | the character snapshot | tests/fights_harness_v4.lua tests/id_freshness.lua | sv:HelloForever:snapshot |
| F-fights | HelloForever | fights, resets and the fight log | tests/fights_harness_v4.lua tests/fights_harness_more.lua | sv:HelloForever:fightLog |
| F-outbox | HelloForever | the strip's outbox: each stored record handed on for HelloLink, its saved counts, `/hello fights test` (#449) | tests/fights_harness_v4.lua | sv:HelloForever:fightStrip |
| F-sheet | HelloForever | the sheet and the auras a fight was pulled with: their saved states, their ids and read times in each fight record (#489) | tests/sheet_context_test.lua | manual:`/hello debug` out of combat names a sheet and an auras id with their age (`plan/01` section 45) |
| F-auction | HelloForever | the auction house's depth | tests/auction_test.lua | sv:HelloForever:auction |
| F-calendar | HelloForever | the realm's calendar | tests/calendar_test.lua | sv:HelloForever:calendar |
| F-merchants | HelloForever | each merchant's whole list | tests/merchant_test.lua | sv:HelloForever:merchants |
| F-assistant | HelloForever | the assistant | tests/assist_harness.lua | sv:HelloForever:settings |
| F-strip | HelloForever | the live-state strip's row | tests/strip1_addon_test.lua tests/strip_perf_test.lua | strip |
| L-slots | HelloLink | a tool's text reaches the add-on through a slot | tests/hellolink_test.lua | manual:a tool's text reaches the add-on through a slot |
| L-probe | HelloLink | `/hlink probe`: the API probe | tests/hellolink_probe_test.lua tests/hellolink_probe_errors_test.lua | sv:HelloLink:probe |
| L-paint | HelloLink | `/hlink probe paint`: secret combat values straight to squares and bars (#685 A5) | tests/hellolink_paint_test.lua | manual:the panel beside the game's own frames (`plan/01` section 28) |
| L-where | HelloLink | `/hlink probe where`: the client's map pins around the player, the nearest creature and object (docs/SECRETS.md 4.4) | tests/hellolink_where_test.lua | manual:the window's pins and numbers beside the game (`plan/01` section 30) |
| L-aura | HelloLink | `/hlink probe aura`: the client's own aura container made by HelloLink, its buttons, time and stack bars (docs/SECRETS.md 4.1) | tests/hellolink_aura_test.lua | manual:the window's buttons and bars beside the game (`plan/01` section 31) |
| L-minimap | HelloLink | `/hlink probe minimap`: the minimap's marks asked by point, their names and places (docs/SECRETS.md 4.4) | tests/hellolink_minimap_test.lua | manual:the hits beside a picture of the minimap (`plan/01` section 43) |
| L-way | HelloLink, reader | A waypoint from outside: `hellolink write --way`, the client's own pin and arrow, the name on the screen, object 37's answer (docs/STRIP.md 12) | tests/hellolink_way_test.lua | manual:one request shown, reached and cleared (`plan/01` section 44) |
| L-recipes | HelloLink | The learnt recipes of each profession, saved: learnt, not learnt, not known and unread apart (docs/STRIP.md 11) | tests/hellolink_recipes_test.lua | manual:a profession window opened, then a logout: the saved file has its record (plan/01, section 46) |
| L-auras | HelloLink | the aura area beside the strip (#719): cells the client fills, its marker, object 32's manifest, a strip move held in a fight | tests/hellolink_auraarea_test.lua tests/strip1_addon_test.lua | manual:the cells and the marker in a capture, in a fight (`plan/01` section 32) |
| L-send | HelloLink | `/hlink send`, `/hlink probe depth` | tests/hellolink_strip_test.lua | manual:`/hlink send` reaches the reader |
| L-assist | HelloLink | the assistant's way in | tests/hellolink_assist_test.lua | manual:the assistant answers an ask in game |
| L-objects | HelloLink | objects: target, units, names, completed quests | reader/hellolink-format/src/lib.rs | state:objects |
| L-cast | HelloLink | object 31: HelloCast's manifest, the keys bound now | tests/strip1_addon_test.lua | manual:with `/hcast on` in a party, object 31 holds the generation that the party section's byte 3 shows |
| L-stores | HelloLink | object 33: the bank and the mail as Syndicator last saw them, also while closed (#735) | tests/strip1_addon_test.lua reader/hellolink/tests/processes/api.rs | manual:plan/01 section 34; with the bank closed, `objects.33` in `/state` holds the bank's items as last seen |
| L-sheet | HelloLink | object 34: the sheet, each stat, attack power, chance and armour of the player and the pet, with its read time and the getters the client kept secret (#489) | tests/strip1_addon_test.lua reader/hellolink/tests/processes/api.rs | manual:plan/01 section 35; out of combat with the pet out, `objects.34` in `/state` has `player` and `pet` and `secret` `[]`; a buff gives a new version within about 2 s |
| L-tree | HelloLink | object 35: the talent tree's shape, every node bought or not, with its tabs, places, most ranks, spells, edges, conditions and gates | tests/strip1_addon_test.lua reader/hellolink/tests/processes/api.rs reader/hellolink/tests/watch.rs | manual:plan/01 section 38; after a login, `objects.35` in `/state` has `tree`, a node for each talent of the class and `tabs` with the three tab names |
| L-account | HelloLink | object 36: the account's BattleTag and the register of its characters (GUID, name, class, race, level, faction, last seen), the latest seen first (#768) | tests/strip1_addon_test.lua reader/hellolink/tests/watch.rs | manual:plan/01 section 39; after a login, `objects.36` in `/state` has the account's `tag` and the character in the game first in `characters` |
| L-prices | HelloLink | object 22: Auctionator's last scanned price of each item in the bags, the open bank, the gear and (as many as fit) the bank and the mail as Syndicator last saw them (#769) | tests/strip1_addon_test.lua | manual:plan/01 section 40; with the bank closed, each item of `objects.33` in `/state` has a row in `objects.22`, but for stored items left out when all do not fit, the highest ids first (`docs/STRIP.md` section 6, object 22) |
| L-journey | HelloLink | the event ring's kinds 9 to 12: `quest`, `loading`, `kill`, `killer` (#787) | tests/strip1_addon_test.lua reader/hellolink/tests/strip3.rs | manual:plan/01 section 42; the line `the first ring event` of each in the reader's log |
| L-pet-auras | HelloLink | object 26 in shape revision 2: the pet's auras and each aura's `points` (#489) | tests/strip1_addon_test.lua reader/hellolink-format/tests/strip3.rs | manual:plan/01 section 35; out of combat with the pet out, `objects.26` in `/state` has the pet's list, each aura with its `points` |
| H-cast | HelloCast | `/hcast on\|off`: keys that cast one spell on one unit | tests/hellocast_test.lua | manual:plan/01, section 7: each key casts its spell on its unit, once, also in combat |
| X-capture | tools | the capture tool's rules | tests/strip_capture_rules_test.swift | strip |
| X-installed | tools | the installed files equal main | tests/diagnostics_test.sh | ivm |
| X-live | tools | `live-features.pl`: each row's live verdict by its check (the trading log by the contract's reused results) | tests/diagnostics_test.sh | manual:run it after an install (HT_LOG, SINCE) |
