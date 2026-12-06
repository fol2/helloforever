-- HelloTrade 0.4.34: `mail item ITEM` finds a mail by the header's first-item link, else (a header with no link, as a
-- purchase's was live on 5 Dec 2026) by its attachments' ids (`GetInboxItem`); each mail it passes is logged with the
-- ids it read; the inbox count's log line gives the client's total too; "auction channel ready" is logged only when
-- something waited on the channel (live on 6 Dec 2026 it filled 270 of the 500 log lines). On
-- tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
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

-- A purchase's mail whose header gives no first-item link: found by its attachment's id, and taken.
open({ { items = 1, count = 29, id = 3662, noLink = true } })
s = ht("mail item 3662")
advance(0.4 * 8)
r = done(s)
check("mail item: a mail with no header link, its attachment that item: taken", loots() == "loot 1"
  and r ~= nil and r.result == "ok" and r.taken == 1)

-- Mails of other items, with a link and without, are passed and logged with the ids read; the one of that item is
-- taken. The inbox's count line gives the client's total.
open({ { items = 1, count = 7, id = 1645 }, { items = 1, count = 20, id = 10562, noLink = true },
  { items = 1, count = 33, id = 3486, noLink = true, attach = 3486 } })
s = ht("mail item 10562")
advance(0.4 * 10)
r = done(s)
check("mail item: of three mails, only the one with that item (no link) is taken", loots() == "loot 2"
  and r ~= nil and r.result == "ok" and r.taken == 1)
check("... the passed mails logged with what was read: a link's id, and an attachment's id",
  logged(("mail %d: passes mail 3 (link none, attachment 3486)"):format(s))
  and logged(("mail %d: passes mail 1 (link 1645, attachment 1645)"):format(s)))
check("... the count line gives the total", logged(("mail %d: counts the inbox: 3 mails"):format(s))
  and logged("after the command; the client holds 3 in all"))

-- A header link that names another item is not overruled by an attachment: the header comes first.
open({ { items = 1, count = 5, id = 2589, attach = 3662 } })
s = ht("mail item 3662")
advance(0.4 * 8)
check("mail item: a header link of another item: passed, though the attachment is that item", loots() == ""
  and logged(("mail %d: passes mail 1 (link 2589, attachment 3662)"):format(s)))

-- A mail with no item and no link: passed, logged with none.
open({ { money = 500 } })
s = ht("mail item 3662")
advance(0.4 * 8)
check("mail item: a mail with money only: passed, its ids none", loots() == ""
  and logged(("mail %d: passes mail 1 (link none, attachment none)"):format(s)))

-- Plain `mail` and `mail money` log no passes (only `mail item` reads the ids).
open({ { items = 1, count = 1, id = 2589 }, { money = 300 } })
s = ht("mail money")
advance(0.4 * 8)
check("mail money: no pass lines", not logged(("mail %d: passes mail"):format(s)))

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
