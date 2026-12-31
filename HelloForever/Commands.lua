-- HelloForever / Commands.lua
-- The /hello slash command.
local addonName, ns = ...

local type, tostring, tonumber, pairs, next, ipairs = type, tostring, tonumber, pairs, next, ipairs
local floor = math.floor
local call = ns.Call

local function say(msg)
    _G.print(ns.PREFIX .. ": " .. msg)
end

local function printApiUsed()
    local a = ns.ApiUsed()
    local c = ns.Char()
    if type(a) ~= "table" or next(a) == nil then
        a = (c.snapshot and c.snapshot._apiUsed) or {}
    end
    _G.print(ns.PREFIX .. " debug _apiUsed:")
    _G.print("  talents=" .. tostring(a.talents)
        .. " cfgType=" .. tostring(a.talentConfigType)
        .. " tabs=" .. tostring(a.talentTabs)
        .. " scanned=" .. tostring(a.talentNodesScanned)
        .. " learned=" .. tostring(a.talentLeaves)
        .. " unspent=" .. tostring(a.talentUnspent))
    _G.print("  talentFirst3=" .. tostring(a.talentFirst))
    local s = c.snapshot
    local tt = s and s.talents
    if type(tt) == "table" and type(tt.tabs) == "table" then
        local parts = {}
        for i = 1, #tt.tabs do
            local tb = tt.tabs[i]
            parts[#parts + 1] = tostring(tb.name) .. "=" .. tostring(tb.points)
        end
        _G.print("  talentTabs: " .. table.concat(parts, "  ")
            .. (tt.spec and ("  spec=" .. tostring(tt.spec.name) .. "#" .. tostring(tt.spec.id)) or ""))
    end
    _G.print("  skills=" .. tostring(a.skills) .. " count=" .. tostring(a.skillCount))
    _G.print("  reputations=" .. tostring(a.reputations) .. " count=" .. tostring(a.repCount))
    _G.print("  quests=" .. tostring(a.quests) .. " count=" .. tostring(a.questCount))
    _G.print("  equipped=" .. tostring(a.equipped) .. " count=" .. tostring(a.equippedCount))
    _G.print("  bags=" .. tostring(a.bags) .. " count=" .. tostring(a.bagCount)
        .. " pet=" .. tostring(a.pet) .. " petAbilities=" .. tostring(a.petAbilityCount))
    if s then
        local eqN = 0
        if type(s.equipped) == "table" then for _ in pairs(s.equipped) do eqN = eqN + 1 end end
        _G.print(("  snapshot reason=%s valid=%s level=%s xp=%s/%s money=%s eq=%d tal=%d sk=%d q=%d")
            :format(
                tostring(s.reason), tostring(s._valid),
                tostring(s.level), tostring(s.xp), tostring(s.xpMax),
                tostring(s.money), eqN,
                type(s.talents) == "table" and type(s.talents.nodes) == "table" and #s.talents.nodes or 0,
                type(s.skills) == "table" and #s.skills or 0,
                type(s.quests) == "table" and (s.quests.log and #s.quests.log or #s.quests) or 0
            ))
        if type(s.freshness) == "table" then
            local parts = {}
            for _, name in ipairs({ "level", "gold", "gear", "bags", "stats", "talents",
                "professions", "reputation", "quests", "pet", "zone", "timePlayed" }) do
                local f = s.freshness[name]
                if f then parts[#parts + 1] = name .. "=" .. tostring(f.status) end
            end
            _G.print("  freshness: " .. table.concat(parts, " "))
        end
    else
        _G.print("  (no snapshot yet)")
    end
    local cl = ns.ClientInfo()
    _G.print(("  addon=%s sourceRevision=%s schemaVersion=%s installId=%s"):format(
        tostring(ns.version), tostring(ns.SOURCE_REVISION), tostring(ns.SCHEMA_VERSION),
        tostring(HelloForeverDB and HelloForeverDB.installId)))
    _G.print(("  client=%s gameBuild=%s toc=%s project=%s secrets=%s combat=%s"):format(
        tostring(cl.version), tostring(cl.build), tostring(cl.toc), tostring(_G.WOW_PROJECT_ID),
        tostring(type(_G.issecretvalue) == "function"), tostring(ns.InCombat())))
    local ids = c.contextIds
    if type(ids) == "table" then
        _G.print(("  context gear=%s talents=%s pet=%s"):format(
            tostring(ids.gear), tostring(ids.talents), tostring(ids.pet)))
    end
    _G.print(ns.StateLine())
    local mh = ns.SampleMH()
    _G.print(("  mh status=%s addon=%s"):format(tostring(mh.status), tostring(mh.addon or "-")))
    _G.print(ns.FightsDebugLine())
end

local HELP = {
    "/hello                     status and this list",
    "/hello ui                  fight history window (or click the panel)",
    "/hello settings            the settings window: every setting below, without typing",
    "/hello show | hide         XP panel on / off",
    "/hello lock | unlock       pin the panel / allow dragging",
    "/hello scale <0.5-2.5>     panel size",
    "/hello resetpos            put the panel back at the top of the screen",
    "/hello reset               restart the session counters (XP/h, gold, fights)",
    "/hello snap                force a character snapshot",
    "/hello fights [n|read]     last n fights in chat / re-read the meter now",
    "/hello fights test [on|off|big]  the strip's outbox: its counts / print each stored record's key, rev and SHA-256 / a 4 KB test record",
    "/hello levels [n]          level-up log",
    "/hello announce on|off     one chat line per captured fight",
    "/hello baseline on|off|reset  after a fight: how it went against the usual fight",
    "/hello scan fast on|off   the auction scan: ask at the open, read for 200 ms a frame (a trading machine)",
    "/hello scan probe <id>|off  keep one item's rows from the whole auction list after the scan and at the close",
    "/hello assist [on|off|list|test|lang <code>|mute <key>|unmute <key>|outside on|off]  the assistant (/hello assist opens its window)",
    "/hello ask <topic>         ask the companion (the topic: session)",
    "/hello export              fight-log size, budget and trim status",
    "/hello budget <MB>         fight-log size budget per character (1-20)",
    "/hello purge <days>        drop stored fights older than <days> days (under 7: add 'force')",
    "/hello combatlog on|off|auto",
    "/hello debug               API / fight-log diagnostics",
    "/hello selftest            which client events and APIs this addon found (run after playing a bit)",
}

local function printStatus()
    local level = call(UnitLevel, "player")
    local zone = call(GetZoneText) or "?"
    local sub = call(GetSubZoneText)
    if sub and sub ~= "" then zone = zone .. " - " .. sub end
    say(("level %s, in %s."):format(tostring(level or "?"), zone))
    local perHour, eta = ns.XPRate()
    local n, days, _, bytes, _, budget = ns.FightsStats()
    _G.print(("  v%s  XP/h %s  level in %s  fights %d in %d day(s), %.0f of %.0f KB"):format(
        ns.version, ns.FmtNum(perHour), eta and ns.FmtDur(eta) or "--", n, days, bytes / 1024, budget / 1024))
end

local function onOff(rest, current)
    if rest == "on" then return true end
    if rest == "off" then return false end
    if rest == "" or rest == "toggle" then return not current end
    return nil
end

local commands = {}

commands.help = function()
    printStatus()
    for i = 1, #HELP do _G.print("  " .. HELP[i]) end
end

commands.reset = function()
    ns.ResetSession()
    say("XP counter reset.")
end

commands.snap = function()
    if ns.InCombat() then
        ns.AfterCombat("snap", function() ns.TakeSnapshot("slash") end)
        say("in combat: snapshot queued until the fight ends.")
        return
    end
    local before = ns.Char().snapshot
    local snap = ns.TakeSnapshot("slash")
    if snap == before then return say("snapshot not saved: the client gave no level, XP or money. The last one stays.") end
    say(("snapshot saved (level %s, %s, valid=%s)."):format(
        tostring(snap.level), tostring(snap.zone), tostring(snap._valid)))
end

commands.debug = function()
    -- Force a live collect so the API trace is fresh, without overwriting a good snapshot
    -- with a wipe (TakeSnapshot guards) and never mid-fight.
    if not ns.InCombat() then ns.TakeSnapshot("debug") end
    if ns.Assist then pcall(ns.Assist.Debug) end
    printApiUsed()
end

-- APIs the collectors rely on, by what breaks without them. Each is optional in code;
-- this only reports which ones this client has.
local API_PROBES = {
    { "fights", "C_DamageMeter.GetAvailableCombatSessions" },
    { "fights", "C_DamageMeter.GetCombatSessionFromID" },
    { "fights", "C_DamageMeter.GetCombatSessionSourceFromID" },
    { "fight encoding", "C_EncodingUtil.SerializeJSON" },
    { "fight encoding", "C_EncodingUtil.CompressString" },
    { "fight encoding", "C_EncodingUtil.EncodeBase64" },
    { "death recaps", "C_DeathRecap.GetRecapEvents" },
    { "quest log", "C_QuestLog.GetInfo" },
    { "quest objectives", "C_QuestLog.GetQuestObjectives" },
    { "quest ready flag", "C_QuestLog.IsComplete" },
    { "quest ready flag", "IsQuestComplete" },
    { "quest failed flag", "C_QuestLog.IsFailed" },
    { "quest history", "C_QuestLog.IsQuestFlaggedCompleted" },
    { "quest history", "C_QuestLog.GetAllCompletedQuestIDs" },
    { "bags", "C_Container.GetContainerItemInfo" },
    { "talents", "C_Traits.GetConfigInfo" },
    { "talents", "C_SpecializationInfo.GetCombatConfigIDForSpecGroup" },
    { "skills", "C_SkillInfo.GetSkillLineInfo" },
    { "pet", "HasPetUI" },
    { "pet", "GetPetHappiness" },
    { "pet", "GetPetTrainingPoints" },
    { "pet", "GetPetActionInfo" },
    { "pet", "C_SpellBook.HasPetSpells" },
    { "spell names", "C_Spell.GetSpellName" },
    { "pull stats", "UnitHealth" },
    { "pull stats", "UnitPower" },
    { "pull stats", "UnitClassification" },
    { "context auras", "C_UnitAuras.GetAuraDataByIndex" },
    { "addon list", "C_AddOns.IsAddOnLoaded" },
}

local function resolve(path)
    local v = _G
    for part in path:gmatch("[^%.]+") do
        if type(v) ~= "table" then return nil end
        v = v[part]
    end
    return v
end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

-- One screen that answers "did this client give the addon what it expects?". Also stored
-- in SavedVariables (HelloForeverDB.selftest), so the offline pipeline can read it.
commands.selftest = function()
    local result = { t = _G.time(), missingEvents = {}, silentEvents = {}, missingApis = {}, sections = {} }
    say(("selftest (addon %s, client %s build %s)"):format(
        tostring(ns.version), tostring(ns.ClientInfo().version), tostring(ns.ClientInfo().build)))

    local fired = {}
    for _, event in ipairs(sortedKeys(ns.eventLog)) do
        local n = ns.eventLog[event]
        if n == false then
            result.missingEvents[#result.missingEvents + 1] = event
        elseif n == 0 then
            result.silentEvents[#result.silentEvents + 1] = event
        else
            fired[#fired + 1] = event .. "=" .. n
        end
    end
    _G.print("  events unknown to this client: " .. (#result.missingEvents > 0 and table.concat(result.missingEvents, ", ") or "none"))
    _G.print("  events registered but not fired yet this session: " .. (#result.silentEvents > 0 and table.concat(result.silentEvents, ", ") or "none"))
    _G.print("  events fired: " .. (#fired > 0 and table.concat(fired, " ") or "none"))

    local have = 0
    for i = 1, #API_PROBES do
        local what, path = API_PROBES[i][1], API_PROBES[i][2]
        if type(resolve(path)) == "function" then
            have = have + 1
        else
            result.missingApis[#result.missingApis + 1] = path .. " (" .. what .. ")"
        end
    end
    _G.print(("  APIs present: %d of %d"):format(have, #API_PROBES))
    for i = 1, #result.missingApis do _G.print("    missing: " .. result.missingApis[i]) end

    -- a fresh snapshot says which sections the client could actually fill
    if not ns.InCombat() then ns.TakeSnapshot("selftest") end
    local snap = ns.Char().snapshot
    local notOk = {}
    if snap and type(snap.freshness) == "table" then
        for _, name in ipairs(sortedKeys(snap.freshness)) do
            local status = snap.freshness[name].status
            result.sections[name] = status
            if status ~= "ok" then notOk[#notOk + 1] = name .. "=" .. tostring(status) end
        end
    end
    _G.print("  snapshot sections not ok: " .. (#notOk > 0 and table.concat(notOk, " ") or "none"))
    local mh = ns.SampleMH()
    result.mh = mh.status
    _G.print(("  Matty Hunter: %s%s"):format(tostring(mh.status), mh.note and (" (" .. mh.note .. ")") or ""))
    result.fights = ns.fightStatus and ns.fightStatus.state or nil
    _G.print(ns.FightsDebugLine())
    ns.db.selftest = result
    _G.print("  Saved to SavedVariables at the next /reload or logout. An event that is \"not fired yet\" is only")
    _G.print("  a finding after you have done the thing it reports (loot, hand in a quest, spend a talent point).")
end

commands.fights = function(rest)
    local test = rest == "test" and "" or rest:match("^test%s+(.+)$")   -- #449: the outbox's test switch
    if test == "big" then return ns.FightsTestBig() end
    if test then return ns.OutboxTest(test) end
    if rest == "read" then ns.FightsKick("slash") end
    local n = tonumber(rest)
    n = n and floor(n) or 5
    if n < 1 then n = 1 elseif n > 50 then n = 50 end
    ns.PrintFights(n)
end

commands.export = function()
    ns.PrintExport()
end

commands.levels = function(rest)
    local n = tonumber(rest)
    ns.PrintLevels(n and n >= 1 and floor(n) or 10)
end

commands.combatlog = function(rest)
    if rest ~= "on" and rest ~= "off" and rest ~= "auto" then
        say("combatlog = " .. tostring(ns.settings.combatLog or "on") .. " (use /hello combatlog on|off|auto)")
        return
    end
    ns.SetCombatLogMode(rest)
    say("combatlog set to " .. rest)
end

commands.announce = function(rest)
    local v = onOff(rest, ns.settings.announce)
    if v == nil then
        say("announce = " .. (ns.settings.announce and "on" or "off") .. " (use /hello announce on|off)")
        return
    end
    ns.settings.announce = v
    say("fight announcements " .. (v and "on" or "off") .. ".")
end

-- 0.23.6: `/hello scan probe ITEM|off`: one item's rows from the whole replicate list after the save and at the close
-- of each visit with a request (Snapshot.lua, auctionVisits `probe` and `probeEnd`).
local function scanProbe(arg)
    if arg == "off" then
        ns.settings.scanProbe = false
        say("auction probe off.")
        return
    end
    local id = arg:match("^%d+$") and tonumber(arg)
    if not id or id < 1 then
        local cur = ns.settings.scanProbe
        say("scan probe = " .. tostring(cur or "off") .. " (use /hello scan probe <item id>|off)")
        return
    end
    ns.settings.scanProbe = id
    say(("auction probe on: item %d's rows after each scan's save and at the close."):format(id))
end

commands.scan = function(rest)   -- 0.23.2: the auction depth scan (Snapshot.lua)
    local probe = rest == "probe" and "" or rest:match("^probe%s+(.+)$")
    if probe then return scanProbe(probe) end
    local v = rest == "fast" and "" or rest:match("^fast%s+(.+)$")   -- "fast" a word of its own
    v = v and onOff(v, ns.ScanFast())   -- a toggle turns the value in effect
    if v == nil then
        say("scan fast = " .. (ns.settings.scanFast == nil and "not set (on with HelloTrade's strip scan on)"
            or ns.settings.scanFast and "on" or "off") .. " (use /hello scan fast on|off)")
        return
    end
    ns.settings.scanFast = v
    say("auction scan fast " .. (v and "on" or "off") .. ".")
end

commands.baseline = function(rest)
    if rest == "reset" then
        ns.FightsBaselineReset()
        say("fight baseline emptied. Fights that started before now are not counted.")
        return
    end
    local v = onOff(rest, ns.settings.baseline)
    if v == nil then
        say("baseline = " .. (ns.settings.baseline and "on" or "off") .. " (use /hello baseline on|off|reset)")
        return
    end
    ns.settings.baseline = v
    say("fight baseline line " .. (v and "on" or "off") .. ".")
end

-- 0.8.0 had a reload when AFK. This client refuses ReloadUI without a key press, so it never worked.
commands.afkreload = function()
    say("the reload when AFK is gone: on this client a reload needs a key press. Type /reload yourself.")
end

commands.budget = function(rest)
    local mb = tonumber(rest)
    if not mb or mb < 1 or mb > 20 then
        say(("fight-log budget = %s MB per character (use /hello budget <1-20>)"):format(tostring(ns.settings.budgetMB)))
        return
    end
    ns.settings.budgetMB = mb
    say(("fight-log budget set to %s MB. Days older than a week are trimmed once the log is past it."):format(tostring(mb)))
end

commands.purge = function(rest)
    local arg, force = rest:match("^(%S*)%s*(%S*)$")
    local days = tonumber(arg)
    if not days or days < 1 then
        say("use /hello purge <days> to drop stored fights older than that many days.")
        return
    end
    -- Days inside the keep window may not have been exported yet: ask for it explicitly.
    if days < 7 and force ~= "force" then
        say(("fights newer than 7 days are normally kept for the export. Type /hello purge %d force to drop them anyway."):format(days))
        return
    end
    local fights, buckets = ns.FightsPurge(floor(days))
    say(("purged %d fight(s) in %d day(s) older than %d day(s)."):format(fights, buckets, floor(days)))
end

local function ui() return ns.UI end

commands.ask = function(rest)
    if ns.Assist and not pcall(ns.Assist.Ask, rest) then say("the assistant failed; /hello debug says more.") end
end

commands.assist = function(rest, typed)
    -- The assistant never breaks a command (docs/specs/115.md, decision 8).
    if ns.Assist and not pcall(ns.Assist.Command, rest, typed) then say("the assistant failed; /hello debug says more.") end
end

commands.ui = function()
    if ui() then ui().ToggleFights() end
end
commands.settings = function()
    if ui() then ui().OpenSettings() end
end
commands.show = function()
    if ui() then ui().SetShown(true) end
    say("panel shown.")
end
commands.hide = function()
    if ui() then ui().SetShown(false) end
    say("panel hidden (/hello show brings it back).")
end
commands.toggle = function()
    if ui() then ui().SetShown(not ns.settings.shown) end
end
commands.lock = function()
    ns.settings.locked = true
    say("panel locked.")
end
commands.unlock = function()
    ns.settings.locked = false
    say("panel unlocked; drag it with the left mouse button.")
end
commands.scale = function(rest)
    local v = tonumber(rest)
    if not v then
        say(("scale = %s (use /hello scale <0.5-2.5>)"):format(tostring(ns.settings.scale)))
        return
    end
    if ui() then ui().SetScale(v) else ns.settings.scale = v end
    say("scale set to " .. tostring(ns.settings.scale) .. ".")
end
commands.resetpos = function()
    if ui() then ui().ResetPosition() else ns.db.pos = nil end
    say("panel position reset.")
end

SLASH_HELLOFOREVER1 = "/hello"
SlashCmdList["HELLOFOREVER"] = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$") or ""
    local cmd, rest = msg:match("^(%S+)%s*(.*)$")
    cmd = cmd and cmd:lower() or ""
    rest = rest or ""
    if not ns.db then ns.InitDB() end
    local fn = commands[cmd]
    if fn then
        fn(rest:lower(), rest) -- the second as it was typed: a muted subject's key has its case
        return
    end
    if cmd ~= "" then say("unknown command '" .. cmd .. "'.") end
    commands.help()
end
