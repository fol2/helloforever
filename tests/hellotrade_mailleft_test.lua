-- HelloTrade 0.4.44: the `mail left` message (414 section 15.21): one a command, none after a close, its bytes on the
-- strip (review of #751), on tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_mailleft_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function start(mails, line)   -- a fresh install, the mailbox open with these mails, and a `mail` line
  reset()
  fire("MAIL_SHOW")
  inbox = mails
  return ht(line or "mail")
end
local function gear(id) return { items = 1, count = 1, id = id, invoice = true } end
local function howMany(kind, seq)
  local n = 0
  for _, m in ipairs(HelloTrade.messages) do if m.kind == kind and m.seq == seq then n = n + 1 end end
  return n
end
local s

-- Room for one; the two mails below it are left for room: exactly one `mail left`.
s = start({ gear(100), gear(101), gear(102) })
free = 1
advance(0.4)
free = 0
advance(0.4 * 4)
check("mail: two mails left for room: ok and exactly one `mail left`", res(s) == "ok" and howMany("mail left", s) == 1)

-- A close ends the command `closed`: the inbox then shows nothing to tell, so no `mail left`.
s = start({ gear(100), gear(101), gear(102) })
free = 0
advance(0.4)
fire("MAIL_CLOSED")
advance(0.4 * 2)
check("mail: a close with mails left for room: closed, no `mail left`", res(s) == "closed"
  and howMany("mail left", s) == 0)

-- 0.4.47: the inbox's total beside the mails shown, at the end of a take and of a list.
local mails = { gear(100), gear(101) }
mails.hidden = 48
s = start(mails, "mail list")
advance(0.4)
local ml = msg("mail left", s) or {}
check("mail list: `mail left` says 2 shown and 50 in all", ml.left == 2 and ml.total == 50)
s = start({ gear(100), gear(101) }, "mail first 1")
advance(0.4 * 20)
ml = msg("mail left", s) or {}
check("mail first 1: with none out of view the total is the count shown", ml.left == 1 and ml.total == 1)

-- On the strip: number (2 bytes, big-endian), kind 22, the body's length, then seq, left, why, free, pieces and
-- (0.4.47, after the others) total as varints.
local bytes = HelloTrade.strip.message({ n = 7, kind = "mail left", seq = 300, left = 2, why = 1, free = 0, pieces = 9,
  total = 50 })
check("`mail left` on the strip: 0 7, kind 22, 7 body bytes: seq 300 (172 2), 2, 1, 0, 9, 50",
  bytes == string.char(0, 7, 22, 7, 172, 2, 2, 1, 0, 9, 50), bytes and table.concat({ bytes:byte(1, -1) }, " "))

check("no addon error (mail left 0.4.44)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mailleft_test"))
chunk()
