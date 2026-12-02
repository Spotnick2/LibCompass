-- The ring's states (the issue's "States" and its three acceptance cases):
-- Show evaluates once before returning; every frame reads the player, checks
-- the instance, the policy, arrival, the near band, then draws; hidden by any
-- of those but arrival the target is kept and only the next Show wakes it;
-- arrival clears it. Then the tooltip's lifecycle, the position store, the
-- grip and the drag, the style and the size, and New's checks.
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

local lib = freshLibrary("NodeRadar")
local ORBIT = lib.ORBIT

local function new(opts) return lib:New(opts) end
local function arrowAt(c)
    local p = c._test.arrow._points[1]
    return p and p[4], p and p[5]
end
local function shown(c) return c._test.root._shown == true end
-- Each section starts with the player at the origin, facing north.
local function origin() WoW.pos, WoW.facing, WoW.altDown = { 0, 0, 1 }, 0, false end

--------------------------------------------------------------------------------
-- New
--------------------------------------------------------------------------------

do
    local ok, err = pcall(function() return lib.New({}) end)
    check(not ok and tostring(err):find("with a colon", 1, true), "a dot call errors: " .. tostring(err))
    for _, case in ipairs({
        { { colour = 1 }, "unknown option colour" },
        { { size = "huge" }, "unknown size huge" },
        { { size = 3 }, "option size must be a string" },
        { { style = { tint = { 1, 1 } } }, "style.tint must be" },
        { { style = { glow = true } }, "style: unknown key glow" },
        { { near = true }, "option near must be a number|false" },
        { { near = 0 }, "near must be yards above 0" },
        { { arrive = -1 }, "arrive must be yards" },
        { { home = { 0 } }, "home must be" },
        { { position = { get = function() end } }, "position must be" },
        { { tooltip = "item" }, "option tooltip must be a function" },
    }) do
        local okN, errN = pcall(function() return lib:New(case[1]) end)
        check(not okN and tostring(errN):find(case[2], 1, true), "New refuses: " .. case[2] .. " (" .. tostring(errN) .. ")")
    end
    local okN, errN = pcall(function() local x = lib:New({ size = "huge" }); return x end)
    check(not okN and tostring(errN):find("test_states.lua", 1, true), "...naming the caller's line: " .. tostring(errN))

    local c = new()
    eq(c.opts.size, "medium", "the default size")
    eq(c.opts.near, 15, "the default near band")
    check(c.opts.home[1] == 0 and c.opts.home[2] == -160, "the default home: under the character")
    check(c.opts.style.tint and near(c.opts.style.tint[1], 0.80) and near(c.opts.style.tint[3], 0.38), "the default style: bronze")
    check(c.opts.home ~= lib.DEFAULTS.home and c.opts.style ~= lib.DEFAULTS.style, "defaults copied, never shared")
    local opts = { size = "large", home = { 5, 6 } }
    local d = new(opts)
    opts.size, opts.home[1] = "small", 99
    check(d.opts ~= opts and d.opts.size == "large" and d.opts.home[1] == 5, "New keeps its own copy of the options")
    eq(lib.MEDIA, "Interface\\AddOns\\NodeRadar\\Libs\\LibCompass-1.0\\Media\\", "the media folder is the host's")
    eq(c._test.lens._file, lib.MEDIA .. "CompassLens.tga", "the textures come from it")
    check(c._test.root._parent == UIParent and c._test.root._mouse == false and not shown(c),
        "the ring: a hidden child of UIParent, its root takes no mouse")
    check(c._test.disc._motion == false and c._test.disc._clicks == false, "no tooltip: the disc takes no mouse at all")
    local e = new({ tooltip = function() return true end })
    check(e._test.disc._motion == true and e._test.disc._clicks == false and e._test.disc._mouse == false,
        "a tooltip: mouse motion only, clicks through")

    local ready = lib.ready
    lib.ready = 0
    local okR, errR = pcall(function() return lib:New() end)
    check(not okR and tostring(errR):find("did not finish loading", 1, true), "a half-loaded copy: New fails loudly")
    lib.ready = ready

    local okS, errS = pcall(function() c.Show(5) end)
    check(not okS and tostring(errS):find("Show takes the target table", 1, true)
        and tostring(errS):find("test_states.lua", 1, true), "Show(non-table) errors at the caller: " .. tostring(errS))
end

--------------------------------------------------------------------------------
-- Drawing: the arrow and the arc at (bearing - facing), the distance
--------------------------------------------------------------------------------

do
    origin()
    local c = new()
    local t = targetAt(30, 0)
    c.Show(t)
    check(shown(c) and c.IsShown(), "shown")
    eq(c.Target(), t, "Target() is the table shown")
    local x, y = arrowAt(c)
    check(near(x, 0) and near(y, ORBIT), "north, facing north: the arrow straight up, ORBIT out")
    check(near(c._test.arrow._rotation, 0) and near(c._test.arc._rotation, 0), "...turned 0, the arc with it")
    eq(c._test.text._text, "30 yd", "the distance in whole yards")
    eq(c._test.icon._file, 134412, "the target's icon")
    WoW.facing = math.pi / 2                                   -- the character turned left, to the west
    ticks(0.02)
    x, y = arrowAt(c)
    check(near(x, ORBIT) and near(y, 0), "facing west, the target north: the arrow on the right")
    check(near(c._test.arrow._rotation, -math.pi / 2), "...turned a quarter clockwise")
    WoW.facing = 0
    local e = targetAt(0, 40)
    c.Show(e)
    x, y = arrowAt(c)
    check(near(x, ORBIT) and near(y, 0), "a target east, facing north: on the right")
    eq(c._test.text._text, "40 yd", "...40 yd")
    walk(0, 10.4)
    ticks(0.02)
    eq(c._test.text._text, "30 yd", "every frame: the distance follows the player (29.6 rounds to 30)")
    local n = logSize(c._test.text)
    ticks(0.02)
    eq(logSize(c._test.text), n, "the same whole yards: the text isn't set again")
    c.Hide()
    eq(c.Target(), nil, "Hide: no target")
    check(not shown(c) and not c.IsShown(), "...hidden")
end

--------------------------------------------------------------------------------
-- Hidden by a check: the target kept, OnUpdate stops, only Show wakes it
--------------------------------------------------------------------------------

do
    origin()
    local calls, allow = 0, true
    local reported = {}
    local c = new({ policy = function(t, here)
        calls = calls + 1
        check(type(here) == "table" and here.north == WoW.pos[1] and here.west == WoW.pos[2]
            and here.instance == WoW.pos[3] and here.facing == WoW.facing, "the policy gets here = { north, west, instance, facing }")
        return allow
    end, report = function(text, kind) reported[#reported + 1] = kind end })
    local t = targetAt(40, 0)
    c.Show(t)
    check(shown(c), "allowed: shown")
    local function hiddenKept(label, undo)
        ticks(0.02)
        check(not shown(c), label .. ": hidden")
        eq(c.Target(), t, label .. ": the target kept")
        local before = calls
        ticks(0.02, 3)
        eq(calls, before, label .. ": OnUpdate stopped (no evaluation while hidden)")
        undo()
        ticks(0.02, 3)
        check(not shown(c), label .. ": undone, still hidden until the addon's next Show")
        c.Show(t)
        check(shown(c), label .. ": the next Show wakes it")
    end
    allow = false
    hiddenKept("the policy false", function() allow = true end)
    WoW.posSecret = true
    hiddenKept("the position secret", function() WoW.posSecret = false end)
    WoW.posError = true
    hiddenKept("the position unreadable", function() WoW.posError = false end)
    WoW.posMarked = true
    hiddenKept("the position a secret number", function() WoW.posMarked = false end)
    WoW.facingSecret = true
    hiddenKept("the facing secret", function() WoW.facingSecret = false end)
    WoW.facingError = true
    hiddenKept("the facing unreadable", function() WoW.facingError = false end)
    eq(#reported, 0, "unreadable reads are not failures")
    t.instance = 2
    hiddenKept("another instance", function() t.instance = 1 end)
    walk(30, 0)                                                -- 10 yards away
    hiddenKept("inside near", function() walk(-30, 0) end)
    local errs = 0
    c.opts.policy = function() errs = errs + 1; error("policy broke") end
    c.Show(t)
    check(not shown(c) and errs == 1 and reported[#reported] == "policy", "a policy that throws: hidden, reported (policy)")
    c.opts.policy = nil

    -- keepNear: drawn inside the band; near = false: no band.
    walk(30, 0)
    t.keepNear = true
    c.Show(t)
    check(shown(c) and c._test.text._text == "10 yd", "keepNear: drawn inside the near band")
    t.keepNear = nil
    c.Show(t)
    check(not shown(c), "...without it: hidden")
    local f = new({ near = false })
    f.Show(t)
    check(shown(f) and f._test.text._text == "10 yd", "near = false: never hidden for being near")
    walk(-30, 0)

    -- A position function: recomputed every frame, nil hides, an error is reported.
    local spot = { 50, 0 }
    local seen
    local p = { icon = 1, position = function(self, here) seen = { self, here }; if spot then return spot[1], spot[2] end end }
    c.Show(p)
    check(shown(c) and seen[1] == p and seen[2].north == WoW.pos[1], "position(target, here) gives the spot")
    eq(c._test.text._text, "50 yd", "...50 yd north")
    spot = { 0, -20 }                                          -- 20 yards east (west is negative)
    ticks(0.02)
    eq(c._test.text._text, "20 yd", "...read again every frame")
    spot = nil
    ticks(0.02)
    check(not shown(c) and c.Target() == p, "no spot: hidden, the target kept")
    p.position = function() return "50", "0" end
    c.Show(p)
    check(not shown(c), "a spot that isn't two numbers (text): hidden")
    p.position = function(_, here) return WoW.MarkSecret(here.north + 50.000321, "spot"), here.west end
    c.Show(p)
    check(not shown(c), "a secret spot: hidden")
    p.position = function() error("no book") end
    c.Show(p)
    check(not shown(c) and reported[#reported] == "position", "a position function that throws: hidden, reported (position)")
end

--------------------------------------------------------------------------------
-- Acceptance: arrival
--------------------------------------------------------------------------------

do
    origin()
    local arrived = {}
    local c
    c = new({ near = false, arrive = 10, onArrive = function(t)
        arrived[#arrived + 1] = { t, c and c.Target() }
    end })
    local t = targetAt(20, 0)
    c.Show(t)
    check(shown(c) and #arrived == 0, "20 yards: shown")
    walk(8, 0); c.Show(t)
    check(shown(c) and #arrived == 0 and c._test.text._text == "12 yd", "12 yards: shown, not arrived")
    walk(3, 0); c.Show(t)
    eq(#arrived, 1, "9 yards: onArrive at once (from inside Show)")
    eq(arrived[1][1], t, "...with the target")
    eq(arrived[1][2], nil, "...already cleared when it runs")
    check(not shown(c) and c.Target() == nil, "...the target cleared, the ring hidden")
    walk(-11, 0)
    ticks(0.02, 5)
    check(not shown(c) and c.Target() == nil and #arrived == 1, "backing away to 20 yards: it doesn't come back")
    -- Arrival is checked before the near band.
    local first = {}
    local d = new({ near = 15, arrive = 20, onArrive = function() first[#first + 1] = true end })
    d.Show(targetAt(12, 0))
    eq(#first, 1, "arrive before near: at 12 yards inside both, it arrives")
    -- A Show from inside onArrive (the next target) is kept.
    local nextT = targetAt(60, 0)
    local e
    e = new({ near = false, arrive = 10, onArrive = function() e.Show(nextT) end })
    e.Show(targetAt(5, 0))
    check(shown(e) and e.Target() == nextT and e._test.text._text == "60 yd", "onArrive shows the next target: kept")
    -- An onArrive that throws: reported, the target still cleared.
    local kinds = {}
    local g = new({ near = false, arrive = 10, onArrive = function() error("boom") end,
                    report = function(_, kind) kinds[#kinds + 1] = kind end })
    g.Show(targetAt(5, 0))
    check(g.Target() == nil and not shown(g) and kinds[1] == "arrive", "onArrive throws: reported (arrive), cleared")
end

--------------------------------------------------------------------------------
-- Acceptance: the icon, and the tooltip on identity only
--------------------------------------------------------------------------------

do
    origin()
    local filled = 0
    local c = new({ tooltip = function(tt, t) filled = filled + 1; tt:AddLine("t" .. tostring(t.icon)); return true end })
    local t = targetAt(40, 0, { icon = 111 })
    c.Show(t)
    eq(c._test.icon._file, 111, "the icon")
    WoW.enter(c._test.disc)
    eq(GameTooltip:GetOwner(), c._test.disc, "hovering: the disc owns the tooltip")
    eq(GameTooltip._ownerAnchor[1], "ANCHOR_TOP", "...above it")
    check(GameTooltip._shown and filled == 1 and GameTooltip._lines[1] == "t111", "...filled by the addon, shown")
    t.icon = 222
    ticks(0.02)
    eq(c._test.icon._file, 111, "the icon value changed: not set by a frame")
    c.Show(t)
    eq(c._test.icon._file, 222, "...the next Show sets it")
    eq(filled, 1, "...the same table: the tooltip isn't set again")
    t.icon = 333
    c.SetStyle({ plain = true })
    eq(c._test.icon._file, 333, "SetStyle sets a changed icon too")
    t.icon = 444
    c.SetSize("large")
    eq(c._test.icon._file, 444, "...and SetSize")
    eq(filled, 1, "...the tooltip still not re-set")
    local n = logSize(c._test.icon)
    c.Show(t)
    eq(logSize(c._test.icon), n, "nothing changed: the icon isn't set again")
    -- A new table under a still cursor: the owned tooltip follows it.
    local u = targetAt(50, 0, { icon = 555 })
    c.Show(u)
    check(filled == 2 and GameTooltip._lines[1] == "t555", "a new target table: the owned tooltip follows it")
    WoW.leave(c._test.disc)
    check(not GameTooltip._shown, "leaving: hidden")
    GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR")            -- another's tooltip
    GameTooltip:Show()
    WoW.leave(c._test.disc)
    c.Show(targetAt(60, 0))
    check(GameTooltip._shown and GameTooltip:GetOwner() == UIParent and filled == 2,
        "another's tooltip: left alone, never refreshed")
    GameTooltip:Hide()
    -- A falsy return or an error hides it; the error is reported.
    local kinds = {}
    local mode = "no"
    local d = new({ tooltip = function(tt) if mode == "throw" then tt:Show(); error("bad item") end; return false end,
                    report = function(_, kind) kinds[#kinds + 1] = kind end })
    d.Show(targetAt(40, 0))
    WoW.enter(d._test.disc)
    check(not GameTooltip._shown and #kinds == 0, "the tooltip function returns false: hidden")
    mode = "throw"
    WoW.enter(d._test.disc)
    check(not GameTooltip._shown and kinds[1] == "tooltip", "it throws (after showing it): hidden, reported (tooltip)")
    -- Hidden by a check while it owns the tooltip: the tooltip goes too.
    mode = "no"
    local e = new({ tooltip = function(tt) tt:AddLine("x"); return true end, policy = function() return mode == "no" end })
    e.Show(targetAt(40, 0))
    WoW.enter(e._test.disc)
    check(GameTooltip._shown, "shown over a ring")
    mode = "off"
    ticks(0.02)
    check(not GameTooltip._shown, "the ring hidden by its policy: its tooltip hidden")
end

--------------------------------------------------------------------------------
-- Acceptance: a synchronous Show
--------------------------------------------------------------------------------

do
    origin()
    -- The drawing calls: the arrow placed and turned, the arc turned, the text.
    local DRAW = { ClearAllPoints = true, SetPoint = true, SetRotation = true, SetText = true }
    local function draws(c)
        local n = 0
        for _, w in ipairs({ c._test.arrow, c._test.arc, c._test.text }) do
            for _, call in ipairs(w._log) do if DRAW[call[1]] then n = n + 1 end end
        end
        return n
    end
    local function nothingDrawn(label, opts, setup, undo)
        local c = new(opts)
        setup()
        local before = draws(c)
        c.Show(targetAt(12, 0))
        check(not shown(c) and not c.IsShown(), label .. ": Show returns with the frame hidden")
        eq(draws(c), before, label .. ": nothing drawn (no arrow, arc or text call)")
        check(c._test.arrow._rotation == nil and c._test.text._text == nil, label .. ": no angle, no distance")
        undo()
        -- After a drawn frame, an ineligible Show draws nothing either.
        c.Show(targetAt(40, 0))
        check(shown(c) and draws(c) > before, label .. ": eligible, shown and drawn")
        setup()
        before = draws(c)
        c.Show(targetAt(12, 0))
        check(not shown(c) and draws(c) == before, label .. ": a stale angle never redrawn")
        undo()
    end
    local allow = true
    nothingDrawn("a policy returning false", { near = false, policy = function() return allow end },
        function() allow = false end, function() allow = true end)
    nothingDrawn("an unreadable facing", { near = false },
        function() WoW.facingSecret = true end, function() WoW.facingSecret = false end)
    -- (12 yards is always inside a 15-yard band; 40 isn't.)
    nothingDrawn("a target inside near", { near = 15 }, function() end, function() end)
end

--------------------------------------------------------------------------------
-- The position store, the size, the clamp
--------------------------------------------------------------------------------

do
    origin()
    local store = { x = nil, y = nil }
    local sets = 0
    local c = new({ home = { 20, -100 }, position = {
        get = function() return store.x, store.y end,
        set = function(x, y) sets = sets + 1; store.x, store.y = x, y end } })
    local root = c._test.root
    local function at() local p = root._points[#root._points]; return p[4], p[5] end
    c.Show(targetAt(40, 0))
    local x, y = at()
    check(x == 20 and y == -100, "nothing stored: home")
    store.x, store.y = 300, 200
    ticks(0.02)
    x, y = at()
    check(x == 20 and y == -100, "a change to the store: not by a frame")
    c.Show(c.Target())
    x, y = at()
    check(x == 300 and y == 200, "...the next Show re-places from the store")
    store.x, store.y = 5000, -5000
    c.Show(c.Target())
    x, y = at()
    check(near(x, 960 - lib.REACH) and near(y, -540 + lib.FOOT), "clamped: the whole footprint on screen")
    c.SetSize("large")
    x, y = at()
    local s = lib.SIZES.large / lib.DISC
    check(near(c._test.body._scale, s), "SetSize scales the body at once")
    check(near(x, 960 - lib.REACH * s) and near(y, -540 + lib.FOOT * s), "...and re-clamps at the new size")
    eq(store.x, 5000, "a clamp never writes the store")
    c.ResetPosition()
    x, y = at()
    check(store.x == nil and store.y == nil and sets == 1, "ResetPosition: the store cleared (set(nil, nil))")
    check(x == 20 and y == -100, "...home")
    local okS = pcall(function() c.SetSize("huge") end)
    check(not okS and c.opts.size == "large", "an unknown size errors, the size kept")
    -- No store: the instance keeps it in memory.
    local m = new()
    m.Show(targetAt(40, 0))
    WoW.altDown = true
    m._test.hit._mouseOver = true
    ticks(0.02)
    m._test.grip._scripts.OnDragStart(m._test.grip)
    WoW.dropAt = { 960 + 100, 540 - 50 }
    m._test.grip._scripts.OnDragStop(m._test.grip)
    WoW.altDown = false
    local p = m._test.root._points[1]
    check(p[4] == 100 and p[5] == -50 and m.posX == 100, "no store: the drop kept in memory")
    m.Show(m.Target())
    p = m._test.root._points[1]
    check(p[4] == 100 and p[5] == -50, "...and placed from it at the next Show")
    -- A store that throws: reported, home.
    local kinds = {}
    local b = new({ position = { get = function() error("db gone") end, set = function() end },
                    report = function(_, kind) kinds[#kinds + 1] = kind end })
    b.Show(targetAt(40, 0))
    p = b._test.root._points[1]
    check(p[4] == 0 and p[5] == -160 and kinds[1] == "position", "a store that throws: home, reported (position)")
end

--------------------------------------------------------------------------------
-- The grip and the drag
--------------------------------------------------------------------------------

do
    origin()
    local store = {}
    local c = new({ position = { get = function() return store.x, store.y end,
                                 set = function(x, y) store.x, store.y = x, y end } })
    local grip, hit, root = c._test.grip, c._test.hit, c._test.root
    local tgt = targetAt(40, 0)
    c.Show(tgt)
    eq(grip._shown, false, "no Alt: no grip")
    eq(grip._drag[1], "LeftButton", "the grip drags with the left button")
    check(grip._mouse == true, "...and takes clicks")
    check(grip:GetFrameLevel() > c._test.arrow:GetParent():GetFrameLevel(), "the grip above the arrow")
    WoW.altDown = true
    c._test.frame()
    eq(grip._shown, false, "Alt with the mouse elsewhere: no grip")
    hit._mouseOver = true
    c._test.frame()
    eq(grip._shown, true, "Alt over the compass: the grip")
    WoW.altDown = false
    c._test.frame()
    eq(grip._shown, false, "Alt let go (no key event): gone at the next frame")
    WoW.altDown = true
    WoW.fire("MODIFIER_STATE_CHANGED", "LALT", 1)
    eq(grip._shown, true, "Alt's key event: at once")
    WoW.altDown = false
    WoW.fire("MODIFIER_STATE_CHANGED", WoW.Secret("key"), 0)
    eq(grip._shown, true, "a secret key: ignored")
    WoW.fire("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
    eq(grip._shown, true, "another key: ignored")
    WoW.fire("MODIFIER_STATE_CHANGED", "RALT", 0)
    eq(grip._shown, false, "RALT let go: gone")
    WoW.altDown = WoW.Secret("alt")
    c._test.frame()
    eq(grip._shown, false, "a secret Alt: not held")
    WoW.altDown = true
    c.SetLocked(true)
    eq(grip._shown, false, "locked: gone at once")
    grip._scripts.OnDragStart(grip)
    eq(c._test.dragging(), false, "locked: a drag start moves nothing")
    c.SetLocked(false)
    eq(grip._shown, true, "unlocked: back")
    -- A drag: moved, dropped, stored, placed.
    grip._scripts.OnDragStart(grip)
    check(root._moving and c._test.dragging(), "the drag starts: the root moves")
    local pts = root._points
    c.Show(c.Target())
    check(root._points == pts, "a Show during the drag doesn't re-anchor it")
    WoW.dropAt = { 960 + 300, 540 + 100 }
    grip._scripts.OnDragStop(grip)
    check(not root._moving and not c._test.dragging(), "dropped")
    check(store.x == 300 and store.y == 100, "...stored")
    local p = root._points[1]
    check(p[4] == 300 and p[5] == 100 and #root._points == 1, "...placed there, one anchor")
    WoW.dropAt = { 5000, 5000 }
    grip._scripts.OnDragStart(grip)
    grip._scripts.OnDragStop(grip)
    check(store.x == 960 - lib.REACH and store.y == 540 - lib.REACH, "dropped off screen: clamped before it's stored")
    -- A drag ends when Alt is let go, the lock is set, it hides, the UI rescales.
    local function midDrag(label, cause, undo)
        WoW.altDown = true
        hit._mouseOver = true
        c.Show(tgt)
        c._test.frame()
        grip._scripts.OnDragStart(grip)
        check(c._test.dragging(), label .. ": dragging")
        WoW.dropAt = { 960 + 10, 540 + 20 }
        cause()
        eq(c._test.dragging(), false, label .. ": the drag ended")
        eq(root._moving, false, label .. ": the root stopped")
        check(store.x == 10 and store.y == 20, label .. ": where it was let go, stored")
        eq(grip._shown, false, label .. ": the grip gone")
        undo()
    end
    midDrag("Alt let go", function() WoW.altDown = false; c._test.frame() end, function() end)
    midDrag("locked", function() c.SetLocked(true) end, function() c.SetLocked(false) end)
    midDrag("hidden by Hide", function() c.Hide() end, function() end)
    midDrag("the UI rescaled", function() WoW.fire("UI_SCALE_CHANGED") end, function() end)
    midDrag("the display resized", function() WoW.fire("DISPLAY_SIZE_CHANGED") end, function() end)
    local stops = 0
    local stop = root.StopMovingOrSizing
    root.StopMovingOrSizing = function(...) stops = stops + 1; return stop(...) end
    grip._scripts.OnHide(grip)
    eq(stops, 0, "the grip's OnHide with no drag: nothing (idempotent)")
    root.StopMovingOrSizing = nil
    -- A rescale re-places every instance, shown or not.
    store.x, store.y = 9000, 0
    c.Hide()
    WoW.fire("UI_SCALE_CHANGED")
    p = root._points[1]
    check(near(p[4], 960 - lib.REACH), "a rescale while hidden: re-placed, clamped")
    WoW.altDown = false
end

--------------------------------------------------------------------------------
-- The style
--------------------------------------------------------------------------------

do
    origin()
    local c = new({ style = { tint = { 0.97, 0.97, 1 } } })
    c.Show(targetAt(40, 0))
    check(c._test.rim._shown and c._test.arc._shown and near(c._test.rim._vertex[1], 0.97), "a tint: the rim tinted, the arc shown")
    eq(c._test.arrow._vertex, nil, "the arrow never tinted")
    c.SetStyle({ plain = true })
    check(c._test.rim._shown == false and c._test.arc._shown == false, "plain: no rim, no arc, at once")
    check(c._test.lens._shown and c._test.icon._shown, "...the lens and the icon")
    eq(c._test.text._text, "40 yd", "...the distance kept")
    c.SetStyle({ tint = { 0.80, 0.62, 0.38 } })
    check(c._test.rim._shown and near(c._test.rim._vertex[1], 0.80), "a tint again: the rim back, tinted")
    local ok = pcall(function() c.SetStyle({ tint = "red" }) end)
    check(not ok and near(c.opts.style.tint[1], 0.80), "a bad style errors, the style kept")
    local style = { tint = { 0.1, 0.2, 0.3 } }
    c.SetStyle(style)
    style.tint[1] = 0.9
    check(near(c.opts.style.tint[1], 0.1), "SetStyle keeps its own copy")
    local d = new({ style = { plain = true } })
    d.Show(targetAt(40, 0))
    check(d._test.rim._shown == false, "plain from New")
end

--------------------------------------------------------------------------------
-- A refused input event is reported to each instance
--------------------------------------------------------------------------------

do
    WoW.REFUSED_EVENTS.DISPLAY_SIZE_CHANGED = true
    local lib2 = freshLibrary("GlassPearls")
    WoW.REFUSED_EVENTS.DISPLAY_SIZE_CHANGED = nil
    local got = {}
    lib2:New({ report = function(text, kind) got[#got + 1] = { text, kind } end })
    check(#got == 1 and got[1][2] == "events" and got[1][1]:find("DISPLAY_SIZE_CHANGED", 1, true),
        "a refused registration: reported (events)")
    eq(lib2.MEDIA, "Interface\\AddOns\\GlassPearls\\Libs\\LibCompass-1.0\\Media\\", "another host: its folder")
end

--------------------------------------------------------------------------------
-- r2 (LibCompass#2): a label in the lens in place of the icon
--------------------------------------------------------------------------------

do
    lib = freshLibrary("GlassPearls")
    origin()
    local c = new()
    local plain = targetAt(40, 0, { icon = 111 })
    c.Show(plain)
    eq(c._test.label, nil, "an icon-only target: no label made")
    local t = targetAt(40, 0, { icon = 111, label = "3" })
    c.Show(t)
    local label = c._test.label
    check(label ~= nil and label._shown and label._text == "3", "a label: drawn in the lens (" .. tostring(label and label._text) .. ")")
    eq(c._test.icon._shown, false, "...the icon hidden: the label wins over an icon")
    local p = label._points[1]
    check(p and p[1] == "CENTER" and p[2] == c._test.disc and p[5] == 1, "...centred on the disc, 1 up")
    t.label = "4"
    ticks(0.02)
    eq(label._text, "3", "the label changed: not set by a frame")
    c.Show(t)
    eq(label._text, "4", "...the next Show sets it")
    t.label = nil
    c.Show(t)
    check(not label._shown and c._test.icon._shown and c._test.icon._file == 111, "no label any more: the icon back")
    t.label = "5"
    c.SetStyle({ plain = true })
    check(label._shown and label._text == "5", "SetStyle dresses a changed label too")
    c.Show(plain)
    check(not label._shown and c._test.icon._shown, "another target without a label: the icon")
    c.Show(targetAt(40, 0, { icon = 111, label = "" }))
    check(not label._shown and c._test.icon._shown, "an empty label: the icon")
    c.Show(targetAt(40, 0, { icon = 111, label = 7 }))
    check(not label._shown and c._test.icon._shown, "a non-string label: the icon")
    c.Show(targetAt(40, 0, { icon = 111, label = WoW.MarkSecret("6", "label") }))
    check(not label._shown and c._test.icon._shown, "a secret label: the icon, never read")
    c.Show(targetAt(40, 0, { label = "8" }))
    check(label._shown and label._text == "8", "a label alone, no icon: drawn")
    -- One label per ring: made once, reused.
    c.Show(targetAt(40, 0, { label = "9" }))
    check(c._test.label == label and label._text == "9", "...the same label reused")
end

--------------------------------------------------------------------------------
-- r2: arrival per target, over the instance's
--------------------------------------------------------------------------------

do
    origin()
    local arrived = {}
    local function onArrive(t) arrived[#arrived + 1] = t end
    -- The instance arrives at 10; a route never does.
    local c = new({ near = false, arrive = 10, onArrive = onArrive })
    local route = targetAt(5, 0, { arrive = false })
    c.Show(route)
    check(shown(c) and #arrived == 0 and c.Target() == route, "arrive = false: drawn at 5 yards, never arrives")
    -- No instance arrive; a book's own 10.
    local d = new({ near = false, onArrive = onArrive })
    local book = targetAt(9, 0, { arrive = 10 })
    d.Show(book)
    check(#arrived == 1 and arrived[1] == book and d.Target() == nil, "the target's arrive 10, none on the instance: arrives at 9")
    -- The target's smaller arrive wins over the instance's.
    local e = new({ near = false, arrive = 10, onArrive = onArrive })
    local close = targetAt(5, 0, { arrive = 3 })
    e.Show(close)
    check(shown(e) and #arrived == 1, "the target's 3 over the instance's 10: shown at 5")
    walk(3, 0)
    e.Show(close)
    check(#arrived == 2 and arrived[2] == close, "...arrives at 2")
    -- Not yards: the instance's.
    origin()
    for _, case in ipairs({ { -1, "a negative arrive" }, { "10", "a string arrive" },
                            { WoW.MarkSecret(1, "arrive"), "a secret arrive" } }) do
        local f = new({ near = false, arrive = 10, onArrive = onArrive })
        local n = #arrived
        f.Show(targetAt(9, 0, { arrive = case[1] }))
        eq(#arrived, n + 1, case[2] .. ": the instance's 10, arrives at 9")
    end
end

done("test_states")
