-- wow_stubs.lua: LibCompass's part of the WoW: Forever mock for its Lua 5.1
-- tests. dofile("tests/wow_stubs.lua") FIRST in every test; drive it via the
-- WoW table.
--
-- The mechanics are WowTestKit's core (tests/kit.lua loads it at the commit
-- and build tests/kit.pin names; its README is the reference): strict
-- globals, CreateFrame and the widget method recorder (WoW.methodsCalled,
-- checked by Kit.checkMethods) with each widget's call log (w._log), events
-- checked against the build, OnShow / OnHide, OnUpdate ticks (WoW.tick),
-- timers, hooksecurefunc, secrets (WoW.Secret). This file adds only what the
-- library, its tests and the frozen NodeRadar compass (test_parity) use
-- beyond them, each global confirmed in the build's lists.
--
-- What it models, on purpose:
-- - The PLAYER: WoW.pos = { north, west, instance } as UnitPosition returns
--   it (north first, then west, then z, then the instance), WoW.facing for
--   GetPlayerFacing; WoW.posSecret / WoW.facingSecret make them secret
--   (proxies), WoW.posMarked a secret north that is still a number,
--   WoW.posError / WoW.facingError make the call throw.
-- - ALT: IsAltKeyDown reads WoW.altDown (true, false or a secret).
-- - MOVING a frame (NodeRadar's model, its #57): StartMoving marks it;
--   StopMovingOrSizing leaves its centre where the test dropped it
--   (WoW.dropAt = { x, y } in UIParent's units) or where it was. GetCenter:
--   UIParent's is the screen's middle, a dropped frame's its drop, else its
--   CENTER anchor's frame's centre plus the offsets. UIParent is 1920 x 1080.
-- - GameTooltip, fresh each reset, hidden, with FrameXML's SetItemByID (a
--   TooltipDataHandlerMixin method in Lua: it sets the item and shows it).
-- - Textures keep SetRotation and SetTexCoord (t._rotation, t._texCoord);
--   frames keep RegisterForDrag (f._drag).

dofile("tests/kit.lua")
local Methods = WoW.Methods

function Methods.SetRotation(t, radians) t._rotation = radians end
function Methods.SetTexCoord(t, ...) t._texCoord = { ... } end
function Methods.RegisterForDrag(f, ...) f._drag = { ... } end

function Methods.StopMovingOrSizing(w)
    w._moving, w._sizing, w._sizingPoint = false, false, nil
    if WoW.dropAt then w._center = { WoW.dropAt[1], WoW.dropAt[2] }; WoW.dropAt = nil end
end
function Methods.GetCenter(w)
    if w == UIParent then return UIParent._width / 2, UIParent._height / 2 end
    if w._center then return w._center[1], w._center[2] end
    local p = w._points[#w._points]
    if p and p[1] == "CENTER" and type(p[2]) == "table" and (p[3] == nil or p[3] == "CENTER") then
        local cx, cy = Methods.GetCenter(p[2])
        if cx then return cx + (p[4] or 0), cy + (p[5] or 0) end
    end
end
-- A re-anchor forgets a drop (the frame is where its anchor says again).
local setPoint = Methods.SetPoint
function Methods.SetPoint(w, ...)
    w._center = nil
    return setPoint(w, ...)
end

-- FrameXML's GameTooltip:SetItemByID (TooltipDataHandlerMixin, Lua: not in
-- the dump's widget walk).
Kit.allowMethods({ ["GameTooltip:SetItemByID"] = "TooltipDataHandlerMixin (Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua), Lua" })
function Methods.SetItemByID(t, id) t._item = id; t._shown = true; return true end

-- The player.
function UnitPosition(unit)
    if unit ~= "player" then return nil end
    if WoW.posError then error("UnitPosition failed") end
    if not WoW.pos then return nil end
    if WoW.posSecret then return WoW.Secret("north"), WoW.Secret("west"), 0, WoW.pos[3] end
    -- A secret that keeps its type (a number), as the client's do.
    if WoW.posMarked then return WoW.MarkSecret(WoW.pos[1] + 0.000123, "north"), WoW.pos[2], 0, WoW.pos[3] end
    return WoW.pos[1], WoW.pos[2], 0, WoW.pos[3]
end
function GetPlayerFacing()
    if WoW.facingError then error("GetPlayerFacing failed") end
    if WoW.facingSecret then return WoW.Secret("facing") end
    return WoW.facing
end
function IsAltKeyDown() return WoW.altDown end
-- The frozen NodeRadar compass reads these (test_parity).
function UnitOnTaxi(unit) return unit == "player" and WoW.onTaxi == true end
function UnitIsDeadOrGhost(unit) return unit == "player" and WoW.dead == true end

table.insert(WoW.onReset, function()
    WoW.now = 1000
    WoW.pos, WoW.facing = { 0, 0, 1 }, 0
    WoW.posSecret, WoW.facingSecret, WoW.posError, WoW.facingError = false, false, false, false
    WoW.posMarked = false
    WoW.altDown = false
    WoW.dropAt = nil
    WoW.dead, WoW.onTaxi = false, false
    UIParent._width, UIParent._height, UIParent._shown = 1920, 1080, true
    GameTooltip = WoW.newWidget("GameTooltip", UIParent, "GameTooltip")
    GameTooltip._strata = "TOOLTIP"
    GameTooltip._shown = false
end)

-- A fresh client: no LibStub, so the next load starts the library from scratch.
function WoW.resetLibStub()
    rawset(_G, "LibStub", nil)
end

WoW.reset()

-- Strict globals: any read of an undefined global is an error, except these.
Kit.strict({
    LibStub = true,           -- the bundled file checks for an earlier copy
    LIBCOMPASS_MARK = true,   -- the synthetic newer copy's call counters (test_upgrade)
    NodeRadar = true,         -- the frozen compass's namespace (test_parity sets it first)
})
