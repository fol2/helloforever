-- HelloLink / Recipes.lua
-- Saved, not on the strip: the recipes the character has learnt, by profession (#833; docs/STRIP.md, section 11). They
-- are read while a profession's window is open and kept in HelloLinkDB.recipes for a program that reads the saved file.
-- Only what the client says counts: with no answer nothing is written, and a recipe with no answer is in neither list.
local _, ns = ...
ns = ns or {}

local WAIT, TRIES = 0.5, 120   -- seconds between two tries while the window has no list yet; then the wait ends

local done            -- the profession read in the open window
local new = {}        -- the recipes learnt since the window opened
local waited, tries = 0, 0
local refused         -- why the last try wrote nothing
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

-- The open window's profession; nil when there is none (the client then gives profession 0, 23 Nov 2026).
local function profession()
    local _, info = ask("GetBaseProfessionInfo")
    local id = number(info, "professionID")
    if id and id > 0 then return id, info end
end

-- nil when the list is whole and the character's own; else the call that did not say so. Each must be the client's own
-- answer: a window that may be another player's is never read.
local function blocked()
    local ok, yes = ask("IsTradeSkillReady")
    if not ok or yes ~= true then return "IsTradeSkillReady" end
    for _, name in ipairs({ "IsDataSourceChanging", "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember",
        "IsNPCCrafting" }) do
        local answered, v = ask(name)
        if not answered or v then return name end
    end
end

-- Whose recipe it is, as the client says: true for profession `id`, false for another one, nil with no answer.
local function belongs(recipe, id)
    local _, info = ask("GetProfessionInfoByRecipeID", recipe)
    local own = number(info, "professionID")
    if not own or own == 0 then return nil end
    return own == id or number(info, "parentProfessionID") == id
end

local function now()
    local ok, at = pcall(_G.time)
    return ok and plain(at) or nil
end

local function saved()
    if type(_G.HelloLinkDB) ~= "table" then _G.HelloLinkDB = {} end
    return _G.HelloLinkDB
end

-- One reading of the open window into the saved data. nil when it was written, else why not.
local function record()
    local guid = ns.MyGuid()
    if not guid then return "no GUID" end
    local id, info = profession()
    if not id then return "no profession" end
    local why = blocked()
    if why then return why, id end
    local _, list = ask("GetAllRecipeIDs")
    if type(list) ~= "table" then return "GetAllRecipeIDs", id end
    local learned, notLearned = {}, {}
    for i = 1, #list do
        local recipe = number(list, i)
        local own = recipe and belongs(recipe, id)
        if own == false then return "another profession's recipe", id end   -- the list of the window before
        local _, r = ask("GetRecipeInfo", recipe)
        local has = type(r) == "table" and plain(r.learned)
        if own and type(r) == "table" and type(has) == "boolean" then
            local to = (has or new[recipe]) and learned or notLearned
            to[#to + 1] = recipe
        end
    end
    if #learned + #notLearned == 0 then return "no recipe", id end
    table.sort(learned)
    table.sort(notLearned)
    local db = saved()
    if type(db.recipes) ~= "table" then db.recipes = {} end
    if type(db.recipes[guid]) ~= "table" then db.recipes[guid] = {} end
    db.recipes[guid][id] = { at = now(), rank = number(info, "skillLevel"), max = number(info, "maxSkillLevel"),
        learned = learned, notLearned = notLearned }
    done = id
end

-- A recipe learnt, also with no window open: from the one list to the other. A recipe that no record lists stays out:
-- its profession is not guessed.
local function learnt(recipe)
    if type(recipe) ~= "number" then return end
    new[recipe] = true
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

local function start()
    waited, tries, refused = 0, 0, nil
    f:Show()
end

-- The end of the wait. A window that stayed unread leaves the reason of its last try, for a person (not an interface).
local function stop()
    f:Hide()
    if refused then saved().recipesUnread = refused end
    refused = nil
end

-- Shown only while a reading is due. The list comes at some time after the window opened (it was empty at the window's
-- first two events, 23 Nov 2026), so the wait does not depend on one more event: it ends with the reading, the window or
-- its last try. A later update of the list starts it again.
f:SetScript("OnUpdate", function(_, elapsed)
    waited = waited + elapsed
    if waited < WAIT then return end
    waited, tries = 0, tries + 1
    local why, id = record()
    refused = why and { at = now(), why = why, profession = id } or nil
    if not why or tries >= TRIES then stop() end
end)
f:Hide()

local EVENTS = {
    TRADE_SKILL_SHOW = function() done, new = nil, {} start() end,
    -- also at each craft and each filter: read again only for a profession not yet read
    TRADE_SKILL_LIST_UPDATE = function()
        local id = profession()
        if id and id ~= done then start() end
    end,
    TRADE_SKILL_CLOSE = function() done = nil stop() end,
    NEW_RECIPE_LEARNED = function(recipe)
        learnt(plain(recipe))
        if profession() then start() end
    end,
}
for name in pairs(EVENTS) do pcall(f.RegisterEvent, f, name) end
f:SetScript("OnEvent", function(_, event, ...) EVENTS[event](...) end)
