-- The feature register's gate (docs/FEATURES.md). It has three jobs, and only these:
--   1. The inventory. Every HelloTrade verb, strip section, reader route and reader command has a row, and every
--      row names one that exists. Each is read from its declaration, whole or fail-closed: the verbs at run time
--      (the add-on loaded in tests/hellotrade_test.lua's test double, `VERBS` read from the slash handler's
--      upvalues); the sections from the format (three.rs); the routes and commands from their handler forms only,
--      where a handler line of another form fails.
--   2. The named tests run, as the runner runs them: a `tests/` file is in the command of an active `step` line of
--      tests/run_all.sh; a `reader/` file holds a `#[test]` line and its test target runs it.
--   3. The ids equal tests/features.lock, so that removing a row changes two files and the review sees it.
-- It does not prove that a capability works: the tests a row names do (a route's method, a handler's work, a
-- section's encoder), and they fail in CI.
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

-- A Rust source with its comments blanked (`//` to the line's end, `/* */` nested), strings and char literals kept,
-- line breaks kept: a handler or declaration commented out is not one.
local function rust(path)
    local s, out, i, n = must(path), {}, 1, 0
    n = #s
    while i <= n do
        local c, d = s:sub(i, i), s:sub(i, i + 1)
        if d == "//" then
            local j = s:find("\n", i, true) or n + 1
            i = j
        elseif d == "/*" then
            local depth, j = 1, i + 2
            while j <= n and depth > 0 do
                local e = s:sub(j, j + 1)
                if e == "/*" then depth, j = depth + 1, j + 2
                elseif e == "*/" then depth, j = depth - 1, j + 2
                else
                    if s:sub(j, j) == "\n" then out[#out + 1] = "\n" end
                    j = j + 1
                end
            end
            i = j
        elseif c == '"' or s:match('^r#*"', i) then
            local hashes = s:match('^r(#*)"', i)
            local j
            if hashes then
                j = select(2, s:find('"' .. hashes, i + #hashes + 2, true)) or n
            else
                j = i + 1
                while j <= n and s:sub(j, j) ~= '"' do j = j + (s:sub(j, j) == "\\" and 2 or 1) end
            end
            out[#out + 1] = s:sub(i, j)
            i = j + 1
        elseif c == "'" and (s:match("^'\\.-'", i) and s:sub(i + 1, i + 1) == "\\" or s:match("^'[^\\']'", i)) then
            local j = s:sub(i + 1, i + 1) == "\\" and s:find("'", i + 2, true) or i + 2
            out[#out + 1] = s:sub(i, j)
            i = j + 1
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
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

-- 1a. HelloTrade's verbs, at run time.
local verbs = {}
do
    local src = must("tests/hellotrade_test.lua")
    local cut = src:find("\n-- 0. The test double refuses what the client does not do.", 1, true)
    if not cut then fail("tests/hellotrade_test.lua: its first case is not where the gate expects it") else
        local probe = "\nreset()\nlocal fn = SlashCmdList.HELLOTRADE\nfor i = 1, 255 do\n"
            .. "  local name, v = debug.getupvalue(fn, i)\n  if not name then break end\n"
            .. "  if name == \"VERBS\" then FEATURES_GATE_VERBS = v end\nend\n"
        local chunk, err = loadstring(src:sub(1, cut) .. probe, "=hellotrade test double")
        local ok, why = pcall(chunk or error, err)
        if not ok then fail("the test double did not load the add-on: %s", tostring(why)) end
    end
    if type(FEATURES_GATE_VERBS) ~= "table" then fail("HelloTrade: no VERBS upvalue in the slash handler")
    else for v in pairs(FEATURES_GATE_VERBS) do verbs[v] = true end end
end
-- A T- row that is not one verb (the hover, the trade strip, the contract) starts without a backtick.
check("verb", verbs, "T-", function(r)
    if not r.feature:match("^`") then return nil end
    local v = r.feature:match("^`([a-z]+)")
    return v and { v } or {}
end)

-- 1b. The strip's sections: three.rs's section ids (all `pub const X: u8` but the version and the chunk limit).
local sections = {}
-- any value: a const the gate counts is one whatever its literal
for name in rust("reader/hellolink-format/src/three.rs"):gmatch("\npub const ([%a_][%w_]*)%s*:%s*u8%s*=[^;]*;") do
    if name ~= "VERSION" and name ~= "MAX_CHUNKS" then sections[(name:lower():gsub("_", ""))] = true end
end
check("section", sections, "S-", function(r) return { r.id:sub(3) } end)

-- 1c. The reader's routes. GET: the handler lines `if route == "/x" {`, `if path == "/x" {` and the last,
-- `if path != "/x" {`, at four spaces. POST: the allowlist on the `let order =` line. A four-space `if route`
-- or `if path` line of another form fails.
local routes = {}
local api = rust("reader/hellolink/src/api.rs")
for line in api:gmatch("[^\n]+") do
    if line:match("^    if route") or line:match("^    if path") then
        local p = line:match('^    if route == "(/[%w/_%-%.]*)" {$') or line:match('^    if path [!=]= "(/[%w/_%-%.]*)" {$')
        if p then routes["GET " .. p] = true else fail("api.rs: a route line the gate cannot read: %s", line) end
    end
end
local allow = api:match('\n    let order = method == "POST" && %[([^%]]*)%]%.contains%(&route%);')
if not allow then fail("api.rs: no POST allowlist the gate can read") else
    for p in allow:gmatch('"(/[%w/_%-%.]*)"') do routes["POST " .. p] = true end
end
-- A line that starts with a "/x" string is a match arm (bare, guarded or with `|`): arms serve the POST orders only,
-- so each of its paths must be in the allowlist, or the line is a form the gate cannot read.
for line in api:gmatch("[^\n]+") do
    if line:match('^%s*"/') then
        for p in line:gmatch('"(/[^"]*)"') do
            if not routes["POST " .. p] then fail("api.rs: a route arm the gate cannot read: %s", line) end
        end
    end
end
check("route", routes, "R-", function(r)
    local out = {}
    for m, p in r.feature:gmatch("`([A-Z]+) (/[%w/_%-%.]+)") do out[#out + 1] = m .. " " .. p end
    return out
end)

-- 1d. The reader's commands: `if cmd == "x" {` at four spaces, and the `"x" if ...` or `"x" =>` arms at eight. An
-- eight-space line that starts with a string and is neither fails. The usage line names no command without one.
local commands = {}
local main = rust("reader/hellolink/src/main.rs")
for line in main:gmatch("[^\n]+") do
    local c = line:match('^    if cmd == "([a-z][a-z%-]*)" {$')
    if c then commands[c] = true
    elseif line:match('^        "') then
        c = line:match('^        "([a-z][a-z%-]*)" if ') or line:match('^        "([a-z][a-z%-]*)" =>')
        if c then commands[c] = true else fail("main.rs: a command arm the gate cannot read: %s", line) end
    end
end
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

-- 2. The named tests run. run_all.sh: the command (the last quoted argument) of each active `step` line.
local commandsRun = {}
-- the groups CI runs (.github/workflows/ci.yml's matrix): a step of another group never runs there
local ciGroups = {}
local matrix = must(".github/workflows/ci.yml"):match("\n%s*group: %[([^%]]*)%]")
if not matrix then fail("ci.yml: no group matrix the gate can read") else
    for g in matrix:gmatch("[%w_-]+") do ciGroups[g] = true end
end
for line in (must("tests/run_all.sh"):gsub("\\\n%s*", " ")):gmatch("[^\n]+") do   -- a `\` line goes on
    if line:match("^step ") then
        local g, c = line:match('^step (%S+) "[^"]*"%s+"(.*)"%s*$')
        if not c then fail("run_all.sh: a step line the gate cannot read: %s", line)
        elseif ciGroups[g] then commandsRun[#commandsRun + 1] = c end
    end
end
local runCmds = " " .. table.concat(commandsRun, " \n ") .. " "
local cargoTest = runCmds:find("cargo test", 1, true) ~= nil   -- the reader tests run in CI at all
local plain = function(s) return (s:gsub("%p", "%%%0")) end
-- A reader test file runs when its crate discovers tests/*.rs itself (no `autotests = false`, no [[test]]) and,
-- for a file in a folder, that folder's main.rs declares it (`mod name;`, not commented out).
local function targetRuns(t)
    local root = t:match("^(reader/[^/]+)/src/lib%.rs$")   -- a crate root's unit tests, unless its [lib] says not
    if root then
        if (read(root .. "/Cargo.toml") or ""):match("\ntest%s*=%s*false") then return false, "its [lib] sets test = false" end
        return true
    end
    local crate, rest = t:match("^(reader/[^/]+)/tests/(.+)$")
    if not crate then return false, "neither a crate's src/lib.rs nor in its tests/ folder" end
    local toml = read(crate .. "/Cargo.toml") or ""
    if toml:match("autotests%s*=%s*false") or toml:match("%[%[test%]%]") then
        return false, crate .. "/Cargo.toml sets its own test targets"
    end
    if not rest:find("/", 1, true) then return true end
    local dir, name = rest:match("^([^/]+)/([%w_]+)%.rs$")
    if not dir then return false, "nested deeper than one folder" end
    if name == "main" then return true end
    local mainrs = crate .. "/tests/" .. dir .. "/main.rs"
    if not read(mainrs) then return false, mainrs .. " is missing" end
    local m = "\n" .. rust(mainrs)
    if m:match("\n%s*#!%[cfg") then return false, mainrs .. " is built only under a condition" end
    local lines, at = {}, nil
    for l in m:gmatch("[^\n]*") do
        lines[#lines + 1] = l
        if not at and l:match("^%s*mod%s+" .. name .. "%s*;") then at = #lines end
    end
    if not at then return false, mainrs .. " does not declare mod " .. name end
    local i = at - 1   -- every attribute line above it, not only the last
    while i >= 1 and (lines[i]:match("^%s*#%[") or lines[i]:match("^%s*$")) do
        if lines[i]:match("cfg") then return false, mainrs .. " declares mod " .. name .. " under a condition" end
        i = i - 1
    end
    return true
end
local kinds = { ht = true, strip = true, state = true, route = true, sv = true, ivm = true, manual = true }
local untested = {}
for _, r in ipairs(rows) do
    if r.offline == "-" then
        untested[#untested + 1] = r.id
    else
        for t in r.offline:gmatch("%S+") do
            local s = read(t)
            if not s then fail("%s: no file %s", r.id, t)
            elseif t:match("^tests/") then
                if not runCmds:match("[%s'\"]" .. plain(t) .. "[%s'\"]") then
                    fail("%s: %s is in no step's command in tests/run_all.sh", r.id, t)
                end
            elseif t:match("^reader/") then
                local runs, why = targetRuns(t)
                if not cargoTest then runs, why = false, "no step of a CI group runs cargo test" end
                if not ("\n" .. rust(t)):match("\n%s*#%[test%]") then fail("%s: %s holds no #[test] line", r.id, t)
                elseif not runs then fail("%s: %s does not run: %s", r.id, t, why) end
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
