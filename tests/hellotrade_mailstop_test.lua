-- HelloTrade 0.4.37: a `mail` takes one mail at a time and ends `noanswer` (a `not done`, verb 10, why 39) at the first
-- take that shows no effect within MAIL_SETTLE s after the client was last busy: none of its items in the bags, or its
-- money still on the mail. Live on 6 Dec 2026 a `mail`'s takes moved nothing, and it went on through the inbox. The
-- mailbox's open and close are logged with GetTime(). On tests/hellotrade_test.lua's test double (its set-up part, up to
-- its first case).
-- Run: lua5.1 tests/hellotrade_mailstop_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function open(mails)   -- a fresh install; the mailbox opens; the client has sent the inbox
  reset()
  inbox = mails
  fire("MAIL_SHOW")
end
local function done(s)   -- the command's final result (not "pending"), or nil
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "result" and m.seq == s and m.result ~= "pending" then return m end
  end
end
local function why(s)   -- the why of the command's `not done`, or nil
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "not done" and m.seq == s then return m.verb, m.why end
  end
end
local function logged(text) return table.concat(HelloTradeDB.log, "\n"):find(text, 1, true) ~= nil end
local function loots()
  local l = {}
  for _, c in ipairs(calls) do if c:match("^loot ") then l[#l + 1] = c end end
  return table.concat(l, ",")
end
local s, r, v, w

-- 1. An item mail whose take moves nothing: no next take; noanswer with why 39 once MAIL_SETTLE s have passed.
open({ { items = 1, count = 3, id = 2592 }, { items = 1, count = 5, id = 2589, inert = true } })
s = ht("mail")
advance(0.4 * 3)
check("inert item mail: taken once, the next mail not taken while it waits", loots() == "loot 2" and done(s) == nil)
advance(3.0)
check("inert item mail: still waits before MAIL_SETTLE s", done(s) == nil)
advance(2.0)
r, v, w = done(s), why(s)
check("inert item mail: noanswer", r ~= nil and r.result == "noanswer")
check("... with a not done, verb 10, why 39", v == 10 and w == 39)
check("... and no further take", loots() == "loot 2")
check("... and a log line that names the mail", logged(("mail %d: mail 2's take showed no effect"):format(s)))

-- 2. A money mail whose take moves nothing: noanswer with why 39; the mail before it is not taken.
open({ { money = 200 }, { money = 500, inert = true } })
s = ht("mail")
advance(0.4 * 30)
r, v, w = done(s), why(s)
check("inert money mail: noanswer with why 39", r ~= nil and r.result == "noanswer" and v == 10 and w == 39)
check("... taken once", loots() == "loot 2")

-- 3. Takes that move items and money go on to the end: ok, no why.
open({ { items = 1, count = 3, id = 2592 }, { money = 500 }, { items = 1, count = 5, id = 2589 } })
s = ht("mail")
advance(0.4 * 30)
r = done(s)
check("mails that move: ok", r ~= nil and r.result == "ok" and why(s) == nil)
check("... all three taken", loots() == "loot 3,loot 2,loot 1")

-- 4. An item that shows in the bags late, within MAIL_SETTLE s: the next take waits for it, then goes on.
open({ { items = 1, count = 3, id = 2592 }, { items = 1, count = 5, id = 2589, bagLate = 3 } })
s = ht("mail")
advance(2.0)
check("late item: the next take waits for it", loots() == "loot 2")
advance(0.4 * 20)
r = done(s)
check("late item: then the next take, and ok", loots() == "loot 2,loot 1" and r ~= nil and r.result == "ok"
  and why(s) == nil)

-- 5. A pending client call: MAIL_SETTLE s count from the first tick that sees the client free.
open({ { items = 1, count = 3, id = 2592 }, { items = 1, count = 5, id = 2589, inert = true } })
s = ht("mail")
advance(0.5)
pending = true
advance(4.0)
pending = false
advance(4.0)
check("pending: no end before MAIL_SETTLE s after the client is free", done(s) == nil)
advance(2.0)
r, v, w = done(s), why(s)
check("pending: then noanswer with why 39", r ~= nil and r.result == "noanswer" and w == 39)

-- 6. A mail with items and money: either one moving is an effect, and the ticker goes on (review of #627).
open({ { items = 1, count = 3, id = 2592 }, { money = 300, items = 1, count = 2, id = 2589, keeps = true } })
s = ht("mail")
advance(0.4 * 30)
check("items and money, the money stays: an effect; the next mail is taken", loots() == "loot 2,loot 1" and why(s) == nil)
open({ { items = 1, count = 3, id = 2592 }, { money = 300, items = 1, count = 2, id = 2589, bagLate = 100 } })
s = ht("mail")
advance(0.4 * 30)
check("items and money, the items never show: an effect; the next mail is taken", loots() == "loot 2,loot 1" and why(s) == nil)

-- 7. An item that shows in the bags after the deadline does not count (review of #627).
open({ { items = 1, count = 3, id = 2592 }, { items = 1, count = 5, id = 2589, bagLate = 5.05 } })
s = ht("mail")
advance(0.4 * 30)
r, v, w = done(s), why(s)
check("an item shown after MAIL_SETTLE s: noanswer with why 39, no next take",
  r ~= nil and r.result == "noanswer" and w == 39 and loots() == "loot 2")

-- 8. A client busy on and off restarts the settle clock, but a take waits MAIL_TAKE_MAX (75 s) at most (review of #627).
open({ { items = 1, count = 3, id = 2592 }, { items = 1, count = 5, id = 2589, inert = true } })
s = ht("mail")
advance(0.5)
for _ = 1, 8 do pending = true; advance(4.0); pending = false; advance(4.0) end
check("busy on and off: still waiting at 64.5 s", done(s) == nil)
for _ = 1, 2 do pending = true; advance(4.0); pending = false; advance(4.0) end
r, v, w = done(s), why(s)
check("busy on and off: noanswer with why 39 by 80.5 s", r ~= nil and r.result == "noanswer" and w == 39)
pending = false
-- 9. The 75 s bound settles the take first: an effect it holds is kept, and its money is reported once (review of #627).
open({ { items = 1, count = 3, id = 2592 }, { money = 300, items = 1, count = 2, id = 2589, keeps = true } })
s = ht("mail")
advance(0.5)
for _ = 1, 12 do pending = true; advance(4.0); pending = false; advance(4.0) end
check("items in, money kept, busy on and off: the take settles at 75 s; the next mail is taken; no why 39",
  loots() == "loot 2,loot 1" and why(s) == nil)
pending = false
advance(0.4 * 20)
r = done(s)
check("... and the command ends ok", r ~= nil and r.result == "ok")
open({ { items = 1, count = 3, id = 2592 }, { money = 300, inert = true } })
s = ht("mail")
advance(0.5)
for _ = 1, 9 do pending = true; advance(4.0); pending = false; advance(4.0) end
pending = true   -- 72.5 s: busy up to the bound; the money leaves meanwhile, first seen at the bound's tick
inbox[2].money, money = 0, money + 300
advance(4.0)
pending = false
advance(4.0)
local rows = 0
for _, m in ipairs(HelloTrade.messages) do if m.kind == "mail taken" and m.seq == s and m.money == 300 then rows = rows + 1 end end
check("money that left before the bound: no why 39, one money row", why(s) == nil and rows == 1)
pending = false
advance(0.4 * 20)


-- 10. The mailbox's open and close in the log, with GetTime().
reset()
fire("MAIL_SHOW")
check("mailbox open: logged with its time", logged(("mailbox open t=%.3f"):format(GetTime())))
advance(1.5)
fire("MAIL_CLOSED")
check("mailbox closed: logged with its time", logged(("mailbox closed t=%.3f"):format(GetTime())))

check("no addon error (mail stop 0.4.37)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mailstop_test"))
chunk()
