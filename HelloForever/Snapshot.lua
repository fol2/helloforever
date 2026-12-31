-- HelloForever / Snapshot.lua
-- Character snapshot + delta timeline for offline analysis, the play-session counters
-- behind the XP panel, the level log and the optional combat-log helper.
local addonName, ns = ...

local type, ipairs, pairs, tostring, tonumber, pcall, next = type, ipairs, pairs, tostring, tonumber, pcall, next
local rawget = rawget
local floor, min, huge = math.floor, math.min, math.huge
local GetTime, time = GetTime, time
local call, callAll, isSecret = ns.Call, ns.CallAll, ns.IsSecret
local sort = table.sort

----------------------------------------------------------------------
-- 1. Snapshot collectors
----------------------------------------------------------------------
local INVENTORY_SLOTS = {
    {1, "head"}, {2, "neck"}, {3, "shoulder"}, {4, "shirt"}, {5, "chest"},
    {6, "waist"}, {7, "legs"}, {8, "feet"}, {9, "wrist"}, {10, "hands"},
    {11, "finger1"}, {12, "finger2"}, {13, "trinket1"}, {14, "trinket2"},
    {15, "back"}, {16, "mainhand"}, {17, "offhand"}, {18, "ranged"}, {19, "tabard"},
}

-- Which API branch each collector used (filled during collect*, shown by /hello debug)
local lastApiUsed = {}

-- The collectors return nil when the client withheld a value (nil, failed or secret) that the
-- last read has: the section then keeps that read and says stale.

local STAT_IDS = { str = 1, agi = 2, sta = 3, int = 4, spi = 5 }

local function collectStats(prev)
    local s, withheld = {}, false
    local function put(key, fn, v)
        s[key] = v
        -- a getter this client does not have withholds nothing
        if v == nil and type(fn) == "function" and prev and prev[key] ~= nil then withheld = true end
    end
    for key, i in pairs(STAT_IDS) do
        local r = callAll(UnitStat, "player", i) or { n = 0 } -- the base, then the effective stat
        put(key, UnitStat, r[min(r.n, 2)])
    end
    local base, pos, neg = call(UnitAttackPower, "player")
    put("ap", UnitAttackPower, base and pos and neg and base + pos + neg)
    base, pos, neg = call(UnitRangedAttackPower, "player")
    put("rangedAP", UnitRangedAttackPower, base and pos and neg and base + pos + neg)
    put("crit", GetCritChance, (call(GetCritChance)))
    put("rangedCrit", GetRangedCritChance, (call(GetRangedCritChance)))
    put("hit", GetHitModifier, (call(GetHitModifier)))
    put("spellHit", GetSpellHitModifier, (call(GetSpellHitModifier)))
    put("dodge", GetDodgeChance, (call(GetDodgeChance)))
    put("parry", GetParryChance, (call(GetParryChance)))
    put("block", GetBlockChance, (call(GetBlockChance)))
    put("armor", UnitArmor, (call(UnitArmor, "player")))
    if withheld or next(s) == nil then return nil end
    return s
end

local function collectEquipped(prev)
    local eq = {}
    local count = 0
    for i = 1, #INVENTORY_SLOTS do
        local slot, name = INVENTORY_SLOTS[i][1], INVENTORY_SLOTS[i][2]
        local link = call(GetInventoryItemLink, "player", slot)
        if link then
            eq[name] = link
            count = count + 1
        else
            local id = call(GetInventoryItemID, "player", slot)
            if id then
                eq[name] = "item:" .. tostring(id)
                count = count + 1
            end
        end
    end
    lastApiUsed.equipped = "GetInventoryItemLink+ID"
    lastApiUsed.equippedCount = count
    -- never wipe a populated equipped table with an empty one
    if count == 0 and prev and next(prev) ~= nil then return nil end
    return eq
end

-- Talents.
-- WoW Forever (TOC 16001) has NO classic GetTalentInfo/GetNumTalentTabs. Talents are a
-- C_Traits tree in a config of type Enum.TraitConfigType.CamelotCombat (4), one tree per
-- class; the three classic "tabs" are trait GROUPS of that tree. Blizzard's own Camelot
-- talent frame (wow-ui-source `forever` branch,
-- Blizzard_PlayerSpells/Camelot/ClassTalents/Blizzard_ClassTalentsFrame.lua) gets the
-- config via C_SpecializationInfo.GetCombatConfigIDForSpecGroup(GetActiveSpecGroup()),
-- tabs via C_Traits.GetGroupDisplayInfoByTreeID(treeID), points per tab via
-- C_Traits.GetGroupCurrencyInfo. Snapshot-only (never on the tick). Returns:
--   { src, configID, configType, configName, treeID, spent, unspent,
--     spec = {index,id,name,role},
--     tabs = { {g=groupID, name, points, order} },
--     nodes = { {n=nodeID, r=rank, m=maxRanks, s=spellID, name, g=tabGroupID} } }  -- purchased only
local function spellNameOf(spellID)
    if not spellID then return nil end
    local CS = _G.C_Spell
    if type(CS) == "table" then
        local n = call(CS.GetSpellName, spellID)
        if n then return n end
        local info = call(CS.GetSpellInfo, spellID)
        if type(info) == "table" and info.name then return info.name end
    end
    return (call(_G.GetSpellInfo, spellID)) -- legacy global, absent on Forever
end
ns.SpellName = spellNameOf

local function collectTalents()
    local out = { nodes = {}, tabs = {} }
    lastApiUsed.talents = "none"
    lastApiUsed.talentTabs = 0
    lastApiUsed.talentLeaves = 0
    lastApiUsed.talentNodesScanned = 0
    lastApiUsed.talentFirst = nil

    -- Spec (on Forever the "spec" is class-level, e.g. Warrior specID 1491, pointsSpent 0)
    local SI = _G.C_SpecializationInfo
    local getSpec = (type(SI) == "table" and SI.GetSpecialization) or _G.GetSpecialization
    local getSpecInfo = (type(SI) == "table" and SI.GetSpecializationInfo) or _G.GetSpecializationInfo
    local specIndex = call(getSpec)
    if type(specIndex) == "number" and specIndex > 0 then
        local id, name, _, _, role = call(getSpecInfo, specIndex)
        out.spec = { index = specIndex, id = id, name = name, role = role }
    end

    -- The trait tree. Its config, points spent or nodes not given: nil, never an empty build (a real
    -- respec still answers, with no nodes). A secret among them raises in the arithmetic: the same.
    local TR = _G.C_Traits
    if type(TR) == "table" and type(TR.GetConfigInfo) == "function" then
        local configID, src
        if type(SI) == "table" and SI.GetCombatConfigIDForSpecGroup then
            local grp = call(SI.GetActiveSpecGroup) or 1
            configID = call(SI.GetCombatConfigIDForSpecGroup, grp)
            src = "SpecInfo.GetCombatConfigIDForSpecGroup"
        end
        if not configID and type(_G.C_ClassTalents) == "table" then
            configID = call(_G.C_ClassTalents.GetActiveConfigID)
            src = "C_ClassTalents.GetActiveConfigID"
        end
        local cfg = configID and call(TR.GetConfigInfo, configID)
        if type(cfg) == "table" and type(cfg.treeIDs) == "table" and cfg.treeIDs[1] then
            local treeID = cfg.treeIDs[1]
            out.src = src .. "+C_Traits"
            out.configID, out.configType, out.configName, out.treeID = configID, cfg.type, cfg.name, treeID
            lastApiUsed.talents = out.src
            lastApiUsed.talentConfigType = cfg.type

            -- Tabs = trait groups of the tree
            local groupSet, groupIDs = {}, {}
            local disp = call(TR.GetGroupDisplayInfoByTreeID, treeID)
            if type(disp) == "table" then
                for _, d in ipairs(disp) do
                    if d.groupID then
                        groupSet[d.groupID] = #out.tabs + 1
                        groupIDs[#groupIDs + 1] = d.groupID
                        out.tabs[#out.tabs + 1] = { g = d.groupID, name = d.displayName, order = d.orderIndex }
                    end
                end
            end
            if #groupIDs > 0 then
                local gc = call(TR.GetGroupCurrencyInfo, configID, groupIDs)
                if type(gc) == "table" then -- not read: the tabs have no points, never 0
                    for _, tab in ipairs(out.tabs) do tab.points = 0 end
                    for _, gi in ipairs(gc) do -- groups with 0 spent are omitted
                        local idx = groupSet[gi.traitNodeGroupID]
                        local ci = type(gi.currencyInfos) == "table" and gi.currencyInfos[1]
                        if idx then out.tabs[idx].points = ci and ns.Plain(ci.spent) end
                    end
                end
            end
            lastApiUsed.talentTabs = #out.tabs

            -- Spent / unspent across the whole tree
            local tc = call(TR.GetTreeCurrencyInfo, configID, treeID, false)
            if type(tc) == "table" and type(tc[1]) == "table" then
                out.spent = ns.Plain(tc[1].spent)
                out.unspent = ns.Plain(tc[1].quantity)
            end

            -- Purchased nodes
            local nodeIDs = call(TR.GetTreeNodes, treeID)
            if out.spent == nil or type(nodeIDs) ~= "table" then return nil end
            lastApiUsed.talentNodesScanned = #nodeIDs
            local sum = 0
            for _, nodeID in ipairs(nodeIDs) do
                local ni = call(TR.GetNodeInfo, configID, nodeID)
                local rank = type(ni) == "table" and (ni.activeRank or ni.ranksPurchased)
                if not rank then return nil end
                sum = sum + rank
                if rank > 0 then
                    local entryID = (ni.activeEntry and ni.activeEntry.entryID)
                        or (type(ni.entryIDs) == "table" and ni.entryIDs[1])
                    local spellID, name
                    local ei = entryID and call(TR.GetEntryInfo, configID, entryID)
                    local def = ei and ei.definitionID and call(TR.GetDefinitionInfo, ei.definitionID)
                    if type(def) == "table" then
                        spellID = def.overriddenSpellID or def.spellID
                        name = def.overrideName or spellNameOf(spellID)
                    end
                    local g
                    if type(ni.groupIDs) == "table" then -- tab group is not always first
                        for _, gid in ipairs(ni.groupIDs) do
                            if groupSet[gid] then g = gid break end
                        end
                    end
                    out.nodes[#out.nodes + 1] = {
                        n = nodeID, r = rank, m = ni.maxRanks, s = spellID, name = name, g = g,
                    }
                end
            end
            if sum ~= out.spent then return nil end -- a part of the tree only (as ns.TalentNodes in HelloLink/Strip.lua)
            lastApiUsed.talentLeaves = #out.nodes
        end
    end

    if not out.src then return nil end

    -- Unspent fallback
    if out.unspent == nil then
        local u = call(_G.UnitCharacterPoints, "player")
        if type(u) ~= "number" then u = call(_G.GetUnspentTalentPoints) end
        if type(u) == "number" then out.unspent = u end
    end
    lastApiUsed.talentUnspent = out.unspent

    local first = {}
    for i = 1, min(3, #out.nodes) do
        local nd = out.nodes[i]
        first[i] = tostring(nd.name or nd.s or nd.n) .. " " .. tostring(nd.r) .. "/" .. tostring(nd.m)
    end
    lastApiUsed.talentFirst = table.concat(first, ", ")
    return out
end

local function collectSkills()
    local skills = {}
    lastApiUsed.skills = "none"
    lastApiUsed.skillCount = 0

    -- Branch A: C_SkillInfo (this client's, seen in /hello debug on 16 Nov 2026). A count, a
    -- line, a rank or a maximum the client cannot give (missing, failed or secret), or a count
    -- of 0 (every character has skill lines), makes the whole read unknown: nil, so the section keeps its last read and says stale. A maximum
    -- of 0, or a list without that line, would be a false value (#157). The strip's skills
    -- object reads the same lines as strictly and was read whole in the game.
    local SI = _G.C_SkillInfo
    if type(SI) == "table" and type(SI.GetNumSkillLines) == "function" then
        lastApiUsed.skills = "C_SkillInfo"
        local n = call(SI.GetNumSkillLines)
        if type(n) ~= "number" then return nil end
        for i = 1, n do
            local info = call(SI.GetSkillLineInfo, i)
            if type(info) ~= "table" or ns.IsSecret(info.name) or ns.IsSecret(info.isHeader) then return nil end
            if info.name and not info.isHeader then
                local rank, max = info.rank, info.maxRank
                if rank == nil then rank = info.skillRank end
                if max == nil then max = info.skillMaxRank end
                if ns.IsSecret(rank) or ns.IsSecret(max) or type(rank) ~= "number" or type(max) ~= "number"
                    or type(info.name) ~= "string" then
                    return nil
                end
                -- id / cat tell a profession from a class or weapon line offline; the rest
                -- of the API table (16 fields per line) was a debugging aid and is not kept.
                skills[#skills + 1] = {
                    name = info.name,
                    rank = rank,
                    max = max,
                    id = type(info.skillID) == "number" and info.skillID or nil,
                    cat = type(info.skillLineCategoryID) == "number" and info.skillLineCategoryID or nil,
                }
            end
        end
        lastApiUsed.skillCount = #skills
        return #skills > 0 and skills or nil
    end

    -- Branch B: GetProfessions / GetProfessionInfo (Cataclysm+)
    if type(_G.GetProfessions) == "function" and type(_G.GetProfessionInfo) == "function" then
        lastApiUsed.skills = "GetProfessions"
        -- GetProfessions returns up to 5 indices (prof1, prof2, archaeology, fishing, cooking)
        local idxs = callAll(_G.GetProfessions) or {}
        for i = 1, (idxs.n or 0) do
            local idx = idxs[i]
            if type(idx) == "number" then
                local raw = callAll(_G.GetProfessionInfo, idx) or {}
                -- name, icon, skillLevel, maxSkillLevel, numAbilities, spelloffset, skillLine, ...
                if type(raw[1]) == "string" then
                    skills[#skills + 1] = {
                        name = raw[1],
                        rank = type(raw[3]) == "number" and raw[3] or 0,
                        max = type(raw[4]) == "number" and raw[4] or 0,
                        id = type(raw[7]) == "number" and raw[7] or nil,
                    }
                end
            end
        end
        lastApiUsed.skillCount = #skills
    end

    return #skills > 0 and skills or nil
end

-- A list with no whole faction row is no read: nil. With every header closed the client lists headers only, so the
-- last read stays, stale, until the player opens one: an empty list would say that the character has no reputation.
local function collectReputations()
    local reps = {}
    local function add(name, standing, value, lo, hi)
        if not (name and standing and value and lo and hi) then return false end
        reps[#reps + 1] = { name = name, standing = standing, value = value, min = lo, max = hi }
        return true
    end
    lastApiUsed.reputations = "none"
    local R = _G.C_Reputation
    if type(R) == "table" and type(R.GetNumFactions) == "function"
        and type(R.GetFactionDataByIndex) == "function" then
        lastApiUsed.reputations = "C_Reputation"
        for i = 1, call(R.GetNumFactions) or 0 do
            local fd = call(R.GetFactionDataByIndex, i)
            if type(fd) ~= "table" then return nil end
            for _, v in pairs(fd) do if isSecret(v) then return nil end end
            if not fd.isHeader and not add(fd.name, fd.reaction or fd.standingID, fd.currentStanding or fd.barValue,
                fd.currentReactionThreshold or fd.barMin, fd.nextReactionThreshold or fd.barMax) then return nil end
        end
    else
        lastApiUsed.reputations = "GetFactionInfo"
        for i = 1, call(_G.GetNumFactions) or 0 do
            local raw = callAll(_G.GetFactionInfo, i)
            if not raw or not raw[9] and not add(raw[1], raw[3], raw[6], raw[4], raw[5]) then return nil end
        end
    end
    lastApiUsed.repCount = #reps
    return #reps > 0 and reps or nil
end

-- Quest complete flag. Forever's C_QuestLog.GetInfo (1.60.1) has NO isComplete
-- field — treating missing as false marked every log quest incomplete. Prefer
-- APIs documented to mean "in the log and ready to turn in":
--   IsQuestComplete / C_QuestLog.IsComplete (log, ready)
--   GetQuestLogTitle return 6 on Classic 1.13 / 6.0+: 1 ready, -1 failed, nil else
--   C_QuestLog.IsQuestFlaggedCompleted / GetAllCompletedQuestIDs (turned-in history)
--   GetQuestLogLeaderBoard / C_QuestLog.GetQuestObjectives (progress)
-- "Defias Trapper slain: 3/8" -> 3, 8 (the counts are digits in every locale).
local function countsFromText(text)
    if type(text) ~= "string" then return nil, nil end
    local have, need = text:match("(%d+)%s*/%s*(%d+)")
    return tonumber(have), tonumber(need)
end

-- Returns the objective rows, how many are finished, how many there are, and whether
-- any of them has moved at all. Finished objectives are counted, never summed kill
-- counts: "10/10 boars, 0/1 talk to X" is one of two, not ten of eleven.
local function questObjectives(logIndex, questID)
    local out, done, progress = {}, 0, false
    local function add(text, typ, finished, have, need)
        if type(have) ~= "number" or type(need) ~= "number" then
            local h, n = countsFromText(text)
            if type(have) ~= "number" then have = h end
            if type(need) ~= "number" then need = n end
        end
        finished = finished and true or false
        out[#out + 1] = { text = text, type = typ, finished = finished, have = have, need = need }
        if finished then done = done + 1 end
        if finished or (type(have) == "number" and have > 0) then progress = true end
    end
    local QL = _G.C_QuestLog
    if questID and type(QL) == "table" and type(QL.GetQuestObjectives) == "function" then
        local objs = call(QL.GetQuestObjectives, questID)
        if type(objs) == "table" then
            for i = 1, #objs do
                local o = objs[i]
                if type(o) == "table" then add(o.text, o.type, o.finished, o.numFulfilled, o.numRequired) end
            end
            return out, done, #out, progress
        end
    end
    local n = call(_G.GetNumQuestLeaderBoards, logIndex)
    if type(n) ~= "number" then n = 0 end
    for i = 1, n do
        local text, typ, finished = call(_G.GetQuestLogLeaderBoard, i, logIndex)
        add(text, typ, finished)
    end
    return out, done, #out, progress
end

local function questReadyFlag(questID, logIndex, info)
    -- Only trust GetInfo.isComplete when the field is actually present.
    if type(info) == "table" and info.isComplete ~= nil then return info.isComplete end
    local QL = _G.C_QuestLog
    if questID and type(QL) == "table" and type(QL.IsComplete) == "function" then
        local v = call(QL.IsComplete, questID)
        if v ~= nil then return v end
    end
    if questID then
        local v = call(_G.IsQuestComplete, questID)
        if v ~= nil then return v end
    end
    if type(_G.GetQuestLogTitle) ~= "function" then return nil end
    local raw = callAll(_G.GetQuestLogTitle, logIndex) or {}
    -- Classic 1.13 / 6.0+: title, level, suggestedGroup, isHeader, isCollapsed, isComplete
    -- Pre-6.0 1.12: title, level, questTag, suggestedGroup, isHeader, isCollapsed, isComplete
    if type(raw[4]) == "boolean" then return raw[6] end
    if type(raw[7]) == "number" or raw[7] == nil and type(raw[5]) == "boolean" then return raw[7] end
    return raw[6]
end

local function questFlaggedCompleted(questID)
    if not questID then return nil end
    local QL = _G.C_QuestLog
    if type(QL) == "table" and type(QL.IsQuestFlaggedCompleted) == "function" then
        local v = call(QL.IsQuestFlaggedCompleted, questID)
        if v ~= nil then return v and true or false end
    end
    local v = call(_G.IsQuestFlaggedCompleted, questID)
    if v ~= nil then return v and true or false end
    return nil
end

-- Turned-in history. Returns the id list (ascending, at most COMPLETED_CAP ids) and how
-- many ids the client reported, or nil when this client has no history API.
local COMPLETED_CAP = 4000

local function allCompletedIDs()
    local QL = _G.C_QuestLog
    if type(QL) == "table" and type(QL.GetAllCompletedQuestIDs) == "function" then
        local ids = call(QL.GetAllCompletedQuestIDs)
        if type(ids) == "table" then
            lastApiUsed.questHistory = "C_QuestLog.GetAllCompletedQuestIDs"
            local out, total = {}, #ids
            for i = 1, min(total, COMPLETED_CAP) do out[i] = ids[i] end
            return out, total
        end
    end
    local t = call(_G.GetQuestsCompleted)
    if type(t) == "table" then
        lastApiUsed.questHistory = "GetQuestsCompleted"
        local out = {}
        for id, yes in pairs(t) do
            if yes and type(id) == "number" then out[#out + 1] = id end
        end
        sort(out)
        local total = #out
        for i = total, COMPLETED_CAP + 1, -1 do out[i] = nil end
        return out, total
    end
    lastApiUsed.questHistory = "none"
    return nil, nil
end

-- Quest ids handed in this session (QUEST_TURNED_IN). A repeatable quest is never
-- flagged completed, so without this its turn-in would look like an abandon.
local handedIn = {}

-- Was this quest turned in? true / false, or nil when the client cannot say (no id, or
-- no history API). `set` is the turned-in list as a lookup; `whole` is true when that
-- list is not truncated, so an id missing from it really is not completed.
local function turnedIn(id, set, whole)
    if type(id) ~= "number" then return nil end
    if handedIn[id] or (set and set[id]) then return true end
    local v = questFlaggedCompleted(id)
    if v ~= nil then return v end
    if set and whole then return false end
    return nil
end

local function questWatchKey(id, title)
    if type(id) == "number" and id > 0 then return "q" .. id end
    return "t" .. tostring(title or "?")
end

local ABANDONED_CAP = 40
local EMPTY_AGAIN = 10 -- s after an empty log that was not taken: read it again
local emptySince       -- GetTime() of that read

-- `full` is true for a whole-character snapshot; the quest-log event path passes false
-- and re-reads the turned-in history only when a quest left the log.
local function collectQuests(prevQ, full)
    local log, seen = {}, {}
    lastApiUsed.quests = "none"
    lastApiUsed.questCount = 0
    local QL = _G.C_QuestLog

    local function addLog(logIndex, title, level, questID, info)
        if not title then return end
        local objs, done, tot, progress = questObjectives(logIndex, questID)
        local ready = questReadyFlag(questID, logIndex, info)
        local state = ns.ClassifyQuest({
            inLog = true,
            isComplete = ready,
            objectivesDone = done,
            objectivesTotal = tot,
            progress = progress,
            failed = type(QL) == "table" and call(QL.IsFailed, questID) == true,
        })
        log[#log + 1] = {
            id = questID, title = title, level = level or 0,
            state = state, objectives = objs,
        }
        seen[questWatchKey(questID, title)] = { id = questID, title = title, state = state }
        -- in the log again (a repeatable quest taken once more): an earlier hand-in no
        -- longer says anything about how this one ends
        if questID then handedIn[questID] = nil end
    end

    local unread = false -- no count, or a line the client counts and does not give
    if type(QL) == "table" and type(QL.GetNumQuestLogEntries) == "function" then
        local n = call(QL.GetNumQuestLogEntries)
        unread = n == nil
        for i = 1, n or 0 do
            local info = call(QL.GetInfo, i)
            if type(info) ~= "table" or not info.title then
                unread = true
            elseif not info.isHeader then
                local level = info.level
                if (not level or level == 0) and type(_G.GetQuestLogTitle) == "function" then
                    local raw = callAll(_G.GetQuestLogTitle, i) or {}
                    if type(raw[2]) == "number" and raw[2] > 0 then level = raw[2] end
                end
                addLog(i, info.title, level, info.questID, info)
            end
        end
        if #log > 0 then lastApiUsed.quests = "C_QuestLog.GetInfo" end
    end

    if #log == 0 then
        local n = call(_G.GetNumQuestLogEntries) or 0
        lastApiUsed.quests = "GetQuestLogTitle"
        for i = 1, n do
            local raw = callAll(_G.GetQuestLogTitle, i) or {}
            local title = type(raw[1]) == "string" and raw[1] or nil
            local level = type(raw[2]) == "number" and raw[2] or 0
            local isHeader = raw[4]
            -- 1.13/6.0: isHeader at 4 (boolean). 1.12: suggestedGroup at 4, isHeader at 5.
            if type(raw[4]) ~= "boolean" and type(raw[5]) == "boolean" then isHeader = raw[5] end
            -- Classic 1.13: isHeader at 4. 1.12: isHeader at 5. questID at 8 (3.3+/Classic).
            local questID = type(raw[8]) == "number" and raw[8] or nil
            if title and not isHeader then addLog(i, title, level, questID, nil) end
        end
    end
    lastApiUsed.questCount = #log
    if #log == 0 and unread then return nil end -- not an empty log, however often it is read

    local c = ns.Char()
    local watch = c.questWatch
    if type(watch) ~= "table" then watch = {} end
    local left -- quests that were in the log at the last read and are not now
    for k, prev in pairs(watch) do
        if not seen[k] then
            left = left or {}
            left[#left + 1] = prev
        end
    end

    -- Turned-in history is thousands of ids on a levelled character, and QUEST_LOG_UPDATE
    -- fires on every objective tick: copy it again only when it can have changed.
    local prevIsV6 = type(prevQ) == "table" and (prevQ.log ~= nil or prevQ.abandoned ~= nil)
    local completed, completedTotal
    if full or left or not prevIsV6 or type(prevQ.completed) ~= "table" then
        completed, completedTotal = allCompletedIDs()
    else
        completed, completedTotal = prevQ.completed, prevQ.completedTotal
    end
    local completedSet
    local function isTurnedIn(id)
        if not completedSet and type(completed) == "table" then
            completedSet = {}
            for i = 1, #completed do completedSet[completed[i]] = true end
        end
        return turnedIn(id, completedSet, type(completed) == "table" and (completedTotal or 0) <= #completed)
    end

    -- Several quests gone at once, not handed in, and none left: a log that has not loaded, or a true end. The first
    -- such read is no answer (nil keeps the last log and its watch); a later one is, and it comes even with no event.
    local unsure = 0
    if #log == 0 and left then
        for i = 1, #left do if isTurnedIn(left[i].id) ~= true then unsure = unsure + 1 end end
    end
    if unsure > 1 then
        if not emptySince then
            emptySince = GetTime()
            ns.After(EMPTY_AGAIN, function() ns.AfterCombat("quests", ns.PatchQuests) end)
        end
        if GetTime() == emptySince then return nil end
    end
    emptySince = nil

    -- Abandoned = left the log and the client says it was NOT turned in. A quest the
    -- client cannot vouch for either way is not recorded (never guessed). An entry is
    -- dropped again once the quest is back in the log or shows up as turned in: the
    -- completed flag can lag a turn-in, and a log that had not loaded yet looks empty.
    local abandoned = {}
    local prevAb = prevIsV6 and prevQ.abandoned
    if type(prevAb) == "table" then
        local lateTurnIn = false
        for i = 1, #prevAb do
            local e = prevAb[i]
            if type(e) == "table" and not seen[questWatchKey(e.id, e.title)] then
                if isTurnedIn(e.id) == true then
                    lateTurnIn = true
                else
                    abandoned[#abandoned + 1] = e
                end
            end
        end
        -- the flag arrived after the quest left the log: a reused history list lacks it
        if lateTurnIn and completed == prevQ.completed then
            completed, completedTotal = allCompletedIDs()
            completedSet = nil
        end
    end
    if left then
        local now = time()
        for i = 1, #left do
            local prev = left[i]
            if isTurnedIn(prev.id) == false then
                abandoned[#abandoned + 1] = { id = prev.id, title = prev.title, observedAt = now }
            end
        end
    end
    -- An empty log cuts nothing: if it was only slow to load, its quests leave this list again at the next read.
    if #log > 0 then ns.TrimHead(abandoned, ABANDONED_CAP, 0) end
    c.questWatch = seen

    return {
        log = log,
        completed = completed,           -- nil = this client has no history API
        completedTotal = completedTotal, -- > #completed when the list was capped
        abandoned = abandoned,
    }
end

local function collectQuestsFull(prevQ)
    return collectQuests(prevQ, true)
end

local function collectBags()
    lastApiUsed.bags = "none"
    lastApiUsed.bagCount = 0
    local CC = _G.C_Container
    local getSlots, getLink, getInfo
    if type(CC) == "table" and type(CC.GetContainerNumSlots) == "function" then
        lastApiUsed.bags = "C_Container"
        getSlots = function(b) return call(CC.GetContainerNumSlots, b) end
        getLink = type(CC.GetContainerItemLink) == "function"
            and function(b, s) return call(CC.GetContainerItemLink, b, s) end
        getInfo = type(CC.GetContainerItemInfo) == "function"
            and function(b, s) return call(CC.GetContainerItemInfo, b, s) end
    elseif type(_G.GetContainerNumSlots) == "function" then
        lastApiUsed.bags = "GetContainerNumSlots"
        getSlots = function(b) return call(_G.GetContainerNumSlots, b) end
        getLink = function(b, s) return call(_G.GetContainerItemLink, b, s) end
    else
        return nil
    end
    local nBags = 4
    if type(_G.NUM_BAG_SLOTS) == "number" then nBags = _G.NUM_BAG_SLOTS end
    local CI = _G.Constants and _G.Constants.InventoryConstants
    if type(CI) == "table" and type(CI.NumBagSlots) == "number" then nBags = CI.NumBagSlots end
    -- A bag whose size, or an item whose count, the client cannot give (nil or secret) makes
    -- the whole read unknown: nil, so the section keeps its last read and says stale. A count
    -- of 1 or a bag of no slots in its place would be a false value in the saved data.
    local items = {}
    for bag = 0, nBags do
        local slots = getSlots(bag)
        if type(slots) ~= "number" then return nil end
        for slot = 1, slots do
            local id, count, link
            if getInfo then
                local info = getInfo(bag, slot)
                if type(info) == "table" then
                    id, count, link = info.itemID, info.stackCount, info.hyperlink
                end
            end
            if not link and getLink then link = getLink(bag, slot) end
            if not id then id = call(_G.GetContainerItemID, bag, slot) end
            if not count and type(_G.GetContainerItemInfo) == "function" then
                local raw = callAll(_G.GetContainerItemInfo, bag, slot)
                count = raw and raw[2]
            end
            if link or id then
                if ns.IsSecret(count) or type(count) ~= "number" then return nil end
                items[#items + 1] = { bag = bag, slot = slot, id = id, count = count, link = link }
            end
        end
    end
    lastApiUsed.bagCount = #items
    return items
end

-- Hunter pet. Classic-era APIs only (plus Forever replacements of those
-- APIs: C_SpellBook.HasPetSpells for HasPetSpells). C_StableInfo /
-- C_PetJournal are not Classic-era and are not used. Anything the client
-- does not return is stored as "unknown", never guessed.
-- Permanent hunter pet (HasPetUI isHunterPet) is kept separate from a
-- temporary summon (UnitExists("pet") without isHunterPet), e.g. Summon Hawk.
local PET_ACTION_SLOTS = 10

local function petRank(name, sub, spellID)
    local s = sub
    if (not s or s == "") and spellID then
        local CS = _G.C_Spell
        if type(CS) == "table" and type(CS.GetSpellSubtext) == "function" then
            s = call(CS.GetSpellSubtext, spellID)
        end
        if not s or s == "" then s = call(_G.GetSpellSubtext, spellID) end
    end
    if type(s) == "string" then
        local n = s:match("(%d+)")
        if n then return tonumber(n) end
    end
    if type(name) == "string" then
        local n = name:match("[Rr]ank%s*(%d+)")
        if n then return tonumber(n) end
    end
    return "unknown"
end

local function petAutocastByName()
    local map = {}
    for i = 1, PET_ACTION_SLOTS do
        local raw = callAll(_G.GetPetActionInfo, i)
        if type(raw) == "table" and type(raw[1]) == "string" then
            map[raw[1]] = {
                slot = i,
                autocastAllowed = raw[5] and true or false,
                autocast = raw[6] and true or false,
                spellID = raw[7],
                isToken = raw[3] and true or false,
            }
        end
    end
    return map
end

local function collectPetAbilities()
    local abilities, src = {}, "none"
    local n, token
    local SB = _G.C_SpellBook
    local petBank = 1
    local E = _G.Enum
    if type(E) == "table" and type(E.SpellBookSpellBank) == "table" and type(E.SpellBookSpellBank.Pet) == "number" then
        petBank = E.SpellBookSpellBank.Pet
    end
    if type(SB) == "table" and type(SB.HasPetSpells) == "function" then
        n, token = call(SB.HasPetSpells)
        src = "C_SpellBook.HasPetSpells"
    elseif type(_G.HasPetSpells) == "function" then
        n, token = call(_G.HasPetSpells)
        src = "HasPetSpells"
    end
    local autocast = petAutocastByName()
    if type(n) == "number" and n > 0 then
        for i = 1, n do
            local name, sub, spellID
            if src:find("C_SpellBook", 1, true) and type(SB.GetSpellBookItemName) == "function" then
                name, sub = call(SB.GetSpellBookItemName, i, petBank)
                if type(SB.GetSpellBookItemType) == "function" then
                    local _, sid = call(SB.GetSpellBookItemType, i, petBank)
                    if type(sid) == "number" then spellID = sid end
                end
            else
                name, sub, spellID = call(_G.GetSpellBookItemName, i, "pet")
                if not name then name, sub, spellID = call(_G.GetSpellName, i, "pet") end
            end
            if type(name) == "string" and name ~= "" then
                local ac = autocast[name]
                abilities[#abilities + 1] = {
                    name = name,
                    rank = petRank(name, sub, spellID or (ac and ac.spellID)),
                    spellID = spellID or (ac and ac.spellID) or "unknown",
                    autocast = ac and ac.autocast or (ac == nil and "unknown" or false),
                    slot = ac and ac.slot or nil,
                    sub = (type(sub) == "string" and sub ~= "") and sub or nil,
                }
            end
        end
    elseif next(autocast) then
        src = src == "none" and "GetPetActionInfo" or src
        for name, ac in pairs(autocast) do
            if not ac.isToken then
                abilities[#abilities + 1] = {
                    name = name,
                    rank = petRank(name, nil, ac.spellID),
                    spellID = ac.spellID or "unknown",
                    autocast = ac.autocast,
                    slot = ac.slot,
                }
            end
        end
    end
    lastApiUsed.petAbilities = src
    lastApiUsed.petAbilityCount = #abilities
    lastApiUsed.petToken = token
    return abilities
end

local function collectPet()
    lastApiUsed.pet = "none"
    local exists = call(_G.UnitExists, "pet")
    local hasUI, isHunter = call(_G.HasPetUI)
    local kind
    if isHunter == true then
        kind = "hunter"
    elseif hasUI == true then
        kind = "minion"
    elseif exists == true then
        kind = "temporary"
    elseif exists == false or hasUI == false then
        kind = "none"
    else
        -- HasPetUI / UnitExists missing: do not guess a hunter pet
        lastApiUsed.pet = "unavailable"
        return nil
    end
    lastApiUsed.pet = "HasPetUI+UnitExists"
    if kind == "none" then
        return { kind = "none" }
    end
    local family, familyId = call(_G.UnitCreatureFamily, "pet")
    local hap, hapPct, loyalty = call(_G.GetPetHappiness)
    local tpTotal, tpSpent = call(_G.GetPetTrainingPoints)
    local xp, xpNext = call(_G.GetPetExperience)
    local function unk(v)
        if v == nil then return "unknown" end
        return v
    end
    local training = "unknown"
    if type(tpTotal) == "number" then
        training = { total = tpTotal, spent = tpSpent }
    end
    local xpT = "unknown"
    if type(xp) == "number" then
        xpT = { curr = xp, next = xpNext }
    end
    return {
        kind = kind,
        name = unk(call(UnitName, "pet")),
        family = unk(family),
        familyId = familyId,
        level = unk(call(UnitLevel, "pet")),
        happiness = unk(hap),
        happinessDamagePct = unk(hapPct),
        loyaltyRate = unk(loyalty),
        training = training,
        xp = xpT,
        hasUI = hasUI == true,
        isHunterPet = (isHunter == nil) and "unknown" or (isHunter and true or false),
        abilities = collectPetAbilities(),
        icon = unk(call(_G.GetPetIcon)),
    }
end

----------------------------------------------------------------------
-- Time played: TIME_PLAYED_MSG arrives once after login; later reads add the time
-- elapsed since, so snapshots and the level log carry current values.
----------------------------------------------------------------------
local played = { total = nil, level = nil, at = nil, levelAt = nil }

-- Returns total seconds played, seconds played this level (either may be nil).
local function playedNow()
    local now = GetTime()
    local total = played.total and (played.total + (now - (played.at or now)))
    local level = played.level and (played.level + (now - (played.levelAt or now)))
    return total and floor(total + 0.5), level and floor(level + 0.5)
end

local function timePlayedTable(prev)
    local total, level = playedNow()
    return {
        total = total or (prev and prev.total),
        level = level or (prev and prev.level),
    }
end

-- Writes snap.timePlayed. Fresh only when the client's own counter is known this
-- session; values carried over from the previous snapshot are stale, not "ok". `prevT`
-- is the previous snapshot's own time, the best known for a pre-0.6.0 carry-over.
local function stampPlayed(snap, prev, prevT)
    local live = playedNow()
    local tp = timePlayedTable(prev and prev.timePlayed)
    snap.timePlayed = tp
    if live then
        ns.SetFresh(snap, "timePlayed", "ok")
    elseif tp.total then
        local pf = prev and prev.freshness and prev.freshness.timePlayed
        ns.SetFresh(snap, "timePlayed", "stale", pf and pf.observedAt or prevT)
    else
        ns.SetFresh(snap, "timePlayed", "unavailable")
    end
end

local function zoneText()
    return call(GetRealZoneText) or call(GetZoneText)
end

local function atLevelCap()
    local lvl = call(UnitLevel, "player")
    if type(lvl) ~= "number" or lvl <= 0 then return false end
    if call(_G.IsPlayerAtEffectiveMaxLevel) == true then return true end
    local cap = call(_G.GetMaxLevelForPlayerExpansion) or call(_G.GetMaxPlayerLevel)
    return type(cap) == "number" and cap > 0 and lvl >= cap
end

-- A read of money==0 AND xp==0 AND xpMax==0 is the logout wipe, not real data. A
-- level-capped character legitimately reads xp==0 / xpMax==0, so that pair only counts
-- as real when the client still reports a capped level and some money.
local function isValidXPMoney(xp, xpMax, money)
    if xp == nil and xpMax == nil and money == nil then return false end
    local x = xp or 0
    local xm = xpMax or 0
    if x == 0 and xm == 0 then
        if money == 0 then return false end -- nil is money withheld, not the wipe
        return atLevelCap()
    end
    return true
end

-- A section whose value the client did not give now. Read before (`prev` has the whole value and its time): stale,
-- with that time, and true. Never read: unavailable, with no time, and false.
local function withheld(snap, name, prev, value)
    local at
    if prev and value ~= nil then
        local row = prev.freshness and prev.freshness[name]
        -- a snapshot written before 0.6.0 has no per-section times: its own time is the best known
        if prev.freshness then at = row and row.observedAt else at = prev.t end
    end
    ns.SetFresh(snap, name, at and "stale" or "unavailable", at)
    return at ~= nil
end

-- A collector that throws keeps the previous snapshot's value instead of losing it.
-- nil with no error means the API is missing (unavailable), not an empty result.
local function collectField(prev, field, fn)
    local ok, a = pcall(fn, prev and prev[field])
    if not ok then
        lastApiUsed[field .. "Err"] = tostring(a)
        if prev and prev[field] ~= nil then return prev[field], "stale" end
        return nil, "unavailable"
    end
    if a == nil then
        if prev and prev[field] ~= nil then return prev[field], "stale" end
        return nil, "unavailable"
    end
    return a, "ok"
end

local function putSection(snap, prev, name, field, value, status)
    if status == "ok" then
        snap[field] = value
        ns.SetFresh(snap, name, "ok")
    elseif prev and prev[field] ~= nil then
        snap[field] = prev[field]
        -- a snapshot written before 0.6.0 has no per-section times: its own time is the best known
        local at = prev.freshness and prev.freshness[name] and prev.freshness[name].observedAt
        ns.SetFresh(snap, name, "stale", at or prev.t)
    else
        snap[field] = value
        ns.SetFresh(snap, name, status or "unavailable")
    end
end

local function collectSnapshot(reason, prev)
    lastApiUsed = {}
    local className, classFile = call(UnitClass, "player")
    local raceName, raceFile = call(UnitRace, "player")
    local factionEn, factionLoc = call(UnitFactionGroup, "player")
    local xp = call(UnitXP, "player")
    local xpMax = call(UnitXPMax, "player")
    local money = call(GetMoney)
    local snap = {
        t = time(),
        reason = reason or "manual",
        name = call(UnitName, "player"),
        realm = call(GetRealmName),
        class = classFile or className,
        className = className,
        race = raceFile or raceName,
        raceName = raceName,
        faction = factionEn or factionLoc,
        subzone = call(GetSubZoneText),
        _apiUsed = lastApiUsed,
        _valid = isValidXPMoney(xp, xpMax, money),
    }
    local liveOK = snap._valid
    snap.level = call(UnitLevel, "player")
    snap.xp, snap.xpMax, snap.rested = xp, xpMax, call(GetXPExhaustion)
    snap.money = money
    snap.zone = zoneText()
    -- a read that is good as a whole can still lack one value: only its own section keeps the last one
    if liveOK and snap.level and xp and xpMax then
        ns.SetFresh(snap, "level", "ok")
    elseif withheld(snap, "level", prev, prev and prev.level and prev.xp and prev.xpMax) then
        snap.level, snap.xp, snap.xpMax, snap.rested = prev.level, prev.xp, prev.xpMax, prev.rested
    end
    if liveOK and money then
        ns.SetFresh(snap, "gold", "ok")
    elseif withheld(snap, "gold", prev, prev and prev.money) then
        snap.money = prev.money
    end
    if liveOK then
        ns.SetFresh(snap, "zone", "ok")
    elseif withheld(snap, "zone", prev, prev and prev.zone) then
        snap.zone, snap.subzone = prev.zone, prev.subzone
    end
    local stats, st = collectField(prev, "stats", collectStats)
    putSection(snap, prev, "stats", "stats", stats, st)
    local eq, est = collectField(prev, "equipped", collectEquipped)
    putSection(snap, prev, "gear", "equipped", eq, est)
    local bags, bst = collectField(prev, "bags", collectBags)
    putSection(snap, prev, "bags", "bags", bags, bst)
    local tal, tst = collectField(prev, "talents", collectTalents)
    putSection(snap, prev, "talents", "talents", tal, tst)
    local sk, sst = collectField(prev, "skills", collectSkills)
    putSection(snap, prev, "professions", "skills", sk, sst)
    local rep, rst = collectField(prev, "reputations", collectReputations)
    putSection(snap, prev, "reputation", "reputations", rep, rst)
    local q, qst = collectField(prev, "quests", collectQuestsFull)
    putSection(snap, prev, "quests", "quests", q, qst)
    stampPlayed(snap, prev, prev and prev.t)
    local pet, pst = collectField(prev, "pet", collectPet)
    putSection(snap, prev, "pet", "pet", pet, pst)
    return ns.Stamp(snap)
end

----------------------------------------------------------------------
-- Context blobs: cheap fight → gear/talents/pet/sheet/auras links (hashes, not
-- copies per fight). The caps keep SavedVariables slim.
----------------------------------------------------------------------
local CONTEXT_CAP = 40                          -- gear, talents and pet together
local OWN_CAP = { sheet = 200, auras = 200 }    -- a kind with a cap of its own (#489): it evicts no other kind

local function compactTalents(tal)
    if type(tal) ~= "table" then return nil end
    return { spent = tal.spent, unspent = tal.unspent, spec = tal.spec, nodes = tal.nodes }
end

local function compactPet(pet)
    if type(pet) ~= "table" then return nil end
    return {
        kind = pet.kind, name = pet.name, family = pet.family, level = pet.level,
        happiness = pet.happiness, abilities = pet.abilities,
    }
end

-- Store the blob for `id` (or just touch it when it is already there) and evict the
-- least recently used blobs of its group past the cap, never the ones currently in use.
local function putBlob(c, kind, id, data)
    if type(c.contextBlobs) ~= "table" then c.contextBlobs = {} end
    local blobs = c.contextBlobs
    local b = blobs[id]
    if b then
        b.t = time()
        return id
    end
    blobs[id] = { kind = kind, t = time(), data = data }
    local own, n = OWN_CAP[kind], 0
    local function sameGroup(v)
        if own then return v.kind == kind end
        return not OWN_CAP[v.kind]
    end
    for _, v in pairs(blobs) do if sameGroup(v) then n = n + 1 end end
    local keep = c.contextIds
    while n > (own or CONTEXT_CAP) do
        local oldest, oldT
        for k, v in pairs(blobs) do
            if k ~= id and sameGroup(v) and not (keep and (k == keep.gear or k == keep.talents or k == keep.pet)) then
                if not oldT or (v.t or 0) < oldT then oldest, oldT = k, v.t or 0 end
            end
        end
        if not oldest then break end
        blobs[oldest] = nil
        n = n - 1
    end
    return id
end
ns.PutBlob = putBlob

-- Refresh the gear / talents / pet hashes of the current snapshot. `only` names the one
-- part that changed (a patch); without it all three are hashed (a full snapshot).
function ns.RememberContext(only)
    local c = ns.Char()
    local snap = c.snapshot
    if not snap then return nil end
    local ids = c.contextIds
    if type(ids) ~= "table" then
        ids, only = {}, nil
        c.contextIds = ids
    end
    if not only or only == "gear" then
        ids.gear = putBlob(c, "gear", ns.HashGear(snap.equipped), snap.equipped)
    end
    if not only or only == "talents" then
        ids.talents = putBlob(c, "talents", ns.HashTalents(snap.talents), compactTalents(snap.talents))
    end
    if not only or only == "pet" then
        ids.pet = putBlob(c, "pet", ns.HashPet(snap.pet), compactPet(snap.pet))
    end
    return ids
end

----------------------------------------------------------------------
-- Matty7500Hunter / MHP-Hunter-Helper: read-only observe. Never write.
----------------------------------------------------------------------
local MH_ADDONS = { "Matty7500Hunter", "MHP-Hunter-Helper", "Matty7500HunterClassic", "Matty7500HunterForever" }
local MH_GLOBALS = { "Matty7500Hunter", "MHPHunterHelper", "MHP_Hunter_Helper" }
local MH_SV = { "Matty7500HunterDB", "MHPHunterHelperDB", "Matty7500Hunter_lastDecision" }

local function mhAddonLoaded(name)
    local CA = _G.C_AddOns
    if type(CA) == "table" and type(CA.IsAddOnLoaded) == "function" then
        local v = call(CA.IsAddOnLoaded, name)
        if v ~= nil then return v and true or false end
    end
    return call(_G.IsAddOnLoaded, name) == true
end

local function mhAddonVersion(name)
    local CA = _G.C_AddOns
    if type(CA) == "table" then
        local v = call(CA.GetAddOnMetadata, name, "Version")
        if type(v) == "string" and v ~= "" then return v end
    end
    return call(_G.GetAddOnMetadata, name, "Version")
end

local MH_STRING_MAX = 200

-- At most `max` bytes of `s`, never cutting a UTF-8 character in half (the fight record
-- is serialised to JSON).
local function clipUtf8(s, max)
    if #s <= max then return s end
    local cut = max
    while cut > 0 do
        local b = s:byte(cut + 1)
        if b < 128 or b >= 192 then break end -- the next byte starts a character
        cut = cut - 1
    end
    return s:sub(1, cut)
end

-- Copy of the plain values in someone else's table: strings (clipped), finite numbers
-- and booleans, two levels deep. Secret values and anything else are left out, so the
-- copy can always be serialised.
local function mhPlainCopy(t, depth, cap)
    if type(t) ~= "table" or depth > 2 then return nil end
    local out, n = {}, 0
    for k, v in pairs(t) do
        if n >= cap then break end
        if not isSecret(k) and not isSecret(v) then
            local tk, tv = type(k), type(v)
            if tk == "string" or tk == "number" then
                if tv == "string" then
                    out[k] = clipUtf8(v, MH_STRING_MAX)
                    n = n + 1
                elseif tv == "boolean" or (tv == "number" and v == v and v ~= huge and v ~= -huge) then
                    out[k] = v
                    n = n + 1
                elseif tv == "table" and depth < 2 and tk == "string" then
                    local sub = mhPlainCopy(v, depth + 1, 10)
                    if sub then
                        out[k] = sub
                        n = n + 1
                    end
                end
            end
        end
    end
    return n > 0 and out or nil
end

-- Field of another addon's table without running its metamethods (reading through
-- __index would be calling its code).
local function mhField(t, k)
    local v = rawget(t, k)
    if isSecret(v) then return nil end
    return v
end

-- Passive: globals + other addons' SV tables only. Never call MH methods,
-- never write, never register callbacks (that would mutate MH).
local function sampleMH()
    local loadedName
    for i = 1, #MH_ADDONS do
        if mhAddonLoaded(MH_ADDONS[i]) then
            loadedName = MH_ADDONS[i]
            break
        end
    end
    local glob, globName
    for i = 1, #MH_GLOBALS do
        local g = _G[MH_GLOBALS[i]]
        if type(g) == "table" then
            glob, globName = g, MH_GLOBALS[i]
            break
        end
    end
    local svName
    for i = 1, #MH_SV do
        if type(_G[MH_SV[i]]) == "table" then
            svName = MH_SV[i]
            break
        end
    end
    if not loadedName and not glob and not svName then
        -- Stored on every fight, so it stays small: MH is not loaded and left no readable
        -- global or SavedVariables table (docs/SCHEMA.md has the long version).
        return { status = "unavailable", observedAt = time() }
    end
    local decision, scores
    if glob then
        local last = mhField(glob, "lastDecision")
        if type(last) == "table" then
            decision = mhPlainCopy(last, 0, 20)
        elseif type(last) == "string" or type(last) == "number" then
            decision = mhPlainCopy({ value = last }, 0, 1)
        end
        scores = mhPlainCopy(mhField(glob, "lastScores"), 0, 15) or mhPlainCopy(mhField(glob, "scores"), 0, 15)
    end
    if not decision and svName then
        local sv = _G[svName]
        if type(sv) == "table" then decision = mhPlainCopy(mhField(sv, "lastDecision"), 0, 20) end
    end
    return {
        status = decision and "ok" or "unknown",
        observedAt = time(),
        addon = loadedName or globName,
        version = loadedName and mhAddonVersion(loadedName) or nil,
        global = globName,
        decision = decision,
        scores = scores,
        sv = svName,
        note = (not decision)
            and "MH present but lastDecision was not readable plain data; methods were not called"
            or nil,
    }
end

-- Runs at combat start, so a surprise in another addon's tables must never throw here.
function ns.SampleMH()
    local ok, r = pcall(sampleMH)
    if ok and type(r) == "table" then return r end
    return { status = "unknown", observedAt = time(), note = "MH read failed; nothing was called or written" }
end

local lastSkillRank = {}

local function skillRankMap(skills)
    local m = {}
    if type(skills) ~= "table" then return m end
    for i = 1, #skills do
        local s = skills[i]
        if type(s) == "table" and s.name then m[s.name] = s.rank end
    end
    return m
end

local function noteSkillRanks(skills)
    lastSkillRank = skillRankMap(skills)
end

-- Full snapshot (entering world, slash, level-up). Skips the overwrite if the new read
-- looks wiped (all zeros) and we already have a good one.
function ns.TakeSnapshot(reason)
    local c = ns.Char()
    local snap = collectSnapshot(reason, c.snapshot)
    if not snap._valid and c.snapshot and c.snapshot._valid ~= false then
        return c.snapshot
    end
    c.snapshot = snap
    ns.RememberContext()
    -- The ranks known for skill-ups move only with a fresh read: a kept (stale) list is older
    -- than what a skill-up line may have taught since, and would count that skill-up again
    -- (#157). With no ranks known yet, the kept list is the best start.
    local fr = snap.freshness and snap.freshness.professions
    if (fr and fr.status == "ok") or next(lastSkillRank) == nil then noteSkillRanks(snap.skills) end
    return snap
end

-- Lightweight logout: do NOT re-read stats/money/xp/equipment (the APIs return 0 by
-- then). Keep the last good snapshot and only update timePlayed / zone / reason / t.
function ns.LogoutTouch()
    local c = ns.Char()
    local prev = c.snapshot
    if not prev then
        c.snapshot = ns.Stamp({
            t = time(),
            reason = "logout",
            name = call(UnitName, "player"),
            realm = call(GetRealmName),
            zone = zoneText(),
            subzone = call(GetSubZoneText),
            timePlayed = timePlayedTable(),
            _valid = false,
            _logoutStub = true,
        })
        ns.SetFresh(c.snapshot, "zone", c.snapshot.zone and "ok" or "unavailable")
        ns.SetFresh(c.snapshot, "timePlayed", c.snapshot.timePlayed.total and "ok" or "unavailable")
        return c.snapshot
    end
    local prevT = prev.t
    prev.t = time()
    prev.reason = "logout"
    -- Only what the client still answers at logout counts as observed now.
    local zone = zoneText()
    if zone then
        prev.zone = zone
        prev.subzone = call(GetSubZoneText) or prev.subzone
        ns.SetFresh(prev, "zone", "ok")
    end
    stampPlayed(prev, prev, prevT)
    ns.Stamp(prev)
    return prev
end

-- Money-only patch of the current snapshot.
function ns.PatchMoney()
    local c = ns.Char()
    local snap = c.snapshot
    if not snap then return end
    local money = call(GetMoney)
    if money == nil then withheld(snap, "gold", snap, snap.money) return end -- the last read, kept
    -- Reject a zero-wipe if we previously had non-zero money
    if money == 0 and type(snap.money) == "number" and snap.money > 0 then return end
    snap.money = money
    snap.t = time()
    ns.SetFresh(snap, "gold", "ok")
end

-- Equipment-only patch.
function ns.PatchEquipped()
    local c = ns.Char()
    local snap = c.snapshot
    if not snap then return end
    local eq = collectEquipped(snap.equipped)
    if eq == nil then return ns.SetFresh(snap, "gear", "stale") end -- the last read, kept
    snap.equipped = eq
    snap.t = time()
    ns.SetFresh(snap, "gear", "ok")
    ns.RememberContext("gear")
end

function ns.PatchBags()
    local c = ns.Char()
    local snap = c.snapshot
    if not snap then return end
    local bags = collectBags()
    if bags == nil then
        if snap.bags ~= nil then ns.SetFresh(snap, "bags", "stale") end -- the last read, kept
        return
    end
    if #bags == 0 and type(snap.bags) == "table" and #snap.bags > 0 then return end
    snap.bags = bags
    snap.t = time()
    ns.SetFresh(snap, "bags", "ok")
end

function ns.PatchPet()
    local c = ns.Char()
    local snap = c.snapshot
    if not snap then return end
    local pet = collectPet()
    if pet == nil then return end
    snap.pet = pet
    snap.t = time()
    ns.SetFresh(snap, "pet", "ok")
    ns.RememberContext("pet")
end

-- Talents-only patch, so a fight's context.talents is the build it was fought with and
-- not the one from the last login.
function ns.PatchTalents()
    local c = ns.Char()
    local snap = c.snapshot
    if not snap then return end
    local ok, tal = pcall(collectTalents)
    if not ok or tal == nil then
        if snap.talents ~= nil then ns.SetFresh(snap, "talents", "stale") end -- the last read, kept
        return
    end
    snap.talents = tal
    snap.t = time()
    ns.SetFresh(snap, "talents", "ok")
    ns.RememberContext("talents")
end

function ns.PatchQuests()
    local c = ns.Char()
    local snap = c.snapshot
    if not snap then return end
    local ok, q = pcall(collectQuests, snap.quests, false)
    if not ok or type(q) ~= "table" then
        if snap.quests ~= nil then ns.SetFresh(snap, "quests", "stale") end -- the last read, kept
        return
    end
    snap.quests = q
    snap.t = time()
    ns.SetFresh(snap, "quests", "ok")
end

-- Refresh stats (+ xp/money/zone) on the existing snapshot without rebuilding talents etc.
function ns.RefreshLiveFields()
    local c = ns.Char()
    local snap = c.snapshot
    if not snap then return ns.TakeSnapshot("periodic") end
    local xp = call(UnitXP, "player")
    local xpMax = call(UnitXPMax, "player")
    local money = call(GetMoney)
    if isValidXPMoney(xp, xpMax, money) then
        local level, stats = call(UnitLevel, "player"), collectStats(snap.stats)
        if level and xp and xpMax then
            snap.level, snap.xp, snap.xpMax, snap.rested = level, xp, xpMax, call(GetXPExhaustion)
            ns.SetFresh(snap, "level", "ok")
        else
            withheld(snap, "level", snap, snap.level and snap.xp and snap.xpMax)
        end
        if money then
            snap.money = money
            ns.SetFresh(snap, "gold", "ok")
        else
            withheld(snap, "gold", snap, snap.money)
        end
        snap.stats = stats or snap.stats
        snap.zone = zoneText() or snap.zone
        snap.subzone = call(GetSubZoneText) or snap.subzone
        stampPlayed(snap, snap, snap.t)
        snap.t = time()
        snap._valid = true
        ns.SetFresh(snap, "stats", stats and "ok" or snap.stats and "stale" or "unavailable")
        ns.SetFresh(snap, "zone", "ok")
    end
    return snap
end

function ns.ApiUsed()
    return lastApiUsed
end

----------------------------------------------------------------------
-- 2. Timeline: idle dedupe + delta encoding + periodic keyframes
----------------------------------------------------------------------
local TL_FIELDS = { "zone", "subzone", "level", "xp", "money" }
local TL_N = #TL_FIELDS
local TL_CAP = 2000
local TL_KEYFRAME_EVERY = 12
local lastState = nil

local function currentTLState()
    local xp = call(UnitXP, "player")
    local xpMax = call(UnitXPMax, "player")
    local money = call(GetMoney)
    local level = call(UnitLevel, "player")
    -- Invalid wipe read: nil so TimelineTick skips it. Money, XP or a level the client cannot
    -- give (nil or secret) is no 0 either: the tick is skipped. A 0 in their place is a false
    -- loss for the gold card (#144), and a false XP gain to the pipeline, which counts the XP
    -- from one entry to the next within a level.
    if money == nil or xp == nil or level == nil or not isValidXPMoney(xp, xpMax, money) then return nil end
    return {
        zone = zoneText() or "",
        subzone = call(GetSubZoneText) or "",
        level = level,
        xp = xp,
        money = money,
    }
end

-- Deltas can only be decoded from a keyframe, so after dropping the oldest entries the
-- list is cut forward to the next keyframe.
local function trimTimeline(tl)
    if ns.TrimHead(tl, TL_CAP, 24) == 0 then return end
    local first = 1
    while tl[first] and not tl[first].k do first = first + 1 end
    if first > 1 and tl[first] then
        local n = #tl
        local drop = first - 1
        for i = 1, n - drop do tl[i] = tl[i + drop] end
        for i = n - drop + 1, n do tl[i] = nil end
    end
end

local function timelineTick(forceKeyframe)
    local c = ns.Char()
    local tl = c.timeline
    local state = currentTLState()
    if not state then return end
    local now = time()

    if lastState and not forceKeyframe then
        local same = true
        for i = 1, TL_N do
            local f = TL_FIELDS[i]
            if state[f] ~= lastState[f] then same = false break end
        end
        if same then
            local last = tl[#tl]
            if last then
                last.last = now
                last.n = (last.n or 1) + 1
            end
            return
        end
    end

    local entry = { t = now, last = now, n = 1 }
    if forceKeyframe or lastState == nil or (c._tlCount % TL_KEYFRAME_EVERY) == 0 then
        entry.k = true
        for i = 1, TL_N do
            local f = TL_FIELDS[i]
            entry[f] = state[f]
        end
    else
        for i = 1, TL_N do
            local f = TL_FIELDS[i]
            if state[f] ~= lastState[f] then entry[f] = state[f] end
        end
    end

    tl[#tl + 1] = entry
    c._tlCount = c._tlCount + 1
    lastState = state
    trimTimeline(tl)
end

function ns.TimelineTick(forceKeyframe)
    timelineTick(forceKeyframe)
    ns.Notify("TIMELINE") -- the gold card reads the hours of play from the timeline
end

----------------------------------------------------------------------
-- 3. Combat-log helper. "on" (the default, #354) starts the client's combat log at every login.
--    "off" means hands off: HelloForever only stops logging when asked to with
--    /hello combatlog off, never on its own at login, so it does not fight a logger the player
--    started some other way.
----------------------------------------------------------------------
local function setLogging(on)
    -- #356: advanced logging (unit health, power and position on each line) for the offline
    -- simulator. Set it before the log starts: the file's header records it. "off" leaves it alone.
    if on then
        local set = (_G.C_CVar and _G.C_CVar.SetCVar) or _G.SetCVar
        if type(set) == "function" then pcall(set, "advancedCombatLogging", "1") end
    end
    if type(_G.LoggingCombat) == "function" then pcall(_G.LoggingCombat, on and true or false) end
end

local function wantAutoLogging()
    if type(_G.IsInInstance) ~= "function" then return false end
    local ok, inInst, instType = pcall(_G.IsInInstance)
    return ok and inInst and (instType == "party" or instType == "raid") or false
end

function ns.SetCombatLogMode(mode)
    local settings = ns.settings or ns.InitDB().settings
    settings.combatLog = mode
    if mode == "on" then
        setLogging(true)
    elseif mode == "off" then
        setLogging(false)
    elseif mode == "auto" then
        setLogging(wantAutoLogging())
    end
end

local function refreshAutoCombatLog()
    if ns.settings and ns.settings.combatLog == "auto" then setLogging(wantAutoLogging()) end
end

----------------------------------------------------------------------
-- 4. Play session (in memory): XP rate, gold, fight totals for the panel
----------------------------------------------------------------------
local session = {}
ns.session = session

function ns.ResetSession()
    session.start = GetTime()
    session.xp = 0
    session.lastXP, session.lastMax = call(UnitXP, "player"), call(UnitXPMax, "player")
    session.money0 = call(GetMoney)
    session.fights, session.dmg, session.fightSec, session.deaths = 0, 0, 0, 0
    session.bestDps, session.bestName = 0, nil
    session.last = nil
    ns.Notify("SESSION")
end

local function onXPUpdate()
    local cur, max = call(UnitXP, "player"), call(UnitXPMax, "player")
    if not cur or not max then return end
    local lastXP = session.lastXP
    if lastXP then
        local delta = cur - lastXP
        -- XP went down: we levelled, so add what was left of the old level
        if delta < 0 then delta = ((session.lastMax or lastXP) - lastXP) + cur end
        if delta > 0 then session.xp = (session.xp or 0) + delta end
    end
    session.lastXP, session.lastMax = cur, max
end

-- XP per hour this session, seconds until the next level at that rate (nil if unknown).
function ns.XPRate()
    local start = session.start
    if not start then return 0, nil end
    local hours = (GetTime() - start) / 3600
    local perHour = hours > 0 and (session.xp or 0) / hours or 0
    if perHour <= 0 then return 0, nil end
    local cur, max = call(UnitXP, "player"), call(UnitXPMax, "player")
    if not cur or not max or max <= 0 then return perHour, nil end
    return perHour, (max - cur) / perHour * 3600
end

-- Copper gained (or lost) this session and the hourly rate.
function ns.MoneyRate()
    local now = call(GetMoney)
    if not now or not session.money0 or not session.start then return 0, 0 end
    local delta = now - session.money0
    local hours = (GetTime() - session.start) / 3600
    return delta, hours > 0 and delta / hours or 0
end

-- Fight totals for the session; fed by Fights.lua each time a fight is stored.
ns.Listen("FIGHT", function(s, isNew, prev)
    if type(s) ~= "table" or s.gap then return end
    local dmg, dur = s.dmg or 0, s.dur or 0
    if isNew then
        session.fights = (session.fights or 0) + 1
        if s.died then session.deaths = (session.deaths or 0) + 1 end
    elseif type(prev) == "table" then
        -- a re-read of a grown session: count only what was added
        dmg, dur = dmg - (prev.dmg or 0), dur - (prev.dur or 0)
        if s.died and not prev.died then session.deaths = (session.deaths or 0) + 1 end
    else
        -- a later revision whose earlier row is gone: already counted, size of the change unknown
        dmg, dur = 0, 0
    end
    session.dmg = (session.dmg or 0) + dmg
    session.fightSec = (session.fightSec or 0) + dur
    if (s.dps or 0) > (session.bestDps or 0) and (s.dur or 0) >= 5 then
        session.bestDps, session.bestName = s.dps, s.name
    end
    session.last = s
end)

----------------------------------------------------------------------
-- 5. Level log: when each level was reached and how long the previous one took
----------------------------------------------------------------------
local LEVELS_CAP = 100

local function logLevel(level)
    if type(level) ~= "number" then return end
    local c = ns.Char()
    if type(c.levels) ~= "table" then c.levels = {} end
    local total, inLevel = playedNow()
    local log = c.levels
    log[#log + 1] = { level = level, t = time(), played = total, took = inLevel }
    ns.TrimHead(log, LEVELS_CAP, 0)
    -- the per-level clock restarts at the ding
    if played.level then played.level, played.levelAt = 0, GetTime() end
end

function ns.PrintLevels(n)
    local log = ns.Char().levels
    if type(log) ~= "table" or #log == 0 then
        ns.Print("no level-ups recorded yet (each ding is logged from now on).")
        return
    end
    n = n or 10
    print(("%s levels: last %d of %d"):format(ns.PREFIX, min(n, #log), #log))
    for i = #log, math.max(1, #log - n + 1), -1 do
        local e = log[i]
        print(("  %s  level %s%s%s"):format(
            date("%Y-%m-%d %H:%M", e.t or 0), tostring(e.level),
            e.took and ("  took " .. ns.FmtDur(e.took)) or "",
            e.played and ("  (played " .. ns.FmtDur(e.played) .. ")") or ""))
    end
end

----------------------------------------------------------------------
-- 6. Events
----------------------------------------------------------------------
local PERIODIC_SEC = 300

-- The character's hours of play, read from the timeline (the gold card, docs/specs/115.md,
-- section 5). Play runs while the timeline's entries follow each other with at most PLAY_GAP
-- between them (it ticks every PERIODIC_SEC while the character is in the game); a longer gap,
-- logged out, is not play. ponytail: a logout shorter than PLAY_GAP counts as play; the event
-- log's login and logout would mark it, if that ever matters.
-- The hours are counted back from the timeline's last moment, so a trim of its head moves no
-- recent hour. Each is 3600 s of play and may span two logins; its money is the money at its end
-- less the money at its start (the last change at or before each moment: a change at the moment
-- an hour ends belongs to that hour). Returns the gains, newest first (at most maxHours), a
-- function giving the seconds of play after a time, and the timeline's last moment; nil when the
-- timeline knows no money.
local PLAY_GAP = PERIODIC_SEC + 60
function ns.PlayHours(tl, maxHours)
    if type(tl) ~= "table" then return nil end
    local spans, changes, prevEnd = {}, {}, nil
    for i = 1, #tl do
        local e = tl[i]
        local t = type(e) == "table" and e.t
        if type(t) == "number" then
            if type(e.money) == "number" then changes[#changes + 1] = { t, e.money } end
            local last = type(e.last) == "number" and e.last > t and e.last or t
            if prevEnd and t >= prevEnd and t - prevEnd <= PLAY_GAP then
                spans[#spans][2] = last
            else
                spans[#spans + 1] = { t, last }
            end
            prevEnd = last
        end
    end
    if #changes == 0 then return nil end
    local function moneyAt(t)
        local m
        for i = 1, #changes do
            if changes[i][1] > t then break end
            m = changes[i][2]
        end
        return m
    end
    local function back(p) -- the moment p seconds of play before the last one, or nil
        for i = #spans, 1, -1 do
            local len = spans[i][2] - spans[i][1]
            if p <= len then return spans[i][2] - p end
            p = p - len
        end
        return nil
    end
    local function since(t)
        local n = 0
        for i = 1, #spans do
            local a, b = math.max(spans[i][1], t), spans[i][2]
            if b > a then n = n + (b - a) end
        end
        return n
    end
    local hours = {}
    for k = 1, maxHours or 100 do
        local stop, start = back(3600 * (k - 1)), back(3600 * k)
        local m1, m0 = start and moneyAt(stop), start and moneyAt(start)
        if not m1 or not m0 then break end
        hours[k] = m1 - m0
    end
    return hours, since, spans[#spans][2]
end

ns.On("PLAYER_LOGIN", function()
    ns.ResetSession()
    call(_G.RequestTimePlayed)
    ns.PushEvent("login")
    lastState = nil
    ns.TimelineTick(true)
    local mode = ns.settings.combatLog
    if mode == "on" or mode == "auto" then ns.SetCombatLogMode(mode) end
    -- 5-minute timeline tick + live field refresh (stats/xp/money/zone)
    ns.Ticker(PERIODIC_SEC, function()
        ns.TimelineTick(false)
        ns.AfterCombat("live", ns.RefreshLiveFields)
    end)
end)

local worldPending = false

ns.On("PLAYER_ENTERING_WORLD", function()
    if worldPending then return end
    worldPending = true
    -- Delay so unit/zone/equipment APIs settle; this is the primary full snapshot
    ns.After(3, function()
        worldPending = false
        ns.AfterCombat("snap", function() ns.TakeSnapshot("entering_world") end)
        if not lastState then ns.TimelineTick(true) end
        refreshAutoCombatLog()
    end)
end)

ns.On("PLAYER_LOGOUT", function()
    ns.PushEvent("logout")
    -- TimelineTick no-ops if the logout wipe is detected.
    ns.TimelineTick(false)
    ns.LogoutTouch()
    if ns.settings.combatLog == "auto" then setLogging(false) end
end)

ns.On("PLAYER_LEVEL_UP", function(level)
    level = ns.Plain(level)
    ns.PushEvent("level_up", { level = level })
    logLevel(level)
    ns.After(1, function()
        ns.AfterCombat("snap", function() ns.TakeSnapshot("level_up") end)
        ns.TimelineTick(false)
        ns.Notify("XP")
    end)
end)

ns.On("PLAYER_XP_UPDATE", function()
    onXPUpdate()
    ns.Notify("XP")
end)

ns.On("UPDATE_EXHAUSTION", function()
    ns.Notify("XP")
end)

local zonePushed, zonePushedAt

local function zoneChanged()
    local zone, now = zoneText(), GetTime()
    -- The trailing call of a burst re-reads the zone; log it only if it is a different one.
    if zone ~= zonePushed or not zonePushedAt or now - zonePushedAt > 15 then
        ns.PushEvent("zone", { zone = zone })
        zonePushed, zonePushedAt = zone, now
    end
    ns.TimelineTick(false)
    refreshAutoCombatLog()
end

ns.On("ZONE_CHANGED_NEW_AREA", function()
    ns.Debounce("zone", 10, zoneChanged)
end)

local function moneyChanged()
    ns.PatchMoney()
    ns.TimelineTick(false)
end

ns.On("PLAYER_MONEY", function()
    ns.Debounce("money", 10, moneyChanged)
end)

ns.On("PLAYER_EQUIPMENT_CHANGED", function()
    ns.Debounce("equip", 10, ns.PatchEquipped)
end)

-- These events arrive in bursts (one BAG_UPDATE per bag, a quest-log update per kill),
-- so the handlers are plain shared functions: no closure is built per event.
local function patchBagsSoon() ns.AfterCombat("bags", ns.PatchBags) end
local function bagsChanged() ns.Debounce("bags", 10, patchBagsSoon) end

-- BAG_UPDATE_DELAYED fires once after a burst of BAG_UPDATEs; older clients only have
-- the per-bag event.
if not ns.On("BAG_UPDATE_DELAYED", bagsChanged) then ns.On("BAG_UPDATE", bagsChanged) end

local function patchQuestsSoon() ns.AfterCombat("quests", ns.PatchQuests) end

ns.On("QUEST_TURNED_IN", function(questID)
    questID = ns.Plain(questID)
    if type(questID) == "number" then handedIn[questID] = true end
end)

ns.On("QUEST_LOG_UPDATE", function()
    ns.Debounce("quests", 5, patchQuestsSoon)
end)

local function patchTalentsSoon() ns.AfterCombat("talents", ns.PatchTalents) end
local function talentsChanged() ns.Debounce("talents", 5, patchTalentsSoon) end

-- Forever's trait tree, then the Classic-era talent events; unknown names are skipped.
ns.On("TRAIT_CONFIG_UPDATED", talentsChanged)
ns.On("PLAYER_TALENT_UPDATE", talentsChanged)
ns.On("CHARACTER_POINTS_CHANGED", talentsChanged)

local function patchPetSoon() ns.AfterCombat("pet", ns.PatchPet) end
local function petChanged() ns.Debounce("pet", 2, patchPetSoon) end

ns.On("UNIT_PET", function(unit)
    unit = ns.Plain(unit)
    if unit == "pet" or unit == "player" or unit == nil then petChanged() end
end)
ns.On("PET_BAR_UPDATE", petChanged)
ns.On("UNIT_HAPPINESS", petChanged)

----------------------------------------------------------------------
-- Profession events: skill-ups, gathering/fishing/craft. Combat-safe:
-- UNIT_SPELLCAST_SUCCEEDED and CHAT_MSG_LOOT return at once while in combat.
----------------------------------------------------------------------
local pendingProf

local function diffSkills()
    local ok, skills = pcall(collectSkills)
    if not ok or skills == nil then
        -- unknown now: the list and the ranks known stay; the section says stale (#157)
        local c = ns.Char()
        if c.snapshot and c.snapshot.skills ~= nil then ns.SetFresh(c.snapshot, "professions", "stale") end
        return
    end
    local now = skillRankMap(skills)
    for name, rank in pairs(now) do
        local prev = lastSkillRank[name]
        if type(prev) == "number" and type(rank) == "number" and rank > prev then
            ns.PushEvent("skill_up", { skill = name, rank = rank, from = prev })
        end
    end
    lastSkillRank = now
    local c = ns.Char()
    if c.snapshot then
        c.snapshot.skills = skills
        c.snapshot.t = time()
        ns.SetFresh(c.snapshot, "professions", "ok")
    end
end

local function diffSkillsSoon() ns.AfterCombat("skills", diffSkills) end

ns.On("SKILL_LINES_CHANGED", function()
    ns.Debounce("skills", 2, diffSkillsSoon)
end)

-- The client's text for a chat line ("%s", "%d", "%1$s") as a pattern from the line's start. `text` is the pattern
-- of a "%s".
local function linePattern(fmt, text)
    local pat = fmt:gsub("%%%d%$", "%%"):gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
    return "^" .. pat:gsub("%%s", function() return text end):gsub("%%d", "(%%d+)")
end

-- The client's own format string ("Your skill in %s has increased to %d.") turned into
-- a pattern, so the line parses in every locale that keeps that argument order.
local skillUpPattern
local function skillUpMatch(msg)
    if skillUpPattern == nil then
        skillUpPattern = false
        local fmt = _G.SKILL_RANK_UP
        if type(fmt) == "string" then
            local s, d = fmt:find("%s", 1, true), fmt:find("%d", 1, true)
            if s and d and s < d then skillUpPattern = linePattern(fmt, "(.+)") end
        end
    end
    if skillUpPattern then
        local skill, rank = msg:match(skillUpPattern)
        if skill then return skill, rank end
    end
    return msg:match("Your skill in (.+) has increased to (%d+)")
end

ns.On("CHAT_MSG_SKILL", function(msg)
    msg = ns.Plain(msg)
    if type(msg) ~= "string" then return end
    local skill, rank = skillUpMatch(msg)
    if skill then
        rank = tonumber(rank)
        -- SKILL_LINES_CHANGED may already have logged this rank
        if lastSkillRank[skill] == rank then return end
        local from = lastSkillRank[skill]
        ns.PushEvent("skill_up", { skill = skill, rank = rank, from = type(from) == "number" and from or nil })
        lastSkillRank[skill] = rank
    else
        ns.PushEvent("skill_up", { raw = msg:sub(1, 80) })
    end
end)

-- Gathering spells whose name is not the skill line's name (English client).
local PROF_SPELL_SKILL = {
    ["Herb Gathering"] = "Herbalism",
    ["Smelting"] = "Mining",
    ["Disenchant"] = "Enchanting",
    ["Pick Lock"] = "Lockpicking",
}

-- The skill line a spell belongs to, by exact name only. A substring match would file
-- "Arcane Shot" under the "Arcane" class skill line and flood the event log.
local function professionOf(spellName)
    if lastSkillRank[spellName] ~= nil then return spellName end
    local skill = PROF_SPELL_SKILL[spellName]
    if skill and lastSkillRank[skill] ~= nil then return skill end
    return nil
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if ns.Plain(unit) ~= "player" or ns.InCombat() then return end
    spellID = ns.Plain(spellID)
    local name = ns.SpellName(spellID)
    if type(name) ~= "string" then return end
    local skill = professionOf(name)
    if not skill then return end
    pendingProf = { skill = skill, spellID = spellID, name = name, at = GetTime() }
    ns.PushEvent("profession_cast", { skill = skill, spellID = spellID, spell = name })
end)

-- The client's own texts for what the player got or made. A line that fits none of them is another
-- player's, or cannot be told: it is not recorded (never guessed).
local OWN_LOOT = { "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE",
    "LOOT_ITEM_CREATED_SELF", "LOOT_ITEM_CREATED_SELF_MULTIPLE", "TRADESKILL_LOG_FIRSTPERSON" }
-- One item link, its colour as |cffRRGGBB or |cnNAME:. The item's place in a text takes nothing else, and the text
-- must be the whole line: where it starts with the item, another player's line has a name there.
local ITEM_LINK = "|c[^|]+|Hitem:[^|]+|h%[[^|]*%]|h|r"

-- The item link of the player's own loot line, or nil.
local function ownLoot(msg)
    for i = 1, #OWN_LOOT do
        local fmt = _G[OWN_LOOT[i]]
        if type(fmt) == "string" and msg:find(linePattern(fmt, ITEM_LINK) .. "$") then return msg:match(ITEM_LINK) end
    end
end

local function lootFromProfession(msg)
    if ns.InCombat() then return end
    if not pendingProf or (GetTime() - pendingProf.at) > 3 then
        pendingProf = nil
        return
    end
    msg = ns.Plain(msg)
    local link = type(msg) == "string" and ownLoot(msg)
    if not link then return end
    ns.PushEvent("profession_loot", { skill = pendingProf.skill, item = link, spellID = pendingProf.spellID })
    pendingProf = nil
end

ns.On("CHAT_MSG_LOOT", lootFromProfession)
ns.On("CHAT_MSG_TRADESKILLS", lootFromProfession)

ns.On("TIME_PLAYED_MSG", function(total, level)
    total, level = ns.Plain(total), ns.Plain(level)
    if type(total) ~= "number" then return end
    local now = GetTime()
    played.total, played.at = total, now
    played.level, played.levelAt = type(level) == "number" and level or nil, now
    local c = ns.Char()
    if c.snapshot then
        c.snapshot.timePlayed = { total = total, level = played.level }
        ns.SetFresh(c.snapshot, "timePlayed", "ok")
    end
end)

----------------------------------------------------------------------
-- 7. Auction-house depth (#368; docs/SCHEMA.md, "Auction-house depth"). At a visit to the
-- house, one replicate request once the browse results stop coming (Auctionator's summary
-- scan sends browse queries); each item's units and its cheapest price levels are saved.
-- Only the newest complete scan is kept: a visit that ends while the list is read keeps the
-- one before.
----------------------------------------------------------------------
local AH_GATE = 900                 -- s between two requests (the server's own gate is 15 min)
local AH_FIRST, AH_QUIET, AH_LAST = 20, 10, 150 -- ask 20 s after the open at the soonest,
-- after 10 s with no browse result, and never later than 150 s (the save must be whole well
-- within the 240 s after which the companion reloads)
local AH_BATCH, AH_LEVELS = 2000, 5 -- listings read a frame; price levels saved an item
-- 0.23.2 `/hello scan fast on` (the trading machine, no Auctionator browse to protect): the request at the first look,
-- 2 s after the open. The 15-minute gate is the same. 0.23.4: the list read for AH_FAST_MS of the client's CPU clock a
-- frame (0.23.2 read 10,000 listings a frame: 6 s for 401,563 on 6 Dec), looked at every AH_LOOK listings; AH_FAST
-- listings a frame when the client gives no `debugprofilestop`.
local AH_FAST_MS, AH_LOOK, AH_FAST = 200, 500, 10000   -- AH_FAST: listings a frame when the client has no CPU clock
-- 0.23.3: on unless set off when HelloTrade's `strip scan on` (HelloTradeDB.settings.scan) marks the trading machine: its
-- app cannot type a `/hello` line. `/hello scan fast on|off` sets it either way. HelloTrade's save is read by rawget only.
local function scanFast()
    local s = ns.settings and ns.settings.scanFast
    if s ~= nil then return s end
    local db = rawget(_G, "HelloTradeDB")
    local t = type(db) == "table" and rawget(db, "settings")
    return type(t) == "table" and rawget(t, "scan") == true
end
ns.ScanFast = scanFast   -- the value in effect, for `/hello scan fast` (Commands.lua)
local concat = table.concat
local AH_VISITS = 8                 -- visits kept in HelloForeverDB.auctionVisits (#424)
local ah                            -- this visit: { opened, lastBrowse, npc, asked, reading, log }

local function serverNow()
    return call(_G.GetServerTime) or time()
end

-- The creature id from "Creature-0-<server>-<instance>-<zone>-<id>-<spawn>".
local function npcId()
    local g = call(_G.UnitGUID, "npc")
    return type(g) == "string" and tonumber(g:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")) or nil
end

local function saveDepth(visit, acc, n)
    local items = {}
    for id, levels in pairs(acc.items) do
        local prices, units = {}, 0
        for p, k in pairs(levels) do
            prices[#prices + 1] = p
            units = units + k
        end
        sort(prices)
        local parts = { units .. "," .. prices[1] .. "," .. levels[prices[1]] }
        for i = 2, min(#prices, AH_LEVELS) do parts[i] = prices[i] .. ":" .. levels[prices[i]] end
        items[id] = concat(parts, ";")
    end
    visit.log.saved = serverNow()
    local now = call(_G.C_AuctionHouse.GetNumReplicateItems)   -- 0.23.6: the list's count at the save
    visit.log.nSave = type(now) == "number" and now or nil
    visit.log.frames = acc.frames   -- 0.23.4: the read's frames and CPU time (ms; none without the client's clock)
    if acc.ms then visit.log.ms = floor(acc.ms + 0.5) end
    _G.HelloForeverDB.auction = {
        v = 1, at = visit.log.saved, asked = visit.asked, npc = visit.npc,
        faction = call(UnitFactionGroup, "player"), realm = call(GetRealmName),
        listings = n, skipped = acc.skipped, bidOnly = acc.bidOnly, done = true, items = items,
    }
end

-- One frame's listings, from i up to stop (and, with a budget, until the client's CPU clock shows it spent): only the
-- three values used, read straight, no table a listing (0.23.4; the old read made one of 19 slots for each of ~405,000).
-- acc.at names the listing being read, so a listing that raises is known (readDepth skips it).
local function readSome(get, i, stop, acc, budget, clock)
    local start = budget and clock()
    while i < stop do
        acc.at = i
        local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = get(i)
        if isSecret(count) or isSecret(buyout) or isSecret(id) then id = nil end
        if type(id) ~= "number" or type(count) ~= "number" or count <= 0 or type(buyout) ~= "number" then
            acc.skipped = acc.skipped + 1  -- a secret or missing value
        elseif buyout <= 0 then        -- a listing with no buyout (bid only)
            acc.bidOnly = acc.bidOnly + 1
        else
            local unit = floor(buyout / count)
            local levels = acc.items[id]
            if not levels then
                levels = {}
                acc.items[id] = levels
            end
            levels[unit] = (levels[unit] or 0) + count
        end
        i = i + 1
        if budget and i % AH_LOOK == 0 and clock() - start >= budget then break end
    end
    return i
end

-- One frame's end for a read of the list from i: the stop, the CPU budget (ms, or nil) and the clock (0.23.4).
local function frameStop(i, n)
    local fast = scanFast()
    local clock = _G.debugprofilestop   -- ms, read each frame; nil: no time budget and no `ms`
    local timed = fast and clock ~= nil
    return timed and n or min(n, i + (fast and AH_FAST or AH_BATCH)), timed and AH_FAST_MS or nil, clock
end

-- 0.23.6, the probe (`/hello scan probe ITEM`, settings.scanProbe): live on 9 Dec 2026 the server's commodity search
-- for item 279938 showed a 2-unit lot that the saved scan, read at the list's first event, did not have. One pass over
-- the whole list after the save (`probe`) and one at the close (`probeEnd`) keep that item's rows, so the visit says
-- whether the lot came into the list later. Read only: no request, and the saved scan does not change.
-- 0.23.7 ran the probe on a default item (279938) with no choice stored; that trial ended inconclusive (`plan/01`
-- section 24), and 0.23.8 has no default: with no choice stored (nil) a visit makes no pass. `off` stores false.
local AH_PROBE_ROWS = 20   -- rows kept a pass; `found` counts them all
local probing              -- the pass under way: one at a time, a newer pass ends the older one (`cut`)
local plainValue = ns.Plain

local function probeSome(api, st, stop, p, budget, clock)
    local get, left, item = api.GetReplicateItemInfo, api.GetReplicateItemTimeLeft, p.item
    local start = budget and clock()
    local i = st.i
    while i < stop do
        st.i = i
        local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, ownerFull, _, id, all = get(i)
        if not isSecret(id) and id == item then
            p.found = p.found + 1
            if #p.rows < AH_PROBE_ROWS then
                p.rows[#p.rows + 1] = { count = plainValue(count), buyout = plainValue(buyout),
                    owner = plainValue(ownerFull) or plainValue(owner), hasAllInfo = plainValue(all),
                    timeLeft = type(left) == "function" and call(left, i) or nil }
            end
        end
        i = i + 1
        if budget and i % AH_LOOK == 0 and clock() - start >= budget then break end
    end
    return i
end

-- A frame of the pass. It ends, keeping what it read, when a newer pass or visit started, the client's auction API is
-- gone or the list's count changed (`cut`: the listing it reached), so the pass never waits on a list that went away.
-- A list event in the pass does not end it (live, a visit sees thousands); the pass counts them (`lists`).
local function probeFrame(p, i)
    local api = _G.C_AuctionHouse
    if probing ~= p or type(api) ~= "table" or call(api.GetNumReplicateItems) ~= p.n then
        p.cut = i
        if probing == p then probing = nil end
        return
    end
    local stop, budget, clock = frameStop(i, p.n)
    local st = { i = i }
    local ok, j = pcall(probeSome, api, st, stop, p, budget, clock)
    if not ok then   -- that listing raised: passed over, counted
        p.raised = (p.raised or 0) + 1
        j = st.i + 1
    end
    if j < p.n then
        ns.After(0, function() probeFrame(p, j) end)
    else
        p.done = serverNow()
        probing = nil
    end
end

-- The pass's record is made now; its first frame runs now, or the next frame with `later` (the save's pass: not in the
-- save's frame). A close before that frame starts the close's pass, and the save's pass then ends with `cut` 0.
local function startProbe(visit, key, later)
    local item = ns.settings and ns.settings.scanProbe
    if type(item) ~= "number" then return end
    local n = call(_G.C_AuctionHouse.GetNumReplicateItems)
    if type(n) ~= "number" then return end
    local p = { item = item, n = n, at = serverNow(), found = 0, rows = {} }
    visit.log[key] = p
    probing = p
    if later then ns.After(0, function() probeFrame(p, 0) end) else probeFrame(p, 0) end
end

local function readDepth(visit, i, n, acc)
    if ah ~= visit then return end  -- the house closed: keep the previous complete scan
    local stop, budget, clock = frameStop(i, n)
    local t0 = clock and clock()
    local ok, j = pcall(readSome, _G.C_AuctionHouse.GetReplicateItemInfo, i, stop, acc, budget, clock)
    if not ok then   -- that listing raised: skipped, as before; the next frame goes on after it
        acc.skipped = acc.skipped + 1
        j = acc.at + 1
    end
    acc.frames = acc.frames + 1
    acc.ms = clock and acc.ms and acc.ms + (clock() - t0) or nil   -- a frame with no clock: no `ms` for the scan
    i = j
    if i < n then
        ns.After(0, function() readDepth(visit, i, n, acc) end)
    else
        saveDepth(visit, acc, n)
        startProbe(visit, "probe", true)
    end
end

-- 0.23.5: in three slots the trading session reports lost (5 Dec 23:18, 6 Dec 06:18 and 08:48) the client logged
-- AUCTION_HOUSE_SHOW_ERROR 10 (DatabaseError): at 06:18:04 in HelloTrade's log, at 23:18 and 08:48 in saved
-- auctionVisits (HISTORY.md, v0.23.5). The saved visits of 23:18 and 08:48 record no list; at 08:48 the request
-- and the error have the same second. The visits from 06:48 to 08:18 got their list 15 to 16 s after it. The error names
-- no request, so the retry looks only at whether a list came: none AH_RETRY s after the request, the visit still open,
-- it asks once more, once a visit. Whether the server's 15-minute gate counts a refused request is not known; a list
-- or an error after the retry does not tell which request it answers.
local AH_RETRY = 30
local function retryDepth(visit)
    if ah ~= visit or visit.log.listed or visit.log.retried then return end
    if pcall(_G.C_AuctionHouse.ReplicateItems) then
        visit.log.retried = serverNow()
        _G.HelloForeverDB.auctionAsked = visit.log.retried
    end
end

local function askDepth(visit)
    if ah ~= visit or visit.asked then return end
    local t = GetTime()
    if t - visit.opened > AH_LAST then  -- the browse never went quiet: not this visit
        visit.log.skip = "busy"
        return
    end
    local last = _G.HelloForeverDB.auctionAsked
    if type(last) == "number" and serverNow() - last < AH_GATE then
        visit.log.skip = "gate"
        return
    end
    local fast = scanFast()
    if fast or (t - visit.opened >= AH_FIRST and t - visit.lastBrowse >= AH_QUIET) then
        if pcall(_G.C_AuctionHouse.ReplicateItems) then
            visit.asked = serverNow()
            visit.log.asked = visit.asked
            _G.HelloForeverDB.auctionAsked = visit.asked
            ns.After(AH_RETRY, function() retryDepth(visit) end)
        end
        return
    end
    ns.After(2, function() askDepth(visit) end)
end

ns.On("AUCTION_HOUSE_SHOW", function()
    probing = nil   -- a pass of the last visit ends at its next frame (`cut`)
    local api = _G.C_AuctionHouse
    if type(api) ~= "table" or type(api.ReplicateItems) ~= "function"
        or type(_G.HelloForeverDB) ~= "table" then return end
    local t = GetTime()
    -- Each visit's steps, in server time, so a missing scan says which step failed (#424).
    local visits = _G.HelloForeverDB.auctionVisits
    local kept = 0
    if type(visits) == "table" then
        for _ in pairs(visits) do kept = kept + 1 end
        for i = 1, kept do
            if type(visits[i]) ~= "table" then kept = -1; break end
        end
    end
    if kept < 0 or type(visits) ~= "table" then  -- not a list of visits: start again
        visits = {}
        _G.HelloForeverDB.auctionVisits = visits
    end
    local log = { opened = serverNow() }
    visits[#visits + 1] = log
    while #visits > AH_VISITS do table.remove(visits, 1) end
    ah = { opened = t, lastBrowse = t, npc = npcId(), log = log }
    local visit = ah
    ns.After(2, function() askDepth(visit) end)
end)
-- A visit ends at the close, or at a reload or logout with the house open (`ended`). Each visit keeps the list's count
-- then (`nEnd`; 0.21.2 kept it only for a request that was never read), so a slot with no scan says whether a list had
-- come without its event (#424), and a read visit says whether the list grew after its save (0.23.6). At the close of
-- a visit with a request, the probe's pass starts (`probeEnd`); its first frame runs now.
local function endVisit(how)
    if not ah then return end
    local n = call(_G.C_AuctionHouse.GetNumReplicateItems)
    ah.log.nEnd = type(n) == "number" and n or nil
    if how == "closed" and ah.asked then startProbe(ah, "probeEnd") end
    ah.log[how] = serverNow()
    ah = nil
end
ns.On("AUCTION_HOUSE_CLOSED", function() endVisit("closed") end)
ns.On("PLAYER_LOGOUT", function() endVisit("ended") end)

-- After the request, the client's throttle events by kind; and every error of the house in the visit (#424).
local THROTTLED = {
    AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = "sent", AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = "queued",
    AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = "dropped",
    AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = "response", AUCTION_HOUSE_THROTTLED_SYSTEM_READY = "ready",
}
for event, kind in pairs(THROTTLED) do
    ns.On(event, function()
        if not (ah and ah.asked) then return end
        local counts = ah.log.throttle or {}
        ah.log.throttle = counts
        counts[kind] = (counts[kind] or 0) + 1
    end)
end
local AH_ERRORS = 5  -- errors kept a visit
ns.On("AUCTION_HOUSE_SHOW_ERROR", function(e)
    if not ah then return end
    local errors = ah.log.errors or {}
    ah.log.errors = errors
    if #errors < AH_ERRORS then errors[#errors + 1] = { at = serverNow(), n = ns.Plain(e) } end
end)
local function browsed() if ah then ah.lastBrowse = GetTime() end end
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", browsed)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", browsed)
ns.On("REPLICATE_ITEM_LIST_UPDATE", function()
    if probing then probing.lists = (probing.lists or 0) + 1 end   -- the list may change under the pass
    if not ah then return end
    ah.log.lists = (ah.log.lists or 0) + 1
    if not ah.asked then return end
    ah.log.listed = ah.log.listed or serverNow()  -- the first list after the request
    if ah.reading then return end
    local n = call(_G.C_AuctionHouse.GetNumReplicateItems)
    if type(n) ~= "number" then return end
    ah.reading = true
    ah.log.read, ah.log.n = serverNow(), n
    readDepth(ah, 0, n, { items = {}, skipped = 0, bidOnly = 0, ms = 0, frames = 0 })
end)

----------------------------------------------------------------------
-- The realm's calendar (#466): its holidays and system events of today and the next 60 days, for
-- the trade's event-driven buying and selling. Read only. The month the calendar shows is never
-- moved: GetNumDayEvents and GetDayEvent take a month offset from it. Player, guild and
-- community events are never kept (they name other players); nor are raid lockouts.
----------------------------------------------------------------------
local CAL_DAYS = 60
local CAL_KEEP = { HOLIDAY = true, SYSTEM = true }
local plain = ns.Plain

-- A table field the addon may read: not secret, and open to it (a secret table keeps its type).
local function open(t)
    t = plain(t)
    if type(t) ~= "table" then return nil end
    local can = _G.canaccesstable
    if type(can) == "function" and not can(t) then return nil end
    return t
end

-- "YYYY-MM-DD HH:MM" of a CalendarTime (realm time), or nil when it or a field is missing or secret.
local function calTime(t)
    t = open(t)
    if not t then return nil end
    local y, m, d, h, mi = plain(t.year), plain(t.month), plain(t.monthDay), plain(t.hour), plain(t.minute)
    if type(y) ~= "number" or type(m) ~= "number" or type(d) ~= "number"
        or type(h) ~= "number" or type(mi) ~= "number" then return nil end
    return string.format("%04d-%02d-%02d %02d:%02d", y, m, d, h, mi)
end

-- The block, or nil when a month, a day's count or one of its events cannot be read: then the
-- previous block stays (a part read is never saved). An event that reads but has a missing or
-- secret field is skipped and counted.
local function readCalendar(cal, now)
    local shown = open(call(cal.GetMonthInfo, 0))
    local sy, sm = shown and plain(shown.year), shown and plain(shown.month)
    if type(sy) ~= "number" or type(sm) ~= "number" then return nil end
    -- today's month as an offset from the shown one (the player may have moved the calendar)
    local offset = (plain(now.year) - sy) * 12 + (plain(now.month) - sm)
    local day, n = plain(now.monthDay), 0
    local events, seen, skipped = {}, {}, 0
    while n <= CAL_DAYS do
        local info = open(call(cal.GetMonthInfo, offset))
        local days = info and plain(info.numDays)
        if type(days) ~= "number" then return nil end
        while day <= days and n <= CAL_DAYS do
            local count = call(cal.GetNumDayEvents, offset, day)
            if type(count) ~= "number" then return nil end
            for i = 1, count do
                local e = open(call(cal.GetDayEvent, offset, day, i))
                if not e then return nil end
                local kind = plain(e.calendarType)
                if type(kind) ~= "string" then
                    skipped = skipped + 1
                elseif CAL_KEEP[kind] then
                    local id, title = plain(e.eventID), plain(e.title)
                    local starts, ends = calTime(e.startTime), calTime(e.endTime)
                    if type(id) ~= "number" or type(title) ~= "string" or not starts or not ends then
                        skipped = skipped + 1
                    elseif not seen[id .. "@" .. starts] then  -- a holiday shows on each of its days
                        seen[id .. "@" .. starts] = true
                        -- as the calendar shows it: a custom title as it is, else a global string's key
                        local key = plain(e.isCustomTitle) ~= true and title or nil
                        local name = key and _G[key]
                        events[#events + 1] = {
                            id = id, title = type(name) == "string" and name or title, key = key,
                            type = kind, starts = starts, ends = ends,
                        }
                    end
                end
            end
            day, n = day + 1, n + 1
        end
        offset, day = offset + 1, 1
    end
    return { v = 1, days = CAL_DAYS, skipped = skipped, events = events }
end

-- The player's calendar filters that hide kept events (Blizzard_Calendar's CALENDAR_FILTER_CVARS):
-- the day reads leave those events out, so a block read with one of them off is not the whole
-- calendar. Never changed here: the player's settings are theirs.
local CAL_FILTERS = { "calendarShowHolidays", "calendarShowDarkmoon", "calendarShowWeeklyHolidays",
    "calendarShowBattlegrounds" }

local function calendarHidden()
    local get = type(_G.C_CVar) == "table" and _G.C_CVar.GetCVar or _G.GetCVar
    local hidden = {}
    for _, cvar in ipairs(CAL_FILTERS) do
        local v = call(get, cvar)
        if v ~= "1" then hidden[#hidden + 1] = cvar end  -- off, or not known: not shown as whole
    end
    return hidden
end

function ns.ReadCalendar()
    local cal, dt = _G.C_Calendar, _G.C_DateAndTime
    if type(cal) ~= "table" or type(dt) ~= "table" then return end
    -- today and at, one after the other before the walk: the realm's offset from UTC
    local now = open(call(dt.GetCurrentCalendarTime))
    local today, at = calTime(now), serverNow()
    if not today then return end
    local ok, block = pcall(readCalendar, cal, now)
    if not ok or not block then return end  -- keep the previous block
    block.at, block.today, block.hidden = at, today, calendarHidden()
    _G.HelloForeverDB.calendar = block
end

-- The client sends the calendar's events after OpenCalendar; it may send them again later (the
-- player's own calendar, a new day): each list is read again, at most once in 10 s.
ns.On("CALENDAR_UPDATE_EVENT_LIST", function() ns.Debounce("calendar", 10, ns.ReadCalendar) end)
local calendarAsked = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if calendarAsked or type(_G.C_Calendar) ~= "table" then return end
    calendarAsked = true
    call(_G.C_Calendar.OpenCalendar)
end)

----------------------------------------------------------------------
-- Each merchant's whole list (#478): the vendor's rows as the client gives them (all of them, not
-- only the shown page), for the trading app's vendor prices. Read only: nothing is bought, and the
-- player's merchant filter is never changed (`filter` and `class` say what it hides).
----------------------------------------------------------------------
local merchantOpen, merchantVisit = false, 0  -- the window, and its visit (a count)
-- What HelloForever knows now and does not save, for HelloLink (#481): `merchantVisit` (one more at each
-- MERCHANT_SHOW, before its first read) and `merchant`, the last whole read saved:
-- { seq (one more at each save, per UI load), visit, npc, block }. HelloLink infers neither.
HelloForeverLive = HelloForeverLive or {}

-- The block of the open merchant, or nil when any row, link or cost cannot be read (missing, an
-- error, or a secret value): a part read is never saved.
local function readMerchant()
    local count = call(_G.GetMerchantNumItems)
    if type(count) ~= "number" then return nil end
    local get = type(_G.C_MerchantFrame) == "table" and _G.C_MerchantFrame.GetItemInfo
    local items = {}
    for i = 1, count do
        local info = open(call(get, i))
        local link = call(_G.GetMerchantItemLink, i)
        local item = type(link) == "string" and tonumber(link:match("|Hitem:(%d+)"))
        if not info or not item then return nil end
        local price, stack, stock = plain(info.price), plain(info.stackCount), plain(info.numAvailable)
        if type(price) ~= "number" or type(stack) ~= "number" or type(stock) ~= "number" then return nil end
        local row = { id = item, price = price, stack = stack, stock = stock }
        local ext = plain(info.hasExtendedCost)
        if ext ~= true and ext ~= false then return nil end
        if ext then
            -- the cost slots as the merchant frame reads them: up to MAX_ITEM_COST, an empty one
            -- skipped; a secret value anywhere is a part read (a secret link must not fall to `name`)
            local n = call(_G.GetMerchantItemCostInfo, i)
            if type(n) ~= "number" or n < 1 then return nil end
            local costs = {}
            for j = 1, math.max(n, tonumber(_G.MAX_ITEM_COST) or 3) do
                local ok, tex, value, clink, name = pcall(_G.GetMerchantItemCostItem, i, j)
                if not ok or isSecret(tex) or isSecret(value) or isSecret(clink) or isSecret(name) then return nil end
                if tex ~= nil then  -- occupied: the merchant frame shows a slot by its texture
                    if type(value) ~= "number" then return nil end
                    local cost = { count = value }
                    local itemId = type(clink) == "string" and tonumber(clink:match("|Hitem:(%d+)"))
                    local currency = type(clink) == "string" and tonumber(clink:match("|Hcurrency:(%d+)"))
                    if itemId then
                        cost.item = itemId
                    elseif currency then
                        cost.currency = currency
                    elseif type(name) == "string" and name ~= "" then
                        cost.name = name
                    else
                        return nil
                    end
                    costs[#costs + 1] = cost
                end
            end
            if #costs ~= n then return nil end
            row.costs = costs
        end
        items[i] = row
    end
    local _, class = call(_G.UnitClass, "player")
    return {
        at = serverNow(), realm = call(_G.GetRealmName), faction = call(_G.UnitFactionGroup, "player"),
        class = class, name = call(_G.UnitName, "npc"), filter = call(_G.GetMerchantFilter),
        count = count, items = items,
    }
end

function ns.ReadMerchant(visit)
    if not merchantOpen or (visit and visit ~= merchantVisit) then return end  -- a wait from an earlier visit
    local id = npcId()
    if not id then return end  -- not a creature (a player's or an object's window): not kept
    local ok, block = pcall(readMerchant)
    if not ok or not block then return end  -- keep the previous block
    local db = _G.HelloForeverDB
    if type(db.merchants) ~= "table" or db.merchants.v ~= 1 then db.merchants = { v = 1, npcs = {} } end
    db.merchants.npcs[id] = block
    -- the same read in memory with its visit, for HelloLink's strip (object 29, #481): never saved
    HelloForeverLive.merchantSeq = (HelloForeverLive.merchantSeq or 0) + 1
    HelloForeverLive.merchant = { seq = HelloForeverLive.merchantSeq, visit = merchantVisit, npc = id, block = block }
end

-- At the open, then again as the client fills in rows and links: at most one read a second, by
-- visit, so a wait left by the last vendor's updates never holds this one (review of #479).
-- ponytail: one small debounce entry per visit for the session; a shared key with a reset if it matters.
local function merchantChanged()
    local v = merchantVisit
    if merchantOpen then ns.Debounce("merchant" .. v, 1, function() ns.ReadMerchant(v) end) end
end
ns.On("MERCHANT_SHOW", function()
    merchantOpen, merchantVisit = true, merchantVisit + 1
    HelloForeverLive.merchantVisit = merchantVisit
    merchantChanged()
end)
ns.On("MERCHANT_UPDATE", merchantChanged)
ns.On("GET_ITEM_INFO_RECEIVED", merchantChanged)
ns.On("MERCHANT_CLOSED", function() merchantOpen = false end)
