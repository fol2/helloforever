-- HelloTrade cases added after tests/hellotrade_test.lua, on its test double (its set-up part, up to its first
-- case) so the two never drift apart:
-- #483 (review of #484): AUCTION_CANCELED never changes a request that is not an unpost, even when it comes after
-- that request's 10 s and before its timer runs.
-- #485: an owned row's time left from timeLeftSeconds when the client gives no band.
-- HelloTrade 0.3.3: a buy's `bad` after it parsed says why (`not done`, verb 3).
-- Run: lua5.1 tests/hellotrade_more_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
reset()
fire("AUCTION_HOUSE_SHOW")
local s = ht("owned")
now = now + 10.5   -- its 10 s ran out; its timer has not run yet
fire("AUCTION_CANCELED", 0)
check("#483: AUCTION_CANCELED after an owned request's 10 s, before its timer: raw",
  msg("event") ~= nil and msg("event").event == "AUCTION_CANCELED" and msg("event").a1 == 0)
check("#483: ... and the owned request is not ended by it", res(s) == "pending" and S().inflight == "owned")
advance(0)
check("#483: the timer then ends the owned request as before", res(s) ~= "pending" and S().inflight == nil)

-- #485: this client gives `timeLeftSeconds` and no band (L10, 3 Dec 2026: "band nil, seconds 7180"). The band is
-- derived by the bands' own bounds (Short under 30 min, Medium to 2 h, Long to 12 h, Very Long over 12 h).
local function owned(rows)
  ah.owned = rows
  fire("OWNED_AUCTIONS_UPDATED")
  local got = {}
  for i, r in ipairs(HelloTrade.state.owned.rows) do got[i] = r.left end
  return table.concat(got, " ")
end
local function r(id, band, secs)
  return { auctionID = id, itemKey = key(2589), quantity = 1, buyoutAmount = 5000, timeLeft = band,
    timeLeftSeconds = secs, status = 0 }
end
check("#485: band nil, seconds 7180 (the live row): Medium (1)", owned({ r(1, nil, 7180) }) == "1")
check("#485: the bounds 1799/1800, 7199/7200, 43200/43201: 0 1 1 2 2 3",
  owned({ r(1, nil, 1799), r(2, nil, 1800), r(3, nil, 7199), r(4, nil, 7200), r(5, nil, 43200), r(6, nil, 43201) })
    == "0 1 1 2 2 3")
check("#485: the client's band wins over the seconds", owned({ r(1, 3, 60) }) == "3")
check("#485: no band and no seconds: 255", owned({ r(1, nil, nil) }) == "255")

-- A buy's `bad` says why (the trading session, 3 Dec 2026: a `bad` for an item whose cheap rows were gone could not be
-- told from one never browsed): a `not done` message, verb 3 (buy), before the result. Why 9: the client has no item key
-- info for it (not browsed in this session, or the browse found no listing); why 3: not a commodity. A line that does
-- not parse stays a plain `bad` with no message. Nothing is sent to the house in any of them.
reset()
fire("AUCTION_HOUSE_SHOW")
local function notDone(s) local m = msg("not done", s); return m and (m.verb .. " " .. m.id .. " " .. m.why .. " " .. m.error) end
local b3 = ht("buy 3 1 5")
check("buy: an item the client does not know is bad with not done verb 3, why 9",
  res(b3) == "bad" and notDone(b3) == "3 3 9 0" and #calls == 0)
local b9 = ht("buy 9 1 5")
check("buy: an item that is not a commodity is bad with not done verb 3, why 3",
  res(b9) == "bad" and notDone(b9) == "3 9 3 0" and #calls == 0)
local bx = ht("buy 2589 1")
check("buy: a line that does not parse is a plain bad", res(bx) == "bad" and msg("not done", bx) == nil and #calls == 0)
local q = HelloTrade.messages
check("buy: the not done message comes before its result", q[#q - 1].kind == "result" and q[#q - 1].seq == b9
  and q[#q - 2].kind == "not done" and q[#q - 2].seq == b9)
check("no addon error", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_more_test"))
chunk()
