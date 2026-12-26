--[[
* Port - 1.4.0: the look of the separate button
* Project: XI: Forever Offline
* Copyright (C) 2026 wildthing
* SPDX-License-Identifier: GPL-3.0-only
* Licensed under the GNU General Public License v3.0 only; see LICENSE.
*
* The separate button looks exactly like one button of the Squads | Gambits | Trove row (servermenu, buttonWindow): the
* window itself is the button, with the theme's launcher face, one rounded outline and gold text; the button inside has
* no face of its own, only the highlight under the mouse, or the lit colour while Port is open. The picture stands over
* the name. Without the picture (a missing file, no ffi) it is the name alone, as the row does it.
* Colours and sizes are the row's (xifo_ui.lua U.menu, servermenu X.LAUNCHER_*).
--]]

local B = {}

B.WIDE, B.HIGH, B.ICON = 54, 45, 26 -- with the picture
B.NAME_WIDE, B.NAME_HIGH = 50, 20   -- the name alone

local function times(c, f)
    return { math.min(c[1] * f, 1), math.min(c[2] * f, 1), math.min(c[3] * f, 1), c[4] or 1 }
end

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

-- face, hover, active, border, text, lit, litHover
function B.colors(th)
    if th.current == 'squad' then
        return {
            face = { 0.13, 0.16, 0.26, 0.95 }, hover = { 0.22, 0.27, 0.42, 1 }, active = { 0.30, 0.36, 0.55, 1 },
            border = { 0.89, 0.74, 0.40, 0.55 }, text = { 0.89, 0.74, 0.40, 1 },
            lit = { 0.55, 0.43, 0.18, 1 }, litHover = { 0.68, 0.54, 0.24, 1 },
        }
    end

    local c = th.colors

    return {
        face = alpha(c.button, 0.95), hover = times(c.button, 1.25), active = times(c.button, 1.40),
        border = alpha(c.gold, 0.55), text = c.gold, lit = c.tabSel, litHover = times(c.tabSel, 1.25),
    }
end

-- What to push around the window, as { colours, style variables }.
function B.style(th, lit)
    local c, s = B.colors(th), th.s

    return {
        { ImGuiCol_WindowBg,      c.face },
        { ImGuiCol_Border,        c.border },
        { ImGuiCol_Text,          c.text },
        { ImGuiCol_Button,        lit and c.lit or { 0, 0, 0, 0 } },
        { ImGuiCol_ButtonHovered, lit and c.litHover or c.hover },
        { ImGuiCol_ButtonActive,  lit and c.litHover or c.active },
    }, {
        { ImGuiStyleVar_WindowPadding,    { 1, 1 } },
        { ImGuiStyleVar_WindowBorderSize, 1 },
        { ImGuiStyleVar_WindowMinSize,    { 1, 1 } },
        { ImGuiStyleVar_WindowRounding,   s(6) },
        { ImGuiStyleVar_FrameRounding,    s(5) },
        { ImGuiStyleVar_FrameBorderSize,  0 },
        { ImGuiStyleVar_ItemSpacing,      { 0, 0 } },
    }
end

local picture = nil -- nil = not tried, false = could not be made, else { ptr, image }

-- Replaced by the tests.
function B.load()
    local d3d8, ffi = require('d3d8'), require('ffi')
    local base = addon.path

    if not base:match('[/\\]$') then
        base = base .. '/'
    end

    local f = assert(io.open(base .. 'icons/bar_port.png', 'rb'))
    local data = f:read('*a')
    f:close()

    local raw = ffi.new('IDirect3DTexture8*[1]')
    local hr = ffi.C.D3DXCreateTextureFromFileInMemoryEx(ffi.cast('IDirect3DDevice8*', d3d8.get_device()), data, #data,
        0xFFFFFFFF, 0xFFFFFFFF, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT,
        ffi.C.D3DX_DEFAULT, 0, nil, nil, raw)

    if hr ~= 0 or raw[0] == nil then
        return nil
    end

    local image = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', raw[0]))
    return { image = image, ptr = tonumber(ffi.cast('uint32_t', image)) }
end

function B.picture()
    if picture == nil then
        local ok, made = pcall(B.load)
        picture = (ok and made) or false
    end

    return picture or nil
end

function B.release()
    picture = nil
end

-- Width and height of the button now.
function B.size(th)
    if B.picture() ~= nil then
        return th.s(B.WIDE), th.s(B.HIGH)
    end

    return th.s(B.NAME_WIDE), th.s(B.NAME_HIGH)
end

-- The picture and the name over it, drawn on the button whose corner is x, y.
function B.face(imgui, th, x, y, w, name)
    local tex = B.picture()
    local box = math.floor(th.s(B.ICON) + 0.5)
    local ix, iy = math.floor(x + (w - box) / 2), math.floor(y + th.s(3))
    local dl = imgui.GetWindowDrawList()

    dl:AddImage(tex.ptr, { ix, iy }, { ix + box, iy + box }, { 0, 0 }, { 1, 1 }, th.u32({ 1, 1, 1, 1 }))

    local tw = imgui.CalcTextSize(name)
    tw = type(tw) == 'table' and (tw[1] or tw.x) or tw
    dl:AddText({ math.floor(x + (w - tw) / 2), iy + box - th.s(1) }, th.u32(B.colors(th).text), name)
end

return B
