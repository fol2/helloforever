-- HelloTrade 0.4.35: a `mail` that sees no inbox update since the mailbox opened reads C_Mail.CanCheckInbox() once, at
-- its first tick, and logs it; when the client says it can, it calls CheckInbox() once (414 section 15.18). Live on
-- 6 Dec 2026 the first `mail` after the addon loaded saw 0 mails and no update in 15 s (seq 1824, 1843, 1913).
-- On tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_checkinbox_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local can, wait, canRaises, checkRaises, reads, asks = true, 0, false, false, 0, 0
rawset(C_Mail, "CanCheckInbox", checked("C_Mail.CanCheckInbox", function()
  reads = reads + 1
  if canRaises then error("CanCheckInbox raised") end
  return can, wait
end))
rawset(_G, "CheckInbox", checked("CheckInbox", function()
  asks = asks + 1
  if checkRaises then error("CheckInbox raised") end
end))
local function open(silent, mails)   -- a fresh install; the mailbox opens; the client has or has not sent the inbox
  reset()
  can, wait, canRaises, checkRaises, reads, asks = true, 0, false, false, 0, 0
  inboxSilent = silent
  inbox = mails
  fire("MAIL_SHOW")
end
local function done(s)   -- the command's final result (not "pending"), or nil
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "result" and m.seq == s and m.result ~= "pending" then return m end
  end
end
local function logged(text) return table.concat(HelloTradeDB.log, "\n"):find(text, 1, true) ~= nil end
local function at(text)   -- the place of the first log line that holds the text, or nil
  for i, l in ipairs(HelloTradeDB.log) do if l:find(text, 1, true) then return i end end
end
local s, r

-- No update since the open, the client can check: one call at the first tick; the update it brings lets the command
-- count and take.
open(true, {})
s = ht("mail")
advance(0.4)
check("mail: no update, the client can check: CheckInbox called once at the first tick", reads == 1 and asks == 1)
check("... logged right after the wait line", (at(("mail %d: waits for an inbox update (the inbox shows 0)"):format(s)) or -9) + 1
  == at(("mail %d: the client can check the inbox: asks it"):format(s)))
inbox = { { items = 1, count = 2, id = 2589 } }
fire("MAIL_INBOX_UPDATE")
advance(0.4 * 4)
r = done(s)
check("... the update it brings: counted and taken, ok", calls[1] == "loot 1" and r ~= nil and r.result == "ok")
check("... still one read and one call", reads == 1 and asks == 1)

-- The client cannot check yet: the wait it gives is logged, no call; with no update, noanswer at 15 s as before.
open(true, {})
can, wait = false, 12.5
s = ht("mail")
advance(0.4 * 40)
r = done(s)
local function times(text)   -- how many log lines hold the text
  local n = 0
  for _, l in ipairs(HelloTradeDB.log) do if l:find(text, 1, true) then n = n + 1 end end
  return n
end
check("mail: the client cannot check: no call; read at each tick (0.4.38), the same answer logged once", asks == 0
  and reads > 30 and times(("mail %d: the client can check the inbox in 12.5 s: does not ask"):format(s)) == 1, reads)
check("... noanswer at 15 s as before", r ~= nil and r.result == "noanswer")

-- 0.4.38: live on 6 and 7 Dec 2026 (L45, L48) the first answer was "not now, in 0.0 s" and the inbox stayed 0. The
-- client allows it 2 s later: one call then, logged; its update lets the command count and take.
open(true, {})
can, wait = false, 0
s = ht("mail")
advance(0.4 * 5)
local readsBefore, asksBefore = reads, asks
can = true
advance(0.4)
check("mail: not now at first, allowed 2 s later: read at each tick, one call when allowed", asksBefore == 0
  and readsBefore >= 5 and asks == 1 and logged(("mail %d: the client can check the inbox in 0.0 s: does not ask"):format(s))
  and logged(("mail %d: the client can check the inbox: asks it"):format(s)), readsBefore .. " " .. asks)
inbox = { { items = 1, count = 2, id = 2589 } }
fire("MAIL_INBOX_UPDATE")
advance(0.4 * 8)
r = done(s)
check("... the update it brings: counted and taken, ok, still one call", calls[1] == "loot 1" and r ~= nil
  and r.result == "ok" and asks == 1)
-- after 5 s with no update the wait goes on to 15 s, and the read with it: allowed at 8 s, one call then
open(true, {})
can, wait = false, 0
s = ht("mail")
advance(0.4 * 20)
can = true
advance(0.4 * 2)
check("mail: allowed only after 5 s: still one call within the 15 s wait", asks == 1)
advance(0.4 * 30)
r = done(s)
check("... no update: noanswer at 15 s as before, one call", r ~= nil and r.result == "noanswer" and asks == 1)

-- A read that raises: unreadable, logged, no call, no error; the command goes on as before.
open(true, {})
canRaises = true
s = ht("mail")
advance(0.4 * 40)
r = done(s)
check("mail: CanCheckInbox raises: logged unreadable, no call, noanswer as before", asks == 0
  and logged(("mail %d: the client's inbox check is unreadable"):format(s)) and r ~= nil and r.result == "noanswer")

-- A call that raises: logged, the command goes on.
open(true, {})
checkRaises = true
s = ht("mail")
advance(0.4 * 40)
r = done(s)
check("mail: CheckInbox raises: logged as refused, noanswer as before", asks == 1
  and logged(("mail %d: the client can check the inbox: the call was refused"):format(s)) and r ~= nil
  and r.result == "noanswer")

-- The update came before the command: no read, no call.
open(false, { { items = 1, count = 1, id = 2592 } })
s = ht("mail")
advance(0.4 * 6)
check("mail: the update came before the command: no read, no call", reads == 0 and asks == 0 and calls[1] == "loot 1")

-- mail item and mail money wait the same way: one call each.
open(true, {})
s = ht("mail item 2589")
advance(0.4)
check("mail item: no update: CheckInbox called once", asks == 1)
open(true, {})
s = ht("mail money")
advance(0.4 * 40)
check("mail money: no update: CheckInbox called once over the whole wait", asks == 1 and reads == 1)

check("no addon error (check inbox 0.4.35, 0.4.38)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_checkinbox_test"))
chunk()
