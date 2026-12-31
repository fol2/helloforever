-- HelloTrade 0.4.41 (plan/06 L38): a listing search writes each row it reports to the log (auction id, quantity,
-- buyout, every quantity), and every end of a `bid` writes exactly one line: its auction, its buyout, its result and
-- the purse at its call and at its end (414 section 6, `bid`; section 15.1). A field never read is `none`: the auction
-- and the buyout when the command's words do not parse, the purse at the call when no call was made. On
-- tests/hellotrade_test.lua's test double (its set-up part, up to its first case). Facts only: the log states what the
-- client gave, not what the server sold.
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
local bids = 0   -- every bid command this test sends: each writes one line, no more
local function bid(rest) bids = bids + 1; return ht("bid " .. rest) end
-- Exactly one "SEQ bid:" line for the seq, and it ends with the text (the line starts with the log's date).
local function oneBid(name, seq, text)
  local l = lines((" %d bid: "):format(seq))
  local want = ("%d bid: %s"):format(seq, text)
  check(name, #l == 1 and l[1]:sub(-#want) == want)
  if #l ~= 1 or l[1]:sub(-#want) ~= want then out(("  want 1 line ending %q, got %d: %s"):format(want, #l,
    table.concat(l, " | "))) end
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

-- ok. The double takes the buyout inside PlaceBid (ah.bidSpend), so a purse read after the call gives 99500: the line's
-- "at the call" 100000 proves the read comes before PlaceBid.
ah.bidSpend = 500
local b = bid("41 500")
check("ok: PlaceBid with the row's buyout", calls[#calls] == "bid 41 500")
check("ok: the double took the buyout inside the call", money == 99500)
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 41)
check("ok: ok", res(b) == "ok")
oneBid("ok: one line; the purse at the call read before PlaceBid", b,
  "auction 41, buyout 500, ok; purse at the call 100000, at the end 99500")
ah.bidSpend = nil

-- The same key searched again after its wait: the new rows go to the log under the new seq; auction 41 is not among them.
advance(11)
local s2 = ht("search 9 5 0")
found = { { 42, 700, 1 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0), nil)
check("search again: ok", res(s2) == "ok")
l = lines(("%d listing:"):format(s2))
check("search again: only the rows it got, under its own seq", #l == 1
  and l[1]:find(("%d listing: item 9, auction 42, quantity 1, buyout 700"):format(s2), 1, true) ~= nil)

-- 0.4.51: 64 messages are kept, so a search posts its first 63 rows and its result; the rows after them stay in the log.
local function rowsKept(seq)   -- how many `listing` messages of the seq are kept, the first and the last one's auction
  local n, first, last = 0, nil, nil
  for _, x in ipairs(HelloTrade.messages) do
    if x.kind == "listing" and x.seq == seq then n = n + 1; first = first or x.auction; last = x.auction end
  end
  return n, first, last
end
for _, rows in ipairs({ 63, 64, 100 }) do
  advance(11)
  local many = ht("search 9 5 0")
  found = { { 42, 700, 1 } }
  for i = 2, rows do found[i] = { 1000 + i, 700 + i, 1 } end
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0), nil)
  local n, first, last = rowsKept(many)
  check(("search with %d rows: ok, its first row is kept, 63 rows at most"):format(rows),
    res(many) == "ok" and n == 63 and first == 42 and last == 1063)
  check(("search with %d rows: every row in the log"):format(rows), #lines(("%d listing:"):format(many)) == rows)
  check(("search with %d rows: the log says when rows are not on the strip"):format(rows),
    #lines(("%d search: %d rows, the first 63 on the strip"):format(many, rows)) == (rows > 63 and 1 or 0))
end

-- failed: the auction house's error after the call.
b = bid("42 700")
fire("AUCTION_HOUSE_SHOW_ERROR", 3)
check("failed: failed", res(b) == "failed")
oneBid("failed: one line", b, "auction 42, buyout 700, failed; purse at the call 99500, at the end 99500")

-- noanswer: no answer in 10 s.
b = bid("42 700")
advance(10)
check("timeout: noanswer", res(b) == "noanswer")
oneBid("timeout: one line", b, "auction 42, buyout 700, noanswer; purse at the call 99500, at the end 99500")

-- cancel while the bid waits for its answer: the cancel answers late, and the bid's own end writes the one line.
ah.bidSpend = 700
b = bid("42 700")
local c = ht("cancel")
check("cancel: late (the bid's own result follows)", res(c) == "late" and res(b) == "pending")
check("cancel: no line before the bid ends", #lines((" %d bid: "):format(b)) == 0)
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 42)
check("cancel: then ok", res(b) == "ok")
oneBid("cancel: one line, at the bid's own end", b, "auction 42, buyout 700, ok; purse at the call 99500, at the end 98800")
check("cancel: its own seq writes no bid line", #lines((" %d bid: "):format(c)) == 0)
ah.bidSpend = nil

-- mode off while the bid waits for its answer: the bid runs on to its own end (here no answer in 10 s).
b = bid("42 700")
local o = ht("mode off")
check("mode off: ok, the bid still pending", res(o) == "ok" and res(b) == "pending")
advance(10)
check("mode off: then noanswer", res(b) == "noanswer")
oneBid("mode off: one line, at the bid's own end", b,
  "auction 42, buyout 700, noanswer; purse at the call 98800, at the end 98800")
check("mode off: its own seq writes no bid line", #lines((" %d bid: "):format(o)) == 0)
ht("mode on")

-- Each refusal before the call: one line, with `none` for the purse at the call (no call was made).
calls = {}
b = bid("1 x")
check("bad (words): bad", res(b) == "bad")
oneBid("bad (words): one line, none for what did not parse", b,
  "auction none, buyout none, bad; purse at the call none, at the end 98800")
b = bid("41")
check("bad (one word): bad", res(b) == "bad")
oneBid("bad (one word): one line, none for what did not parse", b,
  "auction none, buyout none, bad; purse at the call none, at the end 98800")
b = bid("43 500")
check("bad (not listed): bad", res(b) == "bad")
oneBid("bad (not listed): one line", b, "auction 43, buyout 500, bad; purse at the call none, at the end 98800")
money = 600
b = bid("42 700")
check("money: money", res(b) == "money")
oneBid("money: one line", b, "auction 42, buyout 700, money; purse at the call none, at the end 600")
money = 98800
check("refusals: no PlaceBid", #calls == 0)

-- busy: a second bid while the first waits; each writes its own one line.
b = bid("42 700")
local busy = bid("42 700")
check("busy: busy", res(busy) == "busy")
oneBid("busy: one line", busy, "auction 42, buyout 700, busy; purse at the call none, at the end 98800")
fire("AUCTION_HOUSE_SHOW_ERROR", 3)
oneBid("busy: the running bid's own one line", b, "auction 42, buyout 700, failed; purse at the call 98800, at the end 98800")

-- wedged: a throttled message with no response for 20 s.
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
advance(20.1)
b = bid("42 700")
check("wedged: wedged", res(b) == "wedged")
oneBid("wedged: one line", b, "auction 42, buyout 700, wedged; purse at the call none, at the end 98800")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")

-- closed: the house closed.
fire("AUCTION_HOUSE_CLOSED")
b = bid("42 700")
check("closed: closed", res(b) == "closed")
oneBid("closed: one line", b, "auction 42, buyout 700, closed; purse at the call none, at the end 98800")

-- unsupported: the gear switch off.
HelloTrade.GEAR = false
b = bid("42 700")
check("unsupported: unsupported", res(b) == "unsupported")
oneBid("unsupported: one line", b, "auction 42, buyout 700, unsupported; purse at the call none, at the end 98800")

-- off: trader mode off.
ht("mode off")
b = bid("42 700")
check("off: off", res(b) == "off")
oneBid("off: one line", b, "auction 42, buyout 700, off; purse at the call none, at the end 98800")

-- A bid with no seq (a person's typing): bad as seq 0, one line.
slash("bid 42 700")
bids = bids + 1
check("no seq: bad as seq 0", res(0) == "bad")
oneBid("no seq: one line as seq 0", 0, "auction 42, buyout 700, bad; purse at the call none, at the end 98800")

-- A repeated seq gives back its recorded result and runs nothing: its first end wrote its line, a repeat writes none.
slash(b .. " bid 42 700")
oneBid("repeat: still the one line of its first end", b,
  "auction 42, buyout 700, off; purse at the call none, at the end 98800")

check("every bid command wrote exactly one bid line", #lines(" bid: auction ") == bids)
check("no addon error (listing log 0.4.41)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_listlog_test"))
chunk()
