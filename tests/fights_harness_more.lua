-- More harness sections for the reset / read-marker fix (0.7.1).
--
--   lua5.1 tests/fights_harness_more.lua ./HelloForever <out_SV.lua> <out_truth.json>
--
-- The sections below need the mock client of fights_harness_v4.lua. That file holds the failing
-- test of a fix and stays as it was committed, so these sections live here and are spliced into
-- its source (before its last section) when this file runs. It runs the whole harness plus
-- these sections, and exits non-zero on any failure.
local path = (arg[0] or "tests/fights_harness_more.lua"):gsub("fights_harness_more%.lua$", "fights_harness_v4.lua")
local f = assert(io.open(path, "r"))
local src = f:read("*a")
f:close()
local marker = 'realprint("== 30. logout")'
local at = assert(src:find(marker, 1, true), "the harness has no logout section to splice before")

local more = [==[
-- After a reset every listed session is read again, over several frames: wait for the reader.
local function settle()
  for _ = 1, 60 do
    advance(0.5)
    if ns.fightStatus.state == "idle" then return end
  end
end

realprint("== 16f. after a reset, only a proven identical session is 'nothing new'")
do
  fightOnce(730, "Coll Boar", 12, {})
  local key, n0 = lastSummary().key, count()
  fire("DAMAGE_METER_RESET")
  slash("fights read"); settle()
  check("the same session, listed after a reset, is not filed again", count() == n0)
  -- another fight on the id: same name, length, totals and row counts; other enemy, other spell
  fire("DAMAGE_METER_RESET")
  makeSession(730, "Coll Boar", 12, {})
  sessions[730].T[10].sources[1].sourceGUID = "Creature-0-9-OTHER"
  sessions[730].T[0].spells[1][1].spellID = 76
  slash("fights read"); settle()
  local s = lastSummary()
  check("another fight with the same totals on a kept id is stored, not dropped", count() == n0 + 1 and s.key ~= key)
  local rec = ns.FightsLoad(s.key)
  check("...under its own key, the earlier record intact", rec and rec.rekeyOf == key and ns.FightsLoad(key) ~= nil)
  -- a marker written before 0.7.1 has no fingerprint: the record is stored rather than dropped
  fightOnce(733, "Old Marker Boar", 12, {})
  local n1 = count()
  C().fightTrack.done[733].fp = nil
  fire("DAMAGE_METER_RESET")
  slash("fights read"); settle()
  check("a marker without a fingerprint proves nothing: the session is stored again", count() == n1 + 1)
  slash("fights read"); settle()
  fire("DAMAGE_METER_RESET"); slash("fights read"); settle()
  check("...once: the new marker has a fingerprint", count() == n1 + 1)
  sessions[730], sessions[733] = nil, nil
end

realprint("== 16f2. the comparison is the whole meter content, in any row order")
do
  -- One fight, a reset, then the same session again with `mutate` applied. `prep` shapes both
  -- reads. Returns how many fights the second read added.
  local function kept(sid, name, mutate, o, prep)
    pull(sid, name, 12, o or {})
    if prep then prep(sessions[sid].T) end
    leave(false); advance(0.5); settle()
    local n0 = count()
    fire("DAMAGE_METER_RESET")
    makeSession(sid, name, 12, o or {})
    if prep then prep(sessions[sid].T) end
    mutate(sessions[sid].T)
    slash("fights read"); settle()
    sessions[sid] = nil
    return count() - n0
  end
  local function noGuid(T) T[10].sources[1].sourceGUID = nil end
  check("a session without a source GUID, unchanged, is the same fight", kept(739, "Fp NoGuid", function() end, nil, noGuid) == 0)
  check("another creature id on a source without a GUID is another fight", kept(740, "Fp Creature", function(T)
    T[10].sources[1].sourceCreatureID = 9999                 -- 2163 before; nothing else changes
  end, nil, noGuid) == 1)
  check("another overkill on a spell row is another fight", kept(741, "Fp Overkill", function(T)
    T[0].spells[1][1].overkillAmount = 77
  end) == 1)
  check("another target in a spell's details is another fight", kept(742, "Fp Target", function(T)
    T[7].spells[1][1].combatSpellDetails.unitName = "Someone Else"
  end) == 1)
  check("the same rows in another order are the same fight", kept(743, "Fp Order", function(T)
    local rows = T[0].spells[1]
    rows[1], rows[#rows] = rows[#rows], rows[1]
  end, { extraSpells = 3 }) == 0)
  local twoMobs = { mobs = { { "Creature-0-1-A", 2163, "Fp Sources" }, { "Creature-0-1-B", 2164, "Fp Other" } } }
  -- two sources with different breakdowns of the same total: only the pairing tells them apart
  local function distinct(T) T[10].spells[2][1].spellID = 76 end
  check("the same sources in another order (with their breakdowns) are the same fight", kept(744, "Fp Sources", function(T)
    local s, b = T[10].sources, T[10].spells
    s[1], s[2] = s[2], s[1]
    b[1], b[2] = b[2], b[1]
  end, twoMobs, distinct) == 0)
  check("a breakdown that moved to the other source is another fight", kept(745, "Fp Sources", function(T)
    local b = T[10].spells
    b[1], b[2] = b[2], b[1]                                   -- the sources stay; nothing else changes
  end, twoMobs, distinct) == 1)
end

realprint("== 16f3. a fight's record has all its parts (seen on the Studio, 31 Dec 2026 and 1 Jan 2027)")
do
  local function recOf(name)
    for i = #C().fightSummary, 1, -1 do
      if C().fightSummary[i].name == name then return ns.FightsLoad(C().fightSummary[i].key) end
    end
  end
  local function enter() inCombat = true; restrictState = 2; fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 1); fire("PLAYER_REGEN_DISABLED") end
  local function lift() inCombat = false; restrictState = 0; fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0) end

  -- the client lifts its restriction before PLAYER_REGEN_ENABLED
  local n0 = count()
  pull(746, "Order Boar", 5, {})
  local calls = dmCalls
  lift(); fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 746); advance(0.5)
  check("parts: nothing is read between the lifted restriction and the end of combat", count() == n0 and dmCalls == calls)
  fire("PLAYER_REGEN_ENABLED"); advance(0.5); settle()
  local r = recOf("Order Boar")
  check("parts: the first revision has the end of combat", r and r.rev == 1 and r.stop and r.pull and r.pull.t1 and r.pull.stop)
  n0 = count()
  pull(747, "Lost Event Boar", 5, {})
  lift(); advance(5); settle()
  check("parts: with no PLAYER_REGEN_ENABLED the fight is still read", count() == n0 + 1 and recOf("Lost Event Boar") ~= nil)
  fire("PLAYER_REGEN_ENABLED"); advance(5); settle()
  n0 = count()
  pull(754, "Long Lockdown Boar", 5, {})
  lift(); inCombat = true; advance(5); inCombat = false; advance(5); settle()
  check("parts: ...also when the lockdown ends after the wait", count() == n0 + 1 and recOf("Long Lockdown Boar") ~= nil)
  fire("PLAYER_REGEN_ENABLED"); advance(5); settle()
  n0 = count()
  pull(761, "Late Lockdown Boar", 5, {})
  lift(); inCombat = true; fire("PLAYER_REGEN_ENABLED"); advance(2); inCombat = false; advance(3); settle()
  check("parts: ...and when it ends well after PLAYER_REGEN_ENABLED", count() == n0 + 1 and recOf("Late Lockdown Boar") ~= nil)
  advance(3)

  -- a session with no meter event, read at the end of the pull it was fought in
  enter()
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 75)
  makeSession(748, "Silent Boar", 5, {})
  advance(5); leave(false); advance(0.5); settle()
  r = recOf("Silent Boar")
  check("parts: a session never announced has the block of the pull it was in", r and r.pull and r.pull.casts
    and r.pull.casts["75"] == 1 and r.pull.approx == nil and r.context.approx == nil and r.startApprox == true)
  -- ...but not when a later session already started in that pull: then its time is a guess
  advance(10)
  makeSession(749, "Nearby Boar", 3, {})
  pull(750, "Own Boar", 5, {}, { combatSec = 5 }); leave(false); advance(0.5); settle()
  check("parts: a session from before the pull's own one gets no block", recOf("Nearby Boar") and recOf("Nearby Boar").pull == nil
    and recOf("Own Boar").pull ~= nil)
  advance(10)
  makeSession(755, "Nearby Wolf", 3, {})
  enter(); makeSession(756, "Silent Wolf", 7.4, {}); advance(5); leave(false); advance(0.5); settle()
  check("parts: ...nor when that later session was not announced either", recOf("Nearby Wolf") and recOf("Nearby Wolf").pull == nil
    and recOf("Silent Wolf").pull ~= nil)
  advance(10)
  makeSession(762, "Nearby Bear", 3, {})
  enter(); advance(20); leave(false); advance(0.5); settle()                    -- a ride: a pull with no session of its own
  check("parts: ...nor when it is much shorter than the pull", recOf("Nearby Bear") and recOf("Nearby Bear").pull == nil)
  advance(10)
  pull(764, "Quick Boar", 2, {}, { combatSec = 2 }); leave(false); advance(0.5)
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED"); makeSession(764, "Quick Boar", 2, { heal = 3 })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 764)
  makeSession(765, "Nearby Cat", 1, {}); slash("fights read"); advance(0.2); settle()
  check("parts: ...nor when the pull has its own session", recOf("Quick Boar").pull and recOf("Nearby Cat")
    and recOf("Nearby Cat").pull == nil)
  -- ...nor one whose time is outside the last pull
  advance(60)
  makeSession(751, "Later Boar", 5, {})
  slash("fights read"); advance(0.5); settle()
  check("parts: a session after the last pull gets no block", recOf("Later Boar") and recOf("Later Boar").pull == nil)

  -- the client announces the session just read again, with a heal from after the fight
  advance(5)
  pull(752, "Healed Boar", 5, {}); leave(false); advance(0.5); settle()
  local first = recOf("Healed Boar")
  n0 = count()
  advance(5)
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  makeSession(752, "Healed Boar", 5, { heal = 9 })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 752); advance(5)
  pull(757, "Next Boar", 5, {}); leave(false); advance(0.5); settle()          -- the next fight's end reads it
  r = recOf("Healed Boar")
  check("parts: a read fight announced again is not filed as a second one", count() == n0 + 1 and r.key == first.key)
  check("parts: ...the heal is its next revision, with its own start, stop and pull", r.rev == 2 and r.types.HealingDone.totalAmount == 9
    and r.start == first.start and r.stop == first.stop and r.pull and r.pull.t0 == first.pull.t0)

  n0 = count()
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  makeSession(752, "Healed Boar", 5, { heal = 4 })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 752); slash("fights read"); advance(0.5); settle()
  r = recOf("Healed Boar")
  check("parts: ...the same damage with a smaller heal is that fight too", count() == n0 and r.key == first.key and r.rev == 3)
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  makeSession(752, "Healed Boar", 5, { heal = 2 })
  throwType = 5                                                                 -- one type fails at the first read
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 752); slash("fights read"); advance(0.5)
  throwType = nil; advance(7); settle()
  r = recOf("Healed Boar")
  check("parts: ...also when the first read of it fails in part", count() == n0 and r.key == first.key and r.rev == 4
    and r.types.HealingDone.totalAmount == 2)
  for i, typ in ipairs({ 0, 10 }) do                                            -- the damage done; the enemies' damage taken
    fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
    makeSession(752, "Healed Boar", 5, { heal = 20 + i })
    throwType = typ
    fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 752); slash("fights read"); advance(0.5)
    throwType = nil; advance(7); settle()
    r = recOf("Healed Boar")
    check("parts: ...also when type " .. typ .. " of the damage fails at first", count() == n0 and r.key == first.key and r.rev == 4 + i
      and r.types.HealingDone.totalAmount == 20 + i and r.pull and r.pull.t0 == first.pull.t0)
  end
  -- the player only heals: the group's damage tells
  local function healOnly(heal)
    makeSession(763, "Group Boar", 5, { heal = heal })
    for _, t in ipairs({ 0, 1, 7 }) do
      local s = sessions[763].T[t].sources[1]
      s.sourceGUID, s.name, s.isLocalPlayer = "Player-1-GROUP", "Groupmate", false
    end
  end
  advance(5)
  pull(763, "Group Boar", 5, {}); healOnly(5); leave(false); advance(0.5); settle()
  first, n0 = recOf("Group Boar"), count()
  advance(5)
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED"); healOnly(9); fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 763)
  slash("fights read"); advance(0.5); settle()
  r = recOf("Group Boar")
  check("parts: a fight in which the player only healed is not filed twice either", count() == n0 and r.key == first.key and r.rev == 2
    and r.types.HealingDone.totalAmount == 9 and r.pull.t0 == first.pull.t0)
  -- two pulls of one training dummy: the same enemy, spells and damage, on one id after a reset
  local function restart() sessions[758] = nil; fire("DAMAGE_METER_RESET"); advance(10) end
  advance(5)
  pull(758, "Dummy", 5, {}); leave(false); advance(0.5); settle()
  local d1 = recOf("Dummy")
  n0 = count()
  restart()
  pull(758, "Dummy", 5, {}); leave(false); advance(0.5); settle()
  r = recOf("Dummy")
  check("parts: the same damage in another pull is another fight", count() == n0 + 1 and r.key ~= d1.key and r.pull.t0 > d1.pull.t0)
  restart()
  pull(758, "Dummy", 5, {}); throwType = 5; leave(false); advance(0.5); throwType = nil; advance(7); settle()
  check("parts: ...also when its first read fails in part", count() == n0 + 2 and recOf("Dummy").pull.t0 > r.pull.t0)
  -- ...and when only the list shows the restart: no reset event, the id lower than the last one read
  for i, case in ipairs({ "", ", with the fight not announced", ", with that and a list empty for a moment before",
    ", with those and its update just before the pull", ", or after a reset, with its update just before the pull" }) do
    advance(5); pull(770 + i, "High Boar", 5, {}); leave(false); advance(0.5); settle()
    local all, last, n = sessions, recOf("Dummy"), count()
    sessions = {}
    if i == 3 or i == 4 then slash("fights read"); advance(1); settle() end
    if i == 5 then fire("DAMAGE_METER_RESET") end
    advance(10)
    if i == 1 then
      pull(758, "Dummy", 5, {})
    else
      if i < 4 then enter() end
      makeSession(758, "Dummy", 5, {}); fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 758)
      if i >= 4 then advance(1); enter() end
      advance(5)
    end
    leave(false); advance(0.5); settle()
    r = recOf("Dummy")
    check("parts: ...also after a restart that only the list shows" .. case, count() == n + 1 and r.key ~= last.key
      and r.pull.t0 > last.pull.t0 and r.rekeyOf == last.key)
    for sid in pairs(sessions) do all[sid] = sessions[sid] end
    sessions = all; slash("fights read"); advance(1); settle()
  end
  -- a heal after the fight, announced just before the next pull
  advance(10)
  pull(759, "Heal Lead Boar", 5, {}); leave(false); advance(0.5); settle()
  first, n0 = recOf("Heal Lead Boar"), count()
  advance(5)
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  makeSession(759, "Heal Lead Boar", 5, { heal = 9 })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 759); advance(1)
  pull(760, "After Heal Boar", 5, {}); leave(false); advance(0.5); settle()
  r = recOf("Heal Lead Boar")
  check("parts: a heal just before the next pull stays with its own fight", count() == n0 + 1 and r.key == first.key and r.rev == 2
    and r.pull.t0 == first.pull.t0 and recOf("After Heal Boar").pull.t0 > first.pull.t0)
  -- ...or in the next pull, between the announcement of its session and that session's first update
  advance(10)
  pull(766, "Heal Inside Boar", 5, {}); leave(false); advance(0.5); settle()
  first, n0 = recOf("Heal Inside Boar"), count()
  advance(10)
  enter(); fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  makeSession(766, "Heal Inside Boar", 5, { heal = 9 })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 766)
  makeSession(767, "Around Heal Boar", 5, {})
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 767); advance(5); leave(false); advance(0.5); settle()
  r = recOf("Heal Inside Boar")
  local around = recOf("Around Heal Boar")
  check("parts: a heal at the start of the next pull stays with its own fight", count() == n0 + 1 and r.key == first.key and r.rev == 2
    and r.types.HealingDone.totalAmount == 9 and r.pull.t0 == first.pull.t0)
  check("parts: ...and the next fight has its own pull", around and around.pull and around.pull.t0 > first.pull.t0 and around.stop)
  -- ...also when the client never announces that pull's session, when the first read of the heal fails in part, when the pull
  -- is a ride, and when the meter is reset in it
  for i, case in ipairs({ "is never announced (after a list empty for a moment)", "is never announced and the heal's first read fails",
    "does not exist", "goes at a reset" }) do
    advance(10)
    local all = sessions
    if i == 1 then sessions = {}; slash("fights read"); advance(1); settle(); sessions = { [766] = all[766] } end
    enter(); fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
    makeSession(766, "Heal Inside Boar", 5, { heal = 20 + i })
    fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 766)
    if i < 3 then makeSession(767 + i, "Silent Bear " .. i, 5, {}) end
    if i == 4 then sessions[769] = nil; fire("DAMAGE_METER_RESET") end             -- 769: stored with a failed type above
    advance(5); if i == 2 then throwType = 0 end
    n0 = count(); leave(false); advance(0.5); throwType = nil; advance(7); settle()
    r = recOf("Heal Inside Boar")
    check("parts: a heal in the next pull, whose own session " .. case, count() == n0 + (i < 3 and 1 or 0) and r.key == first.key
      and r.types.HealingDone.totalAmount == 20 + i and r.pull.t0 == first.pull.t0)
    local silent = i < 3 and recOf("Silent Bear " .. i)
    if i < 3 then check("parts: ...and that session has the block of its pull", silent and silent.pull and silent.pull.t0 > first.pull.t0) end
    if i == 1 then all[766], all[768] = sessions[766], sessions[768]; sessions = all; slash("fights read"); advance(1); settle() end
  end

  -- listed again after a login, with one more interrupt and no more damage
  advance(5)
  pull(753, "Login Boar", 5, {}); leave(false); advance(0.5); settle()
  local before, n1 = recOf("Login Boar"), count()
  local function login() fire("DAMAGE_METER_RESET"); fire("PLAYER_ENTERING_WORLD", true, false); advance(4); settle() end
  sessions[753].T[5] = { sources = { src(PGUID, nil, "FakeHunter", "HUNTER", 1, 5, true) }, spells = { { spell(19503, 1, 5) } } }
  local zoneWas, lvlWas = GetRealZoneText, P.level
  GetRealZoneText = function() return "Elsewhere" end
  P.level = lvlWas + 1
  login()
  GetRealZoneText, P.level = zoneWas, lvlWas
  r = recOf("Login Boar")
  check("parts: ...its place and level stay those of the fight", r.zone == before.zone and r.lvl == before.lvl)
  check("parts: a fight listed again after a login is not filed twice", count() == n1 and r.key == before.key)
  check("parts: ...the interrupt is its next revision, with its own stamps", r.rev == 2 and r.types.Interrupts.totalAmount == 1
    and r.start == before.start and r.stop == before.stop and r.pull and r.pull.t0 == before.pull.t0 and r.context.approx == nil)
  login()
  check("parts: ...and the next login adds nothing", count() == n1 and recOf("Login Boar").rev == 2)
  check("parts: ...nor does it use up one of the re-reads", (C().fightTrack.done[753].stale or 0) == 0)
  sessions[753].T[5].spells[1][1].spellID = 19504                               -- the same totals and row counts
  login()
  r = recOf("Login Boar")
  check("parts: ...a change that moves no total is a revision too", count() == n1 and r.rev == 3
    and r.types.Interrupts.bySource[1].combatSpells[1].spellID == 19504)
  -- announced again, and the login comes before any read
  local gaps = ns.fightStatus.gaps
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED"); fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 753)
  login()
  check("parts: announced again, then a login: no second record and no gap", count() == n1 and ns.fightStatus.gaps == gaps)
  -- a heal announced just before the next pull, and a reset before its read, with the session still listed
  first = recOf("Heal Lead Boar")
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  makeSession(759, "Heal Lead Boar", 5, { heal = 12 })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 759); advance(1)
  enter(); fire("DAMAGE_METER_RESET"); leave(false); advance(0.5); settle()
  r = recOf("Heal Lead Boar")
  check("parts: a heal before the next pull and a reset: still its own fight", r.key == first.key and r.rev == first.rev + 1
    and r.types.HealingDone.totalAmount == 12 and r.pull.t0 == first.pull.t0)
  -- another fight on that id, announced just before its pull, and a reset before its read
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED"); fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 753); advance(1)
  enter(); sessions[753] = nil; gaps = ns.fightStatus.gaps
  fire("DAMAGE_METER_RESET")
  check("parts: an unread session of the player's pull is a gap at a reset", ns.fightStatus.gaps == gaps + 1)
  leave(false); advance(0.5); settle()
  -- ...also when its first read failed in part and the reset comes before the retry
  pull(753, "Login Boar", 5, {}); leave(false); advance(0.5); settle()
  advance(10)
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  makeSession(753, "Login Boar", 5, { extraSpells = 2 })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 753); advance(1)
  enter(); throwType = 0; leave(false); advance(0.5); throwType = nil
  sessions[753] = nil; gaps = ns.fightStatus.gaps
  fire("DAMAGE_METER_RESET")
  check("parts: ...also when its first read failed in part", ns.fightStatus.gaps == gaps + 1)
  -- ...and when the client restarts its numbering with no reset event
  pull(753, "Login Boar", 5, {}); leave(false); advance(0.5); settle()
  advance(10)
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  makeSession(753, "Login Boar", 5, { extraSpells = 3 })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 753); advance(1)
  enter(); throwType = 0; leave(false); advance(0.5); throwType = nil
  local listed = sessions
  sessions = {}; makeSession(1, "First Boar", 5, {}); gaps = ns.fightStatus.gaps
  slash("fights read"); advance(0.5); settle()
  check("parts: ...and when the numbering restarts before the retry", ns.fightStatus.gaps == gaps + 1)
  sessions = listed; advance(7); settle()
  -- fights in a group (seen on the Studio, 2 Jan 2027): the session starts with another player's combat, 4 to 35 s before the
  -- player's own. `grow`: that session now, `dur` seconds long; `others`: the player has no row in it.
  local function grow(sid, name, dur, o, others)
    makeSession(sid, name, dur, o or {})
    for _, t in ipairs(others and { 0, 1, 7 } or {}) do
      local s = sessions[sid].T[t].sources[1]
      s.sourceGUID, s.name, s.isLocalPlayer = "Player-1-GROUP", "Groupmate", false
    end
    fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, sid)
  end
  local function announce(...) fire("DAMAGE_METER_CURRENT_SESSION_UPDATED"); grow(...) end
  local function out() leave(false); advance(0.5); settle() end
  for i, lead in ipairs({ 4, 12, 35 }) do
    advance(10)
    n0 = count()
    announce(779 + i, "Joined Boar " .. i, 1, {}, true)
    advance(lead); enter(); local t0 = time()
    advance(5); grow(779 + i, "Joined Boar " .. i, lead + 5); out()
    r = recOf("Joined Boar " .. i)
    check("group: a session " .. lead .. " s older than the player's combat has the block of that pull", count() == n0 + 1 and r.pull
      and r.pull.t0 == t0 and r.pull.t1 == t0 + 5 and r.pull.stop and r.start == t0 - lead)
  end
  -- that session goes on in the next pull, and the client announces it again: 1 s before or after the combat starts, or 3 s before
  first = recOf("Joined Boar 3")
  for i, gap in ipairs({ -1, 1, 3 }) do
    n0 = count()
    local function on() announce(782, "Joined Boar 3", time() - first.start, { extraSpells = i }) end
    if gap > 0 then on(); advance(gap); enter() else enter(); advance(-gap); on() end
    advance(5); local dur = time() - first.start
    grow(782, "Joined Boar 3", dur, { extraSpells = i }); out()
    r = recOf("Joined Boar 3")
    check("group: a session that goes on in the next pull stays one record (" .. gap .. ")", count() == n0 and r.key == first.key
      and r.rev == first.rev + i and r.dur == dur and r.start == first.start and r.pull and r.pull.t0 == first.pull.t0
      and r.rekeyOf == nil)
  end
  n0 = count()
  enter(); announce(782, "Joined Boar 3", time() - first.start, { extraSpells = 4 }); advance(5)
  local dur = time() - first.start
  grow(782, "Joined Boar 3", dur, { extraSpells = 4 })
  throwType = 0; leave(false); advance(0.5); throwType = nil; advance(7); settle()
  r = recOf("Joined Boar 3")
  check("group: ...also when its first read fails in part", count() == n0 and r.key == first.key and r.dur == dur
    and not r.types.DamageDone.err and r.pull.t0 == first.pull.t0)
  -- the numbering restarts unseen: no reset event, the list never empty, the highest id the same. A longer fight with more
  -- damage and the same enemy on that id is another one: its length does not reach back into the first one.
  for sid in pairs(sessions) do if sid > 786 then sessions[sid] = nil end end
  advance(10)
  pull(786, "Unseen Restart Boar", 5, {}, { combatSec = 5 }); out()
  first, n0 = recOf("Unseen Restart Boar"), count()
  local firstDur = first.dur
  advance(3)
  pull(786, "Unseen Restart Boar", 8, { extraSpells = 3 }, { combatSec = 8 }); out()
  r = recOf("Unseen Restart Boar")
  local kept = ns.FightsLoad(first.key)
  check("group: a longer fight on an id used again unseen is another one", count() == n0 + 1 and r.key ~= first.key and r.dur == 8
    and kept.dur == firstDur and kept.rev == first.rev and r.pull.t0 > first.pull.t0)
  -- read before the player joins it
  advance(10)
  announce(783, "Late Join Boar", 3, {}, true); slash("fights read"); advance(0.5); settle()
  first = recOf("Late Join Boar")
  advance(10); enter(); local joinedAt = time(); advance(5); grow(783, "Late Join Boar", 16); out()
  r = recOf("Late Join Boar")
  check("group: a session read before the player joined it gets the block then", first and not first.pull and r.key == first.key
    and r.rev == 2 and r.pull and r.pull.t0 == joinedAt)
  -- ...and the client announces it again while the player joins: in the combat, or in the 2 s before it
  for i, lead in ipairs({ -2, 1 }) do
    local sid, name = 786 + i, "Late Announced Boar " .. i
    advance(10)
    announce(sid, name, 1, {}, true); local born = time(); advance(4)
    grow(sid, name, 4, {}, true); slash("fights read"); advance(0.5); settle()
    first, n0 = recOf(name), count()
    advance(10)
    if lead > 0 then announce(sid, name, time() - born, {}, true); advance(lead); enter(); joinedAt = time()
    else enter(); joinedAt = time(); advance(-lead); announce(sid, name, time() - born, {}, true) end
    advance(5); grow(sid, name, time() - born); out()
    r = recOf(name)
    check("group: ...also when it is announced again as the player joins (" .. lead .. ")", first and not first.pull and count() == n0
      and r.key == first.key and r.start == first.start and r.pull and r.pull.t0 == joinedAt and r.pull.t1)
  end
  -- a pull beside a fight of others, then the player joins that fight in the next pull
  advance(10)
  announce(789, "Second Chance Boar", 1, {}, true); local born = time(); advance(5)
  enter(); advance(5); grow(789, "Second Chance Boar", time() - born, {}, true); out()
  first = recOf("Second Chance Boar")
  advance(5); enter(); joinedAt = time(); advance(5); grow(789, "Second Chance Boar", time() - born); out()
  r = recOf("Second Chance Boar")
  check("group: the block is that of the pull in which the player joined", first and not first.pull and r.key == first.key
    and r.pull and r.pull.t0 == joinedAt)
  -- ...also when that fight does not change in the first pull: read again all the same, or not read at all
  for i, case in ipairs({ "read again", "not read" }) do
    local sid, name = 791 + i, "Quiet Boar " .. i
    advance(10)
    announce(sid, name, 1, {}, true); born = time(); advance(4)
    grow(sid, name, 4, {}, true); slash("fights read"); advance(0.5); settle()
    first = recOf(name)
    enter(); advance(5)
    if i == 1 then fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, sid) end
    out(); advance(5)
    enter(); joinedAt = time(); advance(5); grow(sid, name, time() - born); out()
    r = recOf(name)
    check("group: ...also when it does not change in the first pull (" .. case .. ")", first and r.key == first.key and r.pull
      and r.pull.t0 == joinedAt and r.pull.approx == nil)
  end
  -- the next pull starts before the first one's read succeeds: the block is the best guess, and says so
  advance(10)
  announce(794, "Unsure Boar", 1, {}, true); born = time(); slash("fights read"); advance(5)
  enter(); local firstPull = time(); advance(5); grow(794, "Unsure Boar", time() - born)
  throwType = 0; leave(false); advance(0.5); throwType = nil
  enter(); advance(5); grow(794, "Unsure Boar", time() - born, { extraSpells = 1 }); leave(false); advance(7); settle()
  r = recOf("Unsure Boar")
  check("group: two pulls before a read that succeeds: the first one's block, marked approx", r and r.pull and r.pull.t0 == firstPull
    and r.pull.approx == true and r.pull.t1)
  -- ...also when the client announces the session again in the first pull, or just before it
  for i, lead in ipairs({ -1, 1 }) do
    local sid, name = 796 + i, "Unsure Again Boar " .. i
    advance(10)
    announce(sid, name, 1, {}, true); born = time(); advance(4); grow(sid, name, 4, {}, true)
    slash("fights read"); advance(0.5); settle()
    advance(5)
    if lead > 0 then announce(sid, name, time() - born, {}, true); advance(lead); enter()
    else enter(); advance(-lead); announce(sid, name, time() - born, {}, true) end
    advance(5); grow(sid, name, time() - born, {}, true)
    throwType = 0; leave(false); advance(0.5); throwType = nil
    enter(); joinedAt = time(); advance(5); grow(sid, name, time() - born); leave(false); advance(7); settle()
    r = recOf(name)
    check("group: ...also when it is announced again at the first pull (" .. lead .. ")", r and r.pull
      and (r.pull.approx == true or r.pull.t0 == joinedAt))
  end
  -- the player's only total is the damage done, and that type fails at the first read: the repaired revision has the block
  advance(10)
  announce(796, "Damage Only Boar", 1, {}, true); born = time(); advance(5)
  enter(); joinedAt = time(); advance(5); grow(796, "Damage Only Boar", time() - born)
  local taken = sessions[796].T[7].sources[1]
  taken.sourceGUID, taken.name, taken.isLocalPlayer = "Player-1-GROUP", "Groupmate", false
  throwType = 0; leave(false); advance(0.5); throwType = nil; advance(7)
  slash("fights read"); fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 796); advance(2); settle()
  r = recOf("Damage Only Boar")
  check("group: a session whose damage is read only later gets the block then", r and not r.types.DamageDone.err and r.pull
    and r.pull.t0 == joinedAt and r.pull.approx == nil)
  -- a short first part, and the read of the grown session succeeds only at the retry, seconds after its end
  advance(10)
  n0 = count()
  announce(795, "Short Boar", 1, {}, true); born = time(); advance(3)
  enter(); advance(2); grow(795, "Short Boar", 5); out()
  first = recOf("Short Boar")
  enter(); announce(795, "Short Boar", time() - born, { extraSpells = 1 }); advance(6)
  local length = time() - born
  grow(795, "Short Boar", length, { extraSpells = 1 })
  throwType = 0; leave(false); advance(0.5); throwType = nil; advance(7); settle()
  r = recOf("Short Boar")
  check("group: a short fight that goes on, read at a late retry, stays one record", count() == n0 + 1 and r.key == first.key
    and r.dur == length and not r.types.DamageDone.err and r.pull.t0 == first.pull.t0)
  -- ...also when the client hides a value for some seconds, after the list gave the length
  advance(10)
  announce(799, "Hidden Boar", 1, {}, true); born = time(); advance(3)
  enter(); advance(2); grow(799, "Hidden Boar", 5); out()
  first, n0 = recOf("Hidden Boar"), count()
  enter(); announce(799, "Hidden Boar", time() - born, { extraSpells = 1 }); advance(6)
  length = time() - born
  grow(799, "Hidden Boar", length, { extraSpells = 1 })
  local realGet, hidden = C_DamageMeter.GetCombatSessionFromID, 0
  C_DamageMeter.GetCombatSessionFromID = function(...) hidden = hidden + 1; return S() end
  leave(false); advance(6)
  C_DamageMeter.GetCombatSessionFromID = realGet
  advance(7); settle()
  r = recOf("Hidden Boar")
  check("group: ...also when its values come seconds after its length", hidden > 0 and count() == n0 and r.key == first.key
    and r.dur == length and r.pull.t0 == first.pull.t0)
  -- a proof is for one read: after an unchanged read, a longer fight on that id, used again unseen, is another one
  for sid in pairs(sessions) do if sid > 800 then sessions[sid] = nil end end
  advance(10)
  pull(800, "Twice Seen Boar", 5, {}, { combatSec = 5 }); out()
  first, n0 = recOf("Twice Seen Boar"), count()
  advance(1); fire("DAMAGE_METER_CURRENT_SESSION_UPDATED"); fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 800)
  slash("fights read"); advance(0.5); settle()
  advance(10)
  pull(800, "Twice Seen Boar", 8, { extraSpells = 3 }, { combatSec = 8 }); out()
  r = recOf("Twice Seen Boar")
  kept = ns.FightsLoad(first.key)
  check("group: ...also after an unchanged read of the first one", count() == n0 + 1 and r.key ~= first.key and r.dur == 8
    and kept.rev == first.rev and kept.dur == first.dur)
  -- ...and for one announcement: a read fails in part, and before its retry the client announces that id again, for the
  -- session that goes on or, after an unseen restart, for another fight
  for i, goesOn in ipairs({ true, false }) do
    local name = "Failed Then Boar " .. i
    advance(10)
    pull(800, name, 5, {}, { combatSec = 5 }); born = time() - 5; out()
    first, n0 = recOf(name), count()
    enter(); announce(800, name, time() - born, { extraSpells = 1 }); advance(3)
    grow(800, name, time() - born, { extraSpells = 1 })
    throwType = 0; leave(false); advance(0.5); throwType = nil
    enter(); if not goesOn then born = time() end
    announce(800, name, time() - born, { extraSpells = 4 }); advance(3)
    length = time() - born; grow(800, name, length, { extraSpells = 4 }); leave(false); advance(8); settle()
    r = recOf(name)
    kept = ns.FightsLoad(first.key)
    if goesOn then check("group: announced again before a retry, the session stays one record", count() == n0 and r.key == first.key
      and r.dur == length and r.pull.t0 == first.pull.t0)
    else check("group: ...and another fight on that id then is another one", count() == n0 + 1 and r.key ~= first.key and r.dur == length
      and kept.dur == first.dur) end
  end
  -- a fight of 5 s, filed; then its session goes on in the next pull to 11 s. What comes between that and its read:
  local function goOn(name)
    for sid in pairs(sessions) do if sid > 800 then sessions[sid] = nil end end
    advance(10)
    pull(800, name, 5, {}, { combatSec = 5 }); born = time() - 5; out()
    first, n0 = recOf(name), count()
  end
  local function secondPull(name)
    enter(); announce(800, name, time() - born, { extraSpells = 1 }); advance(6)
    length = time() - born; grow(800, name, length, { extraSpells = 1 })
  end
  -- its read fails in part, then another fight takes the id, and the client announces nothing
  goOn("Silent Boar"); secondPull("Silent Boar")
  throwType = 0; leave(false); advance(0.5); throwType = nil
  enter(); advance(8); grow(800, "Silent Boar", 8, { extraSpells = 4 }); leave(false); advance(8); settle()
  r, kept = recOf("Silent Boar"), ns.FightsLoad(first.key)
  check("group: ...also when that fight is not announced", r.key ~= first.key and r.dur == 8 and kept.dur == first.dur
    and kept.rev == first.rev)
  -- the next pull stops the read, and the one after it has the session as it was
  goOn("Stopped Boar"); secondPull("Stopped Boar")
  C_DamageMeter.GetCombatSessionFromID = function() return S() end
  leave(false); advance(2); enter(); advance(6)
  C_DamageMeter.GetCombatSessionFromID = realGet
  leave(false); advance(8); settle()
  r = recOf("Stopped Boar")
  check("group: a read that the next pull stops leaves one record", count() == n0 and r.key == first.key and r.dur == length
    and r.pull.t0 == first.pull.t0)
  -- the read waits for a hidden value, and outside the player's combat the id is updated: for another fight, or for the same one
  for i, other in ipairs({ true, false }) do
    local name = "Waiting Boar " .. i
    goOn(name); secondPull(name)
    C_DamageMeter.GetCombatSessionFromID = function() return S() end
    leave(false); advance(3)
    length = other and 1 or time() - born
    grow(800, name, length, { extraSpells = 5 }, other)
    C_DamageMeter.GetCombatSessionFromID = realGet
    advance(8); slash("fights read"); settle()
    r, kept = recOf(name), ns.FightsLoad(first.key)
    if other then check("group: another fight on the id while a read waits leaves the earlier record alone", r.key ~= first.key
      and kept.rev == first.rev and kept.dur == first.dur and r.dur == 1)
      check("group: ...and has no block of the pull before it", r.pull == nil and r.startApprox == true)
    else check("group: a session that grows while its read waits stays one record", count() == n0 and r.key == first.key
      and r.dur == length and r.pull.t0 == first.pull.t0) end
  end
  -- an ordinary re-read waits, and the client announces another fight on the id
  goOn("Re-read Boar")
  C_DamageMeter.GetCombatSessionFromID = function() return S() end
  grow(800, "Re-read Boar", 5, { extraSpells = 1 }); slash("fights read"); advance(3)
  announce(800, "Re-read Boar", 1, { extraSpells = 5 })
  C_DamageMeter.GetCombatSessionFromID = realGet
  advance(8); slash("fights read"); settle()
  r, kept = recOf("Re-read Boar"), ns.FightsLoad(first.key)
  check("group: another fight announced while a re-read waits leaves the earlier record alone", r.key ~= first.key and r.dur == 1
    and kept.rev == first.rev and kept.dur == first.dur and r.pull == nil)
  -- the first read of a fight of others waits, and after the pull beside it another fight takes the id
  for sid in pairs(sessions) do if sid > 800 then sessions[sid] = nil end end
  sessions[800] = nil; slash("fights read"); settle()
  advance(10)
  announce(801, "First Read Boar", 1, {}, true); born = time(); advance(5)
  enter(); advance(5); grow(801, "First Read Boar", time() - born, {}, true)
  C_DamageMeter.GetCombatSessionFromID = function() return S() end
  leave(false); advance(12); grow(801, "First Read Boar", 8, { extraSpells = 5 })
  C_DamageMeter.GetCombatSessionFromID = realGet
  advance(1); slash("fights read"); settle()
  r = recOf("First Read Boar")
  check("group: a fight that takes the id of one not read yet has no pull as its own", r and r.dur == 8
    and (r.pull == nil or r.pull.approx == true))
  sessions[801] = nil
  -- ...also when it starts later in the second in which that pull ended: on an id not read yet, or read before
  for i, case in ipairs({ { false, 8 }, { true, 8 }, { false, 8.5 }, { true, 8.5 } }) do
    local sid, name, readBefore, long = 801 + i, "Same Second Boar " .. i, case[1], case[2]
    advance(10); advance(math.ceil(clock) - clock)
    if readBefore then pull(sid, name, 5, {}, { combatSec = 5 }); out(); enter(); announce(sid, name, 1, {})
    else announce(sid, name, 1, {}, true); advance(5); enter() end
    advance(5); local ended = time()
    C_DamageMeter.GetCombatSessionFromID = function() return S() end
    leave(false); advance(ended + 8.9 - clock); grow(sid, name, long, { extraSpells = 5 })
    C_DamageMeter.GetCombatSessionFromID = realGet
    slash("fights read"); settle()
    r = recOf(name)
    check("group: ...also in the second in which that pull ended (" .. i .. ")", r and r.dur == long and r.read.at == ended + 8
      and (r.pull == nil or r.pull.approx == true))
    sessions[sid] = nil
  end
  -- a read fails in part, its retry waits, and another fight takes the id outside the player's combat
  goOn("Retry Boar"); secondPull("Retry Boar")
  throwType = 0; leave(false); advance(0.5); throwType = nil
  C_DamageMeter.GetCombatSessionFromID = function() return S() end
  advance(8); grow(800, "Retry Boar", 1, { extraSpells = 5 })
  C_DamageMeter.GetCombatSessionFromID = realGet
  advance(8); slash("fights read"); settle()
  r, kept = recOf("Retry Boar"), ns.FightsLoad(first.key)
  check("group: another fight on the id while a retry waits has a rough start, and no pull as its own", r.key ~= first.key and r.dur == 1
    and r.startApprox == true and (r.pull == nil or r.pull.approx == true) and kept.rev == first.rev and kept.dur == first.dur)
  -- the last second in which the length still proves it, and the first in which it does not
  for _, late in ipairs({ 0, 1 }) do
    local name = "Edge Boar " .. late
    goOn(name); secondPull(name)
    local at = ns.FightsLoad(first.key).read.at
    advance(at - 1 + length + late - time()); leave(false); advance(0.5); settle()
    r = recOf(name)
    check("group: the last second of the proof (" .. late .. ")", r.dur == length and (late == 0) == (r.key == first.key)
      and r.rekeyOf == (late == 1 and first.key or nil))
  end
  -- a session with healing only
  local function healing(dur, heal)
    makeSession(800, "Healed Boar", dur, { heal = heal })
    for _, t in ipairs({ 0, 1, 7, 10 }) do sessions[800].T[t] = { sources = {}, spells = {} } end
    fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 800)
  end
  advance(10); enter(); born = time()
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED"); healing(1, 50); advance(5); healing(5, 100); out()
  first, n0 = recOf("Healed Boar"), count()
  enter(); fire("DAMAGE_METER_CURRENT_SESSION_UPDATED"); healing(time() - born, 150); advance(6)
  length = time() - born; healing(length, 200); out()
  r = recOf("Healed Boar")
  check("group: a session with healing only that goes on stays one record", count() == n0 and r.key == first.key
    and r.rev == first.rev + 1 and r.dur == length)
  -- a read fails in part after a pull beside a fight of others; then another fight takes the id, after that pull
  advance(10)
  announce(800, "Left Over Boar", 1, {}, true); born = time(); advance(4); grow(800, "Left Over Boar", 4, {}, true)
  slash("fights read"); advance(0.5); settle()
  enter(); advance(5); grow(800, "Left Over Boar", time() - born, {}, true)
  throwType = 0; leave(false); advance(0.5); throwType = nil
  advance(2); announce(800, "Left Over Boar", 1, { extraSpells = 2 }); advance(1); slash("fights read"); advance(8); settle()
  r = recOf("Left Over Boar")
  check("group: a fight that starts after a pull does not get the block of that pull", r and r.dur == 1 and r.pull == nil)
  -- the client's list was empty for a moment before the session went on
  goOn("Hiccup Boar")
  local realList = C_DamageMeter.GetAvailableCombatSessions
  C_DamageMeter.GetAvailableCombatSessions = function() return {} end
  slash("fights read"); advance(0.5); settle()
  C_DamageMeter.GetAvailableCombatSessions = realList
  secondPull("Hiccup Boar"); out()
  r = recOf("Hiccup Boar")
  check("group: an empty list before the session goes on: filed apart, and it names the earlier record", count() == n0 + 1
    and r.key ~= first.key and r.rekeyOf == first.key and r.dur == length)
  -- the player fights on for 9 s after the session's end: nothing proves that it is the same, so it is filed apart too
  goOn("Unproven Boar"); secondPull("Unproven Boar"); advance(9); out()
  r, kept = recOf("Unproven Boar"), ns.FightsLoad(first.key)
  check("group: with no proof it is filed apart, and names the earlier record", count() == n0 + 1 and r.key ~= first.key
    and r.rekeyOf == first.key and r.dur == length and kept.rev == first.rev and kept.dur == first.dur)
  -- a read that always ends in a fault is stored with its error, also for an id with an earlier record
  goOn("Faulty Boar")
  enter(); announce(800, "Faulty Boar", 5); advance(5)
  local realLoad = ns.FightsLoad
  ns.FightsLoad = function() error("mock load failure") end
  leave(false); advance(3)
  ns.FightsLoad = realLoad
  r = recOf("Faulty Boar")
  check("group: a read that ends in a fault three times is stored with its error", count() == n0 + 1 and r.error
    and ns.FightsLoad(first.key).error == nil)
  -- after a restart of the ids, a group fight with the same damage on that id is another one
  for _, secs in ipairs({ 1, 2 }) do
    advance(10)
    if secs == 2 then sessions[790] = nil; fire("DAMAGE_METER_RESET"); advance(10) end
    announce(790, "Group Dummy", 1, {}, true); advance(12); enter(); advance(5); n0 = count()
    grow(790, "Group Dummy", 17); out()
    if secs == 1 then first = recOf("Group Dummy") end
  end
  r = recOf("Group Dummy")
  check("group: the same damage in a group fight after a restart is another fight", count() == n0 + 1 and r.key ~= first.key
    and r.pull and first.pull and r.pull.t0 > first.pull.t0 and r.rekeyOf == first.key)
  -- no guess: a fight of others, and one that was over before the player's combat
  advance(10)
  announce(791, "Zero Boar", 3, {}, true); advance(10); enter(); advance(5); makeSession(791, "Zero Boar", 15, {})
  for _, t in ipairs({ 0, 1, 7 }) do sessions[791].T[t].sources[1].totalAmount = 0 end
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 791); out()
  check("group: a session in which the player's rows are all zero gets no block", recOf("Zero Boar") and not recOf("Zero Boar").pull)
  advance(10)
  announce(784, "Others Boar", 3, {}, true); advance(10); enter(); advance(5); grow(784, "Others Boar", 15, {}, true); out()
  check("group: a session in which the player did nothing gets no block", recOf("Others Boar") and not recOf("Others Boar").pull)
  advance(10)
  announce(785, "Over Boar", 3, {}); advance(10); enter(); advance(5); out()
  check("group: ...nor does one that was over before the player's combat", recOf("Over Boar") and not recOf("Over Boar").pull)
  advance(10)
  announce(786, "Just Over Boar", 3, {}); advance(4); enter(); advance(5); out()
  check("group: ...also by one second", recOf("Just Over Boar") and not recOf("Just Over Boar").pull)
  -- after a restart of the ids, a longer fight with the same enemy on that id is another one
  advance(10); pull(782, "Restart Boar", 50, {}, { combatSec = 50 }); out()
  first, n0 = recOf("Restart Boar"), count()
  sessions[782] = nil; fire("DAMAGE_METER_RESET"); advance(10)
  pull(782, "Restart Boar", 90, { extraSpells = 5 }); out()
  r = recOf("Restart Boar")
  check("group: a longer fight on that id after a restart is another one", count() == n0 + 1 and r.key ~= first.key
    and r.pull.t0 > first.pull.t0)
  for sid = 746, 800 do sessions[sid] = nil end
end

realprint("== 16g. a reset makes a session that had stopped changing readable again")
do
  fightOnce(731, "Stale Boar", 12, {})
  local key = lastSummary().key
  for _ = 1, 4 do fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, 731); advance(1.5) end
  check("the session is left alone after three empty re-reads", (C().fightTrack.done[731].stale or 0) >= 3)
  fire("DAMAGE_METER_RESET")
  slash("fights read"); settle()
  makeSession(731, "Stale Boar", 12, { heal = 77 })      -- same length, more data
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, 731); advance(1.5); settle()
  check("a change after the reset is captured as a new revision", lastSummary().key == key and lastSummary().rev == 2 and lastSummary().heal == 77)
  sessions[731] = nil
end

realprint("== 16h. a marker whose session is gone expires after the hour without any read")
do
  fightOnce(732, "Gone Boar", 12, {})
  sessions[732] = nil
  fire("DAMAGE_METER_RESET")
  check("the marker is kept at first", C().fightTrack.done[732] ~= nil)
  advance(3700)                                          -- no read, no meter event
  check("...and gone after an hour", C().fightTrack.done[732] == nil)
end


realprint("== 16i. fight baseline: the record (docs/specs/93.md, step 1)")
do
  -- Missing before the build: then every check below fails (each one needs a stored fight).
  local BL = ns.FightsBaseline or function() end
  local LV = P.level
  local fightOnceRaw = fightOnce
  local function fightKeys(c, bkey)
    local e = c.baseline and c.baseline[bkey]
    if type(e) ~= "table" or type(e.fights) ~= "table" then return "none" end
    local out = {}
    for i, fx in ipairs(e.fights) do out[i] = fx.key end
    return table.concat(out, ",")
  end
  local function where(c, key) -- the baseline keys that hold the fight `key`
    local out = {}
    for bk, e in pairs(c.baseline or {}) do
      for _, fx in ipairs(e.fights) do if fx.key == key then out[#out + 1] = bk end end
    end
    table.sort(out)
    return table.concat(out, ",")
  end
  local function fightOf(c, key)
    for _, e in pairs(c.baseline or {}) do
      for _, fx in ipairs(e.fights) do if fx.key == key then return fx end end
    end
  end
  local function nkeys(c) local n = 0 for _ in pairs(c.baseline or {}) do n = n + 1 end return n end

  -- Through the reader: real fights of the mock client. Read what earlier sections left first.
  slash("fights read"); settle()
  C().baseline = nil
  local function fightOnce(...) fightOnceRaw(...); settle() end
  local boar = { { "Creature-0-1-960", 4001, "Base Boar" } }
  local B1 = "4001:" .. LV
  fightOnce(960, "Base Boar", 12, { mobs = boar })
  local k1 = lastSummary().key
  local f1 = fightOf(C(), k1)
  check("baseline: a fight with one enemy is stored under <creature id>:<start level>, with its key",
    fightKeys(C(), B1) == k1 and C().baseline[B1].name == "Base Boar")
  check("baseline: ...with dur, dps, taken and died from the record",
    f1 and f1.dur == 12 and f1.dps == 50 and f1.taken == 40 and f1.died == false)
  fightOnce(961, "Base Pair", 12, { mobs = { { "Creature-0-1-961a", 4001, "Base Boar" }, { "Creature-0-1-961b", 4002, "Base Wolf" } } })
  local k2 = lastSummary().key
  check("baseline: a fight with two enemies is not stored; the one-enemy fight stays",
    fightKeys(C(), B1) == k1 and where(C(), k2) == "" and C().baseline["4002:" .. LV] == nil)
  makeSession(960, "Base Boar", 15, { mobs = boar })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, 960); advance(1.5); settle()
  check("baseline: a revision that changes dur replaces the stored fight",
    ns.FightsLoad(k1).rev == 2 and fightKeys(C(), B1) == k1 and (fightOf(C(), k1) or {}).dur == 15)
  makeSession(960, "Base Boar", 15, { mobs = boar, died = true })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, 960); advance(1.5); settle()
  check("baseline: a revision that adds a death replaces the stored fight",
    ns.FightsLoad(k1).rev == 3 and fightKeys(C(), B1) == k1 and (fightOf(C(), k1) or {}).died == true)
  advance(2)
  fightOnce(962, "Base Boar", 12, { mobs = { { "Creature-0-1-962", 4001, "Base Boar" } } })
  local k3 = lastSummary().key
  makeSession(960, "Base Boar", 15, { mobs = { boar[1], { "Creature-0-1-960b", 4002, "Base Wolf" } }, died = true })
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, 960); advance(1.5); settle()
  check("baseline: a revision that adds a second enemy removes the stored fight",
    ns.FightsLoad(k1).rev == 4 and fightKeys(C(), B1) == k3 and where(C(), k1) == "")
  -- a level up after the fight, before its read: the key keeps the start level
  advance(2)
  pull(963, "Late Boar", 12, { mobs = { { "Creature-0-1-963", 4003, "Late Boar" } } })
  leave(true); advance(0.6)
  P.level = LV + 1
  secretMode = false; restrictState = 0
  fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0); advance(0.5); settle()
  local late = lastSummary().key
  P.level = LV
  check("baseline: a level up between the fight and its read keeps the start level",
    ns.FightsLoad(late).lvl == LV + 1 and fightKeys(C(), "4003:" .. LV) == late)
  -- the game check, here: five fights with one kind of enemy
  C().baseline = nil
  local five = {}
  for i = 1, 5 do
    advance(2)
    fightOnce(970 + i, "Five Boar", 10 + i, { mobs = { { "Creature-0-1-97" .. i, 4005, "Five Boar" } } })
    five[i] = lastSummary().key
  end
  check("baseline: five fights with one kind of enemy give that key with five fights, in start order",
    fightKeys(C(), "4005:" .. LV) == table.concat(five, ","))
  for sid = 960, 975 do sessions[sid] = nil end

  -- Hand-made records, written from the spec (section 1, decisions 2, 3 and 5).
  local INST = ns.InstallId()
  local function hand(start, o)
    o = o or {}
    local enemies = {}
    for _, cid in ipairs(o.cids or { 5001 }) do
      enemies[#enemies + 1] = { sourceCreatureID = cid ~= 0 and cid or nil, name = "Hand Boar" }
    end
    local rec = {
      key = ns.MakeFightKey(INST, start, o.sid or 1, 1), start = start, rev = o.rev or 1, dur = 12, lvl = 14,
      name = "Hand Boar", pull = { start = { level = 14 }, stop = { level = 14 } },
      types = {
        DamageDone = { combatSources = { { isLocalPlayer = true, totalAmount = 600, amountPerSecond = 999 } } },
        DamageTaken = { combatSources = { { isLocalPlayer = true, totalAmount = 210 } } },
        Deaths = { combatSources = {} },
        EnemyDamageTaken = { combatSources = enemies },
      },
    }
    if o.mut then o.mut(rec) end
    return rec
  end
  local H = "5001:14"
  -- Where `rec` is stored, next to a counted control fight; nil when the control is not stored.
  local function stored(rec)
    local c = {}
    local ctl = hand(500, { sid = 99 })
    BL(c, ctl)
    BL(c, rec)
    if where(c, ctl.key) ~= H then return nil end
    return where(c, rec.key)
  end
  do
    local c, a = {}, hand(1000)
    BL(c, a)
    local fa = fightOf(c, a.key)
    check("baseline (hand-made): dps is the DamageDone total divided by dur, not amountPerSecond",
      fightKeys(c, H) == a.key and fa.dps == 50 and fa.dur == 12 and fa.taken == 210 and fa.died == false)
  end
  check("baseline: two enemies, not counted", stored(hand(1000, { cids = { 5001, 5002 } })) == "")
  check("baseline: one enemy without a creature id, not counted", stored(hand(1000, { cids = { 0 } })) == "")
  check("baseline: a failed or missing EnemyDamageTaken, not counted",
    stored(hand(1000, { mut = function(r) r.types.EnemyDamageTaken = { err = "x" } end })) == ""
    and stored(hand(1000, { mut = function(r) r.types.EnemyDamageTaken = nil end })) == "")
  check("baseline: a level up between the fight and its read keeps the start level",
    stored(hand(1000, { mut = function(r) r.lvl = 15 end })) == H)
  check("baseline: a level up inside the pull block, not counted",
    stored(hand(1000, { mut = function(r) r.pull.stop.level = 15 end })) == "")
  check("baseline: no stop level and another read level (a level up), not counted",
    stored(hand(1000, { mut = function(r) r.pull.stop = nil; r.lvl = 15 end })) == ""
    and stored(hand(1000, { mut = function(r) r.pull.stop = {}; r.lvl = 15 end })) == "")
  check("baseline: no stop level and an equal read level, counted",
    stored(hand(1000, { mut = function(r) r.pull.stop = nil end })) == H
    and stored(hand(1000, { mut = function(r) r.pull.stop = {} end })) == H)
  check("baseline: no stop level and no read level, not counted",
    stored(hand(1000, { mut = function(r) r.pull.stop = nil; r.lvl = nil end })) == "")
  check("baseline: no reliable start level (approx, no level, no pull block), not counted",
    stored(hand(1000, { mut = function(r) r.pull.approx = true end })) == ""
    and stored(hand(1000, { mut = function(r) r.pull.start.level = nil end })) == ""
    and stored(hand(1000, { mut = function(r) r.pull = nil end })) == "")
  do
    local c, died = {}, {}
    local deaths = {
      { combatSources = {} },                                                   -- lived: no row
      { combatSources = { { isLocalPlayer = true, deathRecapID = 0 } } },       -- lived: recap 0
      { combatSources = { { isLocalPlayer = true, deathRecapID = 88 } } },      -- died
      false,                                                                    -- no Deaths type
      { err = "mock failure" },                                                 -- a failed read
      { none = true },                                                          -- no data
    }
    for i, d in ipairs(deaths) do
      BL(c, hand(1000 + i, { sid = i, mut = function(r) r.types.Deaths = d or nil end }))
    end
    local e = c.baseline and c.baseline[H]
    for i, fx in ipairs(e and e.fights or {}) do died[i] = tostring(fx.died) end
    check("baseline: deaths known (lived, died) and unknown (no type, err, none), mixed in one key",
      table.concat(died, ",") == "false,false,true,nil,nil,nil")
  end
  do
    local recs = {
      hand(1001, { sid = 1, mut = function(r) r.types.DamageDone = { err = "x" }; r.types.DamageTaken = nil end }),
      hand(1002, { sid = 2, mut = function(r) r.dur = nil end }),
      hand(1003, { sid = 3, mut = function(r) r.dur = 0 end }),
      hand(1004, { sid = 4, mut = function(r)
        r.types.DamageDone.combatSources[1].totalAmount = nil
        r.types.DamageTaken.combatSources[1].totalAmount = -1
      end }),
    }
    local c = {}
    for _, r in ipairs(recs) do BL(c, r) end
    local g = {}
    for i, r in ipairs(recs) do g[i] = fightOf(c, r.key) or {} end
    check("baseline: missing and failed numbers are stored as missing, never as 0",
      fightKeys(c, H) == recs[1].key .. "," .. recs[2].key .. "," .. recs[3].key .. "," .. recs[4].key
      and g[1].dps == nil and g[1].taken == nil and g[1].dur == 12
      and g[2].dur == nil and g[2].dps == nil and g[2].taken == 210
      and g[3].dur == nil and g[3].dps == nil
      and g[4].dps == nil and g[4].taken == nil and g[4].dur == 12)
  end
  do
    local c, a, b = {}, hand(1000), hand(2000, { sid = 2 })
    BL(c, a); BL(c, b)
    BL(c, hand(1000, { rev = 2, mut = function(r) r.pull.approx = true end }))
    check("baseline: a revision whose start level is no longer reliable removes the stored fight", fightKeys(c, H) == b.key)
  end
  do
    local failed = function(r) r.types.EnemyDamageTaken = { err = "x" } end
    local c, a, b = {}, hand(1000), hand(2000, { sid = 2 })
    BL(c, hand(1000, { mut = failed })); BL(c, b); BL(c, hand(1000, { rev = 2 }))
    check("baseline: a revision after a failed read goes into a key with one later fight, before it",
      fightKeys(c, H) == a.key .. "," .. b.key)
    c = {}
    BL(c, hand(1000, { mut = failed })); BL(c, hand(1000, { rev = 2 }))
    check("baseline: ...and into an empty key", fightKeys(c, H) == a.key)
    c = { baselineResetAt = 1500 }
    local d = hand(1600, { sid = 3 })
    BL(c, hand(1000, { rev = 2 })); BL(c, d)
    check("baseline: after a reset, a revision of a fight started before it is left out", fightKeys(c, H) == d.key)
    c = {}
    local ten = {}
    for i = 1, 10 do local r = hand(2000 + i, { sid = i }); BL(c, r); ten[i] = r.key end
    BL(c, hand(1000, { sid = 50, rev = 2 }))
    check("baseline: a revision older than the ten kept falls out", fightKeys(c, H) == table.concat(ten, ","))
  end
  do
    local c, x, y, z = {}, hand(3000, { sid = 3 }), hand(1000, { sid = 1 }), hand(2000, { sid = 2 })
    BL(c, x); BL(c, y); BL(c, z)
    BL(c, hand(2000, { sid = 2, rev = 2, mut = function(r) r.dur = 20 end }))
    check("baseline: the fights stay in start order, also after a revision",
      fightKeys(c, H) == y.key .. "," .. z.key .. "," .. x.key and fightOf(c, z.key).dur == 20)
  end
  do
    local c, keys = {}, {}
    for i = 1, 11 do local r = hand(1000 + i, { sid = i }); BL(c, r); keys[i] = r.key end
    check("baseline: the ring keeps 10; the eleventh fight pushes out the oldest",
      fightKeys(c, H) == table.concat(keys, ",", 2, 11))
  end
  do
    local c = {}
    for i = 1, 200 do BL(c, hand(10000 + i, { sid = i, cids = { 6000 + i } })) end
    local full = nkeys(c)
    BL(c, hand(30000, { sid = 300, cids = { 6001 } }))   -- 6001 fought again: now 6002 is the oldest
    BL(c, hand(30001, { sid = 301, cids = { 7000 } }))
    check("baseline: at most 200 keys; a new key pushes out the key with the oldest t",
      full == 200 and nkeys(c) == 200 and c.baseline["7000:14"] ~= nil and c.baseline["6002:14"] == nil
      and fightKeys(c, "6001:14") ~= "none" and c.baseline["6003:14"] ~= nil)
  end
  do
    -- t follows a removal: the key's latest fight leaves, so its t goes back to the one before
    local c = {}
    BL(c, hand(100, { sid = 1, cids = { 6001 } })); BL(c, hand(300, { sid = 3, cids = { 6001 } }))
    BL(c, hand(200, { sid = 2, cids = { 6002 } }))
    for i = 3, 200 do BL(c, hand(1000 + i, { sid = 10 + i, cids = { 6000 + i } })) end
    BL(c, hand(300, { sid = 3, rev = 2, cids = { 6001, 9999 } }))   -- fight 300 no longer counts
    BL(c, hand(5000, { sid = 500, cids = { 7000 } }))
    check("baseline: after its latest fight is removed, a key's t is its new latest start (the cap removes it first)",
      nkeys(c) == 200 and c.baseline["6001:14"] == nil and fightKeys(c, "6002:14") ~= "none" and c.baseline["7000:14"] ~= nil)
  end
  do
    local c = {}
    BL(c, hand(1000, { cids = { 5001, 5002 } }))
    local afterNot = c.baseline and next(c.baseline) == nil
    BL(c, hand(2000, { sid = 2 }))
    BL(c, hand(2000, { sid = 2, rev = 2, cids = { 5001, 5002 } }))
    check("baseline: an empty table stays empty; removing the last fight of a key leaves no empty key",
      afterNot == true and type(c.baseline) == "table" and next(c.baseline) == nil)
  end
  do
    -- the size of a full table: 200 keys of 10 fights, every number known
    collectgarbage("collect")
    local m0 = collectgarbage("count")
    local c = {}
    for k = 1, 200 do
      for i = 1, 10 do
        BL(c, hand(100000 + k * 100 + i, { sid = k * 100 + i, cids = { 8000 + k },
          mut = function(r) r.dur = 12.345; r.types.DamageTaken.combatSources[1].totalAmount = 1234 end }))
      end
    end
    collectgarbage("collect")
    local kb = (collectgarbage("count") - m0)
    local bytes = #ser(c.baseline, "")
    realprint(("    baseline, 200 keys x 10 fights: %.0f KB on disk (as the client writes it), %.0f KB in Lua memory"):format(bytes / 1024, kb))
    check("baseline: a full table (200 keys x 10 fights) is kept, and stays under 1 MB on disk",
      nkeys(c) == 200 and fightKeys(c, "8001:14") ~= "none" and #c.baseline["8001:14"].fights == 10 and bytes < 1024 * 1024)
  end
end

realprint("== 16j. fight baseline: the line after a fight (docs/specs/93.md, step 2)")
do
  -- Missing before the build: BL returns nothing and there is no line, so every check fails.
  local BL = ns.FightsBaseline or function() end
  local LINE = ns.BaselineLine or function() return "" end
  local DOT = " \194\183 "   -- " · " (U+00B7) between the parts of the line
  local INST = ns.InstallId()
  -- A hand-made record from the spec (section 1, decision 5): one enemy, level 14.
  -- o.dur, o.dmg (DamageDone total), o.taken: false leaves the number out; o.died: true, false or nil (unknown).
  local function rec(start, o)
    o = o or {}
    local function pick(v, default) if v == nil then return default end return v or nil end
    local r = {
      key = ns.MakeFightKey(INST, start, o.sid or start, 1), start = start, rev = 1, dur = pick(o.dur, 12), lvl = 14,
      name = "Hand Boar", pull = { start = { level = 14 }, stop = { level = 14 } },
      types = {
        DamageDone = { combatSources = { { isLocalPlayer = true, totalAmount = pick(o.dmg, 600) } } },
        DamageTaken = { combatSources = { { isLocalPlayer = true, totalAmount = pick(o.taken, 210) } } },
        EnemyDamageTaken = { combatSources = { { sourceCreatureID = 5001, name = "Hand Boar" } } },
      },
    }
    if o.died == true then
      r.types.Deaths = { combatSources = { { isLocalPlayer = true, deathRecapID = 88 } } }
    elseif o.died == false then
      r.types.Deaths = { combatSources = {} }
    end
    return r
  end
  -- Store `earlier` (a list of option tables) in a new character table, then return the line for `last`.
  local function lineAfter(earlier, last)
    local c = {}
    for i, o in ipairs(earlier) do BL(c, rec(1000 + i, o)) end
    local bk, name, fight, prev = BL(c, rec(5000, last))
    if not bk then return nil end
    return LINE(bk, name, fight, prev)
  end
  local function durs(list, extra)
    local out = {}
    for i, d in ipairs(list) do
      local o = { dur = d }
      for k, v in pairs(extra and extra[i] or {}) do o[k] = v end
      out[i] = o
    end
    return out
  end
  local H = "Hand Boar (lvl 14): "

  local got = lineAfter(durs({ 10, 20, 30 }, { { taken = 100 }, { taken = 300 }, { taken = 200 } }), {})
  check("baseline line: the usual values are the medians of the earlier fights (odd count)",
    got == H .. "12 s, usual 20 s" .. DOT .. "50 dps, usual 30" .. DOT .. "taken 210, usual 200 (3 fights)")
  got = lineAfter(durs({ 10, 20, 30, 40 }, { { taken = 100 }, { taken = 200 }, { taken = 300 }, { taken = 400 } }), {})
  check("baseline line: an even count gives the mean of the two middle values",
    got == H .. "12 s, usual 25 s" .. DOT .. "50 dps, usual 25" .. DOT .. "taken 210, usual 250 (4 fights)")
  check("baseline line: fewer than 3 earlier fights: first fights, N so far (N counts this fight)",
    lineAfter(durs({ 10, 20 }), {}) == H .. "first fights, 3 so far"
    and lineAfter({}, {}) == H .. "first fights, 1 so far")
  got = lineAfter(durs({ 10, 20, 30, 40, 50 }, { { taken = 100 }, { taken = false }, { taken = 500 }, { taken = false }, { taken = 300 } }), {})
  check("baseline line: a number known in only some earlier fights has the median of those (3 of 5)",
    got == H .. "12 s, usual 30 s" .. DOT .. "50 dps, usual 20" .. DOT .. "taken 210, usual 300 (5 fights)")
  got = lineAfter(durs({ 10, 20, 30, 40 }, { { taken = 100 }, { taken = false }, { taken = false }, { taken = 400 } }), {})
  check("baseline line: a number that fewer than 3 earlier fights know is shown without its usual value",
    got == H .. "12 s, usual 25 s" .. DOT .. "50 dps, usual 25" .. DOT .. "taken 210 (4 fights)")
  got = lineAfter(durs({ 10, 20, 30 }, { { dmg = false }, { dmg = false }, {} }), { taken = false })
  check("baseline line: only dps is not comparable, and this fight's unknown number is left out",
    got == H .. "12 s, usual 20 s" .. DOT .. "50 dps (3 fights)")
  check("baseline line: no number this fight knows can be compared: first fights",
    lineAfter(durs({ 10, 20, 30 }), { dur = false, dmg = false, taken = false }) == H .. "first fights, 4 so far")
  got = lineAfter(durs({ 10, 20, 30 }, { { died = false }, { died = false }, { died = false } }), { died = true })
  check("baseline line: a death, with how many earlier fights died",
    got == H .. "12 s, usual 20 s" .. DOT .. "50 dps, usual 30" .. DOT .. "taken 210, usual 210 (3 fights)" .. DOT .. "DIED (usual: 0 of 3 died)")
  got = lineAfter(durs({ 10, 20, 30, 40 }, { { died = false }, { died = true }, { died = nil }, { died = false } }), { died = true })
  check("baseline line: ...counted over the earlier fights that know it (1 of 3; one unknown)",
    got ~= nil and got:sub(-#("DIED (usual: 1 of 3 died)")) == "DIED (usual: 1 of 3 died)" and got:find("(4 fights)", 1, true) ~= nil)
  check("baseline line: a death with fewer than 3 earlier fights that know it: DIED alone",
    lineAfter(durs({ 10, 20 }, { { died = false }, { died = false } }), { died = true }) == H .. "first fights, 3 so far" .. DOT .. "DIED"
    and lineAfter(durs({ 10, 20, 30 }, { { died = false } }), { died = true }) ==
      H .. "12 s, usual 20 s" .. DOT .. "50 dps, usual 30" .. DOT .. "taken 210, usual 210 (3 fights)" .. DOT .. "DIED")
  got = lineAfter(durs({ 10, 20, 30 }, { { died = true }, { died = true }, { died = true } }), { died = false })
  check("baseline line: a fight that lived says nothing of deaths",
    got ~= nil and got ~= "" and got:find("DIED", 1, true) == nil)
  -- The eleventh fight: the ten before it are compared, then the oldest leaves.
  -- With the oldest (2 s) the median of ten is (40 + 50) / 2 = 45; without it, nine give 50.
  got = lineAfter(durs({ 2, 10, 20, 30, 40, 50, 60, 70, 80, 90 }), {})
  check("baseline line: the eleventh fight is compared with the ten before it",
    got == H .. "12 s, usual 45 s" .. DOT .. "50 dps, usual 14" .. DOT .. "taken 210, usual 210 (10 fights)")
  do
    local c = {}
    for i = 1, 3 do BL(c, rec(1000 + i)) end
    local two = rec(5000)
    two.types.EnemyDamageTaken.combatSources[2] = { sourceCreatureID = 5002, name = "Hand Wolf" }
    check("baseline line: a fight that does not count gives no line", BL(c, two) == nil and BL(c, rec(5001)) ~= nil)
  end

  -- Through the reader and the slash command (the mock client: 600 damage, 40 taken an enemy).
  local LV = tostring(P.level)
  local function lines(p0)
    local out = {}
    for i = p0 + 1, #printed do if printed[i]:find("(lvl ", 1, true) then out[#out + 1] = printed[i] end end
    return out
  end
  local function boar(sid) return { mobs = { { "Creature-0-1-" .. sid, 4101, "Line Boar" } } } end
  slash("fights read"); settle()
  check("/hello baseline is off by default", ns.settings.baseline == false and ns.DEFAULTS.baseline == false)
  local p0 = #printed
  for i, d in ipairs({ 10, 20, 30, 40 }) do advance(2); fightOnce(980 + i, "Line Boar", d, boar(980 + i)); settle() end
  local e = C().baseline and C().baseline["4101:" .. LV]
  check("baseline off: no line after a counted fight", ns.settings.baseline == false and #lines(p0) == 0 and e ~= nil and #e.fights == 4)
  slash("baseline on")
  check("/hello baseline on turns the setting on", ns.settings.baseline == true and HelloForeverDB.settings.baseline == true)
  p0 = #printed
  advance(2); fightOnce(985, "Line Boar", 12, boar(985)); settle()
  local L = lines(p0)
  check("baseline on: one line after a counted new fight, against the four before it",
    #L == 1 and L[1]:find("Line Boar (lvl " .. LV .. "): 12 s, usual 25 s" .. DOT .. "50 dps, usual 25" .. DOT
      .. "taken 40, usual 40 (4 fights)", 1, true) ~= nil)
  p0 = #printed
  makeSession(985, "Line Boar", 15, boar(985))
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, 985); advance(1.5); settle()
  check("baseline on: a revision of the fight gives no line", ns.settings.baseline == true and lastSummary().rev == 2 and #lines(p0) == 0)
  p0 = #printed
  advance(2); fightOnce(986, "Line Pair", 12, { mobs = { { "Creature-0-1-986a", 4101, "Line Boar" }, { "Creature-0-1-986b", 4102, "Line Wolf" } } }); settle()
  check("baseline on: a fight with two enemies gives no line", ns.settings.baseline == true and lastSummary().name == "Line Pair" and #lines(p0) == 0)
  slash("baseline off")
  p0 = #printed
  advance(2); fightOnce(987, "Line Boar", 12, boar(987)); settle()
  check("/hello baseline off: no line again", ns.settings.baseline == false and lastSummary().rev == 1 and #lines(p0) == 0)
  slash("baseline on")
  local before = lastSummary().key
  slash("baseline reset")
  check("/hello baseline reset empties the table and sets baselineResetAt to the time",
    type(C().baseline) == "table" and next(C().baseline) == nil and C().baselineResetAt == time())
  makeSession(987, "Line Boar", 14, boar(987))
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, 987); advance(1.5); settle()
  check("...a revision of a fight from before the reset is not put back",
    lastSummary().key == before and lastSummary().rev == 2 and next(C().baseline) == nil)
  p0 = #printed
  advance(2); fightOnce(988, "Line Boar", 12, boar(988)); settle()
  L = lines(p0)
  check("...and the next fight is a first fight", #L == 1 and L[1]:find("Line Boar (lvl " .. LV .. "): first fights, 1 so far", 1, true) ~= nil)
  -- A fight that started before a reset and is read after it is left out: no line (review, #106).
  check("baseline line: a fight that started before baselineResetAt gives no line (hand-made)",
    (function()
      local c = { baselineResetAt = 4000 }
      for i = 1, 3 do BL(c, rec(4000 + i)) end
      return BL(c, rec(3999)) == nil and BL(c, rec(4100)) ~= nil
    end)())
  advance(2)
  local n989 = count()
  pull(989, "Line Boar", 12, boar(989))
  leave(true); advance(0.6)                       -- the read waits: the values are secret
  slash("baseline reset")
  p0 = #printed
  secretMode = false; restrictState = 0
  fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0); advance(0.5); settle()
  check("baseline on: a fight started before the reset and read after it gives no line",
    ns.settings.baseline == true and count() == n989 + 1 and lastSummary().name == "Line Boar" and lastSummary().rev == 1
    and #lines(p0) == 0 and next(C().baseline) == nil)
  slash("baseline off")
  for sid = 980, 990 do sessions[sid] = nil end
end

realprint("== 16k. fight baseline: the hand-over to the strip's object 12 (docs/specs/93.md, step 3)")
do
  -- HelloForever leaves the last counted fight in the plain global HelloForeverBaseline; HelloLink
  -- reads it with rawget. Missing before the build: the global is never set, so these checks fail.
  local LV = P.level
  local function G() return rawget(_G, "HelloForeverBaseline") end
  local function tri(t) return type(t) == "table" and (tostring(t[1]) .. "," .. tostring(t[2]) .. "," .. tostring(t[3])) or "none" end
  local function boar(sid) return { mobs = { { "Creature-0-1-" .. sid, 4201, "Strip Boar" } } } end
  local function pair(sid) return { mobs = { { "Creature-0-1-" .. sid .. "a", 4201, "Strip Boar" }, { "Creature-0-1-" .. sid .. "b", 4202, "Strip Wolf" } } } end
  local function revise(sid, dur, o)
    makeSession(sid, "Strip Boar", dur, o)
    fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, sid); advance(1.5); settle()
  end
  local function revOf(key) for _, s in ipairs(C().fightSummary) do if s.key == key then return s.rev end end end
  slash("fights read"); settle()
  advance(2); fightOnce(1100, "Strip Boar", 9, boar(1100)); settle()
  local pre = G()
  slash("baseline reset")
  check("strip: a counted fight sets the table; a reset takes it away", type(pre) == "table" and pre.counted == true and G() == nil)
  local keys = {}
  for i, d in ipairs({ 10, 20, 30 }) do advance(2); fightOnce(1100 + i, "Strip Boar", d, boar(1100 + i)); settle(); keys[i] = lastSummary().key end
  local g = G()
  check("strip: after a counted new fight, its key, rev, enemy, level and triples; usual is nil under 3 earlier fights",
    type(g) == "table" and g.fight == keys[3] and g.rev == 1 and g.counted == true and g.id == 4201 and g.level == LV
    and g.name == "Strip Boar" and tri(g.dur) == "30,nil,2" and tri(g.dps) == "20,nil,2" and tri(g.taken) == "40,nil,2"
    and tri(g.died) == "false,nil,2")
  advance(2); fightOnce(1104, "Strip Boar", 12, boar(1104)); settle()
  local k4 = lastSummary().key
  g = G()
  check("strip: the fourth fight against the medians of the three before it; died counts the deaths",
    type(g) == "table" and g.fight == k4 and g.rev == 1 and g.counted == true
    and tri(g.dur) == "12,20,3" and tri(g.dps) == "50,30,3" and tri(g.taken) == "40,40,3" and tri(g.died) == "false,0,3")
  local sent = G()
  advance(2); fightOnce(1105, "Strip Pair", 12, pair(1105)); settle()
  check("strip: a new fight that does not count leaves the object as it was", sent ~= nil and G() == sent)
  revise(1103, 33, boar(1103))
  check("strip: a revision of another fight than the one last sent leaves the object as it was", revOf(keys[3]) == 2 and sent ~= nil and G() == sent)
  revise(1104, 15, boar(1104))
  g = G()
  check("strip: a counted revision of the fight last sent: sent again with its rev and numbers",
    revOf(k4) == 2 and type(g) == "table" and g.fight == k4 and g.rev == 2 and g.counted == true and tri(g.dur) == "15,20,3"
    and tri(g.dps) == "40,30,3")
  -- The read of EnemyDamageTaken keeps failing: after 3 tries the record is stored with that
  -- type failed (section 16b), and the fight does not count.
  throwType = 10
  makeSession(1104, "Strip Boar", 16, boar(1104))
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 2, 1104); advance(20); settle()
  throwType = nil
  g = G()
  check("strip: a revision that no longer counts (a failed enemy read): fight, rev and counted false, nothing else",
    revOf(k4) == 3 and type(g) == "table" and g.fight == k4 and g.rev == 3 and g.counted == false
    and g.id == nil and g.dur == nil and g.died == nil)
  revise(1104, 17, boar(1104))
  g = G()
  check("strip: after counted false, a revision that counts again is sent with its numbers",
    revOf(k4) == 4 and type(g) == "table" and g.fight == k4 and g.rev == 4 and g.counted == true and tri(g.dur) == "17,20,3")
  revise(1104, 17, pair(1104))
  g = G()
  check("strip: a revision with a second enemy: counted false again",
    revOf(k4) == 5 and type(g) == "table" and g.fight == k4 and g.rev == 5 and g.counted == false and g.dur == nil)
  advance(2); fightOnce(1106, "Strip Boar", 12, boar(1106)); settle()
  local k6 = lastSummary().key
  advance(2); fightOnce(1107, "Strip Boar", 12, boar(1107)); settle()
  local k7 = lastSummary().key
  check("strip: two fights with the same numbers are two objects: the fight's key tells them apart",
    k6 ~= k7 and (G() or {}).fight == k7 and (G() or {}).counted == true)
  pre = G()
  slash("baseline reset")
  check("strip: /hello baseline reset clears the object", type(pre) == "table" and pre.fight == k7 and G() == nil)
  revise(1107, 14, boar(1107))
  check("strip: ...and a revision of the fight sent before the reset does not bring it back",
    type(pre) == "table" and pre.fight == k7 and revOf(k7) == 2 and G() == nil)
  for sid = 1100, 1107 do sessions[sid] = nil end
end

realprint("== 16l. saved data: a value the client cannot give is not written as a number")
do
  local function bagsNow() fire("BAG_UPDATE_DELAYED"); advance(11) end
  local function first() local b = C().snapshot.bags return b and b[1] end
  local saved = bagItems[0][1]
  bagItems[0][1] = { id = 159, count = 5, link = "|Hitem:159|h[Refreshing Spring Water]|h" }
  bagsNow()
  local at = C().snapshot.freshness.bags.observedAt
  check("a read bag: the item and its count, fresh", first() and first().count == 5 and C().snapshot.freshness.bags.status == "ok")
  advance(2)
  -- A real secret is a number, which a type check lets through: the check is that the guard
  -- was asked about the count, and that nothing was written.
  local realIsSecret, asked = ns.IsSecret, 0
  ns.IsSecret = function(v) if getmetatable(v) == SECRET_MT then asked = asked + 1 end return realIsSecret(v) end
  bagItems[0][1].count = S()
  bagsNow()
  ns.IsSecret = realIsSecret
  check("a count the client keeps secret: not written as 1; the last read stays, stale, with its time",
    first() and first().count == 5 and C().snapshot.freshness.bags.status == "stale" and C().snapshot.freshness.bags.observedAt == at,
    first() and (tostring(first().count) .. " " .. C().snapshot.freshness.bags.status))
  check("...and the guard was asked about it", asked >= 1, asked)
  bagItems[0][1].count = 7
  local realSlots = C_Container.GetContainerNumSlots
  C_Container.GetContainerNumSlots = function(b) if b == 1 then error("not now") end return realSlots(b) end
  bagsNow()
  check("a bag whose size cannot be read: not a bag of no slots; the last read stays, stale",
    first() and first().count == 5 and C().snapshot.freshness.bags.status == "stale")
  C_Container.GetContainerNumSlots = realSlots
  bagsNow()
  check("readable again: the new count, fresh", first() and first().count == 7 and C().snapshot.freshness.bags.status == "ok")
  bagItems[0][1] = saved
  bagsNow()
  -- the timeline
  local tl = C().timeline
  local function noZeroAfter(n0)
    for i = n0 + 1, #tl do if tl[i].xp == 0 or tl[i].level == 0 or tl[i].money == 0 then return false end end
    return true
  end
  local n0, xp = #tl, P.xp
  P.xp = S()
  ns.TimelineTick(true)
  check("XP the client keeps secret: the timeline tick is skipped, not written as 0", #tl == n0 and noZeroAfter(n0), #tl - n0)
  P.xp = nil
  ns.TimelineTick(true)
  check("...and XP it does not give", #tl == n0, #tl - n0)
  P.xp = xp
  local realLevel = UnitLevel
  UnitLevel = function(u) if u == "player" then return S() end return realLevel(u) end
  ns.TimelineTick(true)
  check("a level the client keeps secret: the tick is skipped, not written as level 0", #tl == n0 and noZeroAfter(n0), #tl - n0)
  UnitLevel = realLevel
  ns.TimelineTick(true)
  check("all readable: the tick is written", #tl == n0 + 1 and tl[#tl].xp == P.xp and tl[#tl].level ~= 0, #tl - n0)
end

realprint("== 16m. saved data: a skill line the client cannot give in full is not written with a maximum of 0")
do
  local rows = { { name = "Herbalism", rank = 40, maxRank = 75, skillID = 182 }, { name = "Fishing", rank = 76, maxRank = 150, skillID = 356 } }
  local count = 2
  local fail = {}
  C_SkillInfo = {
    GetNumSkillLines = function() if fail.count then error("not now") end return count end,
    GetSkillLineInfo = function(i) if fail.line == i then error("not now") end
      local r = rows[i] if not r then return nil end
      local copy = {} for k, v in pairs(r) do copy[k] = v end return copy end,
  }
  local function skill(name) for _, s in ipairs(C().snapshot.skills or {}) do if s.name == name then return s end end end
  local function fresh() return C().snapshot.freshness.professions end
  slash("snap")
  check("readable skill lines: each with its rank and maximum, fresh", skill("Herbalism") and skill("Herbalism").max == 75 and fresh().status == "ok")
  local at = fresh().observedAt
  advance(2)
  rows[1].maxRank = nil
  slash("snap")
  check("a line with no maximum: not written as 0; the last read stays, stale, with its time",
    skill("Herbalism") and skill("Herbalism").max == 75 and fresh().status == "stale" and fresh().observedAt == at,
    skill("Herbalism") and (tostring(skill("Herbalism").max) .. " " .. fresh().status))
  rows[1].maxRank = 75
  local realIsSecret, asked = ns.IsSecret, 0
  ns.IsSecret = function(v) if getmetatable(v) == SECRET_MT then asked = asked + 1 end return realIsSecret(v) end
  rows[1].rank = S()
  slash("snap")
  ns.IsSecret = realIsSecret
  check("a rank the client keeps secret: the last read stays, stale; the guard was asked about it",
    skill("Herbalism") and skill("Herbalism").rank == 40 and fresh().status == "stale" and asked >= 1, asked)
  rows[1].rank = 40
  fail.count = true
  slash("snap")
  check("a count of lines the client fails to give: not an empty list; the last read stays, stale",
    skill("Herbalism") ~= nil and fresh().status == "stale")
  fail.count, fail.line = nil, 2
  slash("snap")
  check("a line the client fails to give: not a list without it; the last read stays, stale", skill("Fishing") ~= nil and fresh().status == "stale")
  fail.line = nil
  slash("snap")
  check("readable again: fresh", fresh().status == "ok")
  -- a skill change while a line cannot be read keeps the list and the ranks it knew
  local ev = C().events
  local function ups() local n = 0 for _, e in ipairs(ev) do if e.kind == "skill_up" then n = n + 1 end end return n end
  rows[2].maxRank = nil
  fire("SKILL_LINES_CHANGED"); advance(3)
  check("a skill change that cannot be read in full: the list is kept, stale, not emptied",
    skill("Fishing") ~= nil and skill("Fishing").max == 150 and fresh().status == "stale")
  rows[2].maxRank, rows[1].rank = 150, 41
  local u0 = ups()
  advance(3); fire("SKILL_LINES_CHANGED"); advance(3)
  check("...and the next readable change still finds the skill-up from the rank it knew", ups() == u0 + 1 and ev[#ev].skill == "Herbalism" and ev[#ev].from == 40,
    ups() - u0)
  C_SkillInfo = nil
end

realprint("== 16n. saved data: a value the client withholds never replaces a good one with status ok")
do
  local function sn() return C().snapshot end
  local function fr(name) return sn().freshness[name] end
  local function kept(name, at) return fr(name).status == "stale" and fr(name).observedAt == at end

  -- the character sheet
  local realStat, crit = UnitStat, 12.5
  GetCritChance = function() return crit end
  UnitAttackPower = function() return 100, 20, 0 end
  -- The time of a good read of the section, 2 s ago: each path below starts from a fresh section, so it cannot pass on the
  -- `stale` that the path before it left (review of #859). -1 when the section is not fresh.
  local function fresh(name)
    slash("snap")
    advance(2)
    return fr(name).status == "ok" and fr(name).observedAt or -1
  end
  local at = fresh("stats")
  check("stats: read, fresh; a getter this client does not have is only absent", sn().stats.str == 10 and sn().stats.crit == 12.5
    and sn().stats.ap == 120 and sn().stats.dodge == nil and fr("stats").status == "ok")
  UnitStat = function() return 11, S() end
  slash("snap")
  check("stats: a stat the client keeps secret: the last read stays, stale, with its time (snapshot)", sn().stats.str == 10 and kept("stats", at))
  UnitStat = realStat
  at = fresh("stats")
  UnitStat = function() return 11, S() end
  ns.RefreshLiveFields()
  check("...and at the periodic refresh, which still takes the money", sn().stats.str == 10 and kept("stats", at) and fr("gold").observedAt > at)
  UnitStat = realStat
  at = fresh("stats")
  crit = nil
  ns.RefreshLiveFields()
  check("stats: a chance it no longer gives: the last read stays, stale", sn().stats.crit == 12.5 and kept("stats", at))
  crit = 12.5
  at = fresh("stats")
  UnitAttackPower = function() return 100, S(), 0 end
  ns.RefreshLiveFields()
  check("stats: a secret buff: no attack power without it", sn().stats.ap == 120 and kept("stats", at))
  UnitAttackPower, GetCritChance = nil, nil
  ns.RefreshLiveFields()
  check("stats: getters that are gone do not keep the section stale", fr("stats").status == "ok" and sn().stats.crit == nil)

  -- money, xp, level
  local money, xp, xpMax, lvl = P.money, P.xp, P.xpMax, P.level
  at = fresh("gold")
  P.money = S()
  slash("snap")
  check("money withheld: kept, stale; the level section is fresh", sn().money == money and kept("gold", at) and fr("level").status == "ok")
  P.money = money
  at = fresh("gold")
  P.money = S()
  ns.RefreshLiveFields()
  check("...and at the refresh", sn().money == money and kept("gold", at) and fr("level").observedAt > at)
  P.money = money
  at = fresh("gold")
  P.money = S()
  ns.PatchMoney()
  check("...and at a change of the money", sn().money == money and kept("gold", at))
  P.money = money
  at = fresh("level")
  P.xp = nil
  slash("snap")
  check("xp withheld: level, xp and its maximum kept, stale; the money is fresh", sn().xp == xp and sn().level == lvl and kept("level", at) and fr("gold").status == "ok")
  P.xp = xp
  at = fresh("level")
  P.xp = nil
  ns.RefreshLiveFields()
  check("...and at the refresh", sn().xp == xp and kept("level", at))
  P.xp = xp
  at = fresh("level")
  P.level = S()
  slash("snap")
  check("a level withheld: kept, stale", sn().level == lvl and kept("level", at))
  P.level = lvl

  -- at the level cap xp and its maximum are 0: only a money of 0 beside them is the log-out wipe
  P.xp, P.xpMax, P.capped = 0, 0, true
  at = fresh("gold")
  P.money = S()
  ns.RefreshLiveFields()
  check("at the level cap, money withheld: the refresh still takes the rest", at > 0 and sn().money == money and kept("gold", at)
    and fr("level").observedAt > at and fr("stats").observedAt > at and fr("zone").observedAt > at)
  P.money = money
  at = fresh("gold")
  P.money = S()
  slash("snap")
  check("...and so does a full snapshot", at > 0 and sn().money == money and kept("gold", at) and fr("level").observedAt > at)
  P.money = money
  at = fresh("gold")
  P.money = 0
  ns.RefreshLiveFields()
  slash("snap")
  check("...and the all-zero log-out wipe is refused on both", at > 0 and sn().money == money and fr("gold").observedAt == at
    and fr("level").observedAt == at and fr("zone").observedAt == at)
  P.xp, P.xpMax, P.capped, P.money = xp, xpMax, false, money

  -- a section never read has no time and is not stale, however often it is asked
  local whole = sn()
  local function never(name, withhold, give)
    C().snapshot = nil
    withhold()
    local good = true
    local function look() good = good and fr(name).status == "unavailable" and fr(name).observedAt == nil end
    slash("snap") look()
    advance(2)
    slash("snap") look()
    ns.RefreshLiveFields() look()
    ns.PatchMoney() look()
    give()
    slash("snap")
    check(name .. " never read: unavailable, with no time, at each snapshot and refresh; then the first read is ok",
      good and fr(name).status == "ok" and fr(name).observedAt ~= nil)
  end
  never("gold", function() P.money = S() end, function() P.money = money end)
  never("level", function() P.xp = S() end, function() P.xp = xp end)
  C().snapshot = whole
  local realRest = GetXPExhaustion
  GetXPExhaustion = function() return nil end
  slash("snap")
  check("no rested xp is an answer: fresh", fr("level").status == "ok" and sn().rested == nil)
  GetXPExhaustion = realRest

  -- gear
  at = fresh("gear")
  local gear, bow, realLink = C().contextIds.gear, equipped[16], GetInventoryItemLink
  GetInventoryItemLink = function() return nil end
  slash("snap")
  check("gear: no slot readable: kept, stale, and the context id does not move", sn().equipped.mainhand == bow and kept("gear", at) and C().contextIds.gear == gear)
  GetInventoryItemLink = realLink
  at = fresh("gear")
  GetInventoryItemLink = function() return nil end
  ns.PatchEquipped()
  check("...and at an equipment change", sn().equipped.mainhand == bow and kept("gear", at))
  GetInventoryItemLink = realLink
  slash("snap")

  -- talents
  local rank, no = 3, {}
  local function given(name, v) if no[name] then return nil end return v end
  C_SpecializationInfo = { GetActiveSpecGroup = function() return 1 end, GetCombatConfigIDForSpecGroup = function() return given("config", 77) end }
  C_Traits = {
    GetConfigInfo = function() return { type = 4, name = "Combat", treeIDs = { 900 } } end,
    GetGroupDisplayInfoByTreeID = function() return { { groupID = 11, displayName = "Beast Mastery", orderIndex = 1 } } end,
    GetGroupCurrencyInfo = function() return given("groups", rank > 0 and { { traitNodeGroupID = 11, currencyInfos = { { spent = rank } } } } or {}) end,
    GetTreeCurrencyInfo = function() return given("tree", { { spent = rank, quantity = 5 - rank } }) end,
    GetTreeNodes = function() if no.anyNode then return {} end return given("nodes", { 501, 502 }) end,
    GetNodeInfo = function(_, id)
      if id == 502 then return { activeRank = not no.rank and 0 or nil, maxRanks = 5, groupIDs = { 11 } } end
      return given("node", { activeRank = no.wholeRank and rank - 1 or rank, maxRanks = 5, groupIDs = { 11 } })
    end,
  }
  at = fresh("talents")
  local tid = C().contextIds.talents
  check("talents: read, fresh", #sn().talents.nodes == 1 and sn().talents.tabs[1].points == 3 and fr("talents").status == "ok")
  -- anyNode: the tree gives an empty list; rank: a node with no rank field; wholeRank: ranks that do not add up to the points
  for _, name in ipairs({ "config", "nodes", "node", "tree", "anyNode", "rank", "wholeRank" }) do
    local function same() return #sn().talents.nodes == 1 and sn().talents.nodes[1].r == 3 and sn().talents.spent == 3
      and kept("talents", at) and C().contextIds.talents == tid end
    no = { [name] = true }
    slash("snap")
    local full = same()
    no = {}
    at = fresh("talents")
    no = { [name] = true }
    ns.PatchTalents()
    check("talents: no " .. name .. ": kept, stale, the context id does not move, on both paths", full and same())
    no = {}
    at = fresh("talents")
  end
  no = { groups = true }
  slash("snap")
  check("talents: points of the tabs not read: absent, never 0", sn().talents.tabs[1].points == nil and sn().talents.spent == 3)
  no, rank = {}, 0
  slash("snap")
  check("talents: a real respec to no nodes is taken", #sn().talents.nodes == 0 and sn().talents.tabs[1].points == 0
    and fr("talents").status == "ok" and C().contextIds.talents ~= tid)
  C_Traits, C_SpecializationInfo = nil, nil

  -- reputation
  local count, rows = 3, { { name = "Alliance", isHeader = true }, { name = "Darnassus", reaction = 5, currentStanding = 3100, currentReactionThreshold = 3000, nextReactionThreshold = 9000 },
    { name = "Ironforge", reaction = 5, currentStanding = 3200, currentReactionThreshold = 3000, nextReactionThreshold = 9000 } }
  C_Reputation = { GetNumFactions = function() return count end, GetFactionDataByIndex = function(i) return rows[i] end }
  slash("snap")
  check("reputation: read, fresh", #sn().reputations == 2 and fr("reputation").status == "ok")
  at = fr("reputation").observedAt
  advance(2)
  local iron = rows[3]
  local function repKept(what) slash("snap") check("reputation: " .. what .. ": kept, stale", #sn().reputations == 2 and sn().reputations[2].value == 3200 and kept("reputation", at)) end
  count = nil repKept("no count")
  count = 0 repKept("a count of 0")
  count = 3 rows[3] = nil repKept("a row not given")
  rows[3] = { name = "Ironforge", reaction = 5, currentStanding = S() } repKept("a secret standing")
  rows[3] = { reaction = 5, currentStanding = 3300, currentReactionThreshold = 3000, nextReactionThreshold = 9000 } repKept("a row with no name")
  rows[3] = { name = "Ironforge", reaction = 5, currentReactionThreshold = 3000, nextReactionThreshold = 9000 } repKept("a row with no standing")
  rows[3] = iron
  count = 1 repKept("headers only")
  rows[1].isCollapsed = true repKept("every header closed by the player")
  count = 2 slash("snap")
  check("reputation: one header open again: read, fresh", #sn().reputations == 1 and fr("reputation").status == "ok")
  C_Reputation = nil
  local old = { { "Alliance", nil, nil, nil, nil, nil, nil, nil, true }, { "Darnassus", nil, 5, 3000, 9000, 3100, nil, nil, false } }
  local realNum, realInfo = GetNumFactions, GetFactionInfo
  GetNumFactions, GetFactionInfo = function() return count end, function(i) return unpack(old[i], 1, 9) end
  at = fresh("reputation")
  check("reputation, the older call: read, fresh", #sn().reputations == 1 and sn().reputations[1].value == 3100 and at > 0)
  count = 1 slash("snap")
  local headers = #sn().reputations == 1 and kept("reputation", at)
  count, old[2][6] = 2, nil slash("snap")
  check("...and headers only, or a row with no standing: kept, stale", headers and #sn().reputations == 1 and sn().reputations[1].value == 3100 and kept("reputation", at))
  GetNumFactions, GetFactionInfo = realNum, realInfo
  C_Reputation = nil
  slash("snap")

  -- skills: a count of 0
  local n = 1
  C_SkillInfo = { GetNumSkillLines = function() return n end, GetSkillLineInfo = function() return { name = "Fishing", rank = 80, maxRank = 150 } end }
  slash("snap")
  at = fr("professions").observedAt
  advance(2)
  n = 0
  slash("snap")
  check("skills: a count of 0: the last read stays, stale", sn().skills[1] and sn().skills[1].rank == 80 and kept("professions", at))
  C_SkillInfo = nil
end

realprint("== 16o. quests: an empty read keeps the last log; a failed quest is failed")
do
  local real, realAb = questLog, C().snapshot.quests.abandoned
  local function q() return C().snapshot.quests end
  questLog = {}
  for i = 1, 20 do questLog[i] = { title = "Live " .. i, level = 9, isHeader = false, questID = 5000 + i, objectives = {} } end
  ns.PatchQuests()
  q().abandoned = {}
  for i = 1, 31 do q().abandoned[i] = { id = 6000 + i, title = "Old " .. i, observedAt = 1794000000 } end
  local live = questLog
  local function status() return C().snapshot.freshness.quests.status end
  local function whole() return #q().abandoned == 31 and q().abandoned[1].id == 6001 and #q().log == 20 and status() == "ok" end
  questLog = {}
  ns.PatchQuests()
  local held = #q().log == 20 and #q().abandoned == 31 and status() == "stale"
  ns.PatchQuests()
  check("the log reads empty: the last log stays, stale, also at a second read in the same frame", held
    and #q().log == 20 and #q().abandoned == 31 and status() == "stale", #q().log)
  questLog = live
  ns.PatchQuests()
  check("the next read: all 31 abandoned quests are still there, none of the live ones", whole(), #q().abandoned)
  questLog = {}
  slash("snap")
  check("...and on a full snapshot", #q().log == 20 and #q().abandoned == 31 and status() == "stale")
  -- a log that reads empty twice while it loads: the second read is taken, and the cap waits for a log with a quest
  advance(2)
  ns.PatchQuests()
  check("a later empty read is taken: the log is empty, and no abandoned entry is dropped for it", #q().log == 0 and status() == "ok"
    and #q().abandoned == 51 and q().abandoned[1].id == 6001, #q().abandoned)
  questLog = live
  ns.PatchQuests()
  check("...so a log that was only slow to load gets its quests back and loses no entry", whole(), #q().abandoned)
  -- quests counted but not given is no empty log, however often it is read
  local realInfo, realTitle, realCount, realOldCount = C_QuestLog.GetInfo, GetQuestLogTitle, C_QuestLog.GetNumQuestLogEntries, GetNumQuestLogEntries
  local function unreadable(what)
    ns.PatchQuests()
    advance(15)
    slash("snap")
    check(what .. ": the last log stays, stale, at each read", #q().log == 20 and #q().abandoned == 31 and status() == "stale", #q().abandoned)
    C_QuestLog.GetInfo, GetQuestLogTitle = realInfo, realTitle
    C_QuestLog.GetNumQuestLogEntries, GetNumQuestLogEntries = realCount, realOldCount
    ns.PatchQuests()
    check("...and the quests that come back are taken", whole(), #q().abandoned)
  end
  C_QuestLog.GetInfo, GetQuestLogTitle = function() end, function() end
  unreadable("a count of 20 and no row")
  C_QuestLog.GetNumQuestLogEntries, GetNumQuestLogEntries = function() end, function() end
  unreadable("no count")
  questLog = {}
  ns.PatchQuests()
  held = status() == "stale"
  advance(15)
  check("an empty log is read again with no event: it does not stay stale", held and #q().log == 0 and status() == "ok")
  questLog = { { title = "New", level = 9, isHeader = false, questID = 5100, objectives = {} } }
  ns.PatchQuests()
  check("...and the next quest taken puts the cap of 40 back, the newest kept", #q().abandoned == 40 and q().abandoned[1].id == 6012, #q().abandoned)

  -- the last two handed in before the log is read: one by its event, one by the client's history
  for _, path in ipairs({ ns.PatchQuests, function() slash("snap") end }) do
    questLog = { live[2], live[3] }
    ns.PatchQuests()
    questLog = {}
    fire("QUEST_TURNED_IN", 5002, 0, 0)
    completedQuests[#completedQuests + 1] = 5003
    path()
    local last = q().abandoned[#q().abandoned].id
    check("both hand-ins confirmed: the empty log is taken at once, none is called abandoned", #q().log == 0 and status() == "ok"
      and last ~= 5002 and last ~= 5003)
    completedQuests[#completedQuests] = nil
  end
  questLog = { live[1] }
  ns.PatchQuests()
  questLog = {}
  ns.PatchQuests()
  check("one quest left and the log is empty: that is an answer", #q().log == 0 and q().abandoned[#q().abandoned].id == 5001)

  questLog = { { title = "Escort", level = 9, isHeader = false, questID = 7001, isComplete = nil,
    objectives = { { text = "Escort: 0/1", type = "event", finished = false, numFulfilled = 0, numRequired = 1 } } } }
  local answer, asked = true, 0
  local function isFailed(id) asked = asked + 1 return id == 7001 and answer end
  C_QuestLog.IsFailed = isFailed
  ns.PatchQuests()
  check("a quest the client calls failed is failed", q().log[1].state == "failed", q().log[1].state)
  answer, asked = S(), 0
  ns.PatchQuests()
  check("a secret answer is asked for, and is no failure", asked > 0 and q().log[1].state == "accepted" and status() == "ok", asked)
  answer = true
  ns.PatchQuests()
  local was = q().log[1].state
  C_QuestLog.IsFailed = nil
  ns.PatchQuests()
  check("...nor is a client without the call, after one that said failed", was == "failed" and q().log[1].state == "accepted" and status() == "ok", was)
  questLog, q().abandoned = real, realAb
  ns.PatchQuests()
end

realprint("== 16p. profession loot is the player's own")
do
  C_SkillInfo = { GetNumSkillLines = function() return 1 end, GetSkillLineInfo = function() return { name = "Fishing", rank = 80, maxRank = 150 } end }
  slash("snap")
  local oldSpellName = C_Spell.GetSpellName
  C_Spell.GetSpellName = function(id) return id == 7620 and "Fishing" or oldSpellName(id) end
  local ev = C().events
  local function item(name) return "|cffffffff|Hitem:1::::::::1::::|h[" .. name .. "]|h|r" end
  local function loot(...)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 7620)
    local n = #ev
    for i = 1, select("#", ...) do fire("CHAT_MSG_LOOT", (select(i, ...))) end
    return #ev - n, ev[#ev].item
  end
  local n, what = loot("Bob receives loot: " .. item("Sword") .. ".", "You receive loot: " .. item("Trout") .. "x2.")
  check("another player's loot is not mine, and does not take the place of my own line", n == 1 and what:find("Trout", 1, true) ~= nil, what)
  local realSelf, realMany, realMade = LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE, LOOT_ITEM_CREATED_SELF
  LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "Ihr erhaltet (Beute): %1$s.", nil
  n, what = loot("Bob erh\195\164lt Beute: " .. item("Schwert") .. ".", "Ihr erhaltet (Beute): " .. item("Forelle") .. ".")
  check("by the client's own text, in its language", n == 1 and what:find("Forelle", 1, true) ~= nil, what)
  -- a text that starts with the item: another player's line has a name before it, or more after it
  LOOT_ITEM_SELF = "%1$sを手に入れました。"
  n, what = loot("Bobは" .. item("Sword") .. "を手に入れました。", item("Trout") .. "を手に入れました。")
  check("a text that starts with the item: another player's line before it is not mine", n == 1 and what == item("Trout"), what)
  LOOT_ITEM_SELF = "%s: erhalten"
  n, what = loot(item("Sword") .. ": erhalten von Bob", item("Trout") .. ": erhalten")
  check("...nor is a line that goes on after my text", n == 1 and what == item("Trout"), what)
  LOOT_ITEM_SELF = realSelf
  local named = "|cnIQ1:|Hitem:6291::::::::30:1485:::::::::|h[Raw Brilliant Smallfish]|h|r"
  n, what = loot("You receive loot: something.", "You receive loot: " .. named .. ".")
  check("a line with no item link does not count; the link with a named colour does, whole", n == 1 and what == named, what)
  LOOT_ITEM_SELF, LOOT_ITEM_CREATED_SELF = nil, nil
  check("a client without those texts: nobody's loot is called mine", (loot("You receive loot: " .. item("Trout") .. ".")) == 0)
  LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE, LOOT_ITEM_CREATED_SELF = realSelf, realMany, realMade
  C_Spell.GetSpellName, C_SkillInfo = oldSpellName, nil
end

realprint("== 16q. /hello snap says when nothing was saved")
do
  slash("snap")
  check("a snapshot that is saved says so", printed[#printed]:find("snapshot saved", 1, true) ~= nil)
  local xp, xpMax, money, old = P.xp, P.xpMax, P.money, C().snapshot
  P.xp, P.xpMax, P.money = 0, 0, 0
  slash("snap")
  check("a refused read: not called saved, and the old one stays", C().snapshot == old
    and printed[#printed]:find("snapshot saved", 1, true) == nil and printed[#printed]:find("not saved", 1, true) ~= nil, printed[#printed])
  P.xp, P.xpMax, P.money = xp, xpMax, money
end
]==]

local chunk = assert(loadstring(src:sub(1, at - 1) .. more .. src:sub(at), "=fights_harness_v4+more"))
chunk(...)
