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

-- HelloTrade 0.4.2 (reviews of #504): a key of an own query that ended with no answer seen is `busy` for a listing
-- search until the house closes: results name a key, never a query, so no answer (late, or another's) ever frees it;
-- a search keeps the gear switch it started with.
local function listingIds(s)
  local got = {}
  for _, l in ipairs((msg("result", s) or {}).listings or {}) do got[#got + 1] = l.auction end
  return table.concat(got, " ")
end
reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
found = { { 51, 500 } }
ht("search 9")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")   -- the client holds its query
ht("cancel")
advance(10.2)
check("0.4.2: a retry of a key whose query has not answered: busy", res(ht("search 9")) == "busy")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- the first query's late answer
check("0.4.2: ... its late answer (raw) does not free it", res(ht("search 9")) == "busy")
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
local s9 = ht("search 9")
check("0.4.2: ... the house closing does: the retry runs", res(s9) == "pending")
found = { { 52, 200 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2: ... and ends with its own answer", res(s9) == "ok" and listingIds(s9) == "52")
check("0.4.2 r4: a query that was answered: its key waits 10 s from that query (an earlier update can have taken its count)",
  res(ht("search 9")) == "busy")
advance(10.2)
check("0.4.2: ... then a query that was answered leaves its key free", res(ht("search 9")) == "pending")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
ht("search 9 5 0")
ht("cancel")
advance(10.2)
check("0.4.2: the gear form too: busy while its key's query has not answered", res(ht("search 9 5 0")) == "busy")
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
check("0.4.2: ... the house closing ends that wait", res(ht("search 9 5 0")) == "pending")
ht("cancel")
advance(10.2)
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")

local gik2 = C_AuctionHouse.GetItemKeyInfo
local hide = true
rawset(C_AuctionHouse, "GetItemKeyInfo", function(k) if hide and k.itemID == 9 then return nil end return gik2(k) end)
ht("gear off")
local sg = ht("search 9")
ht("gear on")   -- the switch changes while it runs
hide = false
advance(0.2)
check("0.4.2: a search keeps the gear switch it started with: refused (gear off), not stranded",
  res(sg) == "refused" and res(ht("search 2589")) ~= "busy")

-- round 2 of #504: two cache-warming queries of one key (gear off, each cancelled), then a listing search. No answer
-- frees the key, in any order, nor an update another's query brings; the house closing does.
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
hide = true
ht("gear off")
ht("search 9")
ht("cancel")
ht("search 9")
ht("cancel")
hide = false
ht("gear on")
found = { { 51, 500 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- the first query's answer
check("0.4.2: two cancelled queries, the first answered: a listing search is busy", res(ht("search 9")) == "busy")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- the second's
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- another's query of that key (the client's own house frame)
check("0.4.2: ... both answered, and one more update: still busy", res(ht("search 9")) == "busy")
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
local s3 = ht("search 9")
found = { { 52, 200 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2: ... after the house closed, the third search reports its own answer only",
  res(s3) == "ok" and listingIds(s3) == "52")

-- the house closing while a listing search waits: its query is dropped, so its end frees the key
local s4 = ht("search 9")
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
advance(10.2)
check("0.4.2: a search whose house closed under it leaves its key free",
  res(s4) ~= "pending" and res(ht("search 9")) == "pending")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
rawset(C_AuctionHouse, "GetItemKeyInfo", nil)

-- Round 1 after the redesign (#504): an update is a search's answer only when its query is its key's one unproven
-- query (the client's own house-frame searches counted by post-hooks), in its 10 s and its house visit; the counts
-- survive a /reload in HelloTradeDB.
local function logged(text) return table.concat(HelloTradeDB.log or {}, "\n"):find(text, 1, true) ~= nil end
local function visit() fire("AUCTION_HOUSE_CLOSED"); fire("AUCTION_HOUSE_SHOW") end
visit()
found = { { 51, 500 } }
local a = ht("search 9")
C_AuctionHouse.RefreshItemSearchResults(key(9))   -- the house frame refreshes the same key (a person's click)
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- the refresh's answer or the search's: results cannot say
check("0.4.2 r3: a same-key refresh while a search waits: its update is not taken as the search's answer",
  res(a) == "pending")
advance(10.2)
found = { { 52, 200 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- the other answer, late
check("0.4.2 r3: ... the search ends noanswer, and the key stays busy", res(a) == "noanswer" and res(ht("search 9")) == "busy")

visit()
local b = ht("search 9")
now = now + 10.5   -- its 10 s ran out; its timer has not run yet
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
advance(0)
check("0.4.2 r3: an update after a search's 10 s, before its timer: noanswer, the key stays busy",
  res(b) == "noanswer" and res(ht("search 9")) == "busy")

visit()
local c3 = ht("search 9")
visit()   -- its house closes and opens again while it waits
C_AuctionHouse.RefreshItemSearchResults(key(9))
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2 r3: a search whose visit ended is never ended by a later visit's update", res(c3) == "pending")
advance(10.2)
check("0.4.2 r3: ... it ends noanswer", res(c3) == "noanswer")

visit()
ht("search 9")
load()   -- a /reload with the query unanswered: the command ends with no result; HelloTradeDB stays
fire("AUCTION_HOUSE_SHOW")
ht("mode on")
ht("gear on")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- the old query's answer, after the reload
check("0.4.2 r3: after a /reload, a key whose query was not proven answered is busy", res(ht("search 9")) == "busy")
visit()
local d = ht("search 9")
check("0.4.2 r3: ... until the house closes", res(d) == "pending")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2 r3: ... then its own answer ends it", res(d) == "ok")

C_AuctionHouse.SendSellSearchQuery(key(9), {}, false)   -- the house frame's sell search of that key
check("0.4.2 r3: the house frame's sell search counts too: busy", res(ht("search 9")) == "busy")

-- Review of #504, round 2: the hooks are set at load, before the house frame can search; a visit that began before
-- every hook was set refuses listing searches; a search whose house closed never ends by a later visit's state.
reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
C_AuctionHouse.SendSearchQuery(key(9), {}, false)   -- the house frame searches before any /ht search
check("0.4.2 r4: the house frame's query before the first /ht search is counted: busy", res(ht("search 9")) == "busy")

reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
local gik3, hide7 = C_AuctionHouse.GetItemKeyInfo, true   -- a commodity the client has no item info for yet
rawset(C_AuctionHouse, "GetItemKeyInfo", function(k) if hide7 and k.itemID == 7001 then return nil end return gik3(k) end)
local sc = ht("search 7001")
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
hide7 = false   -- a later visit loads its info
advance(0.4)
check("0.4.2 r4: a gear-on search whose house closed: a later visit's item info does not end it", res(sc) == "pending")
advance(10)
check("0.4.2 r4: ... noanswer at its 10 s", res(sc) == "noanswer")
rawset(C_AuctionHouse, "GetItemKeyInfo", gik3)

reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
local a = ht("search 9")
found = { { 61, 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- an update the client sends unasked: taken as a's answer
check("0.4.2 r4: an update after the query went out is taken as its answer (ACCEPTED limit 3) ...", res(a) == "ok")
check("0.4.2 r4: ... a search of that key at once is busy (the query's own answer can still come)",
  res(ht("search 9")) == "busy")
advance(3)
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- a's own answer, late: no counted query explains it
check("0.4.2 r4: an update no counted query explains is logged",
  logged("search: an update of 9:0:0 that no counted query explains"))
advance(7.4)
check("0.4.2 r4: ... the key waits 10 s from it", res(ht("search 9")) == "busy")
advance(3)
local b = ht("search 9")
found = { { 62, 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2 r4: ... then a search runs, ended by its own answer", res(b) == "ok" and listingIds(b) == "62")

-- Review of #504, round 1 of the second redesign: no update while HelloTrade's own query is still queued is its answer;
-- an ended command's request goes only with its own answer; gear off keeps its close behaviour; 10 s is inclusive.
reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
local qd = ht("search 9")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")   -- the client holds its query
found = { { 51, 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- an update before the query is sent
check("0.4.2 r5: an update while the query is queued is not its answer", res(qd) == "pending")
advance(3)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
found = { { 52, 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2 r5: ... the update after it is sent is", res(qd) == "ok" and listingIds(qd) == "52")

for _, verb in ipairs({ "cancel", "mode off" }) do
  reset()
  fire("AUCTION_HOUSE_SHOW")
  ht("gear on")
  ht("search 9")
  C_AuctionHouse.RefreshItemSearchResults(key(9))   -- the house frame's refresh of that key
  ht(verb)
  if verb == "mode off" then ht("mode on") end
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- two queries counted: not the ended search's answer
  check("0.4.2 r5: after " .. verb .. ", an update of a key with two counted queries keeps the request in flight",
    res(ht("search 9 5 0")) == "busy")
  advance(10.2)
  check("0.4.2 r5: ... until its 10 s", res(ht("search 9 5 0")) == "pending")
end

reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear off")
local gik4, hide8 = C_AuctionHouse.GetItemKeyInfo, true
rawset(C_AuctionHouse, "GetItemKeyInfo", function(k) if hide8 and k.itemID == 7001 then return nil end return gik4(k) end)
local so = ht("search 7001")
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
hide8 = false
advance(0.4)
check("0.4.2 r5: gear off: a search whose house closed still ends by the client's item info, as on 0.4.0", res(so) == "ok")
rawset(C_AuctionHouse, "GetItemKeyInfo", gik4)

reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
local s10 = ht("search 9")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2 r5: a search answered ...", res(s10) == "ok")
advance(10)
check("0.4.2 r5: ... its key is still busy at exactly 10 s", res(ht("search 9")) == "busy")

-- Review of #504, round 2 of the second redesign: a query the client may have dropped is never attributed.
for _, after in ipairs({ "running", "cancel" }) do
  reset()
  fire("AUCTION_HOUSE_SHOW")
  ht("gear on")
  local sd = ht("search 9")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")   -- the client holds its query, the only one queued
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")   -- and drops it
  if after == "cancel" then ht("cancel") end
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")   -- a later send, for something else
  found = { { 51, 100 } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
  if after == "running" then
    check("0.4.2 r6: a dropped query: a same-key update is not its answer", res(sd) == "pending")
    advance(10.2)
    check("0.4.2 r6: ... it ends noanswer", res(sd) == "noanswer")
  else
    check("0.4.2 r6: a dropped query after cancel: its request stays in flight", res(ht("search 9 5 0")) == "busy")
  end
end
reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
local sr = ht("search 9")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")   -- the client's channel starts again
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")   -- a later send, for something else
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2 r6: a queued query when the channel starts again: no update is its answer", res(sr) == "pending")

-- Review of #504 (third redesign, round 1): an earlier queued message's send is not HelloTrade's own.
for _, lost in ipairs({ "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
  for _, after in ipairs({ "running", "cancel", "mode off" }) do
    reset()
    fire("AUCTION_HOUSE_SHOW")
    ht("gear on")
    fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")   -- an earlier message waits in the queue
    local se = ht("search 9")
    fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")   -- HelloTrade's query waits behind it
    fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")   -- the earlier one goes out
    fire(lost)   -- the client loses HelloTrade's query
    if after ~= "running" then ht(after) end
    if after == "mode off" then ht("mode on") end
    fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")   -- a later send, for something else
    found = { { 51, 100 } }
    fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
    local name = lost:match("_([A-Z]+)$")
    if after == "running" then
      check("0.4.2 r7: " .. name .. " behind an earlier send: a same-key update is not its answer", res(se) == "pending")
    else
      check("0.4.2 r7: " .. name .. " behind an earlier send, then " .. after .. ": the request stays in flight",
        res(ht("search 9 5 0")) == "busy")
    end
  end
end

hookFails = 1   -- the next load: the client refuses its first search hook
reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
check("0.4.2 r4: a visit that began before every hook was set: unsupported, nothing sent",
  res(ht("search 9")) == "unsupported" and #calls == 0
  and logged("search: the client's search calls were not all followed from this visit's start"))
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")   -- the first visit's start set the missing hook
check("0.4.2 r4: ... the next visit runs", res(ht("search 9")) == "pending")
check("no addon error (0.4.2)", #errors == 0)
-- 0.4.5, the review of #513: HelloTrade's own take opens an Accept dialog while the client refuses the Accept's hook
-- (a mail its header does not show as a player's): no flag, no money message for it, and the command ends `failed` at
-- once, so no next take runs while that dialog may be open.
do
  local header = GetInboxHeaderInfo
  GetInboxHeaderInfo = function(i)   -- canReply (its 12th value) false for a mail marked noReply
    local v = { header(i) }
    if inbox[i] and inbox[i].noReply then v[12] = false end
    return unpack(v, 1, 15)
  end
  refuseHook.TakeMailMoney = true
  reset()
  fire("MAIL_SHOW")
  inbox = { { money = 100, invoice = true }, { money = 200, player = true, noReply = true } }
  local s = ht("mail")
  advance(0.4)
  check("0.4.5: its own take opens a dialog with the Accept's hook refused: failed at once, no flag",
    calls[1] == "loot 2" and res(s) == "failed" and S().mailMoney == false)
  advance(2)
  check("0.4.5: ... no next take, no money message, the reason in the log",
    #calls == 1 and msg("mail taken", s) == nil and logged("its own take opened an Accept dialog"))
  refuseHook.TakeMailMoney = nil
  GetInboxHeaderInfo = header
  check("no addon error (0.4.5)", #errors == 0)
end

-- 0.4.51, the review of #853: a row past the 63rd is not on the strip, and a `bid` still takes it.
reset()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
local many = ht("search 9")
found = {}
for i = 1, 65 do found[i] = { 1000 + i, 100 + i } end
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.51: a search with 65 rows: ok", res(many) == "ok")
ht("bid 1065 165")
check("0.4.51: ... a bid on its 65th row is sent", calls[#calls] == "bid 1065 165")
check("no addon error (0.4.51)", #errors == 0)

out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_more_test"))
chunk()
