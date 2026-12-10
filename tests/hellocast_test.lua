-- HelloCast 0.1.0 (docs/specs/685.md, part B): keys that cast one spell on one unit. A test double of the client:
-- the spellbook, combat, secure buttons, override bindings, and C_Timer.After, whose callbacks the test runs.
-- A protected call (a binding, a button's attribute, a secure button made) in combat raises and is recorded.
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
issecretvalue = function(v) return v == SECRET end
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
local frames = {}
CreateFrame = function(kind, name, parent, template)
  if template == "SecureActionButtonTemplate" and combat then
    inCombatCalls[#inCombatCalls + 1] = "CreateFrame"
    error("CreateFrame: a secure button not in combat", 0)
  end
  local f = { kind = kind, name = name, parent = parent, template = template, attrs = {}, events = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(what, fn) self[what] = fn end
  function f:RegisterForClicks(...) self.clicks = table.concat({ ... }, " ") end
  f.SetAttribute = protected("SetAttribute", function(self, k, v) self.attrs[k] = v end)
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
UIParent = { kind = "Frame" }
local timers = {}   -- C_Timer.After's waits and callbacks, run by the test
C_Timer = { After = function(s, fn) timers[#timers + 1] = { s = s, fn = fn } end }
local function runTimers()
  local due = timers
  timers = {}
  for _, t in ipairs(due) do t.fn() end
end
local said = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }

-- The spellbook: the spells known, in book order, in two skill lines. Rank 3 of Heal is a future spell (not learned).
local NAMES = { [2050] = "Lesser Heal", [2052] = "Lesser Heal", [2053] = "Lesser Heal", [2054] = "Heal", [2055] = "Heal",
  [6063] = "Heal", [2060] = "Greater Heal", [2061] = "Flash Heal", [139] = "Renew", [6074] = "Renew", [17] = "Power Word: Shield",
  [527] = "Dispel Magic", [528] = "Cure Disease", [552] = "Abolish Disease", [1243] = "Power Word: Fortitude",
  [14752] = "Divine Spirit", [976] = "Shadow Protection", [2006] = "Resurrection", [588] = "Inner Fire", [586] = "Fade",
  [13908] = "Desperate Prayer" }
local SUB = { [2050] = "Rank 1", [2052] = "Rank 2", [2053] = "Rank 3", [2054] = "Rank 1", [2055] = "Rank 2", [6063] = "Rank 3",
  [2060] = "Rank 1", [2061] = "Rank 1", [139] = "Rank 1", [6074] = "Rank 2", [528] = "", [552] = "", [1243] = "Rank 1",
  [588] = "Rank 1", [586] = "" }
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
check("off by default: saved off, nothing bound, generation 0, no manifest, no wait",
  HelloCastDB and HelloCastDB.on == false and count(bindings) == 0 and HelloCast.generation == 0
    and HelloCast.manifest == nil and #timers == 0, HelloCast.generation)
check("SLASH /hcast", SLASH_HELLOCAST1 == "/hcast" and type(SlashCmdList.HELLOCAST) == "function")

-- /hcast on: keys 0 at once, the bindings unchanged during the hold, then bound, then the generation
slash("on")
check("/hcast on is saved per character", HelloCastDB.on == true)
check("the hold: keys 0 and a wait of HOLD = 0.5 s before any binding",
  HelloCast.generation == 0 and HelloCast.manifest == nil and #timers == 1 and timers[1].s == 0.5 and count(bindings) == 0,
  #timers)
runTimers()
check("after the hold: generation 1", HelloCast.generation == 1, HelloCast.generation)
check("each unit's key: the row's key with its modifier, the highest rank known (Lesser Heal rank 3)",
  key("NUMPAD1") == "2053@player" and key("SHIFT-NUMPAD1") == "2053@party1" and key("CTRL-NUMPAD1") == "2053@party2"
    and key("ALT-NUMPAD1") == "2053@party3" and key("ALT-SHIFT-NUMPAD1") == "2053@party4", key("NUMPAD1"))
check("a future spell is not known: Heal rank 2, not rank 3", key("CTRL-NUMPAD2") == "2055@party2", key("CTRL-NUMPAD2"))
check("Renew, Fortitude and Cure Disease (Abolish Disease not known)",
  key("ALT-NUMPAD5") == "6074@party3" and key("ALT-SHIFT-NUMPAD9") == "1243@party4" and key("NUMPAD8") == "528@player",
  tostring(key("ALT-NUMPAD5")) .. " " .. tostring(key("NUMPAD8")))
check("the player's rows: Inner Fire and Fade (no rank: the book's order) on the player only",
  key("NUMPADMINUS") == "588@player" and key("NUMPADMULTIPLY") == "586@player" and bindings["SHIFT-NUMPADMINUS"] == nil,
  key("NUMPADMULTIPLY"))
check("a spell not known binds nothing (Greater Heal, Flash Heal, Desperate Prayer)",
  bindings.NUMPAD3 == nil and bindings.NUMPAD4 == nil and bindings.NUMPADDIVIDE == nil and bindings["SHIFT-NUMPAD3"] == nil)
check("27 keys: 5 rows for 5 units, 2 rows for the player", count(bindings) == 27, count(bindings))
local b1 = _G[bindings.NUMPAD1]
check("a named secure action button, type spell, both edges",
  b1 and b1.kind == "Button" and b1.template == "SecureActionButtonTemplate" and b1.name:match("^HelloCastButton%d+$")
    and b1.attrs.type == "spell" and b1.clicks == "AnyDown AnyUp", b1 and b1.name)
local m = HelloCast.manifest
check("the manifest: the generation and each bound key, {key, spell, unit}, in the table's order",
  type(m) == "table" and m.generation == 1 and #m.keys == 27 and m.keys[1].key == "NUMPAD1" and m.keys[1].spell == 2053
    and m.keys[1].unit == "player" and m.keys[2].key == "SHIFT-NUMPAD1" and m.keys[2].unit == "party1",
  m and m.keys and m.keys[1] and m.keys[1].key)
local whole = true
for _, k in ipairs(m.keys) do
  if count(k) ~= 3 or bindings[k.key] == nil or key(k.key) ~= k.spell .. "@" .. k.unit then whole = false end
end
check("every manifest key is bound to its spell and unit, and nothing else is in it", whole)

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
fire("LEARNED_SPELL_IN_TAB", 2060, 2)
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

-- a read that fails or is secret: that row binds nothing
subFails[6074] = true
BOOK[#BOOK + 1] = 976
fire("SPELLS_CHANGED")
runTimers()
check("a failed subtext read: Renew's row binds nothing, the others bound",
  bindings.NUMPAD5 == nil and key("NUMPADDECIMAL") == "976@player" and HelloCast.generation == 5, key("NUMPAD5"))
subFails[6074] = nil
fire("SPELLS_CHANGED")
runTimers()
check("the read again: Renew bound again, generation 6", key("NUMPAD5") == "6074@player" and HelloCast.generation == 6)

-- /hcast alone: the state, the generation and the keys
said = {}
slash("")
local text = table.concat(said, "\n")
check("/hcast prints on, the generation and the bound keys",
  text:find("on", 1, true) and text:find("generation 6", 1, true) and text:find("SHIFT-NUMPAD2", 1, true), text)

-- /hcast off: keys 0, the hold, then every binding cleared; the counter kept
local clearsBefore = clears
slash("off")
check("/hcast off: keys 0, the bindings kept during the hold", HelloCast.generation == 0 and count(bindings) > 0 and #timers == 1)
runTimers()
check("then every binding cleared, generation 0, no manifest",
  count(bindings) == 0 and clears > clearsBefore and HelloCast.generation == 0 and HelloCast.manifest == nil)
slash("on")
runTimers()
check("on again: the counter goes on (7), never back to 1", HelloCast.generation == 7, HelloCast.generation)

-- the counter: 255, then 1
local guard = 0
while HelloCast.generation ~= 255 and guard < 300 do
  guard = guard + 1
  slash("off") runTimers()
  slash("on") runTimers()
end
check("the counter reaches 255", HelloCast.generation == 255, HelloCast.generation)
slash("off") runTimers()
slash("on") runTimers()
check("after 255 comes 1, never 0", HelloCast.generation == 1 and HelloCast.manifest.generation == 1, HelloCast.generation)
check("no protected call in combat, in all", #inCombatCalls == 0, table.concat(inCombatCalls, " "))

print(("== %d checks, %d failed"):format(n, fails))
os.exit(fails == 0 and 0 or 1)
