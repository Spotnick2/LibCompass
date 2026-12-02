-- Every widget method the library calls must exist on this client.
--
-- A method the pinned build lacks on one widget type can still answer on the
-- stub (an implementation another type uses), so a call to it would
-- otherwise pass silently. This exercises the library (build, show, every
-- frame, every hide, the tooltip, the grip and a drag, the style and the
-- size, the input events, arrival), then checks each recorded "Type:Method"
-- against the build's widget methods with WowTestKit's Kit.checkMethods.
-- Only the library's calls are kept: the test's own calls are cleared.
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

local lib = freshLibrary("NodeRadar")
WoW.methodsCalled = {}
local store = {}
local c = lib:New({ position = { get = function() return store.x, store.y end, set = function(x, y) store.x, store.y = x, y end },
                    tooltip = function() return true end })
local t = targetAt(40, 0)
c.Show(t)
ticks(0.02, 2)
WoW.enter(c._test.disc)
WoW.leave(c._test.disc)
WoW.altDown = true
c._test.hit._mouseOver = true
WoW.fire("MODIFIER_STATE_CHANGED", "LALT", 1)
c._test.grip._scripts.OnDragStart(c._test.grip)
WoW.dropAt = { 1000, 500 }
c._test.grip._scripts.OnDragStop(c._test.grip)
c._test.grip._scripts.OnMouseDown(c._test.grip)
WoW.fire("UI_SCALE_CHANGED")
c.SetStyle({ plain = true })
c.SetStyle({ tint = { 1, 1, 1 } })
c.SetSize("small")
c.SetLocked(true)
c.ResetPosition()
walk(30, 0)
ticks(0.02)                                                -- inside near: hidden
c.Show(t)
c.Hide()
local a = lib:New({ near = false, arrive = 10, onArrive = function() end })
a.Show(targetAt(5, 0))

local recorded = Kit.checkMethods()
check(recorded >= 30, "the exercise reached the build, the frame, the tooltip, the grip and the drag (" .. recorded .. " recorded)")
done("test_methods")
