-- Two addons, two rings at once: each instance's target, settings, callbacks,
-- widgets, position, hover and drag are its own; only the input frame (one
-- for all) and the public read-only tables are shared.
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

local lib = freshLibrary("NodeRadar")
local storeA, tipsA, tipsB, arrivedB = {}, 0, 0, 0
-- The consumers' homes (README): NodeRadar under the character, GlassPearls
-- to its left, PetStable to its right.
local A = lib:New({ home = { 0, -160 }, position = { get = function() return storeA.x, storeA.y end,
                                                       set = function(x, y) storeA.x, storeA.y = x, y end },
                    tooltip = function(tt) tipsA = tipsA + 1; tt:AddLine("A"); return true end })
local B = lib:New({ home = { -110, -160 }, size = "small", style = { plain = true }, near = false, arrive = 10,
                    onArrive = function() arrivedB = arrivedB + 1 end,
                    tooltip = function(tt) tipsB = tipsB + 1; tt:AddLine("B"); return true end })
local P = lib:New({ home = { 110, -160 } })

eq(#lib.instances, 3, "the library knows the three instances")
check(A.opts ~= B.opts and A.opts.home ~= B.opts.home and A.opts.style ~= B.opts.style, "each has its own options")
check(A.Show ~= B.Show, "each has its own methods (closures over itself)")
check(A._test.root ~= B._test.root and A._test.grip ~= B._test.grip and A._test.text ~= B._test.text, "...and its own widgets")

-- Both shown at once, both capsules readable.
local tA, tB = targetAt(40, 0, { icon = 1 }), targetAt(0, 25, { icon = 2 })
A.Show(tA)
B.Show(tB)
P.Show(targetAt(-50, 0))
check(A.IsShown() and B.IsShown() and P.IsShown(), "three rings shown at once")
eq(A._test.text._text, "40 yd", "A's capsule: A's distance")
eq(B._test.text._text, "25 yd", "B's capsule: B's distance")
eq(P._test.text._text, "50 yd", "P's capsule: P's distance")
check(A.Target() == tA and B.Target() == tB, "each its own target")
-- Each its own distance cache: the same whole yards on two rings, both written.
A.Show(tA)
local tP40 = targetAt(0, -40)
P.Show(tP40)
eq(P._test.text._text, "40 yd", "P at A's distance: P's capsule written too")
check(A._test.icon._file == 1 and B._test.icon._file == 2, "each its own icon")
check(A._test.rim._shown and not B._test.rim._shown, "A's rim, B's plain style")
check(near(A._test.body._scale, 1) and near(B._test.body._scale, 44 / 52), "A medium, B small")
-- The homes don't overlap, even at the large size.
local function span(c, size)
    local x = c._test.root._points[1][4]
    local half = lib.REACH * lib.SIZES[size] / lib.DISC
    return x - half, x + half
end
local la, ra = span(A, "large")
local lb, rb = span(B, "large")
local lp, rp = span(P, "large")
check(rb < la and ra < lp, ("the footprints apart at large: B %.0f..%.0f, A %.0f..%.0f, P %.0f..%.0f"):format(lb, rb, la, ra, lp, rp))

-- A setting on one never reaches the other.
A.SetSize("large")
check(near(A._test.body._scale, 60 / 52) and near(B._test.body._scale, 44 / 52), "A's size: A only")
A.SetStyle({ plain = true })
B.SetStyle({ tint = { 0.97, 0.97, 1 } })
check(not A._test.rim._shown and B._test.rim._shown, "each one's style: its own")
A.SetStyle({ tint = { 0.8, 0.62, 0.38 } })
A.SetLocked(true)
eq(B.locked, false, "A's lock: A only")
A.SetLocked(false)

-- Hover: each its own tooltip.
WoW.enter(A._test.disc)
check(GameTooltip:GetOwner() == A._test.disc and tipsA == 1 and tipsB == 0, "hovering A: A's tooltip")
WoW.leave(B._test.disc)
check(GameTooltip._shown, "leaving B: A's tooltip stays")
B.Show(targetAt(0, 30))
eq(tipsB, 0, "B's new target: B doesn't refresh A's tooltip")
A.Hide()
check(not GameTooltip._shown and B.IsShown(), "A hidden: its tooltip goes, B stays")
A.Show(tA)
WoW.enter(B._test.disc)
check(GameTooltip:GetOwner() == B._test.disc and tipsB == 1, "hovering B: B's tooltip")
ticks(0.02)
check(GameTooltip._shown and GameTooltip._lines[1] == "B", "a frame of A doesn't touch B's tooltip")
WoW.leave(B._test.disc)

-- Drag: A's grip and drag, B untouched.
WoW.altDown = true
A._test.hit._mouseOver = true
ticks(0.02)
check(A._test.grip._shown and not B._test.grip._shown, "Alt over A: A's grip only")
A._test.grip._scripts.OnDragStart(A._test.grip)
check(A._test.dragging() and not B._test.dragging(), "A drags, B doesn't")
local bPoints = B._test.root._points
B.Show(B.Target())
check(B._test.root._points ~= bPoints, "B re-placed at its Show while A drags")
WoW.dropAt = { 960 + 200, 540 - 100 }
A._test.grip._scripts.OnDragStop(A._test.grip)
check(storeA.x == 200 and storeA.y == -100, "A's drop in A's store")
check(B.posX == nil and P.posX == nil, "nothing stored for B or P")
eq(B._test.root._points[1][4], -110, "B where it was")
WoW.altDown = false

-- Arrival: B's, not A's.
walk(0, 25)
ticks(0.02)
check(arrivedB == 1 and B.Target() == nil and not B.IsShown(), "B arrived (its arrive = 10)")
check(A.Target() == tA and A.IsShown(), "A untouched")

done("test_isolation")
