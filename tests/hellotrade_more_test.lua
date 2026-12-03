-- HelloTrade cases added after tests/hellotrade_test.lua, on its test double (its set-up part, up to its first
-- case) so the two never drift apart:
-- #483 (review of #484): AUCTION_CANCELED never changes a request that is not an unpost, even when it comes after
-- that request's 10 s and before its timer runs.
-- #485: an owned row's time left from timeLeftSeconds when the client gives no band.
-- HelloTrade 0.3.3: a buy's `bad` after it parsed says why (`not done`, verb 3).
-- HelloTrade 0.4.1 (review of #501): a mail's money by what its header says, not its row; a close kept; the Accept
-- dialog's wait kept through another credit; the settle clock from when the client is free; round 2: a drop another
-- cause can explain gives no money message; the dialog's end from its own frame; a close before a cancel.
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

-- HelloTrade 0.4.1 (review of #501): a mail's money follows that mail's own header, by what the header says (sender,
-- subject, money), never by its row or the inbox's count.
local function mailMsgs(s)   -- a seq's money messages as "money/sender", in order
  local got = {}
  for _, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == "mail taken" and m.money > 0 then got[#got + 1] = m.money .. "/" .. m.sender end
  end
  return table.concat(got, " ")
end
local function accept(i)   -- the Accept dialog clicked for mail i: its gold goes to the purse
  money = money + inbox[i].money
  table.remove(inbox, i)
  fire("PLAYER_MONEY")
end
reset()
fire("MAIL_SHOW")
inbox[1] = { money = 0 }   -- a letter
inbox[2] = { money = 200, invoice = true, keeps = true }
s = ht("mail")
advance(0.4)
table.remove(inbox, 1)   -- the letter goes: one mail fewer, the taken mail still holds its money
advance(0.4)
check("#501: another mail going is not the taken mail's money", mailMsgs(s) == "" and res(s) == "pending")
advance(12)
check("#501: ... the mail kept its money: ok, no money message", res(s) == "ok" and mailMsgs(s) == "")

reset()
fire("MAIL_SHOW")
inbox[1] = { money = 200, invoice = true }
s = ht("mail")
advance(0.4)
inbox[1] = { money = 300, invoice = true }   -- the client refills the row with a new mail
advance(0.4)
check("#501: a refilled row does not hide the taken mail's money", mailMsgs(s) == "200/1" and res(s) == "ok")

reset()
fire("MAIL_SHOW")
inbox[1] = { money = 200, invoice = true, keeps = true }
s = ht("mail")
advance(0.4)
fire("MAIL_CLOSED")
fire("MAIL_SHOW")
inbox = {}   -- the mailbox opens again; its inbox is still loading
advance(0.4)
check("#501: a close and an open between two ticks: closed, no money message", res(s) == "closed" and mailMsgs(s) == "")

reset()
fire("MAIL_SHOW")
inbox = { { money = 100, invoice = true }, { money = 200, player = true } }
s = ht("mail")
advance(0.4)
fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
money = money + 300   -- a late sale's money while the player's gold waits for Accept
fire("PLAYER_MONEY")
advance(2)
check("#501: another credit keeps the Accept dialog's wait", S().mailMoney == true and #calls == 1 and mailMsgs(s) == "")
accept(2)
check("#501: ... the gold of the mail it took clears it", S().mailMoney == false)
advance(1)
check("#501: ... then that mail's money, then the next mail", mailMsgs(s) == "200/2 100/1" and res(s) == "ok")

reset()
fire("MAIL_SHOW")
inbox[1] = { money = 200, invoice = true, keeps = true }
s = ht("mail")
advance(0.4)
pending = true
advance(5.6)
inbox[1].money, money, pending = 0, money + 200, false   -- the take ends: the mail stays, with no money
advance(0.4)
check("#501: money that leaves the mail as the client's pending command ends: posted (5 s count from when it is free)",
  mailMsgs(s) == "200/1")
check("#501: ... a mail that stays with no money is not taken again", #calls == 1)
advance(0.4)
check("#501: ... ok", res(s) == "ok")

-- Review of #501, round 2 (the redesign note on the PR): a drop another cause can explain gives no money message; the
-- dialog's end is read from the client's own dialog frame; a close comes before a cancel or a mode off.
reset()
advance(601)   -- no key an earlier case left unsettled is recent
fire("MAIL_SHOW")
inbox = { { money = 200, player = true }, { money = 200, player = true } }
s = ht("mail")
advance(0.4)
fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
fire("SECURE_TRANSFER_CANCEL")
table.remove(inbox, 1)   -- the player sends back another mail alike
advance(0.4)
check("#501 r2: a cancelled dialog, then another mail alike goes: no money message", mailMsgs(s) == "")

reset()
advance(601)
fire("MAIL_SHOW")
inbox[1] = { money = 200, invoice = true, keeps = true }
local s1 = ht("mail")
advance(6.4)
check("#501 r2: a sale that still shows its money is left unsettled", res(s1) == "ok" and mailMsgs(s1) == "")
inbox[2] = { money = 200, invoice = true, keeps = true }   -- a new sale alike; the old one still holds its money
local s2 = ht("mail")
advance(0.4)
check("#501 r2: ... the next command takes the new one", calls[#calls] == "loot 2")
table.remove(inbox, 1)   -- the old one pays late
advance(0.4)
check("#501 r2: ... the old one's late money is not the new take's", mailMsgs(s2) == "" and mailMsgs(s1) == "")

reset()
advance(601)
fire("MAIL_SHOW")
inbox = { { money = 100, invoice = true }, { money = 200, invoice = true, keeps = true } }
s = ht("mail")
advance(0.4)
pending = true
advance(5.6)
pending = false
advance(0.4)
check("#501 r2: the mail still funded at the first free tick: no next take", #calls == 1)
advance(4.4)
check("#501 r2: ... still none before 5 s from when the client was free", #calls == 1)
advance(0.8)
check("#501 r2: ... then the next mail", calls[2] == "loot 1")
advance(1)
reset()
advance(601)
fire("MAIL_SHOW")
inbox = { { money = 100, invoice = true }, { money = 200, invoice = true, keeps = true } }
s = ht("mail")
advance(0.4)
fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
advance(5.6)
fire("SECURE_TRANSFER_CANCEL")
advance(0.4)
check("#501 r2: the mail still funded once the dialog went: no next take", #calls == 1)
advance(5.2)
check("#501 r2: ... then the next mail", calls[2] == "loot 1")
advance(1)

reset()
advance(601)
fire("MAIL_SHOW")
inbox = { { money = 100, player = true }, { money = 200, player = true } }
s = ht("mail")
advance(0.4)
fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
accept(2)
advance(0.4)
fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
accept(1)
advance(0.8)
check("#501 r2: two players' gold, each by its own Accept", mailMsgs(s) == "200/2 100/2" and res(s) == "ok")

for _, verb in ipairs({ "cancel", "mode off" }) do
  reset()
  advance(601)
  fire("MAIL_SHOW")
  inbox[1] = { money = 200, invoice = true, keeps = true }
  s = ht("mail")
  advance(0.4)
  fire("MAIL_CLOSED")
  fire("MAIL_SHOW")
  ht(verb)
  check("#501 r2: a close, an open, then " .. verb .. ": closed, no money message",
    res(s) == "closed" and mailMsgs(s) == "")
end

-- Review of #501, new round 1 (v4): the unsettled keys survive a /reload (HelloTradeDB).
local hdb = HelloTradeDB.unsettled
local any = 0
for _, at in pairs(hdb or {}) do if type(at) == "number" then any = any + 1 end end
check("#501 v4: the unsettled keys are kept in HelloTradeDB (a /reload keeps them)", any > 0)

-- The client's own calls, by post-hooks: the double's hooksecurefunc wraps the global (or the table's field) and runs
-- the hook after it, as the client does. These cases come last: once a `mail` installs the hooks, they stay.
hooksecurefunc = function(t, name, fn)
  if type(t) == "string" then t, name, fn = _G, t, name end
  local orig = t[name]
  t[name] = function(...)
    local r = { orig(...) }
    fn(...)
    return unpack(r)
  end
end
C_SecureTransfer = { TakeMailMoney = function() end }   -- the Accept button's call
DeleteInboxItem = function(i) table.remove(inbox, i) end
local function clickAccept(i)   -- the Accept button: TakeMailMoney, then the gold of mail i moves
  C_SecureTransfer.TakeMailMoney()
  accept(i)
end

reset()
advance(601)
fire("MAIL_SHOW")
inbox = { { money = 100, invoice = true }, { money = 200, player = true } }
s = ht("mail")
advance(0.4)
fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
money = money + 300   -- a late sale's money while Accept waits
fire("PLAYER_MONEY")
advance(2)
check("#501 v4: with the Accept hook, other money never ends the dialog's wait", S().mailMoney == true and #calls == 1)
clickAccept(2)
check("#501 v4: ... the Accept ends it at once", S().mailMoney == false)
advance(1)
check("#501 v4: ... then that mail's money and the next mail", mailMsgs(s) == "200/2 100/1" and res(s) == "ok")

reset()
advance(601)
fire("MAIL_SHOW")
inbox = { { money = 100, invoice = true }, { money = 200, player = true } }
s = ht("mail")
advance(0.4)
fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
inbox[3] = { money = 200, player = true }   -- a new mail alike arrives while Accept is open
clickAccept(2)
advance(0.4)
check("#501 v4: an Accept with a mail alike arriving: the flag ends", S().mailMoney == false)
advance(10)
check("#501 v4: ... the ticker goes on to ok, never failed; the hidden drop gives no message",
  res(s) == "ok" and mailMsgs(s) == "100/1")

reset()
advance(601)
fire("MAIL_SHOW")
inbox = { { money = 200, player = true }, { money = 200, player = true } }
s = ht("mail")
advance(0.4)
fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
table.remove(inbox, 1)   -- the other letter alike goes while this dialog shows
fire("PLAYER_MONEY")
advance(2)
check("#501 v4: a drop while the dialog shows: the wait goes on, no message", S().mailMoney == true and mailMsgs(s) == "")
fire("SECURE_TRANSFER_CANCEL")
advance(6)
check("#501 v4: ... cancelled: still no message", mailMsgs(s) == "")
advance(6)

reset()
advance(601)
fire("MAIL_SHOW")
inbox = { { money = 200, invoice = true }, { money = 200, invoice = true, keeps = true } }
s = ht("mail")
advance(0.4)
DeleteInboxItem(1)   -- a person deletes the other sale alike while this take has not paid
advance(0.4)
check("#501 v4: a mail call this addon did not make: no money message", mailMsgs(s) == "")
advance(12)

reset()
advance(601)
fire("MAIL_SHOW")
inbox = { { money = 300, invoice = true } }
s = ht("mail")
advance(0.8)
check("#501 v4: with the hooks, this addon's own take still posts", mailMsgs(s) == "300/1" and res(s) == "ok")
check("no addon error (0.4.1)", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_more_test"))
chunk()
