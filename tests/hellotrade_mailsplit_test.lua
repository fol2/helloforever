-- HelloTrade 0.4.39: a `mail` takes the next mail only once the bags show all of the last take's units, or once the
-- take's wait ends (MAIL_SETTLE s after the client was last busy, MAIL_TAKE_MAX s in all). Live on 9 Dec 2026 one
-- purchase of 117 units came as two bag rises, 40 and 77; the next take (an expired auction's mail) started after the
-- 40, so the 77 got that mail's sender kind 3. A bag rise names no mail, so the takes are serialised instead (414-strip
-- section 8, `mail taken`). On tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_mailsplit_test.lua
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
local function rows(s, id)   -- the `mail taken` rows of an item for a seq: "count/sender" in order, and their sum
  local o, sum = {}, 0
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "mail taken" and m.seq == s and m.item == id then
      o[#o + 1] = m.count .. "/" .. m.sender
      sum = sum + m.count
    end
  end
  return table.concat(o, " "), sum
end
local function done(s)   -- the command's final result (not "pending"), or nil
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "result" and m.seq == s and m.result ~= "pending" then return m end
  end
end
local function noteDone(s)   -- a `not done` for the seq
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "not done" and m.seq == s then return m end
  end
end
local function loots()
  local l = {}
  for _, c in ipairs(calls) do if c:match("^loot ") then l[#l + 1] = c end end
  return table.concat(l, ",")
end
local function logged(text) return table.concat(HelloTradeDB.log, "\n"):find(text, 1, true) ~= nil end
local s, r, got, sum

-- 1. A purchase of 117 (mail 2, kind 1) whose units show as 40 at once and 77 at 1.0 s, a tick after the first count;
-- then an expired auction's mail (mail 1, kind 3). The takes go from the last mail down: mail 2 at 0.4 s.
local function purchase(rest)
  return { { items = 1, count = 5, id = 2589 }, { items = 1, count = 117, id = 2592, invoice = true, rest = rest } }
end
s = start(purchase({ count = 77, after = 0.6 }))
advance(0.4 * 2)
check("mail split: 40 of 117 shown at 0.8 s: no next take yet", loots() == "loot 2")
advance(0.4)
check("... the 77 shown at 1.0 s: the next take at 1.2 s", loots() == "loot 2,loot 1")
advance(0.4 * 3)
r = done(s)
got, sum = rows(s, 2592)
check("mail split: every row of the purchase's item carries sender kind 1, and they sum to 117",
  got == "40/1 77/1" and sum == 117)
got = rows(s, 2589)
check("... the expired auction's item carries sender kind 3", got == "5/3")
check("... result ok, taken 2", r ~= nil and r.result == "ok" and r.taken == 2)

-- 2. The 77 never show: the take showed an effect (the 40), so it is no take without one (no why 39); the next take
-- waits until MAIL_SETTLE (5 s) after the take, then goes on (at 5.6 s, the first tick 5 s after 0.4 s); the log names
-- the units not seen, at the next take and at the end.
s = start(purchase({ count = 77 }))
advance(0.4 * 13)
check("mail split, the rest never shown: no next take at 5.2 s", loots() == "loot 2" and done(s) == nil)
advance(0.4)
check("... the next take at 5.6 s, the first tick MAIL_SETTLE s after the take", loots() == "loot 2,loot 1")
check("... the log names the take incomplete", logged(("mail %d: mail 2's take is incomplete: item 2592 x77 not seen"):format(s)))
advance(0.4 * 20)
r = done(s)
check("... the command ends ok, not noanswer; no why 39", r ~= nil and r.result == "ok" and noteDone(s) == nil)
check("... the end's log names the units not seen in the bags", logged(("mail %d: item 2592 x77 not seen in the bags"):format(s)))
got = rows(s, 2592)
check("... the 40 shown carry sender kind 1; the expired auction's item kind 3", got == "40/1" and rows(s, 2589) == "5/3")

-- 3. A take whose units all show at once: the next take at the next tick, as before.
s = start(purchase(nil))
advance(0.4 * 2)
check("mail split: all 117 shown at once: the next take at the next tick", loots() == "loot 2,loot 1")

check("no addon error (mail split 0.4.39)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mailsplit_test"))
chunk()
