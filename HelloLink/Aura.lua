-- /hlink probe aura on [target spell id] [player spell id] | off (docs/SECRETS.md section 4.1): the
-- client's own aura container, made by HelloLink. Questions for the game:
-- 1. Can an add-on make one (CustomAuraContainerTemplate) and give it slots, an icon and bars?
-- 2. Does the client fill the slots in a fight: your debuffs on the target, the buffs on the player?
-- 3. Do the bars show the time left and the stacks, so that a reader can measure them?
-- Each unit has a slot for its first aura and, with a spell id, a slot for that spell (a debuff on a
-- hostile target and a buff on the player are the cases where the client allows a spell filter). Every
-- 0.2 s the addon asks only whether each button is shown and what kind its duration bar's value is; it
-- never compares, indexes or does arithmetic on a value that may be secret. Counts by combat state in
-- HelloLinkDB.auraProbe (/reload writes it); a screenshot of the window shows the bars (plan/01 section 31).
local _, ns = ...
ns = ns or {}
local K = ns.ProbeKit

local WIN_W, ROW_H, TOP, RIGHT, EVERY, ICON, BAR_W, BAR_H, STACKS = 240, 56, 420, 20, 0.2, 32, 76, 10, 5
local WHITE = "Interface\\Buttons\\WHITE8X8"
-- One row a unit; its slots: the first aura, and a spell (the id from `on`, by row).
local ROWS = {
    { unit = "target", any = "HARMFUL|PLAYER", spell = "HARMFUL", label = "target: your debuffs" },
    { unit = "player", any = "HELPFUL", spell = "HELPFUL", label = "player: buffs" },
}

local clip, unit, results, wait, spells, setupError
local containers, slots = {}, {}

local function tally(name, st)
    local key = name .. ", " .. st
    local r = results[key] or { ok = 0, failed = 0, reads = {}, drawn = 0, empty = 0 }
    results[key] = r
    return r
end
local function failed(r, e)
    r.failed = r.failed + 1
    r.error = r.error or K.errtext(e)
end
-- Counts a read by its kind (one issecretvalue call) and gives the kind: only a plain one may be tested.
local function read(r, v)
    local k = K.kind(v)
    r.reads[k] = (r.reads[k] or 0) + 1
    return k
end

-- One setup call, counted on its own; true when it ran.
local function step(name, fn)
    local r = tally("setup " .. name, K.state())
    local ok, e = pcall(fn)
    if ok then r.ok = r.ok + 1 else failed(r, e) end
    return ok
end

local function bar(button, y, r, g, b)
    local s = _G.CreateFrame("StatusBar", nil, button)
    s:SetSize(BAR_W * unit, BAR_H * unit)
    s:SetPoint("TOPLEFT", button, "TOPLEFT", (ICON + 4) * unit, -y * unit)
    s:SetStatusBarTexture(WHITE)
    s:SetStatusBarColor(r, g, b)
    local back = s:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.25, 0.25, 0.25, 1)
    return s
end

-- A slot's button with its icon and two bars; each call counted, a refusal skips only that call.
local function slot(c, row, kind, x, y, options)
    local name = row.unit .. " " .. kind
    local button
    if not step(name .. ", slot", function() button = c:AddAuraSlot(kind, row[kind], options) end) or not button then
        return
    end
    step(name .. ", place", function()
        button:SetSize(ICON * unit, ICON * unit)
        button:SetPoint("TOPLEFT", clip, "TOPLEFT", x * unit, -y * unit)
    end)
    step(name .. ", icon", function()
        local t = button:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints()
        button:SetIcon(t)
    end)
    local duration
    step(name .. ", duration bar", function()
        local d = bar(button, 2, 0, 1, 0)
        -- The time left; the client's default is the time gone (ElapsedTime).
        button:SetDurationBar(d, { direction = K.lookup("Enum.StatusBarTimerDirection.RemainingTime") })
        duration = d
    end)
    step(name .. ", stack bar", function()
        button:SetApplicationBar(bar(button, 18, 0.2, 0.5, 1), { maxApplications = STACKS })
    end)
    slots[#slots + 1] = { name = name, button = button, duration = duration }
end

local function build()
    clip = _G.CreateFrame("Frame", nil, _G.UIParent)
    clip:SetFrameStrata("TOOLTIP")
    clip:SetSize(WIN_W * unit, #ROWS * ROW_H * unit)
    clip:SetPoint("TOPRIGHT", _G.UIParent, "TOPRIGHT", -RIGHT * unit, -TOP * unit)
    local back = clip:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.6)
    for i, row in ipairs(ROWS) do
        local y = (i - 1) * ROW_H
        local label = clip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", clip, "TOPLEFT", 4 * unit, -y * unit)
        label:SetText(row.label .. (spells[i] and (", spell " .. spells[i]) or ""))
        local ok, c = pcall(_G.CreateFrame, "AuraContainer", nil, clip, "CustomAuraContainerTemplate")
        if not ok then
            setupError = K.errtext(c)
            return
        end
        if step(row.unit .. ", container", function()
            c:SetAllPoints()
            c:SetUnit(row.unit)
        end) then
            containers[row.unit] = c
            slot(c, row, "any", 4, y + 14)
            if spells[i] then
                slot(c, row, "spell", 124, y + 14, { candidateFilters = { includeSpellIDs = { [spells[i]] = true } } })
            end
        end
    end
end

local function update()
    local st = K.state()
    for _, s in ipairs(slots) do
        local r = tally("shown " .. s.name, st)
        local ok, v = pcall(s.button.IsShown, s.button)
        if ok then
            r.ok = r.ok + 1
            if read(r, v) == "boolean" then
                if v then r.drawn = r.drawn + 1 else r.empty = r.empty + 1 end
            end
        else
            failed(r, v)
        end
        if s.duration then
            local rd = tally("duration " .. s.name, st)
            local okV, value = pcall(s.duration.GetValue, s.duration)
            if okV then
                rd.ok = rd.ok + 1
                read(rd, value)
            else
                failed(rd, value)
            end
        end
    end
end

-- The container does not follow a target change by itself (AuraContainerSharedMixin:UpdateAllAuras).
local function refresh()
    local c = containers.target
    if not c then return end
    local r = tally("refresh target", K.state())
    local ok, e = pcall(c.UpdateAllAuras, c)
    if ok then r.ok = r.ok + 1 else failed(r, e) end
end

function ns.ProbeAura(arg)
    if arg == "off" then
        if clip then
            clip:Hide()
            clip:SetScript("OnUpdate", nil)
            clip:UnregisterEvent("PLAYER_TARGET_CHANGED")
        end
        return "probe aura: off; the counts stay in HelloLinkDB.auraProbe, /reload writes them."
    end
    local word, a, b = (arg or ""):match("^(%S*)%s*(%d*)%s*(%d*)$")
    if word ~= "on" then return "use /hlink probe aura on [target spell id] [player spell id] | off" end
    local physical = K.lookup("GetPhysicalScreenSize")
    if type(physical) ~= "function" then return "probe aura: this client has no GetPhysicalScreenSize." end
    if type(_G.HelloLinkDB) ~= "table" then _G.HelloLinkDB = {} end
    if not clip then
        local okAt, at = pcall(K.lookup("time"))
        spells, results = { tonumber(a), tonumber(b) }, {}
        _G.HelloLinkDB.auraProbe = { at = okAt and not K.secret(at) and at or nil, spells = spells, results = results }
        local _, height = physical()
        unit = 768 / height / _G.UIParent:GetEffectiveScale()
        build()
        clip:SetScript("OnEvent", refresh)
    end
    clip:RegisterEvent("PLAYER_TARGET_CHANGED")
    wait = EVERY   -- the first frame updates at once
    clip:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + elapsed
        if wait < EVERY then return end
        wait = 0
        update()
    end)
    clip:Show()
    local reply = "probe aura: on. Below the minimap: the client's own aura buttons, your first debuff on the "
        .. "target and the first buff on you, each with its time left (green bar) and stacks (blue bar)"
        .. ((spells[1] or spells[2]) and ", and a slot for each spell id given" or "")
        .. ". The slots are made once: /reload to change the ids. /hlink probe aura off ends it."
    if setupError then reply = reply .. " No CustomAuraContainerTemplate: " .. setupError end
    return reply
end
