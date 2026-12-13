-- HelloTrade 0.4.4: `buy ID QTY MAX upto` (414 section 6, #506), on tests/hellotrade_test.lua's test double (its set-up
-- part, up to its first case). It buys the units the client's commodity results list at or below MAX, at most QTY;
-- none is `ok` with 0 units and nothing sent; the quote's guard is total <= n x MAX, unit <= MAX and the purse.
-- Run: lua5.1 tests/hellotrade_upto_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function count(p) local n = 0; for _, c in ipairs(calls) do if c:find(p) then n = n + 1 end end; return n end
local function mm(kind, seq) return msg(kind, seq) or {} end   -- a missing message fails its check, not the run
local function open()   -- a fresh install, mode on, the house open
  reset()
  fire("AUCTION_HOUSE_SHOW")
end
local s, m

-- The issue's case: levels 3 @ 90 and 10 @ 120; up to 5 at 100 buys the 3.
open()
tiers[1] = { { 90, 3 }, { 120, 10 } }
s = ht("buy 1 5 100 upto")
check("upto starts a purchase of the units at or below max", res(s) == "pending" and calls[1] == "start 1 3")
fire("COMMODITY_PRICE_UPDATED", 90, 270)
check("... the quote's qty is n", mm("quote", s).qty == 3)
check("... its quote is confirmed for n", calls[2] == "confirm 1 3")
fire("COMMODITY_PURCHASE_SUCCEEDED")
m = mm("result", s)
check("... ok with n units and the quote's total", res(s) == "ok" and m.units == 3 and m.total == 270)

-- n is capped at QTY; the rows' order does not matter; the character's own units are not counted.
open()
tiers[1] = { { 120, 10 }, { 80, 2, 1 }, { 95, 6 } }
s = ht("buy 1 5 100 upto")
check("n: the rows at or below max, less own units, at most qty", calls[1] == "start 1 5")
-- across two levels the total need not be unit x n; total <= n x max is the guard
fire("COMMODITY_PRICE_UPDATED", 95, 460)
check("a quote across levels within n x max is confirmed", calls[2] == "confirm 1 5")
fire("COMMODITY_PURCHASE_SUCCEEDED")
check("... ok with its units and total", res(s) == "ok" and mm("result", s).units == 5 and mm("result", s).total == 460)

-- Each guard alone changes the result (review of #510, round 1, P2).
open()
tiers[1] = { { 90, 3, 1 } }   -- 3 listed, 1 of them the character's own
s = ht("buy 1 5 100 upto")
check("the character's own units are not counted: n = 2", calls[1] == "start 1 2")
open()
tiers[1] = { { 90, 3 } }
s = ht("buy 1 5 100 upto")
fire("COMMODITY_PRICE_UPDATED", 110, 290)   -- the total within n x max, the unit above max
check("a quote with unit above max and total within n x max is cancelled: over",
  res(s) == "over" and calls[2] == "cancel" and count("^confirm") == 0)

-- The recovery from why 15 (review of #510, round 1, P1): `search ITEM` of a commodity the client knows but holds no
-- rows for sends a query and ends ok only once the client holds its rows; then `buy ... upto` runs.
open()
tiers[1] = false   -- the client knows the item, and holds no results for it
s = ht("search 1")
check("search of a known commodity with no rows sends a query", res(s) == "pending" and count("^search 1 0 0") == 1)
tiers[1] = { { 90, 3 } }   -- the client's rows come
advance(0.4)
check("... ok once the client holds its rows", res(s) == "ok")
check("... then buy ... upto starts", res(ht("buy 1 5 100 upto")) == "pending" and calls[#calls] == "start 1 3")
open()
tiers[1] = { { 90, 3 } }
s = ht("search 1")
check("search of a known commodity with rows: ok at once, nothing sent", res(s) == "ok" and #calls == 0)
open()
tiers[1] = false
s = ht("search 1")
advance(10.2)
check("no rows within 10 s: noanswer", res(s) == "noanswer")

-- No unit at or below max: ok with 0 units at once, nothing sent, nothing in flight.
open()
tiers[1] = { { 120, 10 } }
s = ht("buy 1 5 100 upto")
m = mm("result", s)
check("no unit at or below max: ok with 0 units, nothing sent",
  res(s) == "ok" and #calls == 0 and (m.units or 0) == 0 and (m.total or 0) == 0 and S().inflight == nil)
check("... the next buy is not busy", res(ht("buy 1 1 200")) == "pending")

-- The guard on the quote: the levels moved between the client's results and the quote.
open()
tiers[1] = { { 90, 3 } }
s = ht("buy 1 5 100 upto")
fire("COMMODITY_PRICE_UPDATED", 110, 330)
check("a quote with unit above max is cancelled: over", res(s) == "over" and calls[2] == "cancel" and count("^confirm") == 0)
open()
tiers[1] = { { 90, 3 } }
s = ht("buy 1 5 100 upto")
fire("COMMODITY_PRICE_UPDATED", 100, 301)
check("a quote with total above n x max is cancelled: over", res(s) == "over" and calls[2] == "cancel" and count("^confirm") == 0)
open()
money = 200
tiers[1] = { { 90, 3 } }
s = ht("buy 1 5 100 upto")
fire("COMMODITY_PRICE_UPDATED", 90, 270)
check("a quote above the purse is cancelled: money", res(s) == "money" and calls[2] == "cancel" and count("^confirm") == 0)

-- The total is the copper paid, by the purse's fall (live 12 Dec 2026 23:18: `buy 7068 4 2325 upto` was quoted 9300,
-- confirmed, and the purse fell 8500, 4 x 2125: cheaper listings were taken). The quote message keeps the quote's total.
open()
tiers[1] = { { 2125, 4 }, { 2325, 10 } }
money, ah.paid = 100000, 8500
s = ht("buy 1 4 2325 upto")
fire("COMMODITY_PRICE_UPDATED", 2325, 9300)
fire("COMMODITY_PURCHASE_SUCCEEDED")
m = mm("result", s)
check("an upto buy's total is the purse's fall, not the quote's total",
  res(s) == "ok" and m.units == 4 and m.total == 8500 and mm("quote", s).total == 9300)

-- The purse may fall after the success event: the result waits for it.
open()
tiers[1] = { { 90, 3 } }
money, ah.paidLate = 100000, true
s = ht("buy 1 5 100 upto")
fire("COMMODITY_PRICE_UPDATED", 90, 270)
fire("COMMODITY_PURCHASE_SUCCEEDED")
check("with the purse not yet fallen, the result waits", res(s) == "pending")
check("... and a cancel then answers late (the result follows)", res(ht("cancel")) == "late")
check("... and another buy is busy", res(ht("buy 1 1 100")) == "busy")
money = money - 260
fire("PLAYER_MONEY")
m = mm("result", s)
check("... the fall at the next PLAYER_MONEY is the total",
  res(s) == "ok" and m.units == 3 and m.total == 260)

-- No fall within the answer wait (10 s): ok with the quote's total (the log says it was not measured).
open()
tiers[1] = { { 90, 3 } }
money, ah.paidLate = 100000, true
s = ht("buy 1 5 100 upto")
fire("COMMODITY_PRICE_UPDATED", 90, 270)
fire("COMMODITY_PURCHASE_SUCCEEDED")
fire("PLAYER_MONEY")
check("a PLAYER_MONEY with no fall does not end it", res(s) == "pending")
advance(10.1)
m = mm("result", s)
check("with no fall in 10 s: ok with the quote's total",
  res(s) == "ok" and m.units == 3 and m.total == 270)

-- No commodity results for the item: bad, not done verb 3, why 15.
open()
tiers[1] = false
s = ht("buy 1 5 100 upto")
m = mm("not done", s)
check("no results for the item: bad with not done verb 3, why 15, nothing sent",
  res(s) == "bad" and m.verb == 3 and m.why == 15 and m.id == 1 and #calls == 0)

-- The checks of buy come first; other fourth words are bad.
open()
tiers[9] = { { 1, 1 } }
check("upto of a non-commodity: bad with why 3", res(ht("buy 9 1 5 upto")) == "bad" and mm("not done").why == 3)
check("a fourth word other than upto is bad", res(ht("buy 1 1 5 up")) == "bad" and #calls == 0)
check("upto with too few numbers is bad", res(ht("buy 1 5 upto")) == "bad" and #calls == 0)
fire("AUCTION_HOUSE_CLOSED")
tiers[1] = { { 90, 3 } }
check("upto with the house closed: closed", res(ht("buy 1 5 100 upto")) == "closed" and #calls == 0)
check("no addon error (upto)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_upto_test"))
chunk()
