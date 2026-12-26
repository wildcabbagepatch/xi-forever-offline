--[[
* Port - the game's own maps (1.4.0)
* Project: XI: Forever Offline
* Copyright (C) 2026 wildthing
* SPDX-License-Identifier: GPL-3.0-only
* Licensed under the GNU General Public License v3.0 only; see LICENSE.
*
* Which maps a zone has, where a spot is on them, and the map picture itself.
*
* The picture is read from the player's own game files at run time (nothing is
* shipped with Port), through Ashita's resource manager, so map packs loaded
* with XIPivot are used by themselves whatever their resolution. Nothing is
* written, and the game is not changed.
*
* A map picture in the game's files: 0x41 bytes, then width (+4), height
* (+8), format (+40) and the pixels: DXT3 (+52), or 256 colours (palette +44,
* pixels after it, bottom row first). Opaque is stored as half alpha.
*
* Positions are on a 512 x 512 map whatever the size of the picture:
*   px = x * scale / 5 - ox,  py = -y * scale / 5 - oy
* (x, y on the ground; the server calls y "z" and the height "y").
*
* Thanks to xtalmaps by corneliaXi (GPL-3.0-only,
* https://github.com/corneliaXi/xtalmaps), which gave the idea for the Map
* tab and showed where the client answers "which map is this spot on": the
* two byte patterns in FLOOR below are from there.
--]]

local P = {}

P.SIZE      = 512
P.CACHE_MAX = 3 -- a large map pack takes about 20 MB for each picture

local FLOOR = {
    fn    = '8B542408568D4424108BF18B4C2410508B44240C',
    owner = '8B7424148B4424108B7C240C8B0D', -- the address of the object follows it
}

local S = { data = nil, err = nil, cache = {}, tick = 0, floorFn = nil, floorOwner = nil }

function P.load()
    local ok, data = pcall(require, 'port.map_data')

    if ok and type(data) == 'table' and type(data.maps) == 'table' then
        S.data, S.err = data, nil
    else
        S.data, S.err = { maps = {}, dest = {}, exits = {} }, tostring(data)
    end

    return S.err == nil
end

local function data()
    if S.data == nil then
        P.load()
    end

    return S.data
end

-----------------------------------------------------------------------------
-- Zones, maps and positions
-----------------------------------------------------------------------------

function P.zones()
    local out = {}

    for zone in pairs(data().maps) do
        out[#out + 1] = zone
    end

    table.sort(out)
    return out
end

function P.floors(zone)
    local out = {}

    for floor in pairs(data().maps[zone] or {}) do
        out[#out + 1] = floor
    end

    table.sort(out)
    return out
end

function P.has(zone, floor)
    return floor ~= nil and data().maps[zone] ~= nil and data().maps[zone][floor] ~= nil
end

-- The map asked for when the zone has it, else the zone's first; nil without maps.
function P.floorOf(zone, floor)
    return P.has(zone, floor) and floor or P.floors(zone)[1]
end

function P.project(zone, floor, x, y)
    if not P.has(zone, floor) then
        return nil
    end

    local m = data().maps[zone][floor]
    return x * m[1] / 5 - m[3], -y * m[1] / 5 - m[4]
end

-- Where a destination stands: { x, y, floor }; floor is nil when the game has no map there.
function P.spot(row)
    local d = data().dest[row.tab] and data().dest[row.tab][row.id]
    return d and { x = d[1], y = d[2], floor = d[3] } or nil
end

-- { { x, y, to = zone, floor = map there }, ... }
function P.exits(zone, floor)
    local out = {}

    for _, e in ipairs(data().exits[zone] or {}) do
        if e[3] == floor then
            out[#out + 1] = { x = e[1], y = e[2], to = e[4], floor = e[5] }
        end
    end

    return out
end

-----------------------------------------------------------------------------
-- The player
-----------------------------------------------------------------------------

-- x, y (ground), height, direction in radians; nil when not in the world.
function P.player()
    local ok, x, y, h, yaw = pcall(function ()
        local mm    = AshitaCore:GetMemoryManager()
        local index = mm:GetParty():GetMemberTargetIndex(0)

        if index == nil or index == 0 then
            return nil
        end

        local e = mm:GetEntity()
        return e:GetLocalPositionX(index), e:GetLocalPositionY(index), e:GetLocalPositionZ(index), e:GetLocalPositionYaw(index)
    end)

    if ok and type(x) == 'number' then
        return x, y, h, yaw
    end

    return nil
end

local function address(v)
    return type(v) == 'number' and v ~= 0
end

local function findFloorFn()
    S.floorFn = false

    pcall(function ()
        local ffi   = require('ffi')
        local fn    = ashita.memory.find('FFXiMain.dll', 0, FLOOR.fn, 0, 0)
        local owner = ashita.memory.find('FFXiMain.dll', 0, FLOOR.owner, 0x0E, 0)

        if address(fn) and address(owner) then
            S.floorFn, S.floorOwner = ffi.cast('int32_t(__thiscall*)(uint32_t, float, float, float)', fn), owner
        end
    end)
end

-- The number of the map a spot of the CURRENT zone is on, by the client's own function; nil when unknown.
function P.playerFloor(x, y, h)
    if S.floorFn == nil then
        findFloorFn()
    end

    if not S.floorFn then
        return nil
    end

    local ok, floor = pcall(function ()
        local at    = ashita.memory.read_uint32(S.floorOwner)
        local owner = address(at) and ashita.memory.read_uint32(at) or nil

        return address(owner) and tonumber(S.floorFn(owner, x, h, y)) or nil
    end)

    return ok and floor or nil
end

-----------------------------------------------------------------------------
-- The picture
-----------------------------------------------------------------------------

local function u32(s, at) -- at: 0-based
    local a, b, c, d = string.byte(s, at + 1, at + 4)
    return d and a + b * 256 + c * 65536 + d * 16777216 or nil
end

local function le32(v)
    return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256)
end

local DXT3, PALETTE = 0x44585433, 0x0A

P.FILE_MAX = 64 * 1024 * 1024

-- width, height, kind ('dxt3' | 'palette'), offset of the pixels; or nil and the reason.
function P.header(s)
    local w, h, format = u32(s, 0x41 + 4), u32(s, 0x41 + 8), u32(s, 0x41 + 40)

    if format == nil then
        return nil, 'the file is too short'
    elseif w < 16 or h < 16 or w > 8192 or h > 8192 then
        return nil, 'the file is not a map picture'
    end

    local kind = format == DXT3 and 'dxt3' or (format == PALETTE and 'palette' or nil)

    if kind == nil then
        return nil, string.format('unknown picture format 0x%X', format)
    end

    local at = 0x41 + (kind == 'dxt3' and 52 or 44 + 1024)

    if #s < at + w * h then
        return nil, 'the file is cut short'
    end

    return w, h, kind, at
end

-- The picture as a DDS file in memory (buffer, bytes, width, height), or nil and the reason.
function P.decode(s)
    local w, h, kind, at = P.header(s)

    if w == nil then
        return nil, h
    end

    local ffi, bit = require('ffi'), require('bit')
    local bytes = kind == 'dxt3' and w * h or w * h * 4
    local out   = ffi.new('uint8_t[?]', 128 + bytes)
    local zero4 = le32(0)
    local head  = 'DDS ' .. le32(124) .. le32(kind == 'dxt3' and 0x81007 or 0x100F) .. le32(h) .. le32(w)
        .. le32(kind == 'dxt3' and bytes or w * 4) .. zero4:rep(13)
        .. (kind == 'dxt3'
            and le32(32) .. le32(4) .. 'DXT3' .. zero4:rep(5)
            or le32(32) .. le32(0x41) .. zero4 .. le32(32) .. le32(0xFF0000) .. le32(0xFF00) .. le32(0xFF) .. le32(0xFF000000))
        .. le32(0x1000) .. zero4:rep(4)

    assert(#head == 128, 'DDS header')
    ffi.copy(out, head, 128)

    local src = ffi.cast('const uint8_t*', s) + at

    if kind == 'dxt3' then
        ffi.copy(out + 128, src, bytes)

        -- 16 bytes a block, the first 8 are the alpha (4 bits a pixel): half becomes whole.
        local full = ffi.new('uint8_t[256]')

        for v = 0, 255 do
            full[v] = math.min(15, (v % 16) * 2 + 1) + 16 * math.min(15, math.floor(v / 16) * 2 + 1)
        end

        for block = 128, 128 + bytes - 16, 16 do
            for i = block, block + 7 do
                out[i] = full[out[i]]
            end
        end
    else
        local palette = ffi.new('uint32_t[256]')
        ffi.copy(palette, src - 1024, 1024)

        for i = 0, 255 do
            local alpha = math.min(255, bit.rshift(palette[i], 24) * 2)
            palette[i] = bit.bor(bit.band(palette[i], 0xFFFFFF), bit.lshift(alpha, 24))
        end

        local dst = ffi.cast('uint32_t*', out + 128)

        for y = 0, h - 1 do
            local from, to = (h - 1 - y) * w, y * w

            for x = 0, w - 1 do
                dst[to + x] = palette[src[from + x]]
            end
        end
    end

    return out, 128 + bytes, w, h
end

-- A whole file, opened with the C function fopen_s: XIPivot swaps in the files of a map pack there (its
-- redirect_fopens setting), but not when Lua's io.open is used, which would always give the game's own map.
function P.readFile(path)
    local hasFfi, ffi = pcall(require, 'ffi')

    if hasFfi then
        for _, def in ipairs({
            'int fopen_s(void** pFile, const char* filename, const char* mode);',
            'int fclose(void* stream);',
            'int fseek(void* stream, long offset, int origin);',
            'long ftell(void* stream);',
            'size_t fread(void* ptr, size_t size, size_t count, void* stream);',
        }) do
            pcall(ffi.cdef, def) -- already known: fine
        end

        local fp = ffi.new('void*[1]')
        local called, code = pcall(function () return ffi.C.fopen_s(fp, path, 'rb') end)

        if called then
            if code ~= 0 or fp[0] == nil then
                return nil, 'the game file could not be opened'
            end

            ffi.C.fseek(fp[0], 0, 2)
            local size = tonumber(ffi.C.ftell(fp[0]))
            ffi.C.fseek(fp[0], 0, 0)

            local s = nil

            if size > 0 and size <= P.FILE_MAX then
                local buf = ffi.new('uint8_t[?]', size)

                if tonumber(ffi.C.fread(buf, 1, size, fp[0])) == size then
                    s = ffi.string(buf, size)
                end
            end

            ffi.C.fclose(fp[0])
            return s, s == nil and 'the game file could not be read' or nil
        end
    end

    local f = io.open(path, 'rb')

    if f == nil then
        return nil, 'the game file could not be opened'
    end

    local s = f:read('*a')
    f:close()
    return s
end

local function readPicture(file)
    local path = AshitaCore:GetResourceManager():GetFilePath(file)

    if type(path) ~= 'string' or path == '' then
        return nil, 'the game has no such file'
    end

    return P.readFile(path)
end

-- Replaced by the tests.
function P.createTexture(file)
    local s, why = readPicture(file)

    if s == nil then
        return nil, why
    end

    local out, bytes, w, h = P.decode(s)

    if out == nil then
        return nil, bytes
    end

    local ffi, d3d8 = require('ffi'), require('d3d8')
    local tex = ffi.new('IDirect3DTexture8*[1]')
    local hr  = ffi.C.D3DXCreateTextureFromFileInMemoryEx(d3d8.get_device(), out, bytes, w, h, 0, 0, ffi.C.D3DFMT_UNKNOWN,
        ffi.C.D3DPOOL_MANAGED, 0xFFFFFFFF, 0xFFFFFFFF, 0, nil, nil, tex)

    if hr ~= 0 or tex[0] == nil then
        return nil, 'the graphics card refused it'
    end

    return { id = tonumber(ffi.cast('uint32_t', tex[0])), release = function () tex[0]:Release() end }
end

local function forget(file)
    local e = S.cache[file]
    S.cache[file] = nil

    if e ~= nil and e.tex ~= nil then
        pcall(e.tex.release)
    end
end

-- The picture of a map as ImGui takes it, or nil and the reason (a failure is not tried again until release()).
function P.texture(zone, floor)
    if not P.has(zone, floor) then
        return nil, 'no such map'
    end

    local file = data().maps[zone][floor][2]
    local e    = S.cache[file]
    S.tick = S.tick + 1

    if e == nil then
        local count, oldest = 0, nil

        for f, c in pairs(S.cache) do
            count = count + 1

            if oldest == nil or c.tick < S.cache[oldest].tick then
                oldest = f
            end
        end

        if count >= P.CACHE_MAX then
            forget(oldest)
        end

        local ok, tex, why = pcall(P.createTexture, file)
        e = (ok and tex ~= nil) and { tex = tex } or { why = ok and why or tex }
        S.cache[file] = e
        collectgarbage('collect') -- the copies of a large picture go at once
    end

    e.tick = S.tick
    return e.tex and e.tex.id, e.why
end

-- Frees every picture (window closed, addon unloaded).
function P.release()
    for file in pairs(S.cache) do
        forget(file)
    end
end

function P.cached()
    local n = 0

    for _ in pairs(S.cache) do
        n = n + 1
    end

    return n
end

return P
