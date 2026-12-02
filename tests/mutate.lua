-- mutate.lua: mutation-test the suite (CLAUDE.md; EMBEDDED-LIBRARIES §8).
-- Each mutation breaks one rule in a copy of LibCompass.lua; the suite must
-- then go red. A mutation the suite survives is a rule no test enforces.
--
-- Not a test_*.lua file, so run.ps1 doesn't run it. From the repo root, after
-- tests\run.ps1 has run once (the pinned kit is then in the cache):
--   & 'C:\Program Files (x86)\Lua\5.1\lua.exe' tests\mutate.lua [filter]

local LUA = arg[-1]
local filter = arg[1]

local function read(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("*a")
    f:close()
    return (s:gsub("\r\n", "\n"))
end

-- { name, { { from, to }, ... } }: plain-text substitutions, each matching once.
local M = {
    -- Dispatch at call time (§5.2): a script, an instance method, a setter, a seam
    { "OnUpdate captures an implementation", {
        { 'root:SetScript("OnUpdate", function() return lib.impl.OnUpdate(inst) end)',
          'local captured = lib.impl.OnUpdate\n    root:SetScript("OnUpdate", function() return captured(inst) end)' } } },
    { "OnEnter captures an implementation", {
        { 'disc:SetScript("OnEnter", function() return lib.impl.OnEnter(inst) end)',
          'local captured = lib.impl.OnEnter\n    disc:SetScript("OnEnter", function() return captured(inst) end)' } } },
    { "OnLeave captures an implementation", {
        { 'disc:SetScript("OnLeave", function() return lib.impl.OnLeave(inst) end)',
          'local captured = lib.impl.OnLeave\n    disc:SetScript("OnLeave", function() return captured(inst) end)' } } },
    { "OnDragStart captures an implementation", {
        { 'grip:SetScript("OnDragStart", function() return lib.impl.OnDragStart(inst) end)',
          'local captured = lib.impl.OnDragStart\n    grip:SetScript("OnDragStart", function() return captured(inst) end)' } } },
    { "OnDragStop captures an implementation", {
        { 'grip:SetScript("OnDragStop", function() return lib.impl.OnDragStop(inst) end)',
          'local captured = lib.impl.OnDragStop\n    grip:SetScript("OnDragStop", function() return captured(inst) end)' } } },
    { "the grip's OnHide captures an implementation", {
        { 'grip:SetScript("OnHide", function() return lib.impl.OnGripHide(inst) end)',
          'local captured = lib.impl.OnGripHide\n    grip:SetScript("OnHide", function() return captured(inst) end)' } } },
    { "OnMouseDown captures an implementation", {
        { 'grip:SetScript("OnMouseDown", function() return lib.impl.OnGripMouseDown(inst) end)',
          'local captured = lib.impl.OnGripMouseDown\n    grip:SetScript("OnMouseDown", function() return captured(inst) end)' } } },
    { "the input frame's OnEvent captures an implementation", {
        { 'lib.inputFrame:SetScript("OnEvent", function(_, event, ...) return lib.impl.OnInput(event, ...) end)',
          'local captured = lib.impl.OnInput\n    lib.inputFrame:SetScript("OnEvent", function(_, event, ...) return captured(event, ...) end)' } } },
    { "an instance method captures an implementation", {
        { "            inst[name] = function(...) return lib.impl[name](inst, ...) end",
          "            local captured = lib.impl[name]\n            inst[name] = function(...) return captured(inst, ...) end" } } },
    { "the setters capture an implementation", {
        { "            inst[name] = function(...) return lib.impl[name](inst, ...) end",
          "            local captured = lib.impl[name]\n            inst[name] = function(...) if name:find(\"^Set\") then return captured(inst, ...) end return lib.impl[name](inst, ...) end" } } },
    { "the frame() seam captures an implementation", {
        { "        frame = function() return lib.impl.Frame(inst) end,",
          "        frame = (function(f) return function() return f(inst) end end)(lib.impl.Frame)," } } },
    { "methods replaced on upgrade", { { "        if inst[name] == nil then\n            inst[name] = function",
                                         "        if true then\n            inst[name] = function" } } },
    -- Reuse tables in place (§5.1), one input frame
    { "a public table replaced (SIZES)", { { "lib.SIZES = fill(lib.SIZES or {}, {", "lib.SIZES = fill({}, {" } } },
    { "a public list replaced (METHODS)", { { "lib.METHODS = append(lib.METHODS or {},", "lib.METHODS = append({}," } } },
    { "a public table replaced (DEFAULTS)", { { "lib.DEFAULTS = fill(lib.DEFAULTS or {}, {", "lib.DEFAULTS = fill({}, {" } } },
    { "lib.impl replaced", { { "lib.impl = lib.impl or {}", "lib.impl = {}" } } },
    { "the instance registry replaced", { { "lib.instances = lib.instances or {}", "lib.instances = {}" } } },
    { "the input frame recreated", { { "if not lib.inputFrame then", "if true then" } } },
    { "input events registered again", { { "    if not lib.events[event] then", "    if true then" } } },
    -- Per-instance state (§6): a shared registry or setting
    { "the defaults' home shared", { { "                o[k] = fill({}, v)", "                o[k] = v" } } },
    { "the defaults' style shared", { { "                o[k] = copyStyle(v, 1)", "                o[k] = v" } } },
    { "New keeps the caller's options table", { { "    local o = {}\n    for k, v in pairs(opts) do", "    local o = opts\n    for k, v in pairs(opts) do" } } },
    { "the distance cache shared", { { "    if whole ~= inst.shownDist then\n        inst.shownDist = whole",
                                       "    if whole ~= lib.sharedDist then\n        lib.sharedDist = whole" } } },
    -- Narrow migration (§5.4), paths (§5.8), the marker (§5.6)
    { "migration repaints", { { "    I.Bind(inst)\nend\n\n----", "    I.Bind(inst)\n    if inst.w then I.ApplyStyle(inst) end\nend\n\n----" } } },
    { "migration rebuilds", { { "    I.Bind(inst)\nend\n\n----", "    I.Bind(inst)\n    if inst.w then I.Build(inst) end\nend\n\n----" } } },
    { "migration overwrites options", { { "        if o[k] == nil then\n", "        if true then\n" } } },
    { "an older copy changes the media folder", {
        { "if not lib then return end   -- an equal or newer copy is already loaded",
          "if not lib then\n    local l = LibStub(MAJOR)\n    l.MEDIA = \"Interface\\\\AddOns\\\\\" .. tostring((...)) .. \"\\\\Libs\\\\LibCompass-1.0\\\\Media\\\\\"\n    return\nend" } } },
    { "the marker is not checked", { { "    if lib.ready ~= active then\n", "    if false then\n" } } },
    { "a dot-called New accepted", { { "    if self ~= lib then\n", "    if false then\n" } } },
    { "an unknown option accepted", { { "        if not want then fail(", "        if false then fail(" } } },
    -- The states
    { "near before arrive", {
        { "    if arrive and d <= arrive then return I.Arrive(inst, t) end\n    local near = inst.opts.near\n    if near and not t.keepNear and d <= near then return I.Conceal(inst) end\n",
          "    local near = inst.opts.near\n    if near and not t.keepNear and d <= near then return I.Conceal(inst) end\n    if arrive and d <= arrive then return I.Arrive(inst, t) end\n" } } },
    { "the policy ignored", { { "        if not (ok and go) then return I.Conceal(inst) end\n", "" } } },
    { "Show not synchronous", { { "    inst.w.root:Show()\n    I.Frame(inst)\nend", "    inst.w.root:Show()\nend" } } },
    { "arrival keeps the target", { { "function I.Arrive(inst, t)\n    inst.target = nil\n", "function I.Arrive(inst, t)\n" } } },
    { "onArrive never called", { { "        local ok, err = pcall(cb, t)\n", "        local ok, err = true, nil\n" } } },
    { "keepNear ignored", { { "if near and not t.keepNear and d <= near then", "if near and d <= near then" } } },
    { "the instance check dropped", { { "    if t.instance ~= nil and t.instance ~= here.instance then return I.Conceal(inst) end\n", "" } } },
    { "hidden keeps OnUpdate running", { { "    w.grip:Hide()\n    w.root:Hide()\n", "    w.grip:Hide()\n" } } },
    { "Hide keeps the target", { { "function I.Hide(inst)\n    inst.target = nil\n", "function I.Hide(inst)\n" } } },
    { "a secret number read as a position", { { "    if secret(v) or type(v) ~= \"number\"", "    if type(v) ~= \"number\"" } } },
    { "a secret read as true", { { "local function yes(v) return not secret(v) and v == true end", "local function yes(v) return v and true or false end" } } },
    { "a position function's spot not checked", { { "        n, w = num(n), num(w)\n        if n and w then return n, w end\n        return nil\n    end",
                                                    "        if n and w then return n, w end\n        return nil\n    end" } } },
    -- The icon and the tooltip
    { "the icon set on identity only", { { "if t ~= inst.iconFor or t.icon ~= inst.iconValue or label ~= inst.labelValue then",
                                           "if t ~= inst.iconFor or label ~= inst.labelValue then" } } },
    -- r2 (LibCompass#2): the label, arrival per target
    { "a changed label not seen", { { " or label ~= inst.labelValue then", " then" } } },
    { "the icon wins over a label", { { "    local label = labelOf(t)\n", "    local label = not t.icon and labelOf(t) or nil\n" } } },
    { "a secret label read", { { "if secret(v) or type(v) ~= \"string\"", "if type(v) ~= \"string\"" } } },
    { "the icon not back after a label", { { "                w.icon:Show()\n", "" } } },
    { "the label left shown", { { "                w.label:Hide()\n", "" } } },
    { "the label made in Build", { { "    -- TEST-ONLY, not part of the contract", "    I.Label(inst)\n    -- TEST-ONLY, not part of the contract" } } },
    { "a label made but not handed to _test", { { "        if inst._test then inst._test.label = label end\n", "" } } },
    { "the target's arrive ignored", { { "    local arrive = t.arrive\n", "    local arrive = nil\n" } } },
    { "arrive = false ignored", { { "(arrive ~= false and not", "(not" } } },
    { "a negative arrive kept", { { "num(arrive) and arrive >= 0", "num(arrive)" } } },
    { "SetStyle leaves the icon", { { "    I.ApplyStyle(inst)\n    I.DressIcon(inst)\nend", "    I.ApplyStyle(inst)\nend" } } },
    { "the tooltip re-set at every Show", { { "    if inst.target ~= inst.dressedFor then\n", "    if true then\n" } } },
    { "the owned tooltip not refreshed for a new target", { { "        if I.OwnsTooltip(inst) then I.SetTooltip(inst) end\n", "" } } },
    { "OnLeave hides another's tooltip", { { "function I.OnLeave(inst)\n    if I.OwnsTooltip(inst) then GameTooltip:Hide() end\n",
                                             "function I.OnLeave(inst)\n    GameTooltip:Hide()\n" } } },
    { "a tooltip error leaves it shown", { { "        I.Report(inst, shown, \"tooltip\")\n        GameTooltip:Hide()\n", "        I.Report(inst, shown, \"tooltip\")\n" } } },
    { "a false tooltip shown", { { "    if not shown then\n        GameTooltip:Hide()\n        return\n    end\n", "" } } },
    { "the disc takes clicks", { { "disc:SetMouseClickEnabled(false)", "disc:SetMouseClickEnabled(true)" } } },
    { "the disc always takes motion", { { "disc:SetMouseMotionEnabled(inst.opts.tooltip ~= nil)", "disc:SetMouseMotionEnabled(true)" } } },
    -- Placing and moving
    { "Show doesn't re-place", { { "    inst.w.body:SetScale(I.Scale(inst))\n    I.Place(inst)\n    I.DressIcon(inst)\n    if inst.target",
                                   "    inst.w.body:SetScale(I.Scale(inst))\n    I.DressIcon(inst)\n    if inst.target" } } },
    { "SetSize doesn't re-clamp", { { "    inst.w.body:SetScale(I.Scale(inst))\n    I.Place(inst)\n    I.DressIcon(inst)\nend",
                                      "    inst.w.body:SetScale(I.Scale(inst))\n    I.DressIcon(inst)\nend" } } },
    { "the clamp ignores the size", { { "    local s = I.Scale(inst)\n", "    local s = 1\n" } } },
    { "a place during a drag", { { "    if not w or inst.dragging then return end\n    local x, y = I.Stored(inst)", "    if not w then return end\n    local x, y = I.Stored(inst)" } } },
    { "Alt let go doesn't end a drag", { { "        if not altDown() or inst.locked then\n", "        if inst.locked then\n" } } },
    { "a drag starts while locked", { { "    if inst.locked or not inst.w then return end\n", "    if not inst.w then return end\n" } } },
    { "a drop not clamped", { { "        I.Store(inst, I.Clamp(inst, rx - ux, ry - uy))", "        I.Store(inst, rx - ux, ry - uy)" } } },
    { "ResetPosition keeps the store", { { "    I.StopDrag(inst)\n    I.Store(inst, nil, nil)\n", "    I.StopDrag(inst)\n" } } },
    -- (Not "a rescale doesn't end the drag": dropping OnInput's StopDrag is an
    -- equivalent mutant, since its grip:Hide() runs the grip's OnHide, which
    -- ends the drag the same way. The first mutation run showed it.)
    { "a rescale doesn't re-place", { { "            inst.w.grip:Hide()\n            I.Place(inst)\n", "            inst.w.grip:Hide()\n" } } },
    { "the grip ignores the lock", { { "local want = altDown() and not inst.locked and", "local want = altDown() and" } } },
    { "the plain style keeps the rim", { { "    w.rim:SetShown(tint ~= nil)\n", "" } } },
    { "a refused event never reported", { { "    for _, why in ipairs(lib.eventFailures) do I.Report(inst, why, \"events\") end\n", "" } } },
}

local source = read("LibCompass.lua")
local tests = {}
for name in io.popen('dir /b tests\\test_*.lua 2>NUL || ls tests/test_*.lua'):lines() do
    tests[#tests + 1] = "tests/" .. name:gsub("^tests[/\\]", "")
end
table.sort(tests)

local mutant = os.tmpname()
if mutant:sub(1, 1) == "\\" then mutant = (os.getenv("TEMP") or ".") .. mutant end
local survived, bad, ran = {}, {}, 0

local function suiteRed()
    for _, t in ipairs(tests) do
        local rc = os.execute(('set "LIBCOMPASS_MUTANT=%s" && "%s" %s >NUL 2>&1'):format(mutant, LUA, t))
        if rc ~= 0 and rc ~= true then return t end
    end
end

-- Control: the unmutated source, through the same path, must be green, or a
-- "red" below proves nothing.
do
    local f = assert(io.open(mutant, "wb")); f:write(source); f:close()
    local red = suiteRed()
    if red then
        io.write("control run FAILED in " .. red .. ": fix the suite before mutating\n")
        os.exit(1)
    end
    io.write("control run: green\n")
end

for _, m in ipairs(M) do
    if not filter or m[1]:find(filter, 1, true) then
        local src, ok = source, true
        for _, r in ipairs(m[2]) do
            local i, j = src:find(r[1], 1, true)
            if not i or src:find(r[1], j + 1, true) then ok = false; break end
            src = src:sub(1, i - 1) .. r[2] .. src:sub(j + 1)
        end
        if not ok then
            bad[#bad + 1] = m[1]
        else
            ran = ran + 1
            local f = assert(io.open(mutant, "wb")); f:write(src); f:close()
            local red = suiteRed()
            io.write(("%-55s %s\n"):format(m[1], red and ("red (" .. red:match("test_[%w_]+") .. ")") or "SURVIVED"))
            if not red then survived[#survived + 1] = m[1] end
        end
    end
end
os.remove(mutant)
io.write(("\n%d mutations, %d survived, %d did not apply\n"):format(ran, #survived, #bad))
for _, b in ipairs(bad) do io.write("  did not apply (fix the mutation): " .. b .. "\n") end
os.exit((#survived == 0 and #bad == 0) and 0 or 1)
