-- HelloTrade 0.4.50 (#837): `owned` ends when the client holds the whole list that answers its own query, not only at
-- its 10 s (414 section 14.3), on tests/hellotrade_test.lua's test double (its set-up part, up to its first case) and
-- its strip read-back (the helpers at the start of its section 14).
-- The answer: one message sent since the call, its throttled response with nothing left in the queue, and an update in
-- that response's own frame. Whole: HasFullOwnedAuctionResults(), no row missing, at least one row. Anything else: 10 s.
-- Run: lua5.1 tests/hellotrade_ownedend_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")
local h1 = assert(src:find("\n-- 14. The trade strip as drawn", 1, true), "tests/hellotrade_test.lua: no section 14")
local h2 = assert(src:find("\nHelloLinkDB = { size2 = 2, y = 0 }", h1, true), "tests/hellotrade_test.lua: no read-back end")

local cases = [==[
local SENT, RESPONSE = "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED"
local QUEUED, UPDATE = "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", "OWNED_AUCTIONS_UPDATED"
local function rows(n)
  local o = {}
  for i = 1, n do
    o[i] = { auctionID = 900 + i, itemKey = key(2589), quantity = 1, buyoutAmount = 100, timeLeft = 2, status = 0 }
  end
  return o
end
local function open()
  reset()
  fire("AUCTION_HOUSE_SHOW")
  bags[0] = { [2] = item(2589, 20) }
end
local function snap() return HelloTrade.state.owned end
local function ends(seq)   -- how many results a seq got, its "pending" left out
  local n = 0
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "result" and m.seq == seq and m.result ~= "pending" then n = n + 1 end
  end
  return n
end
local function lines(text)
  local n = 0
  for _, l in ipairs(HelloTradeDB.log or {}) do if l:find(text, 1, true) then n = n + 1 end end
  return n
end
local function start(n, args)   -- the client holds n rows; `owned` runs, its message goes out
  ah.owned = rows(n)
  local s = ht("owned" .. (args or ""))
  fire(SENT)
  return s
end
local function answer(n)   -- the response and its update, in one frame
  if n then ah.owned = rows(n) end
  fire(RESPONSE)
  fire(UPDATE)
end

-- 1. The answer ends it, with the command's snapshot; the request slot is free.
open()
local s = start(65, " 2589")
advance(0.2)
answer(66)
check("the answer (66 rows, whole): ok at 0.2 s, the command's snapshot with its seq, its item and its bag count",
  res(s) == "ok" and snap().seq == s and snap().count == 66 and snap().full and snap().item == 2589 and snap().bags == 20
  and S().inflight == nil)
check("... the log says when it ended", lines(("owned %d: whole at its answer, +0.200 s"):format(s)) == 1)
advance(10.1)
check("... one result, and nothing more at 10 s", ends(s) == 1 and snap().seq == s)

-- 2. An old list, updated before the response (live, 23 Dec 2026, seq 35192: 65 rows, then 66), never ends it.
open()
s = start(65)
advance(0.225)
fire(UPDATE)
check("an update before the response: a passive snapshot, still pending", res(s) == "pending" and snap().seq == 0
  and snap().count == 65)
advance(0.6)
answer(66)
check("... then its answer: ok with the new list", res(s) == "ok" and snap().seq == s and snap().count == 66)

-- 3. A list in several updates.
open()
s = start(0)
advance(0.2)
ah.full = false
answer(30)
check("the answer's first update, not the full list: pending", res(s) == "pending" and snap().seq == 0)
advance(0.1)
ah.owned = rows(50)
fire(UPDATE)
check("... a second, still not full: pending", res(s) == "pending")
advance(0.1)
ah.owned, ah.full = rows(66), true
fire(UPDATE)
check("... the full list: ok with all its rows", res(s) == "ok" and snap().seq == s and snap().count == 66)

-- 4. A row the client does not give yet: not whole.
open()
s = start(5)
advance(0.2)
ah.num = 6   -- the client counts six and gives five
answer()
check("a row missing: pending", res(s) == "pending")
advance(10)
check("... at 10 s: ok, and the snapshot says it is not full", res(s) == "ok" and snap().seq == s and not snap().full)

-- 5. An empty list: the client also shows none before it has the list (live, 23 Dec 2026, 20:18:57), so it waits.
open()
s = start(0)
advance(0.2)
answer()
check("an empty list at the answer: pending", res(s) == "pending")
advance(0.3)
ah.owned = rows(66)
fire(UPDATE)
check("... the rows come after it: ok with them", res(s) == "ok" and snap().count == 66)
open()
s = start(0)
advance(0.2)
answer()
advance(10)
check("an empty list that stays empty: ok at 10 s, full with no row", res(s) == "ok" and snap().seq == s
  and snap().count == 0 and snap().full)

-- 6. A late update after the end: a passive snapshot only; it ends nothing, the next `owned` included.
open()
s = start(66)
advance(0.1)
answer()
check("ended at its answer", res(s) == "ok")
advance(0.12)
fire(UPDATE)
check("a late update after the end: a passive snapshot, no second result", snap().seq == 0 and ends(s) == 1)

-- 7. A response with no update in its frame is no answer: a later update may be the client's own, of the old list.
open()
s = start(65)
advance(0.1)
fire(RESPONSE)
advance(0.1)
fire(UPDATE)
check("an update after the response, not in its frame: pending", res(s) == "pending")
advance(10)
check("... ok at 10 s, as before", res(s) == "ok" and snap().seq == s)

-- 8. Another actor's message in the read: whose answer it is cannot be told.
open()
s = start(65)
advance(0.05)
fire(SENT)
advance(0.1)
answer()
check("two messages sent since the call: pending", res(s) == "pending")
fire(RESPONSE)
fire(UPDATE)
check("... after the second response too", res(s) == "pending")
advance(10)
check("... ok at 10 s", res(s) == "ok")
open()
ah.owned = rows(65)
s = ht("owned")
fire(SENT)     -- another actor's, sent just before
fire(QUEUED)   -- its own waits behind it
advance(0.1)
answer()
check("the response of the message its own waits behind: pending", res(s) == "pending")
advance(0.4)
fire(SENT)
advance(0.1)
answer(66)
check("... two sent since the call: pending to 10 s", res(s) == "pending")
advance(10)
check("... then ok with the list as it is then", res(s) == "ok" and snap().count == 66)
open()
ah.owned = rows(66)
s = ht("owned")
fire(QUEUED)   -- its own, queued by the client and sent later
advance(0.5)
fire(SENT)
advance(0.1)
answer()
check("its own message queued, then sent and answered: ok", res(s) == "ok" and snap().seq == s)
open()
ah.owned = rows(66)
s = ht("owned")
advance(0.1)
answer()
check("a response with no message sent since the call: pending", res(s) == "pending")
fire(SENT)
advance(0.1)
answer()
check("... then one sent and a second response: which is its own cannot be told, so pending", res(s) == "pending")
advance(10)

-- 9. The house closes in the read: the client drops the list, so no update after it counts, at 10 s neither.
open()
s = start(65)
advance(0.1)
fire(UPDATE)
fire("AUCTION_HOUSE_CLOSED")
ah.owned = {}
advance(0.1)
answer()
check("the house closed in the read: pending", res(s) == "pending")
fire("AUCTION_HOUSE_SHOW")
advance(0.1)
ah.owned = rows(65)
answer()
check("... opened again: still pending", res(s) == "pending")
advance(10)
check("... noanswer at 10 s, no snapshot of its own", res(s) == "noanswer" and snap().seq == 0 and S().inflight == nil)

-- 10. A cancelled `owned`: its answer makes a passive snapshot, no second result.
open()
s = start(66)
ht("cancel")
advance(0.1)
answer()
check("cancelled: no second result, no snapshot of its own", res(s) == "cancelled" and ends(s) == 1 and snap().seq == 0)

-- 11. Two reads close together, on the strip: the second is told `busy` while the first list waits for the strip,
-- then runs; a late update of the first does not end it; each command's list goes round whole.
HelloLinkDB = { size2 = 2, y = 0 }
open()
frameNow()
local heads = {}
local function watch(frames)
  for _ = 1, frames do
    local r = frameNow()
    if r.stream == 1 and r.index == 0 then heads[r.data[1] * 256 + r.data[2]] = true end
  end
end
local a = start(66)
advance(0.05)
answer()
check("the first read: ok", res(a) == "ok")
local told = ht("owned")
check("a second one before the strip has the first list: busy, no message sent", res(told) == "busy" and count("^query") == 1)
watch(3)
local b = ht("owned")
check("0.3 s later: it runs", res(b) == "pending")
fire(UPDATE)
check("... a late update of the first read does not end it", res(b) == "pending")
fire(SENT)
advance(0.05)
answer(67)
check("... its own answer does", res(b) == "ok" and snap().seq == b and snap().count == 67)
watch(20)
check("both lists were on the strip, each under its own seq", heads[a] and heads[b])

-- 12. The log line of each update says what the client says of the list, for the live check (plan/06 L60).
check("each update's line: the full flag, the rows and the messages sent since the call",
  lines("full true, 67 rows, sent 1") == 1)

check("no addon error (owned end 0.4.50)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. src:sub(h1, h2) .. cases, "=hellotrade_ownedend_test"))
chunk()
