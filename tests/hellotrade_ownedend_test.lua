-- HelloTrade 0.4.50 (#837): `owned` ends when the client holds the whole list that answers its own query, not only at
-- its 10 s (414 section 14.3), on tests/hellotrade_test.lua's test double (its set-up part, up to its first case) and
-- its strip read-back (the helpers at the start of its section 14).
-- The answer: the client sent the query's message inside the call itself (live, 23 Dec 2026: 11 of the 11 reads whose
-- events were logged), no other message went out, and an update in the frame of the next response finds the list whole:
-- HasFullOwnedAuctionResults(), no row missing, at least one row. Nothing after that frame ends it before its 10 s.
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
local DROPPED, READY = "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY"
local inCall = SENT   -- the event the client fires inside QueryOwnedAuctions: its message sent, queued, or nothing (nil)
local answerInCall = false   -- true: its response and its update come inside the call too
local double = C_AuctionHouse   -- read only: this one stands before it
C_AuctionHouse = setmetatable({ QueryOwnedAuctions = function(sorts)
  double.QueryOwnedAuctions(sorts)
  if inCall then fire(inCall) end
  if answerInCall then fire(RESPONSE); fire(UPDATE) end
end }, { __index = double })
local function start(n, args)   -- the client holds n rows; `owned` runs
  ah.owned = rows(n)
  return ht("owned" .. (args or ""))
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

-- 3. A list in several updates: in the answer's frame the whole one ends it; past that frame an update can be of an
-- earlier request (the review of #839), so the 10 s.
open()
s = start(0)
advance(0.2)
ah.full = false
answer(30)
check("the answer's first update, not the full list: pending", res(s) == "pending" and snap().seq == 0)
ah.owned, ah.full = rows(66), true
fire(UPDATE)
check("... the full list in the same frame: ok with all its rows", res(s) == "ok" and snap().seq == s
  and snap().count == 66)
open()
s = start(0)
advance(0.2)
ah.full = false
answer(30)
advance(0.1)
ah.owned, ah.full = rows(65), true
fire(UPDATE)
check("a full list after the answer's frame: a passive snapshot, pending", res(s) == "pending" and snap().seq == 0
  and snap().count == 65)
ah.owned = rows(66)
advance(10)
check("... ok at 10 s with the list as it is then, once", res(s) == "ok" and ends(s) == 1 and snap().seq == s
  and snap().count == 66)

-- 4. A row the client does not give yet: not whole.
open()
s = start(5)
advance(0.2)
ah.num = 6   -- the client counts six and gives five
answer()
check("a row missing: pending", res(s) == "pending")
advance(10)
check("... at 10 s: ok, and the snapshot says it is not full", res(s) == "ok" and snap().seq == s and not snap().full)

-- 5. An empty list ends nothing: the client also shows none before it has the list (live, 23 Dec 2026, 20:18:57).
open()
s = start(0)
advance(0.2)
answer()
check("an empty list at the answer: pending", res(s) == "pending")
advance(0.3)
ah.owned = rows(66)
fire(UPDATE)
check("... the rows come after its frame: pending", res(s) == "pending" and snap().seq == 0)
advance(10)
check("... ok at 10 s with them", res(s) == "ok" and snap().seq == s and snap().count == 66)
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
s = start(66)
advance(0.05)
fire(QUEUED)   -- another actor's waits behind its own, sent already
advance(0.1)
answer()
check("another actor's message queued behind its own, sent one: ok", res(s) == "ok" and snap().seq == s)

-- 8b. Its message not sent inside the call: no later send can be tied to it (the review of #838), so the 10 s.
-- `after`: what comes between the call and one later message, sent and answered with an update of the old list.
local function notSent(name, first, after)
  inCall = first
  open()
  s = start(65)
  inCall = SENT
  advance(0.1)
  for _, event in ipairs(after) do fire(event) end
  advance(0.1)
  fire(SENT)
  advance(0.1)
  answer()
  check(name .. ", then one message sent and answered: pending", res(s) == "pending" and snap().seq == 0)
  advance(10)
  check("... ok at 10 s, once", res(s) == "ok" and snap().seq == s and ends(s) == 1)
end
notSent("queued", QUEUED, {})
notSent("queued and dropped", QUEUED, { DROPPED })
notSent("queued, and the channel starts again", QUEUED, { READY })
notSent("nothing sent by the call", nil, {})
notSent("nothing sent by the call, a response first", nil, { RESPONSE, UPDATE })
open()
s = start(66)
advance(0.05)
fire(READY)   -- with nothing queued the client fires it about twice a second (live, 6 Dec 2026)
advance(0.05)
answer()
check("the channel ready between its message and its answer: ok", res(s) == "ok")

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

-- 10b. The whole answer inside the call: one result, and no "pending" after it.
open()
answerInCall = true
s = start(66)
answerInCall = false
local said = {}
for _, m in ipairs(HelloTrade.messages) do if m.kind == "result" and m.seq == s then said[#said + 1] = m.result end end
check("the answer inside the call: ok alone", table.concat(said, " ") == "ok" and res(s) == "ok" and snap().seq == s
  and S().inflight == nil)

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
advance(0.05)
answer(67)
check("... its own answer does", res(b) == "ok" and snap().seq == b and snap().count == 67)
watch(20)
check("both lists were on the strip, each under its own seq", heads[a] and heads[b])

-- 12. The log line of each update says what the client says of the list, for the live check (plan/06 L60).
check("each update's line: the full flag, the rows and the messages sent since the call",
  lines("full true, 67 rows, sent 1") == 1)

-- 13. A sale or an expiry between the call and the answer (plan/06 L60: not seen live by 24 Dec 2026). The list is the
-- server's at its answer; the event of an expiry ends nothing. The client's own update at about 0.22 s after the call can
-- come before a slow answer and holds the list from before it (live, 24 Dec 2026, seq 35749: 66 rows, then 67).
local EXPIRED = "AUCTION_HOUSE_AUCTIONS_EXPIRED"
local function expiries()
  local n = 0
  for _, m in ipairs(HelloTrade.messages) do if m.kind == "expired" and m.auction == 966 then n = n + 1 end end
  return n
end
open()
s = start(66)   -- the 66th expires before the server answers
advance(0.1)
fire(EXPIRED, 966)
check("an expiry in the read: its own message, the read still pending", expiries() == 1 and res(s) == "pending")
advance(0.12)
fire(UPDATE)
check("... the client's own update before the answer, still with the expired row: pending", res(s) == "pending"
  and snap().seq == 0 and snap().count == 66)
advance(0.13)
answer(65)
check("... the answer: ok, the list without the expired auction, one result", res(s) == "ok" and ends(s) == 1
  and snap().seq == s and snap().count == 65 and snap().full)

open()
s = start(66)   -- the 66th sells before the server answers, and the list keeps it as sold (status 1)
advance(0.1)
ah.owned = rows(66)
ah.owned[66].status = 1
answer()
local sold = 0
for _, r in ipairs(snap().rows) do sold = sold + (r.status == 1 and 1 or 0) end
check("a sold auction still in the list: ok, in the count, and its row says sold", res(s) == "ok" and snap().seq == s
  and snap().count == 66 and sold == 1 and snap().rows[66].status == 1)

open()
s = start(66)   -- the 66th goes just after the answer
advance(0.1)
answer()
fire(EXPIRED, 966)
advance(0.12)
fire(UPDATE)
check("an expiry just after the answer: its message; the read's list still has the row", res(s) == "ok" and ends(s) == 1
  and expiries() == 1 and S().ownedCommand.seq == s and S().ownedCommand.count == 66)
s = start(65)
advance(0.1)
answer()
check("... the next read's list does not", res(s) == "ok" and snap().seq == s and snap().count == 65)

check("no addon error (owned end 0.4.50)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. src:sub(h1, h2) .. cases, "=hellotrade_ownedend_test"))
chunk()
