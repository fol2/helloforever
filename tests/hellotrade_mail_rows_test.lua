-- HelloTrade 0.4.22: a taken item's `mail taken` row comes before the `mail` command's result, also when the bags
-- show the item later than the command's last tick (section 6, `mail`), on tests/hellotrade_test.lua's test double
-- (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_mail_rows_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function start(mails)   -- a fresh install, the mailbox open with these mails, and a `mail` line
  reset()
  fire("MAIL_SHOW")
  inbox = mails
  return ht("mail")
end
local function seen(kind, s)   -- the messages of a kind for a seq, with their places in HelloTrade.messages
  local o = {}
  for i, m in ipairs(HelloTrade.messages) do
    if m.kind == kind and m.seq == s then o[#o + 1] = { at = i, m = m } end
  end
  return o
end
local function done(s)   -- the command's final result (not "pending"), or nil
  for _, r in ipairs(seen("result", s)) do
    if r.m.result ~= "pending" then return r end
  end
end
local function logged(text) return table.concat(HelloTradeDB.log, "\n"):find(text, 1, true) ~= nil end
local s, r, t

-- The last mail's item: the bags show it 1 s after the take (live, 5 Dec 2026: item 250071 x6 got no row).
s = start({ { items = 1, count = 6, id = 2589, bagLate = 1.0 } })
advance(0.4 * 8)
t, r = seen("mail taken", s), done(s)
check("mail: the last mail's item shown late in the bags: its row comes",
  #t == 1 and t[1].m.item == 2589 and t[1].m.count == 6)
check("... before the command's result ok", r ~= nil and r.m.result == "ok" and #t == 1 and t[1].at < r.at)

-- The bags never show it: the take at 0.4 s; the command waits, and ends ok at the first tick at least MAIL_SETTLE
-- (5 s) after the take (5.6 s), and the log names it.
s = start({ { items = 1, count = 3, id = 2592, bagLate = 100 } })
advance(0.4 * 13)
check("mail: a taken item the bags never show: still pending at 5.2 s (4.8 s after the take)", done(s) == nil)
check("... the log says it waits for the item", logged("waits for item 2592 x3"))
advance(0.4)
r = done(s)
check("... result ok at 5.6 s, the first tick 5 s after the take; no row",
  r ~= nil and r.m.result == "ok" and #seen("mail taken", s) == 0)
check("... the log names the item not seen", logged("item 2592 x3 not seen"))

-- The bags show it at once: no wait (the command ends at the next tick, as before).
s = start({ { items = 1, count = 2, id = 2589 } })
advance(0.4 * 2)
r = done(s)
check("mail: an item the bags show at once: result ok at the next tick, its row before it",
  r ~= nil and r.m.result == "ok" and #seen("mail taken", s) == 1 and seen("mail taken", s)[1].at < r.at)

check("no addon error (mail rows 0.4.22)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mail_rows_test"))
chunk()
