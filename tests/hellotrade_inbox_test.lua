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

check("no addon error (inbox 0.4.23)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_inbox_test"))
chunk()
