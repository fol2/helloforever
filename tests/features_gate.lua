-- The feature register's gate (docs/FEATURES.md): a capability cannot leave the register, or the code, without a
-- red CI step. It checks that
--   every HelloTrade verb, strip section, reader route and reader command in the code has a row, and every row
--   names one that exists;
--   every offline test a row names exists and runs (a `tests/` file is a step of tests/run_all.sh, a `reader/`
--   file holds a `#[test]`);
--   every live check is of a known kind;
--   the row ids equal tests/features.lock, so that removing a row changes two files and the review sees it.
-- Run: lua5.1 tests/features_gate.lua (from the repository root).
local fails = 0
local function fail(fmt, ...)
    fails = fails + 1
    io.write("FAIL ", string.format(fmt, ...), "\n")
end
local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end
local function must(path)
    local s = read(path)
    if not s then
        io.write("FAIL cannot read ", path, "\n")
        os.exit(1)
    end
    return s
end

-- The rows: `| id | part | feature | offline | live |`, a `\|` inside a cell kept as `|`.
local rows, byId, ids = {}, {}, {}
for line in must("docs/FEATURES.md"):gmatch("[^\n]+") do
    if line:match("^| [A-Z]%-") then
        local cells = {}
        for c in (line:gsub("\\|", "\1") .. ""):gmatch("|([^|]*)") do
            cells[#cells + 1] = (c:gsub("\1", "|"):match("^%s*(.-)%s*$"))
        end
        local r = { id = cells[1], part = cells[2], feature = cells[3], offline = cells[4], live = cells[5] }
        if #cells ~= 6 or r.live == "" then
            fail("%s: a row has five cells", r.id or line)
        elseif byId[r.id] then
            fail("%s: two rows", r.id)
        else
            rows[#rows + 1], byId[r.id] = r, r
            ids[#ids + 1] = r.id
        end
    end
end
if #rows == 0 then fail("docs/FEATURES.md: no rows") end

-- The ids against the lock.
local lock = {}
for id in must("tests/features.lock"):gmatch("[^\n]+") do
    if lock[id] then fail("tests/features.lock: %s twice", id) end
    lock[id] = true
    if not byId[id] then fail("%s: in tests/features.lock but has no row (a removal needs the owner's word, REVIEW.md)", id) end
end
for _, id in ipairs(ids) do
    if not lock[id] then fail("%s: a row not in tests/features.lock", id) end
end

-- What the code has, and what the rows name. `named` maps a code name to the rows that name it.
local function check(what, have, prefix, nameOf)
    local named = {}
    for _, r in ipairs(rows) do
        if r.id:sub(1, #prefix) == prefix then
            local names = nameOf(r) -- nil: a row of this part that is not one code name
            if names and #names == 0 then fail("%s: names no %s", r.id, what) end
            for _, n in ipairs(names or {}) do
                if not have[n] then fail("%s: %s %s is not in the code", r.id, what, n) end
                named[n] = true
            end
        end
    end
    for n in pairs(have) do
        if not named[n] then fail("%s %s has no row in docs/FEATURES.md", what, n) end
    end
end

-- HelloTrade's verbs: the keys of `local VERBS = {` at four spaces, to its closing `}`.
local verbs = {}
local ht = must("HelloTrade/HelloTrade.lua")
local body = ht:match("\nlocal VERBS = {\n(.-)\n}\n")
if not body then fail("HelloTrade.lua: no VERBS table") else
    -- every entry at four spaces must be `name = function`: one the gate cannot read fails, so none hides
    for line in ("\n" .. body):gmatch("\n(    [^ ][^\n]*)") do
        local v = line:match("^    ([a-z]+) = function")
        if v then verbs[v] = true
        elseif not line:match("^    end,?$") and not line:match("^    %-%-") then
            fail("HelloTrade.lua: a VERBS entry the gate cannot read: %s", line)
        end
    end
end
if ht:match("VERBS%s*%.%s*[%a_]+%s*=[^=]") or ht:match("VERBS%s*%[[^%]]*%]%s*=[^=]") or ht:match("rawset%s*%(%s*VERBS") then
    fail("HelloTrade.lua: a verb set outside the VERBS table; declare it in the table")
end
-- A T- row that is not one verb (the hover, the trade strip, the contract) starts without a backtick.
check("verb", verbs, "T-", function(r)
    if not r.feature:match("^`") then return nil end
    local v = r.feature:match("^`([a-z]+)")
    return v and { v } or {}
end)

-- The strip's sections: three.rs's section ids (all `pub const X: u8` but the version and the chunk limit).
local sections = {}
for name in must("reader/hellolink-format/src/three.rs"):gmatch("\npub const ([A-Z_]+): u8 = %d+;") do
    if name ~= "VERSION" and name ~= "MAX_CHUNKS" then sections[(name:lower():gsub("_", ""))] = true end
end
check("section", sections, "S-", function(r) return { r.id:sub(3) } end)

-- The reader's routes: every "/path" string in api.rs outside comments. This is the inventory only (a route kept
-- as a string but no longer served passes here); what each route does is proved by tests/processes/api.rs.
local routes = {}
for line in must("reader/hellolink/src/api.rs"):gmatch("[^\n]+") do
    if not line:match("^%s*//") then
        for p in line:gmatch('"(/[%w][%w/_%-%.]*)"') do routes[p] = true end
    end
end
check("route", routes, "R-", function(r)
    local out = {}
    for p in r.feature:gmatch("`[A-Z]+ (/[a-z/]+)") do out[#out + 1] = p end
    return out
end)

-- The reader's commands: those main.rs dispatches (`cmd == "x"`, and `"x" if` arms at eight spaces), and those its
-- usage line names; a usage name with no dispatch fails.
local commands = {}
local main = must("reader/hellolink/src/main.rs")
for c in main:gmatch('cmd == "([a-z][a-z%-]*)"') do commands[c] = true end
for c in main:gmatch('\n        "([a-z][a-z%-]*)" if ') do commands[c] = true end
local usage = main:match('"usage: hellolink ([a-z|%-]+) %.%.%.')
if not usage then fail("main.rs: no usage line") else
    for c in usage:gmatch("[a-z%-]+") do
        if not commands[c] then fail("main.rs: the usage line names %s, which nothing dispatches", c) end
    end
end
check("command", commands, "C-", function(r)
    local c = r.feature:match("^`hellolink ([a-z%-]+)")
    return c and { c } or {}
end)

-- The offline tests, and the live checks' kinds.
-- run_all.sh's steps: its lines that start with `step` (a step commented out is not one).
local steps = {}
for line in must("tests/run_all.sh"):gmatch("[^\n]+") do
    if line:match("^step ") then steps[#steps + 1] = line end
end
local runAll = table.concat(steps, "\n") .. "\n"
local kinds = { ht = true, strip = true, state = true, route = true, sv = true, ivm = true, manual = true }
local plain = function(s) return (s:gsub("%p", "%%%0")) end
local untested = {}
for _, r in ipairs(rows) do
    if r.offline == "-" then
        untested[#untested + 1] = r.id
    else
        for t in r.offline:gmatch("%S+") do
            local s = read(t)
            if not s then fail("%s: no file %s", r.id, t)
            elseif t:match("^tests/") then
                if not runAll:match("[ '/]" .. plain(t:sub(7)) .. "[ '\"]") then fail("%s: %s is not a step of tests/run_all.sh", r.id, t) end
            elseif t:match("^reader/") then
                if not ("\n" .. s):match("\n%s*#%[test%]") then fail("%s: %s holds no #[test] line", r.id, t) end
            else fail("%s: %s is neither under tests/ nor reader/", r.id, t) end
        end
    end
    local kind, arg = r.live:match("^([a-z]+):?(.*)$")
    if not kind or not kinds[kind] then fail("%s: live check %q is of no known kind", r.id, r.live)
    elseif kind == "ht" and not verbs[arg] then fail("%s: live check %s names no verb", r.id, r.live)
    elseif (kind == "state" or kind == "route" or kind == "sv" or kind == "manual") and arg == "" then
        fail("%s: live check %s needs an argument", r.id, r.live)
    end
end

io.write(string.format("%d rows; %d with no offline test: %s\n", #rows, #untested, table.concat(untested, " ")))
if fails > 0 then
    io.write(fails, " failed\n")
    os.exit(1)
end
io.write("the feature register is whole\n")
