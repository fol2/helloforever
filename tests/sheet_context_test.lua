-- The sheet and the auras a fight was pulled with (#489 step 3, docs/plans/489.md, docs/SCHEMA.md "Fight context"):
-- HelloForever's context blobs of kind `sheet` and `auras`, and the ids and read times on each fight record.
-- Run: lua5.1 tests/sheet_context_test.lua (from the repository root).
--
-- The doubles here give what warcraft.wiki.gg says the getters give; they prove nothing about the client (plan/01, the
-- live check). In combat the aura getter raises, as the client's does (docs/SECRETS.md). A secret value is a number of
-- its own that only `issecretvalue` tells: a guard left out puts 987654 into the saved text.
package.path = "./tests/?.lua;" .. package.path
local ML = require("mocklib")
local results, failed = 0, 0
local function check(name, cond, got)
  results = results + 1
  if not cond then failed = failed + 1 end
  print((cond and "PASS " or "FAIL ") .. name .. (not cond and got ~= nil and ("\n  got: " .. tostring(got)) or ""))
end
local function part(name, fn)   -- a part that raises fails, and the next part still runs
  local ok, err = pcall(fn)
  if not ok then check(name .. " (raised: " .. tostring(err) .. ")", false) end
end

-- ---------------- the client ----------------
local clock, timers = 1794211200.0, {}
time = function() return math.floor(clock) end
GetTime = function() return clock end
date = function(fmt, t) return os.date("!" .. fmt, t or time()) end
C_Timer = {
  After = function(sec, fn) timers[#timers + 1] = { at = clock + sec, fn = fn } end,
  NewTicker = function() return { Cancel = function() end } end,
}
local function advance(sec)
  local stop = clock + sec
  while true do
    local nextI
    for i, t in ipairs(timers) do
      if t.at <= stop and (not nextI or t.at < timers[nextI].at) then nextI = i end
    end
    if not nextI then break end
    local t = table.remove(timers, nextI)
    if t.at > clock then clock = t.at end
    t.fn()
  end
  clock = stop
end
local function widget()
  local w = { scripts = {} }
  function w:SetScript(k, fn) self.scripts[k] = fn end
  function w:GetEffectiveScale() return 1 end
  function w:CreateTexture() return widget() end
  for _, m in ipairs({ "RegisterEvent", "UnregisterEvent", "SetFrameStrata", "SetFrameLevel", "ClearAllPoints", "SetSize",
    "SetPoint", "SetColorTexture", "Show", "Hide" }) do w[m] = function() end end
  return w
end
CreateFrame = widget
UIParent, SlashCmdList = widget(), {}
GetPhysicalScreenSize = function() return 2560, 1440 end
GetBuildInfo = function() return "1.60.1", "70862", "Nov 3 2026", 16001 end
C_AddOns = { GetAddOnMetadata = function() return nil end }
local SECRET, asked = 987654, 0
issecretvalue = function(v) if v == SECRET then asked = asked + 1 return true end return false end

local inCombat, petOut, getterCalls = false, true, 0
InCombatLockdown = function() return inCombat end
UnitName = function(u) return u == "pet" and "Wolf" or "FakeHunter" end
GetRealmName = function() return "TestRealm" end
UnitGUID = function(u) return u == "player" and "Player-1-0ABCDEF" or nil end
UnitExists = function(u) return u == "player" or (u == "pet" and petOut) end
HasPetUI = function() return petOut, petOut end
UnitLevel = function() return 40 end
UnitXP, UnitXPMax, GetMoney = function() return 10 end, function() return 100 end, function() return 5 end
UnitHealth, UnitHealthMax = function() return 70 end, function() return 100 end
UnitPower, UnitPowerMax = UnitHealth, UnitHealthMax
GetInventoryItemLink = function(_, slot) return slot == 16 and "|Hitem:2504|h[Worn Shortbow]|h" or nil end

local AP, CHANCE = {}, {}
local function getter(fn) return function(...) getterCalls = getterCalls + 1 return fn(...) end end
UnitStat = getter(function(u, i) return 10 * i, 10 * i + 2.4, u == "pet" and 2 or 3, 0 end)
UnitAttackPower = getter(function(u) return AP[u][1], AP[u][2], AP[u][3] end)
UnitRangedAttackPower = getter(function() return 400, 30, 0 end)
UnitArmor = getter(function(u) return u == "pet" and 1200 or 900, u == "pet" and 1300 or 1000, 1, 2, 3 end)
for _, name in ipairs({ "GetCritChance", "GetRangedCritChance", "GetHitModifier", "GetDodgeChance", "GetParryChance",
  "GetBlockChance" }) do _G[name] = getter(function() return CHANCE[name] end) end

local AURAS   -- unit -> filter -> the client's list
local function aura(id, stacks, source, points, expires)
  return { spellId = id, name = "Aura " .. id, applications = stacks, sourceUnit = source, points = points,
    duration = 1800, expirationTime = expires or clock + 1800 }
end
C_UnitAuras = { GetAuraDataByIndex = getter(function(unit, i, filter)
  if inCombat then error("Auras cannot be accessed when secret while tainted", 0) end
  return AURAS[unit] and AURAS[unit][filter] and AURAS[unit][filter][i] or nil
end) }
local function reset()
  AP.player, AP.pet = { 300, 40, -5.4 }, { 150, 20, 0 }
  CHANCE.GetCritChance, CHANCE.GetRangedCritChance, CHANCE.GetHitModifier = 12.5, 14.21, 3
  CHANCE.GetDodgeChance, CHANCE.GetParryChance, CHANCE.GetBlockChance = 5.12, 0, 0
  AURAS = { player = { HELPFUL = { aura(13165, 0, "player", { 55 }) }, HARMFUL = {} }, pet = { HELPFUL = {}, HARMFUL = {} } }
  inCombat, petOut, asked = false, true, 0
end
reset()

C_EncodingUtil = {
  SerializeJSON = function(v) return ML.json(v) end, DeserializeJSON = function(s) return ML.unjson(s) end,
  CompressString = function(s) return ML.deflateStored(s) end, DecompressString = function(z) return ML.inflateStored(z) end,
  EncodeBase64 = function(s) return ML.b64enc(s) end, DecodeBase64 = function(s) return ML.b64dec(s) end,
}
local meter = {}   -- the meter's sessions: sid -> { name, dur, total }
C_DamageMeter = {
  IsDamageMeterAvailable = function() return true, "" end,
  GetAvailableCombatSessions = function()
    local out = {}
    for sid, s in pairs(meter) do out[#out + 1] = { sessionID = sid, name = s.name, durationSeconds = s.dur } end
    table.sort(out, function(a, b) return a.sessionID < b.sessionID end)
    return out
  end,
  GetCombatSessionFromID = function(sid)
    local s = meter[sid]
    return { totalAmount = s.total, maxAmount = s.total, durationSeconds = s.dur, combatSources = {
      { sourceGUID = "Player-1-0ABCDEF", name = "FakeHunter", totalAmount = s.total, isLocalPlayer = true, deathRecapID = 0 } } }
  end,
  GetCombatSessionSourceFromID = function(sid) return { combatSpells = {}, totalAmount = meter[sid].total, maxAmount = 1 } end,
}

-- ---------------- the addon ----------------
local FILES = {}   -- the TOC's files, but the ones that draw or take a command
for line in io.lines("HelloForever/HelloForever.toc") do
  local f = line:match("^(%w+%.lua)")
  if f and f ~= "UI.lua" and f ~= "Assistant.lua" and f ~= "Commands.lua" then FILES[#FILES + 1] = f end
end
local ns
local function fire(event, ...) ns.eventFrame.scripts.OnEvent(ns.eventFrame, event, ...) end
-- A load (a login, or a `/reload` when HelloForeverDB is there: what is only in memory is gone).
local function load(noWait)
  ns, timers = {}, {}
  for _, f in ipairs(FILES) do assert(loadfile("HelloForever/" .. f))("HelloForever", ns) end
  fire("ADDON_LOADED", "HelloForever")
  fire("PLAYER_LOGIN")
  fire("PLAYER_ENTERING_WORLD", true, false)
  if not noWait then advance(5) end
end
local function login() HelloForeverDB, meter = nil, {} reset() load() end
local function C() return (ns.Char()) end
local function blob(id) return id and C().contextBlobs[id] or nil end
local function blobs(kind)
  local n = 0
  for _, b in pairs(C().contextBlobs) do if b.kind == kind then n = n + 1 end end
  return n
end
local sid = 0
local function pull(total)
  inCombat = true
  fire("PLAYER_REGEN_DISABLED")
  fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
  sid = sid + 1
  meter[sid] = { name = "Boar " .. sid, dur = 5, total = total or 500 }
  fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, sid)
  return sid
end
local function leave() inCombat = false fire("PLAYER_REGEN_ENABLED") end
local function record(id)   -- the stored record of meter session `id`, its newest
  local rows = C().fightSummary
  for i = #rows, 1, -1 do
    if rows[i].name == meter[id].name then return (ns.FightsLoad(rows[i].key)) end
  end
end
local function fight(sec) local id = pull() advance(sec or 5) leave() advance(0.5) return record(id) end
local function context(sec) local r = fight(sec) return r and r.context or {}, r end
local function buff(unit, a) table.insert(AURAS[unit].HELPFUL, a) fire("UNIT_AURA", unit) end
local function unbuff(unit) table.remove(AURAS[unit].HELPFUL) fire("UNIT_AURA", unit) end

local SHEET = '{"secret":[],"player":{"stat":[[10,12,3,0],[20,22,3,0],[30,32,3,0],[40,42,3,0],[50,52,3,0]],'
  .. '"ap":[300,40,-5],"rap":[400,30,0],"crit":1250,"rcrit":1421,"hit":300,"dodge":512,"parry":0,"block":0,'
  .. '"armor":[900,1000]},"pet":{"level":40,"stat":[[10,12,2,0],[20,22,2,0],[30,32,2,0],[40,42,2,0],[50,52,2,0]],'
  .. '"ap":[150,20,0],"armor":[1200,1300]}}'

part("1. a fight names the sheet and the auras", function()
  login()
  advance(20)
  local c, r = context()
  local s, a = blob(c.sheet), blob(c.auras)
  check("a fight's context names a sheet blob: the text of object 34 without `at` and `ms`",
    s and s.kind == "sheet" and s.data == SHEET, s and s.data)
  check("the sheet's id is `s-` and the hash of that text", c.sheet == "s-" .. ns.Hash(SHEET), c.sheet)
  check("and an auras blob: spell id, stacks, source kind, points; no time; the pet's list",
    a and a.kind == "auras" and a.data == '{"secret":[],"player":[[13165,0,"player",[55]]],"pet":[]}', a and a.data)
  check("the auras' id is `a-` and the hash", a and c.auras == "a-" .. ns.Hash(a.data), c.auras)
  check("sheetAt and aurasAt are the read's Unix second, before the fight's start, its age 22 s",
    r and c.sheetAt and r.start - c.sheetAt == 22 and c.aurasAt == c.sheetAt,
    r and tostring(c.sheetAt) .. " " .. tostring(r.start))
  check("no flag on a clean read", c.sheet and c.pending == nil and c.sheetLate == nil and c.aurasLate == nil)
  check("gear, talents and pet stay as before", c.gear and c.talents and c.pet and c.approx == nil)
  local out = HelloForeverOutbox and HelloForeverOutbox[1]
  local sent = out and ML.unjson(ML.inflateStored(ML.b64dec(out.data:sub(4))))
  check("the record in the strip's outbox has the same ids", sent and c.sheet and sent.context.sheet == c.sheet
    and sent.context.aurasAt == c.aurasAt)
end)

part("2. equal content, one id; a changed buff, a new one", function()
  login()
  local a = context()
  advance(10)
  AURAS.player.HELPFUL[1] = aura(13165, 0, "player", { 55 }, clock + 900)   -- renewed: another time, the same aura
  fire("UNIT_AURA", "player")
  advance(3)
  local b = context()
  check("the same state at two pulls gives one id and one blob of each kind", a.sheet and a.sheet == b.sheet
    and a.auras == b.auras and blobs("sheet") == 1 and blobs("auras") == 1)
  check("the second fight has the later read time", a.aurasAt and b.aurasAt and b.aurasAt > a.aurasAt)
  buff("pet", aura(24604, 2, "party1", nil))
  AP.pet = { 150, 77, 0 }
  fire("UNIT_ATTACK_POWER", "pet")
  advance(3)
  local d = context()
  check("a changed buff gives a new id of each kind", d.sheet and d.sheet ~= a.sheet and d.auras ~= a.auras)
  check("the pet's buff is there, from the party, no points: null; the sheet's pet has the bonus apart",
    blob(d.auras) and blob(d.auras).data:find('"pet":[[24604,2,"party",null]]', 1, true)
    and blob(d.sheet).data:find('"ap":[150,77,0]', 1, true), blob(d.auras) and blob(d.auras).data)
  unbuff("pet")
  AP.pet = { 150, 20, 0 }
  fire("UNIT_ATTACK_POWER", "pet")
  advance(3)
  local e = context()
  check("the old state again gives the old id", e.sheet and e.sheet == a.sheet and e.auras == a.auras)
  -- the client's order of the list, and two sources of one spell, do not change the content
  AURAS.player.HELPFUL = { aura(20, 0, "raid3", { 1.25 }), aura(7, 0, "nameplate4", {}), aura(13165, 0, "player", { 55 }) }
  fire("UNIT_AURA", "player")
  advance(3)
  local f = context()
  AURAS.player.HELPFUL = { AURAS.player.HELPFUL[3], AURAS.player.HELPFUL[1], AURAS.player.HELPFUL[2] }
  fire("UNIT_AURA", "player")
  advance(3)
  local g = context()
  check("sorted by spell id: another order of the client's list is the same blob", f.auras and f.auras == g.auras
    and blob(f.auras).data:find('"player":[[7,0,null,[]],[20,0,"party",[1.3]],[13165,0,"player",[55]]]', 1, true),
    blob(f.auras) and blob(f.auras).data)
  local before = blobs("auras")
  buff("player", aura(99, 0, "player", nil))
  advance(3)
  check("a state that no fight was pulled with is not saved", f.auras and blobs("auras") == before)
end)

part("3. the state before the pull, never one after it", function()
  login()
  local id = pull()
  local calls = getterCalls
  buff("player", aura(500, 0, "player", nil))   -- a buff in the fight
  fire("UNIT_STATS", "player")
  fire("UNIT_AURA", "nameplate1")
  advance(4)
  check("no sheet or aura getter is called in combat", getterCalls == calls, getterCalls - calls)
  leave()
  advance(5)
  local a = record(id).context
  check("the fight names the auras before the pull, with no flag", blob(a.auras)
    and not blob(a.auras).data:find("500", 1, true) and a.pending == nil, blob(a.auras) and blob(a.auras).data)
  local b, r = context()
  check("the next fight has the buff: the state is read again after each fight", blob(b.auras)
    and blob(b.auras).data:find("[500,0,", 1, true) and b.aurasAt <= r.start and b.pending == nil)
  leave()
  local id2 = pull()   -- a chain pull: no read between the two
  advance(3)
  leave()
  advance(0.5)
  local d = record(id2).context
  check("a chain pull names the read it has, and `pending` says that a change was not read", d.auras and d.pending == true
    and d.sheetLate == nil)
end)

part("4. a fight that starts within the debounce time", function()
  login()
  advance(5)
  buff("player", aura(600, 0, "player", nil))      -- read at once
  advance(0.3)
  buff("player", aura(601, 0, "player", nil))      -- within the second: waits
  advance(0.2)
  local calls = getterCalls
  local a, r = context()
  check("the fight names the last read before it", blob(a.auras) and blob(a.auras).data:find("[600,0,", 1, true)
    and not blob(a.auras).data:find("[601,0,", 1, true) and a.aurasAt <= r.start, blob(a.auras) and blob(a.auras).data)
  check("and `pending` is true: a change was waiting to be read", a.pending == true)
  advance(5)
  local b = context()
  check("the next fight has both, no `pending`", blob(b.auras) and blob(b.auras).data:find("[601,0,", 1, true)
    and b.pending == nil and getterCalls > calls)
  advance(5)
  calls = getterCalls
  for _ = 1, 20 do fire("UNIT_AURA", "player") advance(0.05) end
  advance(3)
  local burst = getterCalls - calls
  fire("UNIT_AURA", "player")
  advance(3)
  local one = getterCalls - calls - burst
  check("20 events in a second make at most 3 reads", one > 0 and burst <= 3 * one, burst .. " of " .. one)
  calls = getterCalls
  for _, u in ipairs({ "target", "party1", "nameplate3" }) do fire("UNIT_AURA", u) fire("UNIT_STATS", u) end
  advance(3)
  check("another unit's event reads nothing", one > 0 and getterCalls == calls)
end)

part("5. the pet", function()
  login()
  local out = context()
  local id = pull()
  petOut = false                                    -- the pet dies in the fight
  fire("UNIT_PET", "player")
  advance(3)
  leave()
  advance(5)
  local a = record(id).context
  check("a pet that dies in the fight is in that fight's state", a.sheet and a.sheet == out.sheet and a.auras == out.auras)
  local b = context()
  check("the next fight has no pet: null in both", blob(b.sheet) and blob(b.sheet).data:find('"pet":null}', 1, true)
    and blob(b.auras).data:find('"pet":null}', 1, true), blob(b.sheet) and blob(b.sheet).data)
  petOut = true
  fire("UNIT_PET", "player")
  advance(3)
  check("called again: the id with the pet", out.sheet and context().sheet == out.sheet)
  advance(5)
  petOut = false                                    -- dismissed out of combat
  fire("UNIT_PET", "player")
  advance(2)
  local d = context()
  check("a dismissed pet is gone from the next fight", b.sheet and d.sheet == b.sheet and d.auras == b.auras)
end)

part("6. a secret or failing getter", function()
  login()
  local good = context()
  AP.player, CHANCE.GetDodgeChance = { 300, SECRET, 0 }, 0 / 0
  local parry = GetParryChance
  GetParryChance = function() error("no", 0) end
  asked = 0
  fire("UNIT_STATS", "player")
  advance(3)
  local a = context()
  GetParryChance = parry
  local s = blob(a.sheet) and blob(a.sheet).data
  check("a secret return is null and named in `secret`; a failed or not finite one is null; the others stay",
    s == SHEET:gsub('"secret":%[%]', '"secret":["player.ap"]'):gsub('"ap":%[300,40,%-5%]', '"ap":null')
      :gsub('"dodge":512', '"dodge":null'):gsub('"parry":0', '"parry":null') and asked > 0, s)
  reset()
  fire("UNIT_STATS", "player")
  advance(3)
  local before = context()
  -- each value of an aura that the client can keep secret
  local seen = 0
  for _, field in ipairs({ "spellId", "applications" }) do
    AURAS.player.HELPFUL[1][field] = SECRET
    fire("UNIT_AURA", "player")
    advance(3)
    local c = context()
    if c.auras and c.auras == before.auras and c.aurasAt < c.sheetAt and c.pending == true then seen = seen + 1 end
    reset()
  end
  check("a secret spell id or count: the auras' last whole read stays with its own time, and `pending`", seen == 2, seen)
  fire("UNIT_AURA", "player")
  advance(3)
  AURAS.player.HELPFUL[1].sourceUnit, AURAS.player.HELPFUL[1].points = SECRET, { SECRET }
  fire("UNIT_AURA", "player")
  advance(3)
  local d = context()
  check("a secret source or point is null, the aura stays", blob(d.auras)
    and blob(d.auras).data:find('"player":[[13165,0,null,null]]', 1, true), blob(d.auras) and blob(d.auras).data)
  local all = ML.json(HelloForeverDB)
  check("no secret value is in the saved data", good.sheet and not all:find(tostring(SECRET), 1, true))
  reset()
  -- whether there is a pet is itself an answer the client may keep: "not known" is never saved as "no pet"
  local exists = UnitExists
  UnitExists = function(u) if u == "pet" then return SECRET end return exists(u) end
  fire("UNIT_AURA", "player")
  advance(3)
  local hidden = context()
  check("a secret answer to \"is there a pet\": null, and `pet` in the auras' `secret` as in the sheet's",
    blob(hidden.auras) and blob(hidden.auras).data == '{"secret":["pet"],"player":[[13165,0,"player",[55]]],"pet":null}'
    and blob(hidden.sheet).data:find('{"secret":["pet"],', 1, true) == 1, blob(hidden.auras) and blob(hidden.auras).data)
  UnitExists = function(u) if u == "pet" then error("no", 0) end return exists(u) end
  buff("player", aura(701, 0, "player", nil))
  advance(3)
  local failing = context()
  UnitExists = exists
  check("a failing one: the auras' last whole read stays, and `pending`", hidden.auras and failing.auras == hidden.auras
    and failing.aurasAt < failing.sheetAt and failing.pending == true)
  reset()
  local real = C_UnitAuras
  HelloForeverDB, meter, C_UnitAuras = nil, {}, nil
  load()
  local e = context()
  C_UnitAuras = real
  check("a client with no aura getter: the sheet alone", e.sheet and e.auras == nil and e.aurasAt == nil)
end)

part("7. the caps: an eviction", function()
  login()
  local first = context()
  local gear, held = first.gear, 0
  local function pulledWith(ap)
    AP.player = { ap, 0, 0 }
    fire("UNIT_ATTACK_POWER", "player")
    advance(3)
    local c = context(1)
    if c.sheet and blob(c.sheet) then held = held + 1 end
    return c.sheet
  end
  local ids = {}
  for i = 1, 205 do
    ids[i] = pulledWith(1000 + i)
    if i == 150 then pulledWith(1001) end   -- the first of them again
  end
  check("each of 206 fights had its sheet's blob when it was stored", held == 206, held)
  check("a sheet pulled with again is not the one that goes", ids[1] and blob(ids[1]) and not blob(ids[2]))
  check("at most 200 sheets are kept, the least recently pulled one gone", blobs("sheet") == 200 and blob(first.sheet) == nil,
    blobs("sheet"))
  check("the auras of every one of those fights stay (used last)", blob(first.auras) ~= nil and blobs("auras") == 1)
  check("sheets evict no gear, talents or pet", first.sheet and blob(gear) and blob(first.talents) and blob(first.pet))
  for i = 1, 260 do C().contextBlobs["g-old" .. i] = { kind = "gear", t = i, data = {} } end
  for i = 1, 150 do C().contextBlobs["p-old" .. i] = { kind = "pet", t = i, data = {} } end
  local sheets, pets, talents = blobs("sheet"), blobs("pet"), blobs("talents")
  GetInventoryItemLink = function(_, slot) return slot == 16 and "|Hitem:2506|h[Hornwood Recurve Bow]|h" or nil end
  advance(20)
  fire("PLAYER_EQUIPMENT_CHANGED")
  advance(1)
  check("gear has its own cap of 200, the least recently used gone", blobs("gear") == 200 and not blob("g-old1") and blob("g-old260"),
    blobs("gear"))
  check("...and evicts no pet, talents or sheet", pets > 150 and blobs("pet") == pets and blobs("talents") == talents
    and first.sheet and blobs("sheet") == sheets, blobs("pet"))
end)

part("8. a /reload in the middle", function()
  login()
  local id = pull()
  local ctx = C().fightTrack.sessions[id].ctx
  local sheet, at = ctx.sheet, ctx.sheetAt
  buff("player", aura(700, 0, "player", nil))
  advance(2)
  load(true)          -- still in combat
  advance(5)
  local id2 = pull()  -- another session in the same combat: no read since the load
  advance(2)
  leave()
  advance(5)
  local a, b = record(id).context, record(id2)
  check("the fight pulled before the /reload keeps its state and its blob", sheet and a.sheet == sheet and a.sheetAt == at
    and a.sheetLate == nil and blob(sheet) ~= nil)
  check("a fight with no read before it names the read after its end, and says so: sheetLate, aurasLate",
    b.context.sheet and b.context.sheetLate == true and b.context.aurasLate == true and b.context.sheetAt > b.start
    and blob(b.context.auras).data:find("[700,0,", 1, true))
  local c = context()
  check("the fight after it is a clean one", c.sheet and c.sheetLate == nil and c.aurasLate == nil and c.pending == nil)
end)

part("9. a fight the addon never saw start", function()
  login()
  meter[900] = { name = "Catch-up", dur = 60, total = 9 }
  meter[901] = { name = "Catch-up short", dur = 1, total = 9 }
  load()
  local a, b = record(900), record(901)
  check("a catch-up read whose fight began before the read: late, beside `approx`", a and a.context.approx == true
    and a.context.sheet and a.context.sheetLate == true and a.context.aurasLate == true)
  check("the late flag goes by the read's time against the fight's start", b and b.context.sheet
    and (b.context.sheetLate == true) == (b.context.sheetAt > b.start))
  -- a session id used again with no announcement (`rekeyOf`): the latest pull's stamp, whole
  local id = pull(5000)
  advance(3)
  leave()
  advance(5)
  local first = record(id)
  meter[id] = { name = first.name, dur = 9, total = 100 }   -- the player's total went down: another fight
  ns.FightsKick("test")
  advance(1)
  local r = record(id)
  check("a fight on a reused session id takes the latest pull's state with the rest of its stamp", r and r.rekeyOf
    and r.context.approx == true and r.context.sheet and r.context.sheet == first.context.sheet
    and r.context.aurasAt == first.context.aurasAt)
  -- and its late flags go by this fight's own start, not the latest pull's
  local function reused(of, dur, total)   -- the same id read again as another fight, `dur` seconds long
    meter[of] = { name = meter[of].name, dur = dur, total = total or 100 }
    ns.FightsKick("test")
    advance(1)
    local x = record(of)
    return x and x.rekeyOf and x or nil
  end
  local function lateAs(x, want)   -- both flags are `want`, and that is what the times say
    local ctx = x and x.context or {}
    for _, kind in ipairs({ "sheet", "auras" }) do
      if not ctx[kind] or (ctx[kind .. "At"] > x.start) ~= want or (ctx[kind .. "Late"] == true) ~= want then return false end
    end
    return ctx.approx == true
  end
  check("a short fight on a reused id: the state is from before it, no late flag", lateAs(r, false))
  login()
  id = pull(5000)
  advance(3)
  leave()
  advance(5)
  check("a long fight on a reused id began before the read: late, sheet and auras", lateAs(reused(id, 900), true))
  -- the latest pull was late itself (no read before it): the next fight on its id is not
  login()
  inCombat = true
  load(true)
  id = pull(5000)
  advance(3)
  leave()
  advance(5)
  local late = record(id)
  advance(60)
  local after = reused(id, 8)
  check("a fight on a reused id after a late pull: the late flags do not come along", late and late.context.sheetLate == true
    and late.context.aurasLate == true and after and after.context.sheetAt == late.context.sheetAt and lateAs(after, false))
  -- after a /reload no pull is known: the state is that of the moment
  login()
  id = pull(5000)
  advance(3)
  leave()
  advance(5)
  load()
  advance(30)
  check("after a /reload, a long fight on a reused id: late", lateAs(reused(id, 900), true))
  advance(30)
  check("and a short one: not late", lateAs(reused(id, 5, 50), false))
  -- the state is an extra: a fault in it never costs the fight
  login()
  local asked = {}
  ns.StampState = function() asked.stamp = true error("a fault of the stamp") end
  ns.LateState = function() asked.late = true error("a fault of the late fill") end
  local c, whole = context()
  check("a fault in the state's own code: the fight is saved, with its gear", asked.stamp and asked.late and whole
    and c.gear and whole.types and c.sheet == nil)
end)

part("10. old saved data", function()
  login()
  fight()
  local c = C()
  -- as 0.23.11 leaves it: no sheet, no auras, and a session pulled but not read
  for id, b in pairs(c.contextBlobs) do if b.kind == "sheet" or b.kind == "auras" then c.contextBlobs[id] = nil end end
  meter[800] = { name = "Old Boar", dur = 5, total = 50 }
  c.fightTrack.sessions[800] = { start = time() - 60, stop = time() - 55,
    ctx = { gear = c.contextIds.gear, talents = c.contextIds.talents, pet = c.contextIds.pet } }
  local gear = c.contextIds.gear
  load()
  local r = record(800)
  check("a session pulled under the version before: its gear stays, the sheet is a late one", r and r.context.gear == gear
    and r.context.approx == nil and r.context.sheet and r.context.sheetLate == true)
  check("the schema version stays 6 (only new keys)", r and r.schemaVersion == 6)
  local d = context()
  check("and the next fight is whole", d.sheet and blob(d.sheet) and d.sheetLate == nil)
end)

-- The shared shape: HelloLink's object 34 (`Strip2.sheetText`) and HelloForever's blob give the same bytes for the same
-- client, so a reader has one format and can join a record's `sheet` id to an object 34 it holds. The two add-ons load
-- alone, so each has its own code; this check holds the two together.
part("11. one shape with HelloLink's object 34", function()
  login()
  local link = {}
  assert(loadfile("HelloLink/HelloLink.lua"))("HelloLink", link)
  assert(loadfile("HelloLink/Outbox.lua"))("HelloLink", link)
  assert(loadfile("HelloLink/Strip.lua"))("HelloLink", link)
  local cases = {
    { "whole", function() end },
    { "no pet", function() petOut = false end },
    { "secret values", function() AP.pet, CHANCE.GetHitModifier = { 1, 2, SECRET }, SECRET end },
    { "a getter with too few returns", function() AP.player = { 300 } end },
    { "not finite, not a number", function() AP.pet, CHANCE.GetCritChance = { 1, math.huge, 0 }, "12" end },
    { "outside the signed 32-bit range, above", function() AP.player = { 2147483648, 0, 0 } end },
    { "outside the signed 32-bit range, below", function() AP.pet, CHANCE.GetCritChance = { 1, 0, -2147483648 }, 21474837 end },
    { "the range's last values", function() AP.player, AP.pet = { 2147483647, 0, 0 }, { 1, 0, -2147483647 } end },
    { "a missing getter", function() GetBlockChance = nil end },
    { "UnitExists secret", function() UnitExists = function() return SECRET end end },
    { "UnitExists failing", function() UnitExists = function() error("no", 0) end end },
  }
  local block, exists = GetBlockChance, UnitExists
  for _, case in ipairs(cases) do
    case[2]()
    local text = link.Strip2.sheetText()
    local want = text:gsub('"at":%d+,"ms":%d+,', "", 1)
    local got = ns.SheetText and ns.SheetText()
    check("the same bytes as object 34 without `at` and `ms`: " .. case[1], got == want, tostring(got) .. "\n want " .. want)
    reset()
    GetBlockChance, UnitExists = block, exists
  end
end)

-- 64 chunks of 63 bytes, less the format byte and the check: what docs/specs/449.md promises the strip's largest record.
-- The new keys must not push a record over it, so then the strip's copy goes without them; the saved record is whole.
part("12. the strip's copy of a record near the limit", function()
  login()
  local LIMIT = 64 * 63 - 3
  local function sent(nameLen)   -- a fight whose name is `nameLen` long: its stored record, its outbox entry, the bytes
    local id = pull()
    meter[id].name = ("n"):rep(nameLen)
    advance(5)
    leave()
    advance(0.5)
    local entry = HelloForeverOutbox[#HelloForeverOutbox]
    local raw = ML.b64dec(entry.data:sub(4))
    return record(id), ML.unjson(ML.inflateStored(raw)), #raw
  end
  sent(100)                      -- the first fight's record has no earlier one to refer to: a few bytes shorter
  local _, _, base = sent(100)   -- the double's Deflate stores, so a byte of name is a byte of record
  local most = 100 + LIMIT - base
  local fits, strip, bytes = sent(most)
  check("a record that fits with the new keys has them on the strip", bytes <= LIMIT and bytes > LIMIT - 8
    and fits.context.sheet and strip.context.sheet == fits.context.sheet, bytes)
  local saved, lean, leanBytes = sent(most + 8)
  check("a record that only the new keys push over the limit goes without them, within it", leanBytes <= LIMIT
    and lean.key == saved.key and lean.rev == saved.rev and lean.name == saved.name and lean.types.DamageDone, leanBytes)
  local left = true
  for _, k in ipairs({ "sheet", "sheetAt", "sheetLate", "auras", "aurasAt", "aurasLate", "pending" }) do
    if lean.context[k] ~= nil then left = false end
  end
  check("its copy has gear, talents and pet and none of the new keys", left and lean.context.gear == saved.context.gear
    and lean.context.talents == saved.context.talents and lean.context.pet == saved.context.pet)
  check("the saved record is whole", saved.context.sheet and saved.context.auras and saved.context.sheetAt
    and blob(saved.context.sheet))
  -- past this limit without them too: only a longer row takes it, so they stay, up to the full row's own limit
  local FULL = 64 * 128 - 3
  local big, bigStrip, bigBytes = sent(most + 1000)
  check("a record past the limit without them too keeps them", bigBytes == LIMIT + 1000 and big.context.sheet
    and bigStrip.context.sheet == big.context.sheet, bigBytes)
  local _, fullStrip, fullBytes = sent(most + FULL - LIMIT + 8)
  check("and one that only they push over the full row's limit goes without them", fullBytes <= FULL
    and fullBytes > LIMIT and fullStrip.context.sheet == nil and fullStrip.context.gear, fullBytes)
end)

print(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
