-- The realm's calendar (#466): a mock client's calendar, read at login across three months, with
-- the month it shows left where the player put it.
-- Run: lua5.1 tests/calendar_test.lua
local results, failed = 0, 0
local function check(name, cond)
  results = results + 1
  if not cond then failed = failed + 1 end
  print((cond and "PASS " or "FAIL ") .. name)
end

local now, server = 100.0, 1797300000
time = function() return server end
GetTime = function() return now end
GetServerTime = function() return server end
function GetBuildInfo() return "1.60.1", "70862", "Nov 3 2026", 16001 end
C_AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "0.22.0" or nil end }
CreateFrame = function()
  local f = { scripts = {} }
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:RegisterEvent() end
  function f:UnregisterEvent() end
  return f
end
local timers = {}
C_Timer = {
  After = function(sec, fn) timers[#timers + 1] = { at = now + sec, fn = fn } end,
  NewTicker = function() return { Cancel = function() end } end,
}
InCombatLockdown = function() return false end

local SECRET = "secret!"
_G.issecretvalue = function(v) return v == SECRET end

-- The realm's events by day ("YYYY-MM-DD"). A holiday shows on each of its days.
local function at(y, m, d, h, mi) return { year = y, month = m, monthDay = d, hour = h, minute = mi } end
local veil = { eventID = 141, title = "Feast of Winter Veil", calendarType = "HOLIDAY",
  startTime = at(2026, 12, 16, 10, 0), endTime = at(2027, 1, 2, 6, 0) }
local faire = { eventID = 479, title = "Darkmoon Faire", calendarType = "HOLIDAY",
  startTime = at(2027, 2, 7, 0, 1), endTime = at(2027, 2, 13, 23, 59) }
local days = {}
local function on(y, m, d, e)
  local k = string.format("%04d-%02d-%02d", y, m, d)
  days[k] = days[k] or {}
  table.insert(days[k], e)
end
on(2026, 12, 10, { eventID = 9, title = "Before today", calendarType = "HOLIDAY",
  startTime = at(2026, 12, 10, 0, 0), endTime = at(2026, 12, 10, 23, 0) })
for d = 16, 31 do on(2026, 12, d, veil) end
for d = 1, 2 do on(2027, 1, d, veil) end
on(2026, 12, 20, { eventID = 7, title = "A player's raid", calendarType = "PLAYER",
  startTime = at(2026, 12, 20, 20, 0), endTime = at(2026, 12, 20, 23, 0) })
on(2026, 12, 23, { eventID = 8, title = "Lockout", calendarType = "RAID_LOCKOUT",
  startTime = at(2026, 12, 23, 8, 0), endTime = at(2026, 12, 23, 8, 0) })
on(2027, 1, 5, { eventID = 11, title = SECRET, calendarType = "HOLIDAY",
  startTime = at(2027, 1, 5, 0, 0), endTime = at(2027, 1, 6, 0, 0) })
on(2027, 1, 9, { eventID = 12, title = "Maintenance", calendarType = "SYSTEM",
  startTime = at(2027, 1, 9, 3, 0), endTime = at(2027, 1, 9, 7, 0) })
for d = 7, 13 do on(2027, 2, d, faire) end
on(2027, 2, 14, { eventID = 13, title = "Day 61", calendarType = "HOLIDAY",
  startTime = at(2027, 2, 14, 0, 0), endTime = at(2027, 2, 14, 1, 0) })

-- The calendar shows November 2026 (the player moved it back); today is 15 December 2026.
local shownY, shownM, opened = 2026, 11, 0
local function month(offset)
  local m = shownM - 1 + offset
  return shownY + math.floor(m / 12), m % 12 + 1
end
local numDays = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local function list(offset, d)
  local y, m = month(offset)
  return days[string.format("%04d-%02d-%02d", y, m, d)] or {}
end
C_DateAndTime = { GetCurrentCalendarTime = function() return at(2026, 12, 15, 10, 5) end }
C_Calendar = {
  OpenCalendar = function() opened = opened + 1 end,
  GetMonthInfo = function(offset)
    local y, m = month(offset or 0)
    return { year = y, month = m, numDays = numDays[m], firstWeekday = 1 }
  end,
  GetNumDayEvents = function(offset, d) return #list(offset, d) end,
  GetDayEvent = function(offset, d, i) return list(offset, d)[i] end,
  SetMonth = function() error("the shown month must not move") end,
  SetAbsMonth = function() error("the shown month must not move") end,
}

HelloForeverDB = nil
local ns = {}
assert(loadfile("./HelloForever/Core.lua"))("HelloForever", ns)
ns.InitDB()
assert(loadfile("./HelloForever/Snapshot.lua"))("HelloForever", ns)
local function fire(event, ...) ns.eventFrame.scripts.OnEvent(ns.eventFrame, event, ...) end

fire("PLAYER_ENTERING_WORLD")
fire("PLAYER_ENTERING_WORLD")
check("the calendar is opened once a session", opened == 1)
check("nothing is saved before the client sends the events", HelloForeverDB.calendar == nil)
fire("CALENDAR_UPDATE_EVENT_LIST")
local c = HelloForeverDB.calendar
check("the block is saved", type(c) == "table" and c.v == 1 and c.at == server and c.days == 60)
check("today in realm time", c and c.today == "2026-12-15 10:05")
local ids = {}
for i, e in ipairs(c and c.events or {}) do ids[i] = e.id end
check("holidays and system events of today to day 60, each once, in day order",
  table.concat(ids, ",") == "141,12,479")
local v = c and c.events[1]
check("an event's title, type, start and end",
  v and v.title == "Feast of Winter Veil" and v.type == "HOLIDAY"
  and v.starts == "2026-12-16 10:00" and v.ends == "2027-01-02 06:00")
check("a secret title is skipped and counted", c and c.skipped == 1)
check("the faire, two months on", c and c.events[3] and c.events[3].starts == "2027-02-07 00:01")

print(string.format("%d checks, %d failed", results, failed))
os.exit(failed == 0 and 0 or 1)
