-- HelloTrade 0.4.23: the `mail` command counts the inbox only once the client has sent it since the mailbox opened
-- (MAIL_INBOX_UPDATE), at most MAIL_SETTLE (5 s) after the command (section 6, `mail`; 414 section 15.18), on
-- tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_inbox_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function open(silent, mails)   -- a fresh install; the mailbox opens; the client has or has not sent the inbox
  reset()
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
local function times(text)   -- how many log lines hold the text
  local n = 0
  for _, l in ipairs(HelloTradeDB.log) do if l:find(text, 1, true) then n = n + 1 end end
  return n
end
local s, r

-- Live on 5 Dec 2026 a `mail` ended ok 0.63 s after it was sent, with no mail taken; a sale mail came later. The inbox
-- shows no mail until the client sends it: the command waits for that.
open(true, {})
s = ht("mail")
advance(0.4)
-- 0.4.24: the log shows the wait at the first tick, once, with what the inbox showed then (L32 reads it).
check("mail: the wait line at the first tick, with the inbox's count then",
  times(("mail %d: waits for an inbox update (the inbox shows 0)"):format(s)) == 1)
advance(0.4)
check("mail: before the client sends the inbox, an empty inbox does not end the command", done(s) == nil and #calls == 0)
inbox = { { items = 1, count = 2, id = 2589 } }
fire("MAIL_INBOX_UPDATE")
advance(0.4)
check("... once it is sent, the mail in it is taken", calls[1] == "loot 1")
advance(0.4 * 2)
r = done(s)
check("... then ok, one taken", r ~= nil and r.result == "ok" and r.taken == 1)
check("... the wait line only once", times("waits for an inbox update") == 1)
check("... the count at the tick after the update, with its time from the command",
  logged(("mail %d: counts the inbox: 1 mails, 1.2 s after the command"):format(s)))

-- The client never sends it: the command goes on with what the inbox shows at the first tick 5 s or more after the
-- command (5.2 s), with a log line.
open(true, { { items = 1, count = 1, id = 2592 } })
s = ht("mail")
advance(0.4 * 12)
check("mail: no inbox update: no take at 4.8 s", #calls == 0 and done(s) == nil)
advance(0.4)
check("... the take at 5.2 s, the first tick 5 s after the command", calls[1] == "loot 1")
check("... the log says it went on without an inbox update", logged("no inbox update since the mailbox opened"))
check("... the wait line before it shows 1 mail; the count after it", times(("mail %d: waits for an inbox update (the inbox shows 1)"):format(s)) == 1
  and logged(("mail %d: counts the inbox: 1 mails, 5.2 s after the command"):format(s)))

-- The client sent it before the command (the usual case): no wait.
open(false, { { items = 1, count = 1, id = 2589 } })
s = ht("mail")
advance(0.4)
check("mail: the inbox already sent: the take at the first tick", calls[1] == "loot 1")
check("... no wait line; the count logged", times("waits for an inbox update") == 0
  and logged(("mail %d: counts the inbox: 1 mails, 0.4 s after the command"):format(s)))

-- A mailbox that opens again needs a new update: the one of the earlier visit does not count.
open(false, {})
fire("MAIL_CLOSED")
inboxSilent = true
fire("MAIL_SHOW")
s = ht("mail")
advance(0.4 * 2)
check("mail: an update of an earlier visit does not count", done(s) == nil)

-- 0.4.27: live on 5 Dec 2026 (14:20, 14:51) a `mail` sent soon after a mailbox opened after a long idle ended ok at
-- 5.5 s with nothing taken; the inbox held mails. No update and an empty inbox at 5 s: it waits on, up to 15 s after
-- the command, then `noanswer` (taken 0) with a log line, so the app can try again.
open(true, {})
s = ht("mail")
advance(0.4 * 13)
check("mail: no update and an empty inbox at 5.2 s: no end yet", done(s) == nil
  and not logged("no inbox update since the mailbox opened"))
advance(0.4 * 24)
check("... nor at 14.8 s", done(s) == nil)
advance(0.4)
r = done(s)
check("... noanswer at 15.2 s, the first tick 15 s after the command, nothing taken",
  r ~= nil and r.result == "noanswer" and #calls == 0)
check("... the log says why", logged(("mail %d: no inbox update in 15 s and the inbox shows 0: noanswer"):format(s)))
local nd   -- the app tells this `noanswer` from a pending call's (MAIL_PENDING) by its `not done`: verb 10, why 35
for _, m in ipairs(HelloTrade.messages) do if m.kind == "not done" and m.seq == s then nd = m end end
check("... a `not done` before it: verb 10 `mail`, id 0, why 35, error 0", nd ~= nil and nd.verb == 10 and nd.id == 0
  and nd.why == 35 and nd.error == 0)
local ndAt, rAt   -- #578's review: the `not done` comes before the result, and the result says nothing was taken
for i, m in ipairs(HelloTrade.messages) do
  if m.seq == s and m.kind == "not done" then ndAt = i end
  if m.seq == s and m.kind == "result" and m.result == "noanswer" then rAt = i end
end
check("... the `not done` before the `noanswer`; taken 0", ndAt ~= nil and rAt ~= nil and ndAt < rAt and r.taken == 0)

-- The update comes between 5 and 15 s: the command counts and takes as usual.
open(true, {})
s = ht("mail")
advance(0.4 * 20)
inbox = { { items = 1, count = 1, id = 2589 } }
fire("MAIL_INBOX_UPDATE")
advance(0.4)
check("mail: an update at 8 s: the take at the next tick", calls[1] == "loot 1"
  and logged(("mail %d: counts the inbox: 1 mails, 8.4 s after the command"):format(s)))
advance(0.4 * 2)
r = done(s)
check("... then ok, one taken", r ~= nil and r.result == "ok" and r.taken == 1)

check("no addon error (inbox 0.4.23)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_inbox_test"))
chunk()
