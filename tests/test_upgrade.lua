-- What happens when several addons embed the library: the newest copy loaded
-- wins, and it may not be yours (EMBEDDED-LIBRARIES.md, sections 5 and 8).
--
-- r1 has no released predecessor, so the newer copy here is SYNTHETIC: this
-- checkout with MINOR + 1, a new option (with its default and type), a new
-- method, a changed default, and every lib.impl function wrapped to count its
-- calls. Loaded over a visible ring with a drag in progress and a hidden one
-- with its target kept, it must make no widget call (no repaint, no rebuild,
-- no event registered again), keep every shared table, fill only what's
-- missing, and afterwards every old closure (the instance methods, each
-- script, the shared input frame's OnEvent, the test seams) must run the
-- newer code exactly once per call. An equal or older copy loading second is
-- a no-op; a copy that throws mid-load makes New fail loudly.
-- Each released copy is frozen whole in tests/fixtures/LibCompass-rN/ (RELEASES
-- in the harness) and loaded with the current one in both orders; the release
-- with this MINOR must be these files byte for byte (the last section).
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

local MAJOR = "LibCompass-1.0"
local N = currentMinor()
check(N ~= nil, "LibCompass.lua declares its MINOR")
local function activeMinor() return select(2, LibStub:GetLibrary(MAJOR)) end

local NEWER = synthetic(N + 1, [[
LIBCOMPASS_MARK = {}
function lib.impl.Probe(inst) return "probe:" .. tostring(inst.opts.probeOpt) end
for name, f in pairs(lib.impl) do
    lib.impl[name] = function(...)
        LIBCOMPASS_MARK[name] = (LIBCOMPASS_MARK[name] or 0) + 1
        return f(...)
    end
end]], {
    { "    near = 15,                                -- yards\n})",
      "    near = 15,                                -- yards\n    probeOpt = 7,\n})" },
    { "    home = { 0, -160 },                       -- under the character",
      "    home = { 0, -170 },                       -- under the character" },
    { 'tooltip = "function", report = "function",', 'tooltip = "function", report = "function", probeOpt = "number",' },
    { '"SetLocked", "ResetPosition" })', '"SetLocked", "ResetPosition", "Probe" })' },
})
local function mark(name) return (rawget(_G, "LIBCOMPASS_MARK") or {})[name] or 0 end

-- Every widget's call log size: an upgrade must add none.
local function allWidgets()
    local t = { UIParent, GameTooltip }
    for _, w in ipairs(WoW.widgets) do t[#t + 1] = w end
    return t
end
local function logSizes(widgets)
    local t = {}
    for i, w in ipairs(widgets) do t[i] = #w._log end
    return t
end
local function touched(before, widgets)
    local n = 0
    for i, w in ipairs(widgets) do if #w._log ~= before[i] then n = n + 1 end end
    return n
end

local function sharedTables(lib)
    return { lib = lib, impl = lib.impl, instances = lib.instances, events = lib.events, eventFailures = lib.eventFailures,
             inputFrame = lib.inputFrame, SIZES = lib.SIZES, PILL = lib.PILL, TEXTURES = lib.TEXTURES,
             DEFAULTS = lib.DEFAULTS, OPTIONS = lib.OPTIONS, METHODS = lib.METHODS, INPUT_EVENTS = lib.INPUT_EVENTS,
             onEvent = lib.inputFrame._scripts.OnEvent }
end
local function checkKept(lib, held, what)
    local now = sharedTables(lib)
    for k, v in pairs(held) do eq(now[k], v, what .. ": " .. k .. " keeps its identity") end
end

------------------------------------------------------------------------------
-- The same version twice: the second load changes nothing.
------------------------------------------------------------------------------
do
    local lib = freshLibrary("NodeRadar")
    local A = lib:New()
    A.Show(targetAt(40, 0))
    local held = sharedTables(lib)
    local show, media = lib.impl.Show, lib.MEDIA
    local widgets = allWidgets()
    local before, frames = logSizes(widgets), #WoW.frames
    eq(loadCopy(copyOf(), "GlassPearls"), lib, "equal-after-equal keeps the library table")
    checkKept(lib, held, "an equal copy")
    eq(lib.impl.Show, show, "the implementation isn't replaced")
    eq(lib.MEDIA, media, "the media folder stays the first host's")
    eq(#WoW.frames, frames, "no frame created")
    eq(touched(before, widgets), 0, "no widget called")
    eq(#lib.instances, 1, "no instance added or lost")
    A.Show(targetAt(50, 0))
    eq(A._test.text._text, "50 yd", "an instance still works")
end

------------------------------------------------------------------------------
-- An older copy after a newer one: a no-op.
------------------------------------------------------------------------------
do
    WoW.reset()
    WoW.resetLibStub()
    rawset(_G, "LIBCOMPASS_MARK", nil)
    local lib = loadCopy(NEWER, "PetStable")
    eq(activeMinor(), N + 1, "the newer copy first")
    local A = lib:New()
    local held = sharedTables(lib)
    local show, media = lib.impl.Show, lib.MEDIA
    local widgets = allWidgets()
    local before, frames = logSizes(widgets), #WoW.frames
    loadCopy(copyOf(), "NodeRadar")
    eq(activeMinor(), N + 1, "the older copy loading second: still the newer")
    eq(lib.ready, N + 1, "...and its marker")
    checkKept(lib, held, "an older copy")
    eq(lib.impl.Show, show, "the implementation isn't replaced")
    eq(lib.MEDIA, media, "the media folder stays the newer copy's host's")
    eq(#WoW.frames, frames, "no frame created")
    eq(touched(before, widgets), 0, "no widget called")
    check(type(A.Probe) == "function", "an instance keeps the newer copy's methods")
end

------------------------------------------------------------------------------
-- A newer copy over this one: a visible ring mid-drag, a hidden one.
------------------------------------------------------------------------------
do
    rawset(_G, "LIBCOMPASS_MARK", nil)
    local lib = freshLibrary("NodeRadar")
    local storeA = {}
    local tips, allowB = 0, true
    local A = lib:New({ near = 12, position = { get = function() return storeA.x, storeA.y end,
                                                set = function(x, y) storeA.x, storeA.y = x, y end },
                        tooltip = function(tt) tips = tips + 1; tt:AddLine("A"); return true end })
    local B = lib:New({ home = { -110, -160 }, policy = function() return allowB end })
    local tA, tB = targetAt(40, 0), targetAt(0, 30)
    A.Show(tA)
    B.Show(tB)
    allowB = false
    ticks(0.02)
    check(A.IsShown() and not B.IsShown() and B.Target() == tB, "A shown, B hidden with its target kept")
    WoW.altDown = true
    A._test.hit._mouseOver = true
    ticks(0.02)
    A._test.grip._scripts.OnDragStart(A._test.grip)
    check(A._test.dragging(), "A mid-drag")

    -- What an addon or the client holds: the methods, the scripts, the seams.
    local old = {
        Show = A.Show, Hide = A.Hide, IsShown = A.IsShown, Target = A.Target, SetSize = A.SetSize,
        SetStyle = A.SetStyle, SetLocked = A.SetLocked, ResetPosition = A.ResetPosition,
        onUpdate = A._test.root._scripts.OnUpdate, onEnter = A._test.disc._scripts.OnEnter,
        onLeave = A._test.disc._scripts.OnLeave, onDragStart = A._test.grip._scripts.OnDragStart,
        onDragStop = A._test.grip._scripts.OnDragStop, onHide = A._test.grip._scripts.OnHide,
        onMouseDown = A._test.grip._scripts.OnMouseDown,
        frame = A._test.frame, place = A._test.place, dragging = A._test.dragging,
    }
    local held = sharedTables(lib)
    local sizesSmall = lib.SIZES.small
    local optsA, homeA = A.opts, A.opts.home
    local lensFile = A._test.lens._file
    local widgets = allWidgets()
    local before, frames = logSizes(widgets), #WoW.frames
    local inputLog = #lib.inputFrame._log

    loadCopy(NEWER, "GlassPearls")

    eq(activeMinor(), N + 1, "the newer copy is active")
    eq(lib.ready, N + 1, "...and finished loading")
    eq(LibStub(MAJOR), lib, "the same library table")
    checkKept(lib, held, "the newer copy")
    eq(lib.SIZES.small, sizesSmall, "public tables filled in place, values kept")
    eq(#WoW.frames, frames, "no frame created (the input frame reused)")
    eq(touched(before, widgets), 0, "the upgrade made no call on any widget (no repaint, no rebuild)")
    eq(#lib.inputFrame._log, inputLog, "...the input frame's events not registered again")
    check(A._test.dragging() and A._test.root._moving, "the drag in progress survives")
    check(A.IsShown() and not B.IsShown() and B.Target() == tB, "A still shown, B still hidden with its target")
    -- The media path: the winning host's, read at call time; nothing repainted.
    eq(lib.MEDIA, "Interface\\AddOns\\GlassPearls\\Libs\\LibCompass-1.0\\Media\\", "the media folder follows the winning host")
    eq(A._test.lens._file, lensFile, "textures already set keep their path")
    -- Narrow migration.
    eq(A.opts, optsA, "opts keeps its identity")
    eq(A.opts.home, homeA, "...and its tables")
    eq(A.opts.probeOpt, 7, "a missing option is filled")
    eq(B.opts.probeOpt, 7, "on every instance")
    eq(A.opts.near, 12, "an addon's own value is kept")
    eq(A.opts.home[2], -160, "an older default is kept, not replaced by the new one")
    eq(B.opts.home[1], -110, "...and B's own home")
    local okP, probe = pcall(function() return A.Probe() end)
    check(okP and probe == "probe:7", "a new method reaches old instances: " .. tostring(probe))
    local C = lib:New({ probeOpt = 1 })
    eq(C.opts.home[2], -170, "a new instance takes the new defaults")
    eq(C.opts.probeOpt, 1, "...and the new option validates")
    eq(C._test.lens._file, lib.MEDIA .. "CompassLens.tga", "a ring built now uses the winning host's folder")

    eq(A.Show, old.Show, "an instance's methods keep their identity (only missing ones are added)")
    eq(A._test.root._scripts.OnUpdate, old.onUpdate, "...and its scripts")
    -- Each old closure, driven once, runs the newer code exactly once.
    local function once(name, drive, label)
        local before_ = mark(name)
        drive()
        eq(mark(name), before_ + 1, label .. " runs the newer " .. name .. ", once")
    end
    WoW.dropAt = { 960 + 120, 540 - 30 }
    once("OnDragStop", function() old.onDragStop(A._test.grip) end, "the grip's OnDragStop (the drag in progress)")
    check(storeA.x == 120 and storeA.y == -30 and not A._test.dragging(), "  ...which ends that drag where it was let go")
    once("OnDragStart", function() old.onDragStart(A._test.grip) end, "the grip's OnDragStart")
    once("OnGripHide", function() old.onHide(A._test.grip) end, "the grip's OnHide")
    once("OnGripMouseDown", function() old.onMouseDown(A._test.grip) end, "the grip's OnMouseDown")
    once("OnUpdate", function() ticks(0.02) end, "a frame's OnUpdate (A shown, B and C hidden)")
    once("OnUpdate", function() old.onUpdate(A._test.root, 0.02) end, "the root's held OnUpdate")
    once("OnEnter", function() old.onEnter(A._test.disc) end, "the disc's OnEnter")
    eq(tips, 1, "  ...which fills A's tooltip")
    once("OnLeave", function() old.onLeave(A._test.disc) end, "the disc's OnLeave")
    once("OnInput", function() WoW.fire("UI_SCALE_CHANGED") end, "the shared input frame's OnEvent")
    once("OnInput", function() WoW.fire("MODIFIER_STATE_CHANGED", "LALT", 0) end, "...a key event")
    once("Frame", function() old.frame() end, "the frame() seam")
    once("Place", function() old.place() end, "the place() seam")
    once("TestDragging", function() old.dragging() end, "the dragging() seam")
    once("Show", function() old.Show(tA) end, "Show")
    once("IsShown", function() old.IsShown() end, "IsShown")
    once("Target", function() old.Target() end, "Target")
    once("SetSize", function() old.SetSize("large") end, "SetSize")
    once("SetStyle", function() old.SetStyle({ plain = true }) end, "SetStyle")
    once("SetLocked", function() old.SetLocked(true) end, "SetLocked")
    once("ResetPosition", function() old.ResetPosition() end, "ResetPosition")
    once("Hide", function() old.Hide() end, "Hide")
    check(not A.IsShown() and A.Target() == nil, "  ...and the newer code did the work")
    WoW.altDown = false
end

------------------------------------------------------------------------------
-- A newer copy that throws mid-load: New fails loudly.
------------------------------------------------------------------------------
do
    rawset(_G, "LIBCOMPASS_MARK", nil)
    local lib = freshLibrary("NodeRadar")
    local A = lib:New()
    local BROKEN = synthetic(N + 1, 'error("a newer copy broke mid-load")')
    local ok = pcall(loadCopy, BROKEN, "GlassPearls")
    check(not ok, "the broken copy throws while loading")
    eq(activeMinor(), N + 1, "LibStub already counted its MINOR")
    eq(lib.ready, N, "...but its marker was never set")
    local okN, err = pcall(function() local x = lib:New(); return x end)
    check(not okN and tostring(err):find("did not finish loading", 1, true), "New fails loudly: " .. tostring(err))
    check(A.Target() == nil, "(an older instance's closures still dispatch)")
end

------------------------------------------------------------------------------
-- Every release (tests/fixtures/LibCompass-rN/, RELEASES in the harness), with
-- a copy declaring MINOR `n`. The newest frozen release is `n` (the checkout as
-- released) or below it (MINOR raised in a PR, its release frozen once tagged
-- after the merge: Codex, LibCompass#1). A release with MINOR `n` must be these
-- files byte for byte (two builds sharing a MINOR would let either win): raise
-- MINOR for any change. Each release loads with the copy in both orders: an
-- older one is upgraded in place by it, an equal one is a no-op, and neither
-- changes anything loading after it. The files are read themselves, not through
-- copyOf(): mutate.lua's mutants go through copyOf, and this check would catch
-- every one of them for the wrong reason.
------------------------------------------------------------------------------
local MINOR_OF = 'local MAJOR, MINOR = "LibCompass%-1%.0", (%d+)'
local function releases(label, copy, n)
    rawset(_G, "LIBCOMPASS_MARK", nil)
    check(#RELEASES > 0, label .. ": a release is frozen")
    local newest = RELEASES[#RELEASES]
    check(newest <= n, ("%s: the newest frozen release (r%s) is MINOR %d or older"):format(label, tostring(newest), n))
    for _, r in ipairs(RELEASES) do
        local rel = releasedCopy(r)
        local files = {}
        for _, f in ipairs(rel) do
            files[#files + 1] = f.file
            if f.file == "LibCompass.lua" then
                eq(tonumber(f.src:match(MINOR_OF)), r, "r" .. r .. "'s LibCompass.lua declares MINOR " .. r)
            end
        end
        if r == n then
            eq(table.concat(files, ","), table.concat(xmlScripts(), ","), "r" .. r .. " loads this checkout's files")
            check(lfSource("tests/fixtures/LibCompass-r" .. r .. "/LibCompass-1.0.xml") == lfSource("LibCompass-1.0.xml"),
                "LibCompass-1.0.xml is r" .. r .. "'s as released")
            for _, f in ipairs(rel) do
                check(f.src == lfSource(f.file), f.file .. " is r" .. r .. "'s as released: raise MINOR for any change")
            end
        end

        -- The release first, then the copy.
        WoW.reset()
        WoW.resetLibStub()
        local lib = loadCopy(rel, "OldHost")
        eq(activeMinor(), r, label .. ": r" .. r .. " loaded first is active")
        local A = lib:New()
        local sizes = lib.SIZES
        check(loadCopy(copy, "NodeRadar") == lib, label .. ": r" .. r .. ", then the copy: the same library table")
        eq(activeMinor(), n, "...MINOR " .. n .. " active")
        eq(lib.ready, n, "...its marker MINOR " .. n)
        check(lib.SIZES == sizes, "...lib.SIZES the same table")
        local winner = r < n and "NodeRadar" or "OldHost"
        check(lib.MEDIA:find("\\" .. winner .. "\\", 1, true) ~= nil, "...the art from the winning copy's host (" .. tostring(lib.MEDIA) .. ")")
        A.Show(targetAt(30, 0))
        check(A.IsShown(), "...a ring the release made still points")
        check(lib:New() ~= nil, "...New works")
        if r < 2 and n >= 2 then
            -- r2's label on a ring r1 built: no label widget then, made on first use, never while loading.
            A.Show(targetAt(30, 0, { label = "3" }))
            local label = A._test.label
            check(label ~= nil and label._shown and label._text == "3" and not A._test.icon._shown,
                "...a ring r" .. r .. " built shows r2's label, made on first use")
        end

        -- The copy first, then the release: nothing changes.
        WoW.reset()
        WoW.resetLibStub()
        lib = loadCopy(copy, "NodeRadar")
        local B = lib:New()
        local media = lib.MEDIA
        check(loadCopy(rel, "OldHost") == lib, label .. ": the copy, then r" .. r .. ": the same library table")
        eq(activeMinor(), n, "...MINOR " .. n .. " still active")
        eq(lib.ready, n, "...its marker untouched")
        eq(lib.MEDIA, media, "...the art still from the copy's host")
        B.Show(targetAt(30, 0))
        check(B.IsShown(), "...the copy's ring still points")
    end
end

-- This checkout.
releases("this checkout", copyOf(), N)
-- The next behaviour change's PR: MINOR raised, its release not frozen until it's
-- tagged after the merge. It must pass, every release upgrading under it.
releases("MINOR raised, not released yet", synthetic(N + 1), N + 1)

done("test_upgrade")
