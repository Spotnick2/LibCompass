-- harness.lua: the library loader and helpers. dofile it after wow_stubs.lua.
-- Run from the repo root so the relative paths resolve. The assertions (check,
-- eq, done) are WowTestKit's.
--
-- LIBCOMPASS_MUTANT (tests/mutate.lua): a path whose content replaces
-- LibCompass.lua, so the suite can be run against a deliberately broken copy.

-- `n` rendered frames of `dt` seconds each (the kit's WoW.tick is one).
function ticks(dt, n)
    for _ = 1, n or 1 do WoW.tick(dt) end
end

function readFile(path)
    local f = assert(io.open(path, "rb"), "cannot open " .. path)
    local s = f:read("*a")
    f:close()
    return s
end

-- The Lua files LibCompass-1.0.xml loads, in order. Read from the XML itself,
-- so the tests load exactly what the client loads.
function xmlScripts(xmlPath)
    local xml = readFile(xmlPath or "LibCompass-1.0.xml"):gsub("<!%-%-.-%-%->", "")   -- listed in a comment is not loaded
    local files = {}
    for file in xml:gmatch('<Script%s+file="([^"]+)"') do files[#files + 1] = (file:gsub("\\", "/")) end
    return files
end

-- LF, whatever the checkout has: a Windows clone with core.autocrlf gets
-- CRLF, and synthetic()'s substitutions are written with "\n".
local function readSource(path)
    return (readFile(path):gsub("\r\n", "\n"))
end
lfSource = readSource

local function source(file)
    local mutant = os.getenv("LIBCOMPASS_MUTANT")
    if mutant and mutant ~= "" and file == "LibCompass.lua" then file = mutant end
    return readSource(file)
end

-- One copy of the library: { { name, src } }, every file the XML lists.
-- `edit(file, src)` may rewrite a file's source (synthetic copies).
function copyOf(edit)
    local copy = {}
    for _, file in ipairs(xmlScripts()) do
        local src = source(file)
        if edit then src = edit(file, src) end
        copy[#copy + 1] = { name = file, src = src }
    end
    return copy
end

-- Every release, frozen whole when its tag is pushed as tests/fixtures/LibCompass-rN/ (its XML
-- and every file that XML loads, `git show rN:<file>`): append N here.
RELEASES = { 1, 2 }

-- A released copy, as a host that shipped it loads it: its own XML's files, from its fixture.
function releasedCopy(r)
    local dir = "tests/fixtures/LibCompass-r" .. r .. "/"
    local copy = {}
    for _, file in ipairs(xmlScripts(dir .. "LibCompass-1.0.xml")) do
        copy[#copy + 1] = { name = "r" .. r .. "/" .. file, file = file, src = readSource(dir .. file) }
    end
    assert(#copy > 0, "release r" .. r .. "'s XML loads no script")
    return copy
end

-- Load a copy the way the client loads an embedded library: every file the
-- XML lists, in order, each called with (host addon name, namespace).
function loadCopy(copy, host)
    local ns = {}
    for _, file in ipairs(copy) do
        local chunk = assert(loadstring(file.src, "=" .. file.name .. " (" .. tostring(host) .. ")"))
        chunk(host, ns)
    end
    return LibStub("LibCompass-1.0")
end

-- A fresh client with this checkout embedded in `host`.
function freshLibrary(host)
    WoW.reset()
    WoW.resetLibStub()
    return loadCopy(copyOf(), host or "NodeRadar")
end

-- This checkout with a different MINOR and, optionally, `extra` Lua run just
-- before the completion marker (it sees the file's locals: lib, I, ...).
-- `replace` is a list of { from, to } plain-text substitutions, each of which
-- must match exactly once.
local MINOR_LINE = 'local MAJOR, MINOR = "LibCompass%-1%.0", (%d+)'
function currentMinor()
    return tonumber(readFile("LibCompass.lua"):match(MINOR_LINE))
end
function synthetic(minor, extra, replace)
    return copyOf(function(file, src)
        if file ~= "LibCompass.lua" then return src end
        local n
        src, n = src:gsub(MINOR_LINE, 'local MAJOR, MINOR = "LibCompass-1.0", ' .. minor)
        assert(n == 1, "synthetic: MINOR line not found")
        for _, r in ipairs(replace or {}) do
            local i, j = src:find(r[1], 1, true)
            assert(i and not src:find(r[1], j + 1, true), "synthetic: must match once: " .. r[1])
            src = src:sub(1, i - 1) .. r[2] .. src:sub(j + 1)
        end
        if extra then
            local i = src:find("\nlib.ready = MINOR%s*$")
            assert(i, "synthetic: the completion marker is not the last line")
            src = src:sub(1, i) .. extra .. "\n" .. src:sub(i + 1)
        end
        return src
    end)
end

--------------------------------------------------------------------------------
-- The compass's world
--------------------------------------------------------------------------------

-- A target `dn` yards north and `de` yards east of the player now.
function targetAt(dn, de, extra)
    local t = { icon = 134412, north = WoW.pos[1] + dn, west = WoW.pos[2] - de }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

-- The player moves `dn` yards north and `de` east.
function walk(dn, de)
    WoW.pos[1], WoW.pos[2] = WoW.pos[1] + dn, WoW.pos[2] - (de or 0)
end

function near(a, b, tol) return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (tol or 1e-6) end

-- The number of calls in a widget's log, and the calls since a count.
function logSize(w) return #w._log end
function callsSince(w, from)
    local t = {}
    for i = from + 1, #w._log do t[#t + 1] = w._log[i][1] end
    return t
end

-- Every widget an instance built (the root's subtree: frames, regions, masks).
function subtree(root)
    local list = {}
    local function walk_(w)
        list[#list + 1] = w
        for _, r in ipairs(w._regions or {}) do list[#list + 1] = r end
        for _, m in ipairs(w._maskTextures or {}) do list[#list + 1] = m end
        for _, c in ipairs(w._children or {}) do walk_(c) end
    end
    walk_(root)
    return list
end
