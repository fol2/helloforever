-- HelloTrade 0.4.34: `mail item ITEM` finds a mail by the header's first-item link; a header with no link at all (as a
-- purchase's was live on 5 Dec 2026) by any attachment's id (`GetInboxItem`). An attachment read that raises or gives a
-- secret value is unreadable, never an error of the command. The mail it takes and the mails it passes are logged with
-- the ids read (the passes in one line a tick); the inbox count's log line gives the client's total too; "auction
-- channel ready" is logged only when something waited on the channel (live on 6 Dec 2026 it filled 270 of the 500 log
-- lines). On tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_mailitem_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function open(mails)   -- a fresh install; the mailbox opens; the client has sent the inbox
  reset()
  inboxSilent = false
  inbox = mails
  fire("MAIL_SHOW")
  fire("MAIL_INBOX_UPDATE")
end
local function done(s)   -- the command's final result (not "pending"), or nil
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "result" and m.seq == s and m.result ~= "pending" then return m end
  end
end
local function logged(text) return table.concat(HelloTradeDB.log, "\n"):find(text, 1, true) ~= nil end
local function loots()
  local l = {}
  for _, c in ipairs(calls) do if c:match("^loot ") then l[#l + 1] = c end end
  return table.concat(l, ",")
end
local s, r

-- A purchase's mail whose header gives no first-item link: found by its attachment's id, taken, and logged.
open({ { items = 1, count = 29, id = 3662, noLink = true } })
s = ht("mail item 3662")
advance(0.4 * 8)
r = done(s)
check("mail item: a mail with no header link, its attachment that item: taken", loots() == "loot 1"
  and r ~= nil and r.result == "ok" and r.taken == 1)
check("... the take logged with what was read", logged(("mail %d: mail 1 has item 3662 (link none, attachment 3662)"):format(s)))

-- No link, the item in a later attachment slot: taken.
open({ { items = 2, count = 4, noLink = true, attachments = { [1] = 2589, [3] = 10562 } } })
s = ht("mail item 10562")
advance(0.4 * 8)
check("mail item: no link, the item in attachment slot 3: taken", loots() == "loot 1"
  and logged(("mail %d: mail 1 has item 10562 (link none, attachment 2589)"):format(s)))

-- Mails of other items, with a link and without, are passed, in one line for the tick with the ids read; the one of
-- that item is taken. The inbox's count line gives the client's total (two more than it shows).
open({ { items = 1, count = 7, id = 1645 }, { items = 1, count = 20, id = 10562, noLink = true },
  { items = 1, count = 33, id = 3486, noLink = true }, hidden = 2 })
s = ht("mail item 10562")
advance(0.4 * 10)
r = done(s)
check("mail item: of three mails, only the one with that item (no link) is taken", loots() == "loot 2"
  and r ~= nil and r.result == "ok" and r.taken == 1)
check("... the passes of a tick in one line, with what was read",
  logged(("mail %d: passes 1 mail(s): 3 (link none, attachment 3486)"):format(s))
  and logged(("mail %d: passes 1 mail(s): 1 (link 1645, attachment 1645)"):format(s)))
check("... the count line gives the total", logged(("mail %d: counts the inbox: 3 mails"):format(s))
  and logged("after the command; the client holds 5 in all"))

-- A header link decides alone: an item link of another item, or a link of another kind, is never overruled by an
-- attachment.
open({ { items = 1, count = 5, id = 2589, attach = 3662 },
  { items = 2, count = 1, link = "|Hbattlepet:39:1:3:152:13:10:0|h", attachments = { [2] = 3662 } } })
s = ht("mail item 3662")
advance(0.4 * 8)
check("mail item: a header link of another item or kind: passed, though an attachment is that item", loots() == ""
  and logged(("mail %d: passes 2 mail(s): 2 (link other, attachment 3662), 1 (link 2589, attachment 3662)"):format(s)))

-- A mail with no item and no link: passed, logged with none.
open({ { money = 500 } })
s = ht("mail item 3662")
advance(0.4 * 8)
check("mail item: a mail with money only: passed, its ids none", loots() == ""
  and logged(("mail %d: passes 1 mail(s): 1 (link none, attachment none)"):format(s)))

-- An attachment read that raises: that mail is passed as unreadable, the command goes on and takes the right one.
open({ { items = 1, count = 1, id = 3662 }, { items = 1, count = 1, id = 2589, attachRaises = true },
  { items = 1, count = 1, noLink = true, attachRaises = true } })
s = ht("mail item 3662")
advance(0.4 * 10)
r = done(s)
check("mail item: attachment reads that raise: passed as unreadable, the command ends ok with the right take",
  loots() == "loot 1" and r ~= nil and r.result == "ok" and r.taken == 1
  and logged(("mail %d: passes 2 mail(s): 3 (link none, attachment unreadable), 2 (link 2589, attachment unreadable)"):format(s)))
check("... and the next command is not busy", res(ht("mail item 3662")) ~= "busy")

-- Plain `mail` and `mail money` log no passes and read no attachment for a match.
open({ { items = 1, count = 1, id = 2589 }, { money = 300 } })
s = ht("mail money")
advance(0.4 * 8)
check("mail money: no pass lines", not logged(("mail %d: passes"):format(s)))

-- The channel's ready event: logged only when something waited on it.
reset()
fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
check("channel ready with nothing waiting: no log line", not logged("auction channel ready"))
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
check("channel ready after a queued message: logged", logged("auction channel ready"))

check("no addon error (mail item 0.4.34)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mailitem_test"))
chunk()
