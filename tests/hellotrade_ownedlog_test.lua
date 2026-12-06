-- HelloTrade 0.4.31: each OWNED_AUCTIONS_UPDATED goes to the log with its times since the last `owned` call, the last
-- `post` call and the last throttled message response (414 section 14.3; plan/06 L42), on tests/hellotrade_test.lua's
-- test double (its set-up part, up to its first case). Facts only: the update names no request, so the log's reader
-- times it; `owned` still ends at its 10 s.
-- Run: lua5.1 tests/hellotrade_ownedlog_test.lua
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
reset()
fire("AUCTION_HOUSE_SHOW")

-- An update before any owned, post or response: the line says none.
fire("OWNED_AUCTIONS_UPDATED")
local l = lines("owned update:")
check("an update with nothing before it: a log line, none named", #l == 1
  and l[1]:find("owned update: owned none, post none, response none", 1, true) ~= nil)

-- `owned`, its throttled response 0.3 s later, an update 0.1 s after that: the line gives each time.
local s = ht("owned")
advance(0.3)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
advance(0.1)
fire("OWNED_AUCTIONS_UPDATED")
l = lines("owned update:")
check("an update after owned and its response: owned seq and +0.400 s, response +0.100 s", #l == 2
  and l[2]:find(("owned update: owned %d +0.400 s, post none, response +0.100 s"):format(s), 1, true) ~= nil)
check("... owned still pending: it ends at its 10 s", res(s) == "pending")
advance(10)
check("... then ok", res(s) == "ok")

-- A `post`, then an update 0.5 s after its call: the line names the post and its time.
bags[0] = { [2] = item(2589, 20) }
local p = ht("post 2589 2 1500 3")
advance(0.5)
fire("OWNED_AUCTIONS_UPDATED")
l = lines("owned update:")
check("an update after a post: post seq and +0.500 s", #l == 3
  and l[3]:find(("post %d +0.500 s"):format(p), 1, true) ~= nil)

check("no addon error (owned log 0.4.31)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_ownedlog_test"))
chunk()
