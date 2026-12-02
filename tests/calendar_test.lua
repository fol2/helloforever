-- The realm's calendar (#466): a mock client's calendar, read across three months, with the month
-- it shows left where the player put it.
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
local function advance(sec)
  local stop = now + sec
  while true do
    local nextI
    for i, t in ipairs(timers) do
      if t.at <= stop and (not nextI or t.at < timers[nextI].at) then nextI = i end
    end
    if not nextI then break end
    local t = table.remove(timers, nextI)
    if t.at > now then server = server + (t.at - now); now = t.at end
    t.fn()
  end
  server = server + (stop - now); now = stop
end
InCombatLockdown = function() return false end

-- Secret values of each field's type: a string, a number and a table.
local SECRET_S, SECRET_N, SECRET_T = "secret!", 4242, {}
_G.issecretvalue = function(v) return v == SECRET_S or v == SECRET_N or v == SECRET_T end

-- The realm's events by day ("YYYY-MM-DD"). A holiday shows on each of its days.
local function at(y, m, d, h, mi) return { year = y, month = m, monthDay = d, hour = h, minute = mi } end
local days = {}
local function on(y, m, d, e)
  local k = string.format("%04d-%02d-%02d", y, m, d)
  days[k] = days[k] or {}
  table.insert(days[k], e)
end
local function event(id, title, kind, starts, ends)
  return { eventID = id, title = title, calendarType = kind, startTime = starts, endTime = ends }
end
local veil = event(141, "Feast of Winter Veil", "HOLIDAY", at(2026, 12, 16, 10, 0), at(2027, 1, 2, 6, 0))
local faire = event(479, "Darkmoon Faire", "HOLIDAY", at(2027, 2, 7, 0, 1), at(2027, 2, 13, 23, 59))
on(2026, 12, 14, event(9, "The day before today", "HOLIDAY", at(2026, 12, 14, 0, 0), at(2026, 12, 14, 23, 0)))
on(2026, 12, 15, event(100, "Today", "HOLIDAY", at(2026, 12, 15, 0, 0), at(2026, 12, 15, 23, 0)))
for d = 16, 31 do on(2026, 12, d, veil) end
for d = 1, 2 do on(2027, 1, d, veil) end
on(2026, 12, 20, event(7, "A player's raid", "PLAYER", at(2026, 12, 20, 20, 0), at(2026, 12, 20, 23, 0)))
on(2026, 12, 21, event(6, "A guild's raid", "GUILD_EVENT", at(2026, 12, 21, 20, 0), at(2026, 12, 21, 23, 0)))
on(2026, 12, 22, event(5, "A community's", "COMMUNITY_EVENT", at(2026, 12, 22, 20, 0), at(2026, 12, 22, 23, 0)))
on(2026, 12, 23, event(8, "Lockout", "RAID_LOCKOUT", at(2026, 12, 23, 8, 0), at(2026, 12, 23, 8, 0)))
on(2027, 1, 5, event(11, SECRET_S, "HOLIDAY", at(2027, 1, 5, 0, 0), at(2027, 1, 6, 0, 0)))
on(2027, 1, 6, event(SECRET_N, "Secret id", "HOLIDAY", at(2027, 1, 6, 0, 0), at(2027, 1, 7, 0, 0)))
on(2027, 1, 7, event(14, "Secret type", SECRET_S, at(2027, 1, 7, 0, 0), at(2027, 1, 8, 0, 0)))
on(2027, 1, 8, event(15, "Secret start", "HOLIDAY", SECRET_T, at(2027, 1, 9, 0, 0)))
on(2027, 1, 9, event(12, "Maintenance", "SYSTEM", at(2027, 1, 9, 3, 0), at(2027, 1, 9, 7, 0)))
for d = 7, 13 do on(2027, 2, d, faire) end
on(2027, 2, 13, event(160, "Day 60", "HOLIDAY", at(2027, 2, 13, 0, 0), at(2027, 2, 13, 1, 0)))
on(2027, 2, 14, event(161, "Day 61", "HOLIDAY", at(2027, 2, 14, 0, 0), at(2027, 2, 14, 1, 0)))

-- Today is 15 December 2026; the calendar shows the month the player left it on.
local shownY, shownM, opened, setters, reads, asked, failOn = 2026, 11, 0, 0, 0, {}, nil
local function month(offset)
  local m = shownM - 1 + offset
  return shownY + math.floor(m / 12), m % 12 + 1
end
local numDays = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local function key(offset, d)
  local y, m = month(offset)
  return string.format("%04d-%02d-%02d", y, m, d)
end
C_DateAndTime = { GetCurrentCalendarTime = function() reads = reads + 1; return at(2026, 12, 15, 10, 5) end }
C_Calendar = {
  OpenCalendar = function() opened = opened + 1 end,
  GetMonthInfo = function(offset)
    local y, m = month(offset or 0)
    return { year = y, month = m, numDays = numDays[m], firstWeekday = 1 }
  end,
  GetNumDayEvents = function(offset, d)
    local k = key(offset, d)
    asked[#asked + 1] = k
    if k == failOn then return nil end
    return #(days[k] or {})
  end,
  GetDayEvent = function(offset, d, i) return (days[key(offset, d)] or {})[i] end,
  SetMonth = function() setters = setters + 1 end,
  SetAbsMonth = function() setters = setters + 1 end,
}

HelloForeverDB = nil
local ns = {}
assert(loadfile("./HelloForever/Core.lua"))("HelloForever", ns)
ns.InitDB()
assert(loadfile("./HelloForever/Snapshot.lua"))("HelloForever", ns)
local function fire(event, ...) ns.eventFrame.scripts.OnEvent(ns.eventFrame, event, ...) end
local function ids(c)
  local out = {}
  for i, e in ipairs(c and c.events or {}) do out[i] = e.id end
  return table.concat(out, ",")
end

-- 1. The shown month is November 2026: today's month is one on.
fire("PLAYER_ENTERING_WORLD")
fire("PLAYER_ENTERING_WORLD")
check("the calendar is opened once a session", opened == 1)
check("nothing is saved before the client sends the events", HelloForeverDB.calendar == nil)
fire("CALENDAR_UPDATE_EVENT_LIST")
local c = HelloForeverDB.calendar
check("the block is saved", type(c) == "table" and c.v == 1 and c.at == server and c.days == 60)
check("today in realm time", c and c.today == "2026-12-15 10:05")
check("each of the 61 days is asked once, today to day 60",
  #asked == 61 and asked[1] == "2026-12-15" and asked[61] == "2027-02-13")
check("holidays and system events of the window, each once, in day order",
  ids(c) == "100,141,12,479,160")
local v = c and c.events[2]
check("an event's title, type, start and end",
  v and v.title == "Feast of Winter Veil" and v.type == "HOLIDAY"
  and v.starts == "2026-12-16 10:00" and v.ends == "2027-01-02 06:00")
check("a secret title, id, type or start is skipped and counted", c and c.skipped == 4)
check("the shown month is never moved", setters == 0)

-- 2. A burst of updates: one read now, one trailing read; a refresh replaces the block.
on(2027, 1, 20, event(170, "New", "HOLIDAY", at(2027, 1, 20, 0, 0), at(2027, 1, 21, 0, 0)))
reads = 0
advance(11)
for _ = 1, 5 do fire("CALENDAR_UPDATE_EVENT_LIST"); advance(1) end
check("the burst's first update is read at once", reads == 1)
advance(10)
check("one trailing read for the rest of the burst", reads == 2)
check("a refresh replaces the block", HelloForeverDB.calendar ~= c
  and ids(HelloForeverDB.calendar) == "100,141,12,170,479,160")

-- 3. A day whose count cannot be read: the previous block stays.
local before = HelloForeverDB.calendar
failOn = "2027-01-20"
advance(11)
fire("CALENDAR_UPDATE_EVENT_LIST")
check("a part read is never saved", HelloForeverDB.calendar == before)
failOn = nil

-- 4. The shown month is January 2027, the year after today's: today's month is one back.
shownY, shownM, asked = 2027, 1, {}
advance(11)
fire("CALENDAR_UPDATE_EVENT_LIST")
check("a shown month in the next year: the same window",
  asked[1] == "2026-12-15" and asked[61] == "2027-02-13"
  and ids(HelloForeverDB.calendar) == "100,141,12,170,479,160")
check("the shown month is still never moved", setters == 0)

print(string.format("%d checks, %d failed", results, failed))
os.exit(failed == 0 and 0 or 1)
