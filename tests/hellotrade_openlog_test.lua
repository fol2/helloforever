-- HelloTrade 0.4.36: the house-open log (414 section 15.1). Live on 6 Dec 2026 an `owned` at 21:51:54 got no owned
-- update in 10 s, and the house open at 21:51:51 had no update of the client's own query either; the channel's events
-- were not in the log, because they go there only inside a search's probe window. Now each AUCTION_HOUSE_SHOW writes
-- "house open", AUCTION_HOUSE_CLOSED writes "house closed", and for 30 s after an open the auction channel's events go
-- to the log as `open` lines with GetTime() (a probe window's or gear's own prefix first, one line an event).
-- On tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_openlog_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function since(n) return table.concat(HelloTradeDB.log, "\n", n + 1) end
local function count(text, pat) local n = 0; for _ in text:gmatch(pat) do n = n + 1 end; return n end

-- The open: one line; the channel's events in the next 30 s: one `open` line each, with GetTime().
reset()
local n0 = #HelloTradeDB.log
fire("AUCTION_HOUSE_SHOW")
check("AUCTION_HOUSE_SHOW: one `house open` line", count(since(n0), "house open") == 1)
advance(3)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
advance(0.4)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
local l = since(n0)
check("... SENT 3 s after the open: an `open` line with its time",
  l:find("open AUCTION_HOUSE_THROTTLED_MESSAGE_SENT t=103.000", 1, true) ~= nil)
check("... RESPONSE_RECEIVED: an `open` line with its time",
  l:find("open AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED t=103.400", 1, true) ~= nil)
check("... QUEUED and DROPPED: `open` lines", l:find("open AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED t=", 1, true) ~= nil
  and l:find("open AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED t=", 1, true) ~= nil)
check("... no `probe` or `L1` line (no search, gear off)", l:find("probe ", 1, true) == nil and l:find("L1 ", 1, true) == nil)
local nr = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
check("... SYSTEM_READY (about twice a second): no `open` line", since(nr):find("SYSTEM_READY", 1, true) == nil)

-- Only the four channel events: no `open` line for the search events or a show error.
local ne = #HelloTradeDB.log
fire("ITEM_SEARCH_RESULTS_ADDED", { itemID = 9, itemLevel = 5, itemSuffix = 0 })
fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9, itemLevel = 5, itemSuffix = 0 })
fire("AUCTION_HOUSE_SHOW_ERROR", 3)
check("... search events and a show error in the window: no `open` line", since(ne):find("open ", 1, true) == nil)

-- The window's edge: an event just before 30 s is logged; one at 30 s is not.
local t0 = now - 3.4   -- the open
advance(t0 + 29.9 - now)
local n1 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
check("an event 29.9 s after the open: an `open` line", since(n1):find("open AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", 1, true) ~= nil)
advance(0.1)
n1 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
check("an event 30 s after the open: no line", since(n1):find("AUCTION_HOUSE_THROTTLED", 1, true) == nil)

-- The close: one line; an open again starts a new 30 s window.
fire("AUCTION_HOUSE_CLOSED")
check("AUCTION_HOUSE_CLOSED: one `house closed` line", count(since(n1), "house closed") == 1)
advance(1)
fire("AUCTION_HOUSE_SHOW")
advance(1)
local n2 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
check("a new open: its window logs again", since(n2):find("open AUCTION_HOUSE_THROTTLED_MESSAGE_SENT t=", 1, true) ~= nil)

-- Inside a search's probe window an event is one `probe` line, not two.
reset()
fire("AUCTION_HOUSE_SHOW")
tiers[2589] = false
ht("search 2589")
local n3 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
local l3 = since(n3)
check("in a probe window too: one `probe` line, no `open` line",
  count(l3, "probe AUCTION_HOUSE_THROTTLED_MESSAGE_SENT") == 1 and l3:find("open AUCTION_HOUSE", 1, true) == nil)

check("no addon error (open log 0.4.36)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_openlog_test"))
chunk()
