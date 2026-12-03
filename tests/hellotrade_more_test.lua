-- HelloTrade cases added after tests/hellotrade_test.lua, on its test double (its set-up part, up to its first
-- case) so the two never drift apart:
-- #483 (review of #484): AUCTION_CANCELED never changes a request that is not an unpost, even when it comes after
-- that request's 10 s and before its timer runs.
-- #485: an owned row's time left from timeLeftSeconds when the client gives no band.
-- HelloTrade 0.3.3: a buy's `bad` after it parsed says why (`not done`, verb 3).
-- HelloTrade 0.3.4 (review of #500): overdue mail money ends the command, also while the client is pending, and holds a
-- new `mail` for 60 s.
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
-- told from one never browsed): a `not done` message, verb 3 (buy), before the result. Why 9: the client gave no item key
-- info for it (it does not say why); why 3: not a commodity. A line that does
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
-- review of #493: the order and the count for both reasons, also after the same seq is sent again; an item id too
-- long for the strip's varint is a plain `bad` (as `post`: at most 15 digits, 14.3)
local function seqOf(s, kind)   -- the indexes of a seq's messages of a kind
  local out = {}
  for i, m in ipairs(HelloTrade.messages) do if m.seq == s and m.kind == kind then out[#out + 1] = i end end
  return out
end
for _, s in ipairs({ b3, b9 }) do
  local nd, r = seqOf(s, "not done"), seqOf(s, "result")
  check("buy " .. s .. ": one not done, then one result", #nd == 1 and #r == 1 and nd[1] < r[1])
  slash(s .. " buy " .. (s == b3 and 3 or 9) .. " 1 5")
  local r1 = r
  nd, r = seqOf(s, "not done"), seqOf(s, "result")
  check("buy " .. s .. ": the same seq again sends no second not done and one more bad, after the first pair",
    #nd == 1 and #r == 2 and r[2] > r1[1] and HelloTrade.messages[r[2]].result == "bad" and #calls == 0)
end
local gik = C_AuctionHouse.GetItemKeyInfo   -- the client knows no item id this long (the review's case)
rawset(C_AuctionHouse, "GetItemKeyInfo", function(k) if k.itemID > 1e9 then return nil end return gik(k) end)
local big = ht("buy 18446744073709551616 1 5")
check("buy: an item id of 20 digits is a plain bad", res(big) == "bad" and msg("not done", big) == nil and #calls == 0)
local b15 = ht("buy 999999999999999 1 5")
local m15 = msg("not done", b15)
check("buy: an item id of 15 digits still parses (why 9)",
  res(b15) == "bad" and m15 ~= nil and m15.id == 999999999999999 and m15.why == 9)
rawset(C_AuctionHouse, "GetItemKeyInfo", nil)
check("no addon error", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
-- HelloTrade 0.3.4 (review of #500): a mail's money that is overdue at the 5 s look ends the command, also while
-- the client's mail command is pending, and holds a new `mail` for 60 s so it never looks like the new one's.
local function mailMoneyMsgs(s)
  local out = {}
  for _, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == "mail taken" and m.money > 0 then out[#out + 1] = m.money .. "/" .. m.sender end
  end
  return table.concat(out, " ")
end
reset()
fire("MAIL_SHOW")
inbox[1] = { money = 200, invoice = true, late = 6.1 }
s = ht("mail")
advance(0.4)
pending = true   -- the client's mail command stays pending past the 5 s
advance(5.2)
check("0.3.4: overdue money while the client's command is pending: noanswer at the first look at or after 5 s",
  res(s) == "noanswer")
check("0.3.4: ... with a log line that names it (not the 10 s pending stop)",
  HelloTradeDB.log[#HelloTradeDB.log - 1]:find("did not land in 5 s", 1, true) ~= nil)
pending = false
inbox[1] = { money = 100, invoice = true }
check("0.3.4: a new mail while that money may still land: busy", res(ht("mail")) == "busy")
advance(59)
check("0.3.4: ... still busy 59 s later", res(ht("mail")) == "busy")
advance(1.6)
local s2 = ht("mail")
advance(0.8)
check("0.3.4: after 60 s it runs; the old money (landed at 6.5 s) is not its own: only its 100",
  res(s2) == "ok" and mailMoneyMsgs(s2) == "100/1")

os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_more_test"))
chunk()
