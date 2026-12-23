-- The learnt recipes (HelloLink/Recipes.lua): what HelloLinkDB.recipes holds for a reader, and when it is written.
-- The client here is a double of C_TradeSkillUI, after the client's own window (Blizzard_ProfessionsFrame.lua): the
-- list is empty at TRADE_SKILL_SHOW and at the first TRADE_SKILL_LIST_UPDATE (seen 23 Nov 2026), and an update that
-- comes while IsDataSourceChanging() is true does not count.
-- Usage: lua5.1 tests/hellolink_recipes_test.lua
local fails, n = 0, 0
local function check(name, cond, detail)
  n = n + 1
  if not cond then fails = fails + 1 end
  print((cond and "PASS " or "FAIL ") .. name .. ((not cond and detail) and ("  -> " .. tostring(detail)) or ""))
end

-- ---------------- the client ----------------
local unix, guid, frame = 1798000000, "Player-1-0000ABCD", nil
local SECRET = {}
local ui   -- what the open window shows
local calls = 0
local function window(id, rank, recipes)
  ui = { id = id, rank = rank, recipes = recipes, ready = true, changing = false, other = {} }
end
function issecretvalue(v) return v == SECRET end
function time() return unix end
function CreateFrame()
  frame = { events = {}, scripts = {}, shown = true }
  function frame:RegisterEvent(e) self.events[e] = true end
  function frame:SetScript(k, f) self.scripts[k] = f end
  function frame:Show() self.shown = true end
  function frame:Hide() self.shown = false end
  return frame
end
C_TradeSkillUI = {
  IsTradeSkillReady = function() return ui.ready end,
  IsDataSourceChanging = function() return ui.changing end,
  IsTradeSkillLinked = function() return ui.other.linked end,
  IsTradeSkillGuild = function() return ui.other.guild or false end,
  IsTradeSkillGuildMember = function() return ui.other.member or false end,
  IsNPCCrafting = function() return ui.other.npc or false end,
  GetBaseProfessionInfo = function() return { professionID = ui.id, skillLevel = ui.rank, maxSkillLevel = 300 } end,
  GetProfessionInfoByRecipeID = function(id)
    return { professionID = ui.of and ui.of[id] or ui.listOf or ui.id, parentProfessionID = ui.parent }
  end,
  GetAllRecipeIDs = function()
    local ids = {}
    for id in pairs(ui.recipes) do ids[#ids + 1] = id end
    return ids
  end,
  GetRecipeInfo = function(id)
    calls = calls + 1
    local learned = ui.recipes[id]
    if learned == "none" then return nil end
    return { recipeID = id, learned = learned }
  end,
}
local function fire(event, ...)
  if event == "TRADE_SKILL_CLOSE" then ui.id = 0 end   -- profession 0 with no window, the list still there (23 Nov 2026)
  if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
end
local function wait(seconds)
  for _ = 1, seconds * 10 do if frame.shown then frame.scripts.OnUpdate(frame, 0.1) end end
end

local ns = { MyGuid = function() return guid end }
local chunk = loadfile("HelloLink/Recipes.lua")
if not chunk then print("FAIL HelloLink/Recipes.lua loads") os.exit(1) end
chunk("HelloLink", ns)

-- What a reader makes of the saved record: the three answers.
local function answer(profession, recipe)
  local mine = HelloLinkDB and HelloLinkDB.recipes and HelloLinkDB.recipes[guid]
  local rec = mine and mine[profession]
  if not rec then return "unread" end
  for _, id in ipairs(rec.learned) do if id == recipe then return "learnt" end end
  for _, id in ipairs(rec.notLearned) do if id == recipe then return "not learnt" end end
  return "unknown"
end
local function record(profession) return HelloLinkDB.recipes[guid][profession] end
local function open(id, rank, recipes) window(id, rank, recipes) fire("TRADE_SKILL_SHOW") end

-- ---------------- the three answers ----------------
wait(5)
check("nothing is written before a profession window opens", HelloLinkDB == nil)
open(185, 225, {})
fire("TRADE_SKILL_LIST_UPDATE") wait(2)
check("an empty list writes nothing: unread, not \"none learnt\"", answer(185, 2538) == "unread")
ui.recipes, ui.changing = { [2538] = true, [2540] = true, [2539] = false }, true
fire("TRADE_SKILL_LIST_UPDATE") wait(2)
check("a list the client still changes is not read", answer(185, 2538) == "unread")
ui.changing, ui.ready = false, false
wait(2)
check("a window that is not ready is not read", answer(185, 2538) == "unread")
ui.ready = true
wait(2)   -- no event says so: the wait goes on by itself while the window is open
check("a learnt recipe", answer(185, 2538) == "learnt" and answer(185, 2540) == "learnt")
check("a not learnt recipe", answer(185, 2539) == "not learnt")
check("an unread profession", answer(129, 3275) == "unread")
check("an id the client did not list is neither", answer(185, 99999) == "unknown")
local r = record(185)
check("the record has its time, the rank and the lists in order",
  r.at == unix and r.rank == 225 and r.max == 300 and r.learned[1] == 2538 and r.learned[2] == 2540, r.at)

-- ---------------- when it is read again ----------------
calls = 0
for _ = 1, 20 do fire("TRADE_SKILL_LIST_UPDATE") wait(1) end
check("a craft's updates of the same open window read nothing again", calls == 0, calls)
check("... and the frame sleeps", frame.shown == false)
unix = unix + 100
ui.recipes[2539] = true
fire("NEW_RECIPE_LEARNED", 2539) wait(2)
check("a recipe learnt with the window open: read again, with the new time",
  answer(185, 2539) == "learnt" and record(185).at == unix)
unix = unix + 100
ui.recipes[2541] = false
fire("NEW_RECIPE_LEARNED", 2541) wait(2)
check("... the event counts, also while the client still marks the recipe as not learnt",
  answer(185, 2541) == "learnt" and record(185).at == unix)
ui.id, ui.rank, ui.recipes = 129, 150, { [3275] = true, [3276] = false, [3277] = "none", [3278] = SECRET }
fire("TRADE_SKILL_LIST_UPDATE") wait(2)
check("another profession in the same window: its own record", answer(129, 3275) == "learnt" and answer(129, 3276) == "not learnt")
check("a recipe with no answer or a secret one is in neither list",
  answer(129, 3277) == "unknown" and answer(129, 3278) == "unknown")
check("the first profession's record stays", answer(185, 2538) == "learnt")
fire("TRADE_SKILL_CLOSE")

unix = unix + 100
local before = record(129).at
fire("NEW_RECIPE_LEARNED", 3276)   -- at a trainer: no window
wait(2)
check("a recipe learnt with no window open moves to the learnt list", answer(129, 3276) == "learnt")
check("... once, and the time stays the full reading's", record(129).at == before and #record(129).learned == 2
  and #record(129).notLearned == 0)
fire("NEW_RECIPE_LEARNED", 3277)
check("a learnt recipe no record lists is not guessed into one", answer(129, 3277) == "unknown")
fire("NEW_RECIPE_LEARNED", SECRET)
fire("TRADE_SKILL_LIST_UPDATE") wait(2)
check("a list update with no window open reads nothing", record(129).at == before)

-- ---------------- what must not be written ----------------
local function unchanged(name, setup)
  open(185, 300, { [2538] = false })
  setup()
  unix = unix + 100
  wait(3)
  fire("TRADE_SKILL_CLOSE")
  check(name .. ": the older record stays", answer(185, 2538) == "learnt", record(185).at)
end
unchanged("another player's linked window", function() ui.other.linked = true end)
unchanged("a guild's window", function() ui.other.guild = true end)
unchanged("a guild member's window", function() ui.other.member = true end)
unchanged("an NPC's window", function() ui.other.npc = true end)
unchanged("a profession id of 0", function() ui.id = 0 end)
unchanged("the list of another profession", function() ui.listOf = 129 end)
unchanged("a list with one recipe of another profession", function() ui.recipes[3275] = true ui.of = { [3275] = 129 } end)
unchanged("a list whose recipes have profession 0", function() ui.listOf = 0 end)
unchanged("a list whose recipes have a secret profession", function() ui.listOf = SECRET end)
check("why the last window stayed unread is saved, with its time and profession", HelloLinkDB.recipesUnread
  and HelloLinkDB.recipesUnread.why == "no recipe" and HelloLinkDB.recipesUnread.at == unix
  and HelloLinkDB.recipesUnread.profession == 185, HelloLinkDB.recipesUnread and HelloLinkDB.recipesUnread.why)
local byRecipe = C_TradeSkillUI.GetProfessionInfoByRecipeID
unchanged("a client that cannot say whose recipe it is", function() C_TradeSkillUI.GetProfessionInfoByRecipeID = nil end)
C_TradeSkillUI.GetProfessionInfoByRecipeID = byRecipe
unchanged("no recipe with an answer",function() ui.recipes = { [2538] = "none" } end)
unchanged("a window closed before it was ready", function() ui.ready = false wait(1) fire("TRADE_SKILL_CLOSE") ui.ready = true end)
unchanged("no GUID", function() local g = guid guid = nil wait(3) fire("TRADE_SKILL_CLOSE") guid = g end)
local real = C_TradeSkillUI.IsTradeSkillLinked
unchanged("a client that cannot say whose window it is", function() C_TradeSkillUI.IsTradeSkillLinked = nil end)
C_TradeSkillUI.IsTradeSkillLinked = function() error("refused") end
unchanged("a call that fails", function() end)
C_TradeSkillUI.IsTradeSkillLinked = real
local whole = C_TradeSkillUI
unchanged("no C_TradeSkillUI", function() C_TradeSkillUI = nil end)
C_TradeSkillUI = whole
open(185, 300, { [2538] = true })
ui.listOf, ui.parent = 2548, 185
unix = unix + 100
wait(2)
check("a list of the profession's own child line is its list", record(185).at == unix and record(185).rank == 300)
fire("TRADE_SKILL_CLOSE")

open(185, 300, { [2538] = true, [2543] = false })
ui.of = { [2543] = 0 }
wait(2)
check("a recipe with no profession is in neither list; the others are read", answer(185, 2543) == "unknown" and answer(185, 2538) == "learnt")
fire("TRADE_SKILL_CLOSE")

-- ---------------- the wait ends, and starts again ----------------
open(185, 300, { [2538] = true })
ui.ready = false
wait(70)
check("a window that never gives its list, or closes with no event: the wait ends", frame.shown == false)
check("... and says why", HelloLinkDB.recipesUnread.why == "IsTradeSkillReady", HelloLinkDB.recipesUnread.why)
ui.ready, unix = true, unix + 100
fire("TRADE_SKILL_LIST_UPDATE") wait(2)
check("... and a later update of the list starts it again", record(185).at == unix)
fire("TRADE_SKILL_CLOSE")
window(164, 10, { [2660] = true })   -- the window was there before HelloLink: no TRADE_SKILL_SHOW
fire("TRADE_SKILL_LIST_UPDATE") wait(2)
check("a window whose opening was not seen is read at its next update", answer(164, 2660) == "learnt")
fire("TRADE_SKILL_CLOSE")

guid = "Player-1-0000BEEF"
check("another character has read nothing", answer(185, 2538) == "unread")

print(("\n%d checks, %d failed"):format(n, fails))
os.exit(fails == 0 and 0 or 1)
