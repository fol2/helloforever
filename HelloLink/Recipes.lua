-- HelloLink / Recipes.lua
-- Saved, not on the strip: the recipes the character has learnt, by profession (#833; docs/STRIP.md, section 11). The
-- client gives them only while a profession's window is open, so they are read there and kept in HelloLinkDB.recipes for
-- a program that reads the saved file. A reading the client does not give whole writes nothing: unread is not "none".
local _, ns = ...
ns = ns or {}

local WAIT = 0.5   -- seconds between two tries while the open window has no list yet

local open, done, waited   -- a window is open; the profession read in it; the time since the last try
local f = CreateFrame("Frame")

local function plain(v)
    local isSecret = _G.issecretvalue
    if type(isSecret) == "function" and isSecret(v) then return nil end
    return v
end

-- `ok` and the first value of a C_TradeSkillUI function. Not ok when it is not there, fails or gives a secret value.
local function ask(name, ...)
    local t = _G.C_TradeSkillUI
    local fn = type(t) == "table" and t[name]
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    if not ok or (v ~= nil and plain(v) == nil) then return false end
    return true, v
end

-- A number of a table the client gave, or nil.
local function number(t, key)
    local v = type(t) == "table" and plain(t[key])
    return type(v) == "number" and v or nil
end

local function profession()
    local _, info = ask("GetBaseProfessionInfo")
    local id = number(info, "professionID")
    if id and id > 0 then return id, info end
end

-- The window shows this character's own recipes and its list is whole. The client's own window asks the same. Each "no"
-- must be the client's answer: a window that may be another player's is never read.
local function ready()
    local ok, yes = ask("IsTradeSkillReady")
    if not ok or yes ~= true then return false end
    for _, name in ipairs({ "IsDataSourceChanging", "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember",
        "IsNPCCrafting" }) do
        local answered, v = ask(name)
        if not answered or v then return false end
    end
    return true
end

-- False only when the client says that the recipe is another profession's: the list of the window before.
local function belongs(recipe, id)
    local _, info = ask("GetProfessionInfoByRecipeID", recipe)
    local own, parent = number(info, "professionID"), number(info, "parentProfessionID")
    return not own or own == 0 or own == id or parent == id
end

-- One reading of the open window into the saved data; true when it was written.
local function record()
    local guid = ns.MyGuid()
    local id, info = profession()
    if not guid or not id or not ready() then return false end
    local _, list = ask("GetAllRecipeIDs")
    if type(list) ~= "table" then return false end
    local learned, notLearned, first = {}, {}, nil
    for i = 1, #list do
        local recipe = number(list, i)
        local _, r = ask("GetRecipeInfo", recipe)
        local has = type(r) == "table" and plain(r.learned)
        -- a recipe with no answer is in neither list
        if recipe and type(r) == "table" and type(has) == "boolean" then
            first = first or recipe
            local to = has and learned or notLearned
            to[#to + 1] = recipe
        end
    end
    if not first or not belongs(first, id) then return false end
    table.sort(learned)
    table.sort(notLearned)
    local db = type(_G.HelloLinkDB) == "table" and _G.HelloLinkDB or {}
    _G.HelloLinkDB = db
    db.recipes = type(db.recipes) == "table" and db.recipes or {}
    db.recipes[guid] = type(db.recipes[guid]) == "table" and db.recipes[guid] or {}
    local okAt, at = pcall(_G.time)
    db.recipes[guid][id] = { at = okAt and plain(at) or nil, rank = number(info, "skillLevel"),
        max = number(info, "maxSkillLevel"), learned = learned, notLearned = notLearned }
    done = id
    return true
end

-- A recipe learnt, also with no window open (a trainer, a recipe item): from the one list to the other. A recipe that no
-- record lists stays out: its profession is not guessed.
local function learnt(recipe)
    local db = _G.HelloLinkDB
    local mine = type(db) == "table" and type(db.recipes) == "table" and db.recipes[ns.MyGuid() or ""]
    for _, rec in pairs(type(mine) == "table" and mine or {}) do
        for i, id in ipairs(rec.notLearned) do
            if id == recipe then
                table.remove(rec.notLearned, i)
                rec.learned[#rec.learned + 1] = recipe
                table.sort(rec.learned)
                return
            end
        end
    end
end

local function due()
    if not open then return end
    waited = 0
    f:Show()
end

-- Shown only while a reading is due. The list comes at some time after the window opened (it was empty at the window's
-- first two events, 23 Nov 2026), so the wait does not depend on one more event: it ends with the reading or the window.
f:SetScript("OnUpdate", function(_, elapsed)
    waited = waited + elapsed
    if waited < WAIT then return end
    waited = 0
    if record() then f:Hide() end
end)
f:Hide()

local EVENTS = {
    TRADE_SKILL_SHOW = function() open, done = true, nil due() end,
    -- also at each craft and each filter: read again only for another profession
    TRADE_SKILL_LIST_UPDATE = function() if profession() ~= done then due() end end,
    TRADE_SKILL_CLOSE = function() open = nil f:Hide() end,
    NEW_RECIPE_LEARNED = function(recipe) learnt(plain(recipe)) due() end,
}
for name in pairs(EVENTS) do pcall(f.RegisterEvent, f, name) end
f:SetScript("OnEvent", function(_, event, ...) EVENTS[event](...) end)
