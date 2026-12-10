-- HelloCast 0.1.0 (docs/specs/685.md, part B): keys that cast one spell on one unit. A test double of the client:
-- the spellbook, combat, secure buttons, override bindings, the clock and C_Timer.After, whose callbacks the test runs
-- as its clock passes their time. A protected call (a binding, a button's attribute, a secure button made) in combat
-- raises and is recorded; so does an event the Forever client does not have.
-- Run: lua5.1 tests/hellocast_test.lua (from the repository root).
local n, fails = 0, 0
local function check(name, cond, detail)
  n = n + 1
  if cond then
    print("PASS " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name)
    if detail ~= nil then print("  got: " .. tostring(detail)) end
  end
end

-- ---------------- the client ----------------
local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
local secretAsked = 0   -- how often issecretvalue was given the secret
issecretvalue = function(v)
  if v == SECRET then secretAsked = secretAsked + 1 return true end
  return false
end
local combat = false
InCombatLockdown = function() return combat end
local inCombatCalls = {}   -- each protected call made in combat
local function protected(name, fn)
  return function(...)
    if combat then
      inCombatCalls[#inCombatCalls + 1] = name
      error(name .. ": not in combat", 0)
    end
    return fn(...)
  end
end
local bindings, clears = {}, 0   -- the override bindings in force: key -> button name
SetOverrideBindingClick = protected("SetOverrideBindingClick", function(owner, isPriority, key, name, button)
  assert(type(owner) == "table" and isPriority == true and type(key) == "string" and type(name) == "string"
    and button == "LeftButton", "SetOverrideBindingClick: the arguments B1 names")
  bindings[key] = name
end)
ClearOverrideBindings = protected("ClearOverrideBindings", function(owner)
  assert(type(owner) == "table", "ClearOverrideBindings: an owner frame")
  clears = clears + 1
  for k in pairs(bindings) do bindings[k] = nil end
end)
-- The events the add-on may register, all of them events of the Forever client (1.60.1): RegisterEvent raises on
-- any other name, as the client does (LEARNED_SPELL_IN_TAB is not one; review of #689)
local EVENTS = { ADDON_LOADED = true, PLAYER_LOGIN = true, PLAYER_ENTERING_WORLD = true, SPELLS_CHANGED = true,
  PLAYER_REGEN_ENABLED = true, PLAYER_REGEN_DISABLED = true }
local refused = {}
local frames = {}
CreateFrame = function(kind, name, parent, template)
  if template == "SecureActionButtonTemplate" and combat then
    inCombatCalls[#inCombatCalls + 1] = "CreateFrame"
    error("CreateFrame: a secure button not in combat", 0)
  end
  local f = { kind = kind, name = name, parent = parent, template = template, attrs = {}, events = {} }
  function f:RegisterEvent(e)
    if not EVENTS[e] then
      refused[#refused + 1] = e
      error('Attempt to register unknown event "' .. tostring(e) .. '"', 0)
    end
    self.events[e] = true
  end
  function f:SetScript(what, fn) self[what] = fn end
  function f:RegisterForClicks(...) self.clicks = table.concat({ ... }, " ") end
  f.SetAttribute = protected("SetAttribute", function(self, k, v) self.attrs[k] = v end)
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
UIParent = { kind = "Frame" }
-- the clock and C_Timer.After: a wait runs when the test's clock passes its time, in time order
local clock, timers = 1000, {}
GetTime = function() return clock end
C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = clock + s, s = s, fn = fn } end }
local function advance(dt)
  local stop = clock + dt
  while true do
    local at, best = nil, nil
    for i, t in ipairs(timers) do if t.at <= stop + 1e-9 and (not best or t.at < best.at) then at, best = i, t end end
    if not best then break end
    table.remove(timers, at)
    if best.at > clock then clock = best.at end
    best.fn()
  end
  clock = stop
end
local function runTimers() advance(0.5) end   -- HOLD, with no HelloLink frame: the hold's end
local said = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }

-- The spellbook: the spells known, in book order, in two skill lines. Rank 3 of Heal is a future spell (not learned).
local NAMES = { [2050] = "Lesser Heal", [2052] = "Lesser Heal", [2053] = "Lesser Heal", [2054] = "Heal", [2055] = "Heal",
  [6063] = "Heal", [2060] = "Greater Heal", [2061] = "Flash Heal", [139] = "Renew", [6074] = "Renew", [17] = "Power Word: Shield",
  [527] = "Dispel Magic", [528] = "Cure Disease", [552] = "Abolish Disease", [1243] = "Power Word: Fortitude",
  [14752] = "Divine Spirit", [976] = "Shadow Protection", [2006] = "Resurrection", [588] = "Inner Fire", [586] = "Fade",
  [9578] = "Fade", [13908] = "Desperate Prayer", [10901] = "Power Word: Shield", [10963] = "Greater Heal",
  [10917] = "Flash Heal", [988] = "Dispel Magic", [27841] = "Divine Spirit", [10958] = "Shadow Protection",
  [20770] = "Resurrection", [19243] = "Desperate Prayer" }
local SUB = { [2050] = "Rank 1", [2052] = "Rank 2", [2053] = "Rank 3", [2054] = "Rank 1", [2055] = "Rank 2", [6063] = "Rank 3",
  [2060] = "Rank 1", [2061] = "Rank 1", [139] = "Rank 1", [6074] = "Rank 2", [528] = "", [552] = "", [1243] = "Rank 1",
  [588] = "Rank 1", [586] = "", [976] = "Rank 1", [9578] = "" }
local BOOK = { 2050, 2053, 2052, 2054, 2055, 6063, 139, 6074, 528, 1243, 588, 586 }
local FUTURE = { [6063] = true }
local subFails = {}   -- spell ids whose subtext read raises
Enum = { SpellBookSpellBank = { Player = 0 }, SpellBookItemType = { None = 0, Spell = 1, FutureSpell = 2 } }
C_SpellBook = {
  GetNumSpellBookSkillLines = function() return 2 end,
  GetSpellBookSkillLineInfo = function(l)
    if l == 1 then return { name = "General", itemIndexOffset = 0, numSpellBookItems = 3 } end
    return { name = "Holy", itemIndexOffset = 3, numSpellBookItems = #BOOK - 3 }
  end,
  GetSpellBookItemInfo = function(i, bank)
    assert(bank == 0, "the player's spell bank")
    local id = BOOK[i]
    return { spellID = id, itemType = FUTURE[id] and 2 or 1, isPassive = false }
  end,
}
C_Spell = {
  GetSpellName = function(id) return NAMES[id] end,
  GetSpellSubtext = function(id) if subFails[id] then error("no subtext", 0) end return SUB[id] end,
}

-- ---------------- the add-on ----------------
SlashCmdList, HelloCastDB, HelloCast = {}, nil, nil
local chunk = assert(loadfile("HelloCast/HelloCast.lua"))
chunk("HelloCast", {})
local owner
for _, f in ipairs(frames) do if f.events.ADDON_LOADED then owner = f end end
assert(owner, "an event frame for ADDON_LOADED")
check("every event registered is one the Forever client has", #refused == 0, table.concat(refused, " "))
local function fire(e, ...) owner.OnEvent(owner, e, ...) end
local function slash(msg) SlashCmdList.HELLOCAST(msg) end
local function key(k)   -- the bound button's spell and unit, "spell@unit", or nil
  local name = bindings[k]
  local b = name and _G[name]
  return b and (tostring(b.attrs.spell) .. "@" .. tostring(b.attrs.unit)) or nil
end
local function count(t) local c = 0 for _ in pairs(t) do c = c + 1 end return c end

fire("ADDON_LOADED", "HelloCast")
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)
check("off by default: saved off, nothing bound, generation 0, no manifest, never set, no wait",
  HelloCastDB and HelloCastDB.on == false and count(bindings) == 0 and HelloCast.generation == 0
    and HelloCast.manifest == nil and HelloCast.everSet == false and #timers == 0, HelloCast.generation)
check("SLASH /hcast", SLASH_HELLOCAST1 == "/hcast" and type(SlashCmdList.HELLOCAST) == "function")

-- /hcast on: keys 0 at once, the bindings unchanged during the hold, then bound, then the generation
slash("on")
check("/hcast on is saved per character", HelloCastDB.on == true)
check("the hold: keys 0 and a wait of HOLD = 0.5 s before any binding",
  HelloCast.generation == 0 and HelloCast.manifest == nil and #timers == 1 and timers[1].s == 0.5 and count(bindings) == 0,
  #timers)
runTimers()
check("after the hold (no HelloLink frame): generation 1, set once in this load",
  HelloCast.generation == 1 and HelloCast.everSet == true, HelloCast.generation)
check("each unit's key: the row's key with its modifier, the highest rank known (Lesser Heal rank 3)",
  key("NUMPAD1") == "2053@player" and key("SHIFT-NUMPAD1") == "2053@party1" and key("CTRL-NUMPAD1") == "2053@party2"
    and key("ALT-NUMPAD1") == "2053@party3" and key("ALT-SHIFT-NUMPAD1") == "2053@party4", key("NUMPAD1"))
check("a future spell is not known: Heal rank 2, not rank 3", key("CTRL-NUMPAD2") == "2055@party2", key("CTRL-NUMPAD2"))
check("Renew, Fortitude and Cure Disease (Abolish Disease not known)",
  key("ALT-NUMPAD5") == "6074@party3" and key("ALT-SHIFT-NUMPAD9") == "1243@party4" and key("NUMPAD8") == "528@player",
  tostring(key("ALT-NUMPAD5")) .. " " .. tostring(key("NUMPAD8")))
check("the player's rows: Inner Fire, and Fade (no rank: the book's one Fade) on the player only",
  key("NUMPADMINUS") == "588@player" and key("NUMPADMULTIPLY") == "586@player" and bindings["SHIFT-NUMPADMINUS"] == nil,
  key("NUMPADMULTIPLY"))
check("a spell not known binds nothing (Greater Heal, Flash Heal, Desperate Prayer)",
  bindings.NUMPAD3 == nil and bindings.NUMPAD4 == nil and bindings.NUMPADDIVIDE == nil and bindings["SHIFT-NUMPAD3"] == nil)
check("27 keys: 5 rows for 5 units, 2 rows for the player", count(bindings) == 27, count(bindings))
local b1 = _G[bindings.NUMPAD1]
check("a named secure action button, type spell, both edges",
  b1 and b1.kind == "Button" and b1.template == "SecureActionButtonTemplate" and b1.name:match("^HelloCastButton%d+$")
    and b1.attrs.type == "spell" and b1.clicks == "AnyDown AnyUp", b1 and b1.name)
-- the manifest: the generation, each unit's modifier, and each row bound with its units, in the table's order
local m = HelloCast.manifest
check("the manifest: {generation, mods, rows = {{key, spell, units}}}, rows in the table's order",
  type(m) == "table" and m.generation == 1 and m.mods.player == "" and m.mods.party1 == "SHIFT-" and m.mods.party2 == "CTRL-"
    and m.mods.party3 == "ALT-" and m.mods.party4 == "ALT-SHIFT-" and #m.rows == 7 and m.rows[1].key == "NUMPAD1"
    and m.rows[1].spell == 2053 and #m.rows[1].units == 5 and m.rows[1].units[1] == "player"
    and m.rows[7].key == "NUMPADMULTIPLY" and #m.rows[7].units == 1,
  m and m.rows and #m.rows)
local whole, keys = true, 0
for _, r in ipairs(m.rows) do
  for _, u in ipairs(r.units) do
    keys = keys + 1
    if key(m.mods[u] .. r.key) ~= r.spell .. "@" .. u then whole = false end
  end
end
check("every key of the manifest (mods[unit] .. key) is bound to its spell and unit, and nothing else is bound",
  whole and keys == count(bindings), keys)

-- a spell learned out of combat: the same three steps
BOOK[#BOOK + 1] = 552
fire("SPELLS_CHANGED")
check("a new rank known: keys 0, the old bindings kept during the hold",
  HelloCast.generation == 0 and HelloCast.manifest == nil and key("NUMPAD8") == "528@player" and #timers == 1)
runTimers()
check("then Abolish Disease on NUMPAD8, generation 2", key("NUMPAD8") == "552@player" and HelloCast.generation == 2,
  key("NUMPAD8"))
fire("SPELLS_CHANGED")
check("SPELLS_CHANGED with the same result changes nothing", #timers == 0 and HelloCast.generation == 2)

-- in combat: nothing changes until PLAYER_REGEN_ENABLED
combat = true
BOOK[#BOOK + 1] = 2060
fire("SPELLS_CHANGED")
check("a spell learned in combat: no change, no wait, the set in force kept",
  #timers == 0 and HelloCast.generation == 2 and bindings.NUMPAD3 == nil)
slash("off")
check("/hcast off in combat: saved, nothing changed yet", HelloCastDB.on == false and HelloCast.generation == 2 and #timers == 0)
slash("on")
combat = false
fire("PLAYER_REGEN_ENABLED")
check("PLAYER_REGEN_ENABLED: the change takes the same steps (keys 0, the hold)", HelloCast.generation == 0 and #timers == 1)
runTimers()
check("then Greater Heal bound, generation 3", key("NUMPAD3") == "2060@player" and HelloCast.generation == 3)

-- combat begins during the hold: stop, keys stay 0, go on at PLAYER_REGEN_ENABLED
BOOK[#BOOK + 1] = 2061
fire("SPELLS_CHANGED")
combat = true
runTimers()
check("combat during the hold: no binding changed, keys stay 0", HelloCast.generation == 0 and bindings.NUMPAD4 == nil
  and key("NUMPAD3") == "2060@player")
combat = false
fire("PLAYER_REGEN_ENABLED")
check("after combat: the hold again", HelloCast.generation == 0 and #timers == 1)
runTimers()
check("then Flash Heal bound, generation 4", key("NUMPAD4") == "2061@player" and HelloCast.generation == 4)
check("no protected call in combat", #inCombatCalls == 0, table.concat(inCombatCalls, " "))

-- a rank read that fails, gives nil or a secret: that row binds nothing (review of #689); the others bind
BOOK[#BOOK + 1] = 976
subFails[6074] = true
fire("SPELLS_CHANGED")
runTimers()
check("a subtext read that fails: Renew's row binds nothing, the others bound",
  bindings.NUMPAD5 == nil and key("NUMPADDECIMAL") == "976@player" and HelloCast.generation == 5, key("NUMPAD5"))
subFails[6074] = nil
SUB[6074] = nil
fire("SPELLS_CHANGED")
runTimers()
check("a subtext of nil (a failed read on this client): Renew's row binds nothing", bindings.NUMPAD5 == nil
  and key("NUMPADDECIMAL") == "976@player" and HelloCast.generation == 5, key("NUMPAD5"))
SUB[6074] = SECRET
local asked = secretAsked
fire("SPELLS_CHANGED")
runTimers()
check("a secret subtext: Renew's row binds nothing, and the guard was asked",
  bindings.NUMPAD5 == nil and secretAsked > asked and HelloCast.generation == 5, key("NUMPAD5"))
SUB[6074] = "Rank 2"
fire("SPELLS_CHANGED")
runTimers()
check("the read again: Renew bound again, generation 6", key("NUMPAD5") == "6074@player" and HelloCast.generation == 6)
-- a spell with no rank ("") beside another of its name: which is higher is not known, so nothing is bound
BOOK[#BOOK + 1] = 9578
fire("SPELLS_CHANGED")
runTimers()
check('two spells named Fade with no rank (""): Fade binds nothing', bindings.NUMPADMULTIPLY == nil
  and key("NUMPAD1") == "2053@player" and HelloCast.generation == 7, key("NUMPADMULTIPLY"))
table.remove(BOOK)
fire("SPELLS_CHANGED")
runTimers()
check("one Fade again: bound, generation 8", key("NUMPADMULTIPLY") == "586@player" and HelloCast.generation == 8)

-- /hcast alone: the state, the generation and the keys
said = {}
slash("")
local text = table.concat(said, "\n")
check("/hcast prints on, the generation and the bound keys",
  text:find("on", 1, true) and text:find("generation 8", 1, true) and text:find("SHIFT-NUMPAD2", 1, true), text)

-- /hcast off: keys 0, the hold, then every binding cleared; the counter kept
local clearsBefore = clears
slash("off")
check("/hcast off: keys 0, the bindings kept during the hold", HelloCast.generation == 0 and count(bindings) > 0 and #timers == 1)
runTimers()
check("then every binding cleared, generation 0, no manifest, still set once in this load",
  count(bindings) == 0 and clears > clearsBefore and HelloCast.generation == 0 and HelloCast.manifest == nil
    and HelloCast.everSet == true)
slash("on")
runTimers()
check("on again: the counter goes on (9), never back to 1", HelloCast.generation == 9, HelloCast.generation)

-- every row known for every unit: 15 rows, 63 keys
for _, id in ipairs({ 10901, 10963, 10917, 988, 27841, 10958, 20770, 19243 }) do
  BOOK[#BOOK + 1] = id
  SUB[id] = "Rank 9"
end
fire("SPELLS_CHANGED")
runTimers()
check("all 15 rows known: 63 keys, 15 rows in the manifest", count(bindings) == 63 and #HelloCast.manifest.rows == 15
  and HelloCast.manifest.rows[15].key == "NUMPADDIVIDE", count(bindings))
check("no protected call in combat, in all", #inCombatCalls == 0, table.concat(inCombatCalls, " "))

-- ---------------- the hold against HelloLink's frames (review of #689) ----------------
-- HelloLink calls HelloCast.frameBuilt(keys) each time it puts a frame up. The bindings change HOLD after the first
-- frame put up with byte 3 at 0 since the hold began; or, when no new frame comes, GONE (1.5 s) after the last frame,
-- never sooner than HOLD after the hold began: whichever is first. A slow dwell: one frame a second.
local gen = HelloCast.generation
local function frame() HelloCast.frameBuilt(HelloCast.generation) end   -- a frame up, its byte 3 as HelloLink reads it
frame()                                          -- t = 0: a frame with the old generation goes up
advance(0.05)
slash("off")                                     -- the hold begins just after that frame
advance(0.5)
check("dwell 1 s: HOLD after the hold began, with no frame of keys 0 up yet: the bindings stay",
  count(bindings) == 63 and HelloCast.generation == 0, count(bindings))
advance(0.45)
frame()                                          -- t = 1: the first frame with keys 0 goes up
advance(0.45)
check("...and 0.45 s after the first frame of keys 0: the bindings stay", count(bindings) == 63, count(bindings))
advance(0.06)
check("...then HOLD after that frame: the bindings cleared", count(bindings) == 0 and HelloCast.generation == 0,
  count(bindings))
-- a frame of keys 0 up before the hold began does not count
advance(0.49)
frame()                                          -- t = 2: keys 0 (off), before the hold
advance(0.3)
slash("on")
advance(0.6)
check("a frame of keys 0 before the hold began does not count: nothing bound 0.6 s into the hold",
  count(bindings) == 0 and HelloCast.generation == 0, count(bindings))
advance(0.1)
frame()                                          -- t = 3: the first frame since the hold began
advance(0.5)
check("...bound HOLD after the first frame put up since the hold began", count(bindings) == 63
  and HelloCast.generation == gen + 1, HelloCast.generation)
-- HelloLink stops putting frames up (the strip off, HelloLink gone): the hold ends GONE after its last frame
advance(0.2)
frame()                                          -- t = 3.7: its last frame
advance(0.1)
slash("off")
advance(0.5)
check("HelloLink's frames stop: the bindings stay while a frame may still come", count(bindings) == 63, count(bindings))
advance(0.95)
check("...and are cleared once no new frame came for 1.5 s (a reader presses only after a new frame)",
  count(bindings) == 0, count(bindings))
-- a hold that begins more than GONE after HelloLink's last frame ends HOLD after it began
slash("on")
advance(0.5)
check("no new frame for over 1.5 s when the hold begins: bound HOLD after it began",
  count(bindings) == 63 and HelloCast.generation == gen + 2, HelloCast.generation)

-- ---------------- the generations of a load: 1 to 255, each once (review of #689, round 2) ----------------
-- after the 255th set no set is made until a /reload: keys 0, no bindings, no manifest
local guard = 0
while HelloCast.generation ~= 255 and guard < 300 do
  guard = guard + 1
  slash("off") runTimers()
  slash("on") runTimers()
end
check("the counter reaches 255", HelloCast.generation == 255 and count(bindings) == 63, HelloCast.generation)
fire("SPELLS_CHANGED")
check("at 255, a look that finds the same set changes nothing", #timers == 0 and HelloCast.generation == 255)
slash("off") runTimers()
check("at 255, off clears as before", count(bindings) == 0 and HelloCast.generation == 0 and HelloCast.manifest == nil)
slash("on") runTimers()
check("the 256th set is refused: keys 0, no bindings, no manifest, no hold",
  HelloCast.generation == 0 and count(bindings) == 0 and HelloCast.manifest == nil and #timers == 0, HelloCast.generation)
said = {}
slash("")
check("/hcast says the limit", table.concat(said):find("generation limit: /reload", 1, true) ~= nil, table.concat(said))
check("no protected call in combat, after all", #inCombatCalls == 0, table.concat(inCombatCalls, " "))

-- ---------------- an event the client does not know never stops the load ----------------
EVENTS.SPELLS_CHANGED = nil
refused, frames = {}, {}
SlashCmdList, HelloCast = {}, nil
assert(loadfile("HelloCast/HelloCast.lua"))("HelloCast", {})
local again
for _, f in ipairs(frames) do if f.events.ADDON_LOADED then again = f end end
check("a refused event: the load goes on, /hcast and the other events are there",
  #refused == 1 and type(SlashCmdList.HELLOCAST) == "function" and again and again.events.PLAYER_REGEN_ENABLED
    and type(again.OnEvent) == "function" and type(HelloCast) == "table", #refused)

print(("== %d checks, %d failed"):format(n, fails))
os.exit(fails == 0 and 0 or 1)
