-- HelloTrade, #483 (review of #484): AUCTION_CANCELED never changes a request that is not an unpost, even when it
-- comes after that request's 10 s and before its timer runs. Uses the test double of tests/hellotrade_test.lua
-- (its set-up part, up to its first case) so the two never drift apart.
-- Run: lua5.1 tests/hellotrade_cancel_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
reset()
fire("AUCTION_HOUSE_SHOW")
local s = ht("owned")
now = now + 10.5   -- its 10 s ran out; its timer has not run yet
fire("AUCTION_CANCELED", 0)
check("#483: AUCTION_CANCELED after an owned request's 10 s, before its timer: raw",
  msg("event") ~= nil and msg("event").event == "AUCTION_CANCELED" and msg("event").a1 == 0)
check("#483: ... and the owned request is not ended by it", res(s) == "pending" and S().inflight == "owned")
advance(0)
check("#483: the timer then ends the owned request as before", res(s) ~= "pending" and S().inflight == nil)
check("no addon error", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_cancel_test"))
chunk()
