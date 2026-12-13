-- HelloTrade 0.4.41 (plan/06 L38): a listing search writes each row it reports to the log (auction id, quantity,
-- buyout, every quantity), and a `bid` writes its auction, its buyout, its result and the purse at its call and at its
-- end (414 section 6, `bid`; section 15.1). Then one batch (search, bid, search again) can be read from the saved log
-- alone. On tests/hellotrade_test.lua's test double (its set-up part, up to its first case). Facts only: the log
-- states what the client gave, not what the server sold.
-- Run: lua5.1 tests/hellotrade_listlog_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function lines(text)   -- the log lines that hold a text
  local o = {}
  for _, l in ipairs(HelloTradeDB.log or {}) do if l:find(text, 1, true) then o[#o + 1] = l end end
  return o
end
reset()
HelloTrade.GEAR = true
fire("AUCTION_HOUSE_SHOW")

-- A search whose rows have quantity 2 and 1: each row on the strip and in the log, with its quantity.
local s = ht("search 9 5 0")
found = { { 41, 500, 2 }, { 42, 700, 1 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0), nil)
check("search: ok", res(s) == "ok")
local m = msg("listing", s)
check("search: the strip's listing keeps quantity 2 (the double gives it)", m ~= nil and m.auction == 42
  and HelloTrade.messages[#HelloTrade.messages - 2].qty == 2)
local l = lines(("%d listing:"):format(s))
check("search: one log line for each row, quantity above 1 included", #l == 2
  and l[1]:find(("%d listing: item 9, auction 41, quantity 2, buyout 500"):format(s), 1, true) ~= nil
  and l[2]:find(("%d listing: item 9, auction 42, quantity 1, buyout 700"):format(s), 1, true) ~= nil)

-- A bid on the quantity-2 row: its line names the auction, the buyout, the result and the purse at its call and end.
local b = ht("bid 41 500")
check("bid: PlaceBid with the row's buyout", calls[#calls] == "bid 41 500")
money = 99500   -- the test's own step: the purse the client shows when the purchase event comes
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 41)
check("bid: ok", res(b) == "ok")
l = lines(("%d bid:"):format(b))
check("bid: one log line with its auction, buyout, result and purse", #l == 1
  and l[1]:find(("%d bid: auction 41, buyout 500, ok; purse at the call 100000, at the end 99500"):format(b), 1, true)
  ~= nil)

-- The same key searched again after its wait: the new rows go to the log under the new seq; auction 41 is not among them.
advance(11)
local s2 = ht("search 9 5 0")
found = { { 42, 700, 1 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0), nil)
check("search again: ok", res(s2) == "ok")
l = lines(("%d listing:"):format(s2))
check("search again: only the rows it got, under its own seq", #l == 1
  and l[1]:find(("%d listing: item 9, auction 42, quantity 1, buyout 700"):format(s2), 1, true) ~= nil)

-- A bid that fails: its line too, with the purse unchanged.
local b2 = ht("bid 42 700")
fire("AUCTION_HOUSE_SHOW_ERROR", 3)
check("failed bid: failed", res(b2) == "failed")
l = lines(("%d bid:"):format(b2))
check("failed bid: its log line", #l == 1
  and l[1]:find(("%d bid: auction 42, buyout 700, failed; purse at the call 99500, at the end 99500"):format(b2), 1, true)
  ~= nil)

check("no addon error (listing log 0.4.41)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_listlog_test"))
chunk()
