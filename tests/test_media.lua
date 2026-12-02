-- Media\ holds exactly the six textures the code names (lib.TEXTURES, and
-- what the builder sets): a missing one draws nothing in game (no error), and
-- an extra one ships to every consumer for nothing. Each is an uncompressed
-- 32-bit TGA with power-of-two sides, the format the client reads (as
-- LibGlass's). Tools/deploy.ps1 and Tools/make_media.py name the same six.
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

local EXPECTED = { "CompassArc", "CompassArrow", "CompassLens", "CompassPill", "CompassRim", "CompassShadow" }
local SIZES = { CompassArc = { 128, 128 }, CompassArrow = { 64, 64 }, CompassLens = { 128, 128 },
                CompassPill = { 128, 64 }, CompassRim = { 128, 128 }, CompassShadow = { 128, 128 } }

local lib = freshLibrary("NodeRadar")
local named = {}
for _, name in ipairs(lib.TEXTURES) do named[name] = true end
local list = {}
for name in pairs(named) do list[#list + 1] = name end
table.sort(list)
eq(table.concat(list, ","), table.concat(EXPECTED, ","), "lib.TEXTURES: exactly the six, as named")

-- What the builder actually sets from the library's folder.
local c = lib:New()
local used = {}
local prefix = "^" .. lib.MEDIA:gsub("%p", "%%%0")
for _, w in ipairs(subtree(c._test.root)) do
    if type(w._file) == "string" and w._file:find(prefix) then
        local name = w._file:match(prefix .. "([%w_]+)%.tga$")
        check(name ~= nil, "a .tga from the library's folder: " .. w._file)
        if name then used[name] = true end
    end
end
for _, name in ipairs(EXPECTED) do check(used[name], "the builder draws " .. name .. ".tga") end
for name in pairs(used) do check(named[name], name .. " is in lib.TEXTURES") end

-- The files.
local dir = package.config:sub(1, 1) == "\\" and io.popen('dir /b "Media"') or io.popen("ls Media")
local files = {}
for line in dir:lines() do
    line = line:gsub("\r", "")
    if line ~= "" then files[line] = true end
end
dir:close()
local count = 0
for file in pairs(files) do
    count = count + 1
    local name = file:match("^(.+)%.tga$")
    check(name and named[name], "Media\\" .. file .. " is a texture the code names")
    if name and SIZES[name] then
        local data = readFile("Media/" .. file)
        local w = data:byte(13) + data:byte(14) * 256
        local h = data:byte(15) + data:byte(16) * 256
        eq(data:byte(3), 2, file .. ": uncompressed true-colour")
        eq(data:byte(17), 32, file .. ": 32-bit")
        local function pow2(x) while x > 1 and x % 2 == 0 do x = x / 2 end; return x == 1 end
        check(pow2(w) and pow2(h), file .. ": power-of-two sides (" .. w .. "x" .. h .. ")")
        check(w == SIZES[name][1] and h == SIZES[name][2], file .. ": " .. SIZES[name][1] .. "x" .. SIZES[name][2])
        eq(#data, 18 + w * h * 4, file .. ": the pixel data is all there")
    end
end
eq(count, 6, "Media holds six files")

-- Tools/deploy.ps1 copies the same six (its preflight refuses a copy missing one).
local deploy = readFile("Tools/deploy.ps1"):match("%$Textures = @%((.-)%)")
check(deploy, "deploy.ps1 lists its textures")
local listed = {}
for name in (deploy or ""):gmatch('"([%w_]+)"') do listed[#listed + 1] = name end
table.sort(listed)
eq(table.concat(listed, ","), table.concat(EXPECTED, ","), "deploy.ps1 lists exactly the six")

-- Tools/make_media.py generates the same six, at those sizes.
local py = readFile("Tools/make_media.py")
local gen = {}
for name, w, h in py:gmatch('%("(Compass%a+)", (%d+), (%d+), compass_%a+%)') do
    gen[#gen + 1] = name
    check(SIZES[name] and tonumber(w) == SIZES[name][1] and tonumber(h) == SIZES[name][2], "make_media.py draws " .. name .. " at its size")
end
table.sort(gen)
eq(table.concat(gen, ","), table.concat(EXPECTED, ","), "make_media.py generates exactly the six")

done("test_media")
