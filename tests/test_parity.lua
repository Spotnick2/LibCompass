-- Behaviour parity: the library draws exactly what NodeRadar's compass drew
-- (frozen unchanged as tests/fixtures/NodeRadar-Compass.lua, NodeRadar main
-- e59c198, Compass.lua), for the same scenarios.
--
-- Each scenario runs twice, each time in a fresh client: once through the
-- frozen file, driven by a small fake NodeRadar namespace (db, API, Icons,
-- Alert, Share, Learn, Track) through Reconcile, Restyle, UpdateGrip,
-- ResetPosition, Reset and its _test handles; once through the library,
-- driven the way NodeRadar's adapter will drive it (Show, Hide, SetStyle,
-- SetSize, SetLocked, ResetPosition; NodeRadar's freshness, death and taxi
-- as the policy; its height rule as keepNear; its item tooltip; its db as the
-- position store).
--
-- Compared after every step: each compass widget's state (anchors, size,
-- scale, visibility, texture, tex coords, rotation, tint, text, layers and
-- sublevels, masks, frame level, mouse, motion and click flags, drag,
-- movable, scripts present), the target, the stored position, and the
-- tooltip (shown, and while shown its owner, anchor and item). Compared at
-- the end of an EXACT scenario: every call on every compass widget, in order,
-- with its arguments (widgets by their place in the tree, the media folder
-- and functions normalised), the build's calls included.
--
-- The legitimate differences, on purpose:
-- - The icon: NodeRadar set the icon's texture at every sweep; the library
--   sets it only when the target table or its icon changed (the issue's
--   States). A SetTexture on the icon that sets the texture it already has
--   is dropped from both sides' logs.
-- - Restyle (a style or size change): NodeRadar re-dressed everything and
--   evaluated a frame; the library's SetStyle and SetSize apply their own
--   part at once. Those scenarios compare state only (STATE).
-- - The tooltip's calls: with no item, NodeRadar hid an owned tooltip
--   without re-owning it; the library sets the owner, then hides it on the
--   function's false. The library also calls Show after a true return
--   (SetItemByID already shows it). So the tooltip's state is compared, not
--   its calls, and its owner only while it's shown.
-- - The input frame: NodeRadar's own, the library's one shared frame; the
--   event wiring is tested in test_states and test_upgrade.
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

local FIXTURE = "tests/fixtures/NodeRadar-Compass.lua"
local NR_MEDIA = "Interface\\AddOns\\NodeRadar\\Media\\"
local ITEMS = { Silverleaf = 765, Earthroot = 2449 }        -- "Mystery" has none
local YELLOW = { 1, 0.82, 0 }
local TINTS = { glass = { 0.97, 0.97, 1 }, bronze = { 0.80, 0.62, 0.38 }, yellow = YELLOW }
local function styleFor(name)
    return TINTS[name] and { tint = TINTS[name] } or { plain = true }
end

local function fresh()
    WoW.reset()
    WoW.resetLibStub()
    rawset(_G, "NodeRadar", nil)
end

-- A record `dn` yards north and `de` east of the player now.
local function record(id, name, dn, de)
    return { id = id, name = name, icon = 1000 + id, north = WoW.pos[1] + dn, west = WoW.pos[2] - de }
end

--------------------------------------------------------------------------------
-- The two sides
--------------------------------------------------------------------------------

local function original()
    fresh()
    local env = { fresh = true, style = "bronze", records = {} }
    local NR = { db = { enabled = true, compass = true, marker = false, compassSize = "medium", compassLock = false,
                        interval = 2 },
                 DEFAULTS = { compassSize = "medium" } }
    NR.API = {
        Num = function(v) if type(v) == "number" and not issecretvalue(v) then return v end end,
        Yes = function(v) return not issecretvalue(v) and v == true end,
        Dead = function() return WoW.dead == true end,
        RegisterEvents = function(frame, list)
            for _, e in ipairs(list) do frame:RegisterEvent(e) end
            return true
        end,
        LocalFresh = function(last) return last ~= nil and env.fresh end,
        Fail = function() end,
        Blind = function() return false end,
        Trace = function() end,
    }
    NR.Icons = { YELLOW = YELLOW, Style = function() return env.style end, Records = function() return env.records end,
                 Show = function() end }
    NR.Alert = { MEDIA = NR_MEDIA, Wanted = function() return true end }
    NR.Share = { Showing = function() return false end, List = function() return {} end, Live = function() return false end }
    NR.Learn = { Info = function(name) return ITEMS[name] and { item = ITEMS[name] } or nil end }
    NR.Track = { ItemName = function(t) return "item " .. tostring(t.item) end }
    rawset(_G, "NodeRadar", NR)
    assert(loadstring(lfSource(FIXTURE), "=" .. FIXTURE))()
    local C = NR.Compass
    local D = { w = C._test, env = env, db = NR.db, media = NR_MEDIA }
    function D.sweep(r) env.records = r and { r } or {}; C.Reconcile(nil, WoW.now) end
    function D.restyle(s) env.style = s; C.Restyle() end
    function D.size(s) NR.db.compassSize = s; C.Restyle() end
    function D.lock(on) NR.db.compassLock = on; C.UpdateGrip() end
    function D.reset() C.ResetPosition() end
    function D.clear() C.Reset() end
    function D.target() local t = C._test.target(); return t and t.id end
    return D
end

local function library()
    fresh()
    local lib = loadCopy(copyOf(), "NodeRadar")
    local env = { fresh = true, style = "bronze" }
    local db = { compassSize = "medium", compassLock = false }
    local compass = lib:New({
        size = db.compassSize, style = styleFor(env.style), home = { 0, -160 }, near = 15,
        position = { get = function() return db.compassX, db.compassY end,
                     set = function(x, y) db.compassX, db.compassY = x, y end },
        policy = function() return env.fresh and not WoW.dead and not WoW.onTaxi end,
        tooltip = function(tt, t)
            local item = ITEMS[t.name]
            if not item then return false end
            tt:SetItemByID(item)
            return true
        end,
    })
    local D = { w = compass._test, env = env, db = db, media = lib.MEDIA }
    function D.sweep(r)
        if r then
            r.keepNear = r.height ~= nil                       -- NodeRadar's height rule
            compass.Show(r)
        else
            compass.Hide()
        end
    end
    function D.restyle(s) env.style = s; compass.SetStyle(styleFor(s)) end
    function D.size(s) db.compassSize = s; compass.SetSize(s) end
    function D.lock(on) db.compassLock = on; compass.SetLocked(on) end
    function D.reset() compass.ResetPosition() end
    function D.clear() compass.Hide() end
    function D.target() local t = compass.Target(); return t and t.id end
    return D
end

--------------------------------------------------------------------------------
-- Normalising
--------------------------------------------------------------------------------

-- The ring's widgets by their place under the root: r (regions), m (masks),
-- c (child frames), in creation order.
local function names(root)
    local map, list = {}, {}
    local function walk_(w, name)
        map[w] = name
        list[#list + 1] = w
        for i, r in ipairs(w._regions or {}) do map[r] = name .. ".r" .. i; list[#list + 1] = r end
        for i, m in ipairs(w._maskTextures or {}) do map[m] = name .. ".m" .. i; list[#list + 1] = m end
        for i, c in ipairs(w._children or {}) do walk_(c, name .. ".c" .. i) end
    end
    walk_(root, "root")
    return map, list
end

local function value(v, map, media)
    if v == nil then return "nil" end
    if type(v) == "number" then
        local s = ("%.6f"):format(v)
        return s == "-0.000000" and "0.000000" or s
    end
    if type(v) == "string" then
        if v:sub(1, #media) == media then return "<MEDIA>" .. v:sub(#media + 1) end
        return ("%q"):format(v)
    end
    if type(v) == "function" then return "fn" end
    if v == UIParent then return "UIParent" end
    if v == GameTooltip then return "GameTooltip" end
    if type(v) == "table" then
        if map[v] then return map[v] end
        local parts = {}
        for i = 1, #v do parts[i] = value(v[i], map, media) end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return tostring(v)
end

local FIELDS = { "_shown", "_width", "_height", "_scale", "_file", "_texCoord", "_rotation", "_vertex", "_text",
                 "_mouse", "_motion", "_clicks", "_level", "_layer", "_sublevel", "_color", "_drag", "_moving",
                 "_movable", "_fontTemplate", "_alpha" }

-- Everything a widget shows or takes, one line per widget.
local function snapshot(D)
    local map, list = names(D.w.root)
    local out = {}
    for _, w in ipairs(list) do
        local parts = { map[w], w._type }
        for _, f in ipairs(FIELDS) do
            if w[f] ~= nil then parts[#parts + 1] = f .. "=" .. value(w[f], map, D.media) end
        end
        for i, p in ipairs(w._points) do
            local pp = {}
            for j = 1, 5 do pp[j] = value(p[j], map, D.media) end
            parts[#parts + 1] = "pt" .. i .. "=" .. table.concat(pp, ",")
        end
        local masks = {}
        for i, m in ipairs(w._masks or {}) do masks[i] = map[m] or "?" end
        if #masks > 0 then parts[#parts + 1] = "masks=" .. table.concat(masks, ",") end
        local scripts = {}
        for k in pairs(w._scripts) do scripts[#scripts + 1] = k end
        table.sort(scripts)
        if #scripts > 0 then parts[#parts + 1] = "scripts=" .. table.concat(scripts, ",") end
        out[#out + 1] = table.concat(parts, " ")
    end
    out[#out + 1] = "target=" .. tostring(D.target())
    out[#out + 1] = "stored=" .. value(D.db.compassX, map, D.media) .. "," .. value(D.db.compassY, map, D.media)
    local tt = GameTooltip
    if tt._shown then
        out[#out + 1] = "tooltip shown owner=" .. value(tt._owner, map, D.media) .. " anchor="
            .. tostring(tt._ownerAnchor and tt._ownerAnchor[1]) .. " item=" .. tostring(tt._item)
    else
        out[#out + 1] = "tooltip hidden"
    end
    return out
end

-- Every call on every compass widget, in order: { [name] = { "Method(args)", ... } }.
-- An icon SetTexture that sets the texture it already has is dropped.
local function callLog(D)
    local map, list = names(D.w.root)
    local icon = D.w.icon
    local logs = {}
    for _, w in ipairs(list) do
        local calls, file = {}, nil
        for _, c in ipairs(w._log) do
            local args = {}
            for i = 1, c.n do args[i] = value(c[i + 1], map, D.media) end
            local line = c[1] .. "(" .. table.concat(args, ", ") .. ")"
            local redundant = false
            if w == icon and c[1] == "SetTexture" then
                redundant = file ~= nil and c[2] == file
                file = c[2]
            end
            if not redundant then calls[#calls + 1] = line end
        end
        logs[map[w]] = calls
    end
    return logs
end

--------------------------------------------------------------------------------
-- Comparing
--------------------------------------------------------------------------------

local function compareLines(a, b, label)
    local n = math.max(#a, #b)
    for i = 1, n do
        if a[i] ~= b[i] then
            check(false, label .. ": first difference at line " .. i .. "\n      NodeRadar: " .. tostring(a[i])
                .. "\n      library:   " .. tostring(b[i]))
            return false
        end
    end
    return true
end

local function run(side, scenario)
    local D = side()
    local snaps = { snapshot(D) }
    for _, step in ipairs(scenario.steps) do
        step[2](D)
        snaps[#snaps + 1] = snapshot(D)
    end
    return snaps, callLog(D)
end

local scenarios = {}
local function scenario(name, mode, steps) scenarios[#scenarios + 1] = { name = name, mode = mode, steps = steps } end

local function tick(D) WoW.tick(0.02) end
local function drag(D) D.w.grip._scripts.OnDragStart(D.w.grip) end
local function drop(D) D.w.grip._scripts.OnDragStop(D.w.grip) end

-- Each scenario starts with the player at the origin facing north; its
-- records live on the side (D.r).
scenario("the build", "EXACT", {})

scenario("show, turn, ride, a new target", "EXACT", {
    { "a Silverleaf 30 yd north", function(D) D.r = record(1, "Silverleaf", 30, 0); D.sweep(D.r) end },
    { "turned", function(D) WoW.facing = 1.0; tick(D) end },
    { "rode east", function(D) WoW.pos[2] = WoW.pos[2] - 5; tick(D) end },
    { "the same record again", function(D) D.sweep(D.r) end },
    { "its icon changed", function(D) D.r.icon = 4242; D.sweep(D.r) end },
    { "an Earthroot behind and east", function(D) D.r2 = record(2, "Earthroot", -20, 40); D.sweep(D.r2) end },
    { "three frames", function(D) tick(D); tick(D); tick(D) end },
    { "turned past 2pi", function(D) WoW.facing = 6.0; tick(D) end },
    { "cleared", function(D) D.clear() end },
    { "a frame while cleared", function(D) tick(D) end },
    { "shown again", function(D) D.sweep(D.r2) end },
    { "no record", function(D) D.sweep(nil) end },
})

scenario("hidden and woken", "EXACT", {
    { "40 yd north", function(D) D.r = record(1, "Silverleaf", 40, 0); D.sweep(D.r) end },
    { "rode to 10 yd", function(D) WoW.pos[1] = WoW.pos[1] + 30; tick(D) end },
    { "a sweep inside 15 yd", function(D) D.sweep(D.r) end },
    { "above: kept inside", function(D) D.r.height = "above"; D.sweep(D.r) end },
    { "level again, rode back", function(D) D.r.height = nil; WoW.pos[1] = WoW.pos[1] - 30; D.sweep(D.r) end },
    { "stale", function(D) D.env.fresh = false; tick(D) end },
    { "fresh, no sweep", function(D) D.env.fresh = true; tick(D) end },
    { "a sweep wakes it", function(D) D.sweep(D.r) end },
    { "dead", function(D) WoW.dead = true; tick(D) end },
    { "alive, swept", function(D) WoW.dead = false; D.sweep(D.r) end },
    { "on a taxi", function(D) WoW.onTaxi = true; tick(D) end },
    { "off it, swept", function(D) WoW.onTaxi = false; D.sweep(D.r) end },
    { "the facing secret", function(D) WoW.facingSecret = true; tick(D) end },
    { "readable, swept", function(D) WoW.facingSecret = false; D.sweep(D.r) end },
    { "the position secret", function(D) WoW.posSecret = true; tick(D) end },
    { "readable, swept", function(D) WoW.posSecret = false; D.sweep(D.r) end },
})

scenario("the styles", "STATE", {
    { "shown, bronze", function(D) D.r = record(1, "Silverleaf", 30, 0); D.sweep(D.r) end },
    { "glass", function(D) D.restyle("glass") end },
    { "a frame", function(D) tick(D) end },
    { "yellow", function(D) D.restyle("yellow") end },
    { "plain", function(D) D.restyle("plain") end },
    { "a frame, plain", function(D) tick(D) end },
    { "a sweep, plain", function(D) D.sweep(D.r) end },
    { "bronze again", function(D) D.restyle("bronze") end },
})

scenario("the sizes and the clamp", "STATE", {
    { "stored off the corner", function(D) D.db.compassX, D.db.compassY = 2000, -2000; D.r = record(1, "Silverleaf", 30, 0); D.sweep(D.r) end },
    { "large", function(D) D.size("large") end },
    { "a frame", function(D) tick(D) end },
    { "small", function(D) D.size("small") end },
    { "medium", function(D) D.size("medium") end },
    { "stored inside", function(D) D.db.compassX, D.db.compassY = 100, 50; D.sweep(D.r) end },
    { "large again", function(D) D.size("large") end },
})

scenario("the grip and the drag", "EXACT", {
    { "shown", function(D) D.r = record(1, "Silverleaf", 30, 0); D.sweep(D.r) end },
    { "Alt over it", function(D) WoW.altDown = true; D.w.hit._mouseOver = true; D.w.frame() end },
    { "drag", drag },
    { "a sweep mid-drag", function(D) D.sweep(D.r) end },
    { "a frame mid-drag", tick },
    { "dropped", function(D) WoW.dropAt = { 960 + 250, 540 + 80 }; drop(D) end },
    { "locked", function(D) D.lock(true) end },
    { "a locked drag start", drag },
    { "unlocked", function(D) D.lock(false) end },
    { "drag, Alt let go", function(D) drag(D); WoW.dropAt = { 960 - 300, 540 }; WoW.altDown = false; D.w.frame() end },
    { "Alt again", function(D) WoW.altDown = true; D.w.frame() end },
    { "drag, locked", function(D) drag(D); WoW.dropAt = { 960 + 10, 540 + 10 }; D.lock(true) end },
    { "unlocked", function(D) D.lock(false) end },
    { "drag, the UI rescaled", function(D) drag(D); WoW.dropAt = { 4000, 4000 }; WoW.fire("UI_SCALE_CHANGED") end },
    { "Alt's key up", function(D) WoW.altDown = false; WoW.fire("MODIFIER_STATE_CHANGED", "LALT", 0) end },
    { "Alt's key down", function(D) WoW.altDown = true; WoW.fire("MODIFIER_STATE_CHANGED", "RALT", 1) end },
    { "drag, hidden mid-drag", function(D) drag(D); WoW.dropAt = { 960 - 20, 540 - 20 }; WoW.dead = true; D.w.frame() end },
    { "alive, swept", function(D) WoW.dead = false; D.sweep(D.r) end },
    { "reset", function(D) D.reset() end },
    { "the display resized", function(D) WoW.fire("DISPLAY_SIZE_CHANGED") end },
    { "a click on the grip", function(D) D.w.grip._scripts.OnMouseDown(D.w.grip) end },
    { "the place seam", function(D) D.w.place() end },
})

scenario("the tooltip", "EXACT", {
    { "a Silverleaf", function(D) D.r = record(1, "Silverleaf", 30, 0); D.sweep(D.r) end },
    { "hovered", function(D) WoW.enter(D.w.disc) end },
    { "the same target swept", function(D) D.sweep(D.r) end },
    { "an Earthroot under the cursor", function(D) D.r2 = record(2, "Earthroot", 50, 0); D.sweep(D.r2) end },
    { "a node with no item", function(D) D.r3 = record(3, "Mystery", 60, 0); D.sweep(D.r3) end },
    { "left", function(D) WoW.leave(D.w.disc) end },
    { "another's tooltip", function(D) GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR"); GameTooltip:Show() end },
    { "a new target under another's tooltip", function(D) D.sweep(D.r) end },
    { "left again", function(D) WoW.leave(D.w.disc) end },
    { "hovered again", function(D) GameTooltip:Hide(); WoW.enter(D.w.disc) end },
    { "rode inside 15 yd", function(D) WoW.pos[1] = WoW.pos[1] + 20; tick(D) end },
})

--------------------------------------------------------------------------------

for _, s in ipairs(scenarios) do
    local snapsA, logA = run(original, s)
    local snapsB, logB = run(library, s)
    eq(#snapsB, #snapsA, s.name .. ": the same steps")
    local same = true
    for i = 1, #snapsA do
        local label = s.name .. ": " .. (i == 1 and "built" or ("after '" .. s.steps[i - 1][1] .. "'"))
        same = compareLines(snapsA[i], snapsB[i] or {}, label) and same
    end
    check(same, s.name .. ": the same state after every step (" .. #snapsA .. " snapshots)")
    if s.mode == "EXACT" then
        local widgets, calls = 0, 0
        local allSame = true
        for name, calls_ in pairs(logA) do
            widgets = widgets + 1
            calls = calls + #calls_
            allSame = compareLines(calls_, logB[name] or {}, s.name .. ": calls on " .. name) and allSame
        end
        for name in pairs(logB) do
            if not logA[name] then check(false, s.name .. ": the library has a widget NodeRadar didn't: " .. name); allSame = false end
        end
        check(allSame and widgets >= 18, ("%s: every call on the %d widgets the same (%d calls)"):format(s.name, widgets, calls))
    end
end

-- The parity is real: a scenario run drew, hid, dragged and showed the tooltip.
do
    local D = library()
    local r = record(1, "Silverleaf", 30, 0)
    D.sweep(r)
    check(D.w.text._text == "30 yd" and D.w.root._shown, "(the library side draws)")
    local O = original()
    O.sweep(record(1, "Silverleaf", 30, 0))
    check(O.w.text._text == "30 yd" and O.w.root._shown, "(the NodeRadar side draws)")
end

done("test_parity")
