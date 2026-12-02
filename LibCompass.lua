-- LibCompass-1.0: a compass ring under the character that points at one
-- target, for World of Warcraft: Forever (Interface 16001) addons. Extracted
-- from NodeRadar's Compass.lua (NodeRadar #29, #41, #50, #57; NodeRadar #143
-- is the plan this follows), which GlassPearls carried as a hand port.
--
-- The library draws and points; each addon decides what to point at, and
-- when. An instance is a ring: a target's icon on a dark lens, a thin rim
-- (tinted, or none in the plain style), an arrow outside the rim toward the
-- target with a highlight arc on the rim beneath, the distance in a capsule
-- below, an optional tooltip on hover (mouse motion only: clicks reach the
-- world), and Alt-drag to move it, clamped to the screen. From r2 (LibCompass
-- #2, for GlassPearls' routes): a short text label in the lens in place of the
-- icon, and arrival per target.
--
-- Measured by NodeRadar on 70450 (its docs/FOREVER-PROBE.md, "The compass,
-- first round"): GetPlayerFacing is counter-clockwise from north, 0 to 2pi;
-- a point's bearing from UnitPosition (north, west) is atan2(-east, north);
-- an arrow at bearing - facing points true. The facing is the character's,
-- not the camera's.
--
-- Several addons embed copies; the newest loaded wins (References\Docs\
-- EMBEDDED-LIBRARIES.md, section 5):
-- - every script, the shared input frame's OnEvent and every instance method
--   call lib.impl.<name> when they run, never a captured implementation;
-- - lib.impl, lib.instances, lib.inputFrame and every public table keep their
--   identity across copies (X = X or {}, filled in place);
-- - a newer copy fills only missing option keys and methods on older
--   instances, and never touches a frame (no repaint, no rebuild): a changed
--   builder doesn't retrofit rings already built;
-- - lib.ready = MINOR is the last line: New refuses a half-loaded copy.

local MAJOR, MINOR = "LibCompass-1.0", 2
local lib = LibStub:NewLibrary(MAJOR, MINOR)
if not lib then return end   -- an equal or newer copy is already loaded

-- The addon this copy is embedded in, passed by the client to every file its
-- XML loads. The winning copy's folder holds the textures its code names, so
-- the embed path is part of the contract; read at call time (the builder).
local HOST = ...
lib.MEDIA = HOST and ("Interface\\AddOns\\" .. HOST .. "\\Libs\\LibCompass-1.0\\Media\\")
    or "Interface\\AddOns\\LibCompass-1.0\\Media\\"

lib.impl = lib.impl or {}
lib.instances = lib.instances or {}
lib.events = lib.events or {}                 -- [event] = true once registered on lib.inputFrame
lib.eventFailures = lib.eventFailures or {}   -- refused registrations, reported to each instance
local I = lib.impl

local function fill(dst, src)
    for k, v in pairs(src) do dst[k] = v end
    return dst
end
-- Appends the names a list lacks (a public list grows, never shrinks).
local function append(list, names)
    local have = {}
    for _, v in ipairs(list) do have[v] = true end
    for _, v in ipairs(names) do
        if not have[v] then list[#list + 1] = v end
    end
    return list
end

--------------------------------------------------------------------------------
-- Public tables (filled in place)
--------------------------------------------------------------------------------

-- The look, built at medium and scaled to the size (the outer diameter).
lib.SIZES = fill(lib.SIZES or {}, { small = 44, medium = 52, large = 60 })   -- nothing under 44 (rough edges)
lib.DISC = 52      -- the medium diameter, what everything is built at
lib.ICON = 0.58    -- the icon, a share of the diameter
lib.ARROW = 16     -- the arrow's art at medium
-- CompassArrow's art: the apex 0.375 of its size above its centre, the base
-- 0.3125 below. Its base 1 unit outside the rim:
lib.ORBIT = lib.DISC / 2 + 1 + 0.3125 * lib.ARROW
lib.REACH = lib.ORBIT + 0.375 * lib.ARROW                    -- its farthest point, the apex
lib.PILL_TOP = lib.REACH + 3                                 -- the capsule 3 units below that
lib.PILL = fill(lib.PILL or {}, { 56, 18 })                  -- fixed: no width change with the number
lib.FOOT = lib.PILL_TOP + lib.PILL[2]                        -- the footprint's reach below the centre
-- The six textures in Media\ (file names fixed within 1.0).
lib.TEXTURES = append(lib.TEXTURES or {},
    { "CompassShadow", "CompassLens", "CompassRim", "CompassArc", "CompassArrow", "CompassPill" })
lib.CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- New's defaults; an instance keeps its own copy in inst.opts.
lib.DEFAULTS = fill(lib.DEFAULTS or {}, {
    size = "medium",
    style = { tint = { 0.80, 0.62, 0.38 } },  -- bronze
    home = { 0, -160 },                       -- under the character
    near = 15,                                -- yards
})
-- Every option New takes, and its type ("number|false": a number or false).
lib.OPTIONS = fill(lib.OPTIONS or {}, {
    size = "string", style = "table", home = "table", position = "table",
    near = "number|false", arrive = "number",
    onArrive = "function", policy = "function", tooltip = "function", report = "function",
})
-- The instance's methods, dot-called (compass.Show(target)).
lib.METHODS = append(lib.METHODS or {},
    { "Show", "Hide", "IsShown", "Target", "SetSize", "SetStyle", "SetLocked", "ResetPosition" })
-- The events the shared input frame listens to.
lib.INPUT_EVENTS = append(lib.INPUT_EVENTS or {}, { "MODIFIER_STATE_CHANGED", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" })

--------------------------------------------------------------------------------
-- Safe client readers: pcall'd, secrets tested before any other use, finite
-- numbers only. The library loads before any addon's Compat layer.
--------------------------------------------------------------------------------

local function secret(v)
    return type(issecretvalue) == "function" and issecretvalue(v) == true
end
local function num(v)
    if secret(v) or type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end
local function yes(v) return not secret(v) and v == true end

local TAU = 2 * math.pi
local function wrap(a) return (a + math.pi) % TAU - math.pi end

local function altDown()
    local ok, down = pcall(IsAltKeyDown)
    return ok and yes(down)
end

-- `level` is where the consumer's call is, counted from fail's caller (as
-- error's own level); each function that takes one passes level + 1 down.
local function fail(msg, level) error(MAJOR .. ": " .. msg, level + 1) end

--------------------------------------------------------------------------------
-- Options
--------------------------------------------------------------------------------

local function copyStyle(style, level)
    if type(style) ~= "table" then fail("style must be { tint = { r, g, b } } or { plain = true }", level) end
    for k in pairs(style) do
        if k ~= "tint" and k ~= "plain" then fail("style: unknown key " .. tostring(k), level) end
    end
    if style.plain == true then return { plain = true } end
    if style.plain ~= nil and style.plain ~= false then fail("style.plain must be true or false", level) end
    local t = style.tint
    if type(t) ~= "table" or not (num(t[1]) and num(t[2]) and num(t[3])) then
        fail("style.tint must be { r, g, b }, three numbers", level)
    end
    return { tint = { t[1], t[2], t[3] } }
end

local function checkSize(size, level)
    if type(size) ~= "string" or not lib.SIZES[size] then
        fail("unknown size " .. tostring(size) .. ' (use "small", "medium" or "large")', level)
    end
end

-- A checked copy of opts, with the defaults for what it leaves out.
function I.Options(opts, level)
    if opts == nil then opts = {} end
    if type(opts) ~= "table" then fail("New takes an options table, got " .. type(opts), level) end
    local o = {}
    for k, v in pairs(opts) do
        local want = lib.OPTIONS[k]
        if not want then fail("unknown option " .. tostring(k), level) end
        local ok = type(v) == want or (want == "number|false" and (v == false or type(v) == "number"))
        if not ok then fail("option " .. k .. " must be a " .. want .. ", got " .. type(v), level) end
        o[k] = v
    end
    if o.size ~= nil then checkSize(o.size, level + 1) end
    if o.style ~= nil then o.style = copyStyle(o.style, level + 1) end
    if o.home ~= nil then
        if not (num(o.home[1]) and num(o.home[2])) then fail("home must be { x, y }, two numbers", level) end
        o.home = { o.home[1], o.home[2] }
    end
    if o.position ~= nil and not (type(o.position.get) == "function" and type(o.position.set) == "function") then
        fail("position must be { get = function, set = function }", level)
    end
    if type(o.near) == "number" and not (num(o.near) and o.near > 0) then fail("near must be yards above 0, or false", level) end
    if o.arrive ~= nil and not (num(o.arrive) and o.arrive >= 0) then fail("arrive must be yards, 0 or more", level) end
    I.FillDefaults(o)
    return o
end

-- Missing keys only (== nil), deep-copied: an instance never shares a table
-- with the defaults or with another instance.
function I.FillDefaults(o)
    for k, v in pairs(lib.DEFAULTS) do
        if o[k] == nil then
            if k == "style" then
                o[k] = copyStyle(v, 1)
            elseif type(v) == "table" then
                o[k] = fill({}, v)
            else
                o[k] = v
            end
        end
    end
end

function I.Report(inst, text, kind)
    local report = inst.opts and inst.opts.report
    if report then pcall(report, tostring(text), kind) end
end

--------------------------------------------------------------------------------
-- The instance
--------------------------------------------------------------------------------

-- The colon-called entry point; a dot call errors (opts would land in self).
function lib:New(opts)
    if self ~= lib then
        error(MAJOR .. ': call it as LibStub("LibCompass-1.0"):New(opts), with a colon', 2)
    end
    local _, active = LibStub:GetLibrary(MAJOR)
    if lib.ready ~= active then
        error(MAJOR .. ": the loaded copy (MINOR " .. tostring(active) .. ") did not finish loading"
            .. " (ready = " .. tostring(lib.ready) .. "); see the first error this session", 2)
    end
    local inst = lib.impl.New(opts, 3)
    return inst
end

function I.New(opts, level)
    local inst = { opts = I.Options(opts, level + 1), locked = false }
    I.Bind(inst)
    I.Build(inst)
    table.insert(lib.instances, inst)
    for _, why in ipairs(lib.eventFailures) do I.Report(inst, why, "events") end
    return inst
end

-- The instance's methods: each a closure over the instance that looks up
-- lib.impl[name] when it runs. Only missing ones are added (an upgrade adds
-- what a newer copy has; the old ones already dispatch to it).
function I.Bind(inst)
    for _, name in ipairs(lib.METHODS) do
        if inst[name] == nil then
            inst[name] = function(...) return lib.impl[name](inst, ...) end
        end
    end
end

-- Upgrading in place: what this copy adds, nothing else (no widget call).
function I.Migrate(inst)
    if type(inst) ~= "table" then return end
    if type(inst.opts) == "table" then I.FillDefaults(inst.opts) end
    I.Bind(inst)
end

--------------------------------------------------------------------------------
-- The ring: a fixed root on UIParent, a body scaled to the size, our own art
--------------------------------------------------------------------------------

local function layer(parent, file, size, drawLayer, sub)
    local t = parent:CreateTexture(nil, drawLayer, nil, sub)
    t:SetSize(size, size)
    t:SetPoint("CENTER", parent, "CENTER")
    t:SetTexture(lib.MEDIA .. file)
    return t
end

function I.Build(inst)
    local DISC = lib.DISC
    local home = inst.opts.home
    local w = {}
    inst.w = w
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetSize(1, 1)
    root:SetPoint("CENTER", UIParent, "CENTER", home[1], home[2])
    root:EnableMouse(false)
    root:Hide()
    local body = CreateFrame("Frame", nil, root)
    body:SetSize(DISC, DISC)
    body:SetPoint("CENTER", root, "CENTER")
    body:EnableMouse(false)
    -- The shadow, separating the widget from the ground: a little larger, nudged down.
    local shadow = layer(body, "CompassShadow.tga", DISC * 1.25, "BACKGROUND", -8)
    shadow:ClearAllPoints()
    shadow:SetPoint("CENTER", body, "CENTER", 0, -2)
    -- The disc: the lens, the icon, the rim, the arc. Mouse motion only (the tooltip).
    local disc = CreateFrame("Frame", nil, body)
    disc:SetSize(DISC, DISC)
    disc:SetPoint("CENTER", body, "CENTER")
    local lens = layer(disc, "CompassLens.tga", DISC, "BACKGROUND")
    local icon = disc:CreateTexture(nil, "ARTWORK")
    icon:SetSize(DISC * lib.ICON, DISC * lib.ICON)
    icon:SetPoint("CENTER", disc, "CENTER")
    local mask = disc:CreateMaskTexture()
    mask:SetTexture(lib.CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(icon)
    icon:AddMaskTexture(mask)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local rim = layer(disc, "CompassRim.tga", DISC, "OVERLAY", 1)
    local arc = layer(disc, "CompassArc.tga", DISC, "OVERLAY", 2)    -- turned around the disc's centre
    -- The arrow, on its own frame over the disc.
    local over = CreateFrame("Frame", nil, body)
    over:SetAllPoints(body)
    over:SetFrameLevel(disc:GetFrameLevel() + 2)
    over:EnableMouse(false)
    local arrow = over:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(lib.ARROW, lib.ARROW)
    arrow:SetTexture(lib.MEDIA .. "CompassArrow.tga")
    -- The capsule: fixed size, cropped to the art's capsule (2..126 x 12..52 of 128 x 64).
    local pill = CreateFrame("Frame", nil, body)
    pill:SetSize(lib.PILL[1], lib.PILL[2])
    pill:SetPoint("TOP", body, "CENTER", 0, -lib.PILL_TOP)
    pill:EnableMouse(false)
    local pillArt = pill:CreateTexture(nil, "BACKGROUND")
    pillArt:SetAllPoints(pill)
    pillArt:SetTexture(lib.MEDIA .. "CompassPill.tga")
    pillArt:SetTexCoord(2 / 128, 126 / 128, 12 / 64, 52 / 64)
    local text = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", pill, "CENTER")
    -- Moving it: Alt-drag. The hit area is the footprint, the arrow's reach
    -- above the centre to the capsule's bottom below it (it takes no mouse:
    -- it's only asked IsMouseOver); the grip over it takes clicks, and is
    -- shown only while Alt is held over the compass.
    local hit = CreateFrame("Frame", nil, body)
    hit:SetSize(2 * lib.REACH, lib.REACH + lib.FOOT)
    hit:SetPoint("TOP", body, "CENTER", 0, lib.REACH)
    hit:EnableMouse(false)
    local grip = CreateFrame("Frame", nil, hit)
    grip:SetAllPoints(hit)
    grip:SetFrameLevel(over:GetFrameLevel() + 1)             -- above the arrow
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    grip:Hide()
    local gripFill = grip:CreateTexture(nil, "BACKGROUND")
    gripFill:SetAllPoints(grip)
    gripFill:SetColorTexture(0, 0, 0, 0.45)
    local gripText = grip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    gripText:SetPoint("CENTER", body, "CENTER")
    gripText:SetText("Drag to move")
    root:SetMovable(true)

    -- Every script dispatches through lib.impl when it runs.
    disc:SetScript("OnEnter", function() return lib.impl.OnEnter(inst) end)
    disc:SetScript("OnLeave", function() return lib.impl.OnLeave(inst) end)
    disc:EnableMouse(false)
    disc:SetMouseMotionEnabled(inst.opts.tooltip ~= nil)   -- no tooltip: no mouse at all
    disc:SetMouseClickEnabled(false)
    grip:SetScript("OnDragStart", function() return lib.impl.OnDragStart(inst) end)
    grip:SetScript("OnDragStop", function() return lib.impl.OnDragStop(inst) end)
    grip:SetScript("OnHide", function() return lib.impl.OnGripHide(inst) end)
    grip:SetScript("OnMouseDown", function() return lib.impl.OnGripMouseDown(inst) end)   -- a click stays on it
    root:SetScript("OnUpdate", function() return lib.impl.OnUpdate(inst) end)

    w.root, w.body, w.shadow, w.disc, w.lens, w.icon, w.mask, w.rim, w.arc = root, body, shadow, disc, lens, icon, mask, rim, arc
    w.over, w.arrow, w.pill, w.pillArt, w.text = over, arrow, pill, pillArt, text
    w.hit, w.grip, w.gripFill, w.gripText = hit, grip, gripFill, gripText

    -- TEST-ONLY, not part of the contract (README): the widgets and three
    -- seams, each dispatching through lib.impl when called.
    inst._test = {
        root = root, body = body, disc = disc, arrow = arrow, arc = arc, rim = rim, lens = lens, icon = icon,
        shadow = shadow, pill = pill, text = text, hit = hit, grip = grip,
        dragging = function() return lib.impl.TestDragging(inst) end,
        frame = function() return lib.impl.Frame(inst) end,
        place = function() return lib.impl.Place(inst) end,
    }
end

--------------------------------------------------------------------------------
-- The shared input frame: created once, its events registered once each
--------------------------------------------------------------------------------

if not lib.inputFrame then
    lib.inputFrame = CreateFrame("Frame")
    lib.inputFrame:SetScript("OnEvent", function(_, event, ...) return lib.impl.OnInput(event, ...) end)
end
for _, event in ipairs(lib.INPUT_EVENTS) do
    if not lib.events[event] then
        lib.events[event] = true
        local ok, res = pcall(lib.inputFrame.RegisterEvent, lib.inputFrame, event)
        if not ok or res == false then
            lib.eventFailures[#lib.eventFailures + 1] = "event " .. event .. ": " .. (ok and "refused" or tostring(res))
        end
    end
end

-- Alt pressed or let go: each instance's grip. The UI's scale or the
-- display's size changed: a drag under way ended, then placed again so it
-- stays on screen.
function I.OnInput(event, key)
    for _, inst in ipairs(lib.instances) do
        if event == "MODIFIER_STATE_CHANGED" then
            if not secret(key) and (key == "LALT" or key == "RALT") then I.UpdateGrip(inst) end
        elseif inst.w then
            I.StopDrag(inst)
            inst.w.grip:Hide()
            I.Place(inst)
        end
    end
end

--------------------------------------------------------------------------------
-- Placing and moving it
--------------------------------------------------------------------------------

function I.Scale(inst)
    local size = lib.SIZES[inst.opts.size] or lib.SIZES.medium
    return size / lib.DISC
end

-- An offset from UIParent's centre kept so the whole footprint, at the size
-- now, is on UIParent. The root is a 1-unit frame, the footprint its scaled
-- child's.
function I.Clamp(inst, x, y)
    local w, h = num(UIParent:GetWidth()), num(UIParent:GetHeight())
    if not (w and h) then return x, y end
    local s = I.Scale(inst)
    local side, up, down = lib.REACH * s, lib.REACH * s, lib.FOOT * s
    return math.max(-w / 2 + side, math.min(w / 2 - side, x)), math.max(-h / 2 + down, math.min(h / 2 - up, y))
end

-- The offset stored: the addon's store (position.get), or the instance's own
-- memory; nil, nil means home.
function I.Stored(inst)
    local store, x, y = inst.opts.position, nil, nil
    if store then
        local ok
        ok, x, y = pcall(store.get)
        if not ok then
            I.Report(inst, x, "position")
            return nil, nil
        end
    else
        x, y = inst.posX, inst.posY
    end
    x, y = num(x), num(y)
    if x and y then return x, y end
    return nil, nil
end

function I.Store(inst, x, y)
    local store = inst.opts.position
    if store then
        local ok, err = pcall(store.set, x, y)
        if not ok then I.Report(inst, err, "position") end
    else
        inst.posX, inst.posY = x, y
    end
end

-- The root where it's stored (else home), clamped. Not during a drag.
function I.Place(inst)
    local w = inst.w
    if not w or inst.dragging then return end
    local x, y = I.Stored(inst)
    if not (x and y) then
        local home = inst.opts.home or lib.DEFAULTS.home
        x, y = home[1], home[2]
    end
    x, y = I.Clamp(inst, x, y)
    w.root:ClearAllPoints()
    w.root:SetPoint("CENTER", UIParent, "CENTER", x, y)
end

-- A drag ends: stopped, its spot read (the root's centre minus UIParent's,
-- both in UIParent's units, the root at scale 1 under it), clamped, stored,
-- placed. Idempotent: the grip's OnHide calls it too.
function I.StopDrag(inst)
    local w = inst.w
    if not w or not inst.dragging then return end
    inst.dragging = false
    w.root:StopMovingOrSizing()
    local rx, ry = w.root:GetCenter()
    local ux, uy = UIParent:GetCenter()
    rx, ry, ux, uy = num(rx), num(ry), num(ux), num(uy)
    if rx and ry and ux and uy then
        I.Store(inst, I.Clamp(inst, rx - ux, ry - uy))
    end
    I.Place(inst)
end

-- The grip from live input (never one key event: a missed key-up can't leave
-- it on): Alt held over the shown compass, not locked. A drag ends when Alt
-- is let go or the lock is set; the mouse leaving the compass doesn't end it.
function I.UpdateGrip(inst)
    local w = inst.w
    if not w then return end
    if inst.dragging then
        if not altDown() or inst.locked then
            I.StopDrag(inst)
            w.grip:Hide()
        end
        return
    end
    local want = altDown() and not inst.locked and w.root:IsVisible() and yes(w.hit:IsMouseOver())
    w.grip:SetShown(want and true or false)
end

function I.OnDragStart(inst)
    if inst.locked or not inst.w then return end
    inst.dragging = true
    inst.w.root:StartMoving()
end
function I.OnDragStop(inst)
    I.StopDrag(inst)
    I.UpdateGrip(inst)
end
function I.OnGripHide(inst) I.StopDrag(inst) end
function I.OnGripMouseDown() end
function I.TestDragging(inst) return inst.dragging == true end

--------------------------------------------------------------------------------
-- The tooltip: its lifecycle here, its content the addon's
--------------------------------------------------------------------------------

function I.OwnsTooltip(inst)
    if not (inst.w and GameTooltip) then return false end
    local ok, owner = pcall(GameTooltip.GetOwner, GameTooltip)
    return ok and owner == inst.w.disc
end

-- Over the disc: the addon's tooltip for the target, or none. A falsy return
-- or an error hides it (an error is reported, kind "tooltip").
function I.SetTooltip(inst)
    local fn, t = inst.opts.tooltip, inst.target
    if not (fn and t and inst.w) then
        if I.OwnsTooltip(inst) then GameTooltip:Hide() end
        return
    end
    GameTooltip:SetOwner(inst.w.disc, "ANCHOR_TOP")
    local ok, shown = pcall(fn, GameTooltip, t)
    if not ok then
        I.Report(inst, shown, "tooltip")
        GameTooltip:Hide()
        return
    end
    if not shown then
        GameTooltip:Hide()
        return
    end
    GameTooltip:Show()
end

function I.OnEnter(inst) I.SetTooltip(inst) end
function I.OnLeave(inst)
    if I.OwnsTooltip(inst) then GameTooltip:Hide() end
end

--------------------------------------------------------------------------------
-- Dressing: the style, the size, the icon
--------------------------------------------------------------------------------

-- The rim's tint, or the plain style (no rim, no arc).
function I.ApplyStyle(inst)
    local w = inst.w
    if not w then return end
    local style = inst.opts.style or {}
    local tint = not style.plain and style.tint or nil
    w.rim:SetShown(tint ~= nil)
    w.arc:SetShown(tint ~= nil)
    if tint then w.rim:SetVertexColor(tint[1], tint[2], tint[3]) end
end

-- The target's label (r2): a non-empty plain string, else nil (a secret, a
-- non-string, "": no label).
local function labelOf(t)
    local v = t.label
    if secret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

-- The lens's label (r2), made on first use: never in Build (a ring an older
-- copy built has none, and a newer copy never touches a frame while loading).
function I.Label(inst)
    local w = inst.w
    if not w.label then
        local label = w.disc:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        label:SetPoint("CENTER", w.disc, "CENTER", 0, 1)
        w.label = label
        if inst._test then inst._test.label = label end
    end
    return w.label
end

-- The lens: the target's label in place of its icon when it has one (the
-- label wins over an icon), else its icon. Set when the target table, its
-- icon or its label changed.
function I.DressIcon(inst)
    local t, w = inst.target, inst.w
    if not (t and w) then return end
    local label = labelOf(t)
    if t ~= inst.iconFor or t.icon ~= inst.iconValue or label ~= inst.labelValue then
        inst.iconFor, inst.iconValue, inst.labelValue = t, t.icon, label
        if label then
            w.icon:Hide()
            local fs = I.Label(inst)
            fs:SetText(label)
            fs:Show()
            inst.labelShown = true
        else
            -- Back from a label only: an icon-only ring makes the calls it always made.
            if inst.labelShown then
                inst.labelShown = false
                w.label:Hide()
                w.icon:Show()
            end
            w.icon:SetTexture(t.icon)
        end
    end
end

-- At each Show: the style, the size, the place (an outside change to the
-- store takes effect here), the icon; an owned tooltip follows a new target
-- table under a still cursor.
function I.Dress(inst)
    I.ApplyStyle(inst)
    inst.w.body:SetScale(I.Scale(inst))
    I.Place(inst)
    I.DressIcon(inst)
    if inst.target ~= inst.dressedFor then
        inst.dressedFor = inst.target
        if I.OwnsTooltip(inst) then I.SetTooltip(inst) end
    end
end

--------------------------------------------------------------------------------
-- Each frame
--------------------------------------------------------------------------------

-- Hidden for now, the target kept: the grip (its OnHide ends a drag under
-- way), the frame (its OnUpdate stops), the distance cache, an owned tooltip.
-- Only the addon's next Show wakes it.
function I.Conceal(inst)
    local w = inst.w
    if not w then return end
    w.grip:Hide()
    w.root:Hide()
    inst.shownDist = nil
    if I.OwnsTooltip(inst) then GameTooltip:Hide() end
end

-- The player this frame: { north, west, instance, facing } (one table per
-- instance, valid during the frame), or nil when the position or the facing
-- can't be read.
function I.Here(inst)
    local ok, n, w, _, instance = pcall(UnitPosition, "player")
    if not ok then return nil end
    n, w = num(n), num(w)
    local okF, f = pcall(GetPlayerFacing)
    f = okF and num(f) or nil
    if not (n and w and f) then return nil end
    local here = inst.here or {}
    inst.here = here
    here.north, here.west, here.instance, here.facing = n, w, num(instance), f
    return here
end

-- The target's spot: target.position(target, here), or its north and west.
-- nil hides (no spot in the player's domain, an error, a non-number).
function I.Spot(inst, t, here)
    local fn = t.position
    if fn ~= nil then
        local ok, n, w = pcall(fn, t, here)
        if not ok then
            I.Report(inst, n, "position")
            return nil
        end
        n, w = num(n), num(w)
        if n and w then return n, w end
        return nil
    end
    local n, w = num(t.north), num(t.west)
    if n and w then return n, w end
    return nil
end

-- Arrived: the target cleared and the ring hidden, then onArrive(target),
-- once. Cleared first, so a Show from inside onArrive (the next target) is
-- kept, and a re-entrant evaluation can't arrive twice.
function I.Arrive(inst, t)
    inst.target = nil
    I.Conceal(inst)
    local cb = inst.opts.onArrive
    if cb then
        local ok, err = pcall(cb, t)
        if not ok then I.Report(inst, err, "arrive") end
    end
end

-- One evaluation, in this order: the player's position and facing, the
-- target's instance, the policy, arrival, the near band, then the arrow and
-- the arc at (bearing - facing) and the distance.
function I.Frame(inst)
    local w = inst.w
    if not w then return end
    local t = inst.target
    if not t then return I.Conceal(inst) end
    local here = I.Here(inst)
    if not here then return I.Conceal(inst) end
    if t.instance ~= nil and t.instance ~= here.instance then return I.Conceal(inst) end
    local policy = inst.opts.policy
    if policy then
        local ok, go = pcall(policy, t, here)
        if not ok then I.Report(inst, go, "policy") end
        if not (ok and go) then return I.Conceal(inst) end
    end
    local tn, tw = I.Spot(inst, t, here)
    if not tn then return I.Conceal(inst) end
    local north, east = tn - here.north, -(tw - here.west)
    local d = math.sqrt(north * north + east * east)
    -- Arrival: the target's own (r2: yards, or false for never), else the instance's.
    -- A secret, a non-number or a negative one: the instance's (tested for a secret before any compare).
    local arrive = t.arrive
    if secret(arrive) or (arrive ~= false and not (num(arrive) and arrive >= 0)) then arrive = inst.opts.arrive end
    if arrive and d <= arrive then return I.Arrive(inst, t) end
    local near = inst.opts.near
    if near and not t.keepNear and d <= near then return I.Conceal(inst) end
    local a = wrap(math.atan2(-east, north) - here.facing)   -- counter-clockwise from straight ahead
    local orbit = lib.ORBIT
    w.arrow:ClearAllPoints()
    w.arrow:SetPoint("CENTER", w.body, "CENTER", -orbit * math.sin(a), orbit * math.cos(a))
    w.arrow:SetRotation(a)
    w.arc:SetRotation(a)
    local whole = math.floor(d + 0.5)
    if whole ~= inst.shownDist then
        inst.shownDist = whole
        w.text:SetText(whole .. " yd")
    end
    I.UpdateGrip(inst)                                         -- after the show-or-hide decision
end

function I.OnUpdate(inst) I.Frame(inst) end

--------------------------------------------------------------------------------
-- The methods
--------------------------------------------------------------------------------

-- Sets or keeps the target, dresses, shows, and evaluates once before
-- returning (an ineligible target or a stale angle never draws for a frame).
function I.Show(inst, target)
    if type(target) ~= "table" then fail("Show takes the target table, got " .. type(target), 3) end
    if not inst.w then return end
    inst.target = target
    I.Dress(inst)
    inst.w.root:Show()
    I.Frame(inst)
end

-- No target, hidden.
function I.Hide(inst)
    inst.target = nil
    I.Conceal(inst)
end

function I.IsShown(inst)
    return inst.w ~= nil and inst.w.root:IsShown() == true
end

function I.Target(inst) return inst.target end

-- A size: scaled now, re-placed (the footprint's clamp at the new size).
function I.SetSize(inst, size)
    checkSize(size, 4)
    inst.opts.size = size
    if not inst.w then return end
    inst.w.body:SetScale(I.Scale(inst))
    I.Place(inst)
    I.DressIcon(inst)
end

-- A style: the rim and the arc now.
function I.SetStyle(inst, style)
    inst.opts.style = copyStyle(style, 4)
    I.ApplyStyle(inst)
    I.DressIcon(inst)
end

-- The lock set or lifted: a drag under way ends, the grip follows.
function I.SetLocked(inst, locked)
    inst.locked = locked and true or false
    I.UpdateGrip(inst)
end

-- Back home, shown or not: a drag ended, the store cleared, placed.
function I.ResetPosition(inst)
    I.StopDrag(inst)
    I.Store(inst, nil, nil)
    I.Place(inst)
end

-- Upgrading in place: older instances get what this copy adds, nothing else.
for _, inst in ipairs(lib.instances) do lib.impl.Migrate(inst) end

lib.ready = MINOR
