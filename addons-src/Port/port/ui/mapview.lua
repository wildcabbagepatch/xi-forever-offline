--[[
* Port - the map beside the list (1.4.0)
* Project: XI: Forever Offline
* Copyright (C) 2026 wildthing
* SPDX-License-Identifier: GPL-3.0-only
* Licensed under the GNU General Public License v3.0 only; see LICENSE.
*
* Shows the game's own map of one zone with Port's destinations and the exits
* to other zones on it. Clicking a destination only SELECTS it: the footer and
* its Teleport button are the same as for a click in the list (ui/window.lua), so
* nothing here can send a request.
*
* The map is one InvisibleButton with everything drawn on top of it, so the
* mouse is handled here: drag moves the map, the wheel zooms at the pointer,
* a click without a drag picks what is under the pointer, the right button
* goes back to the previous map.
*
* View coordinates are those of the game's 512 x 512 map (port/maps.lua).
--]]

local imgui = require('imgui')
local WG    = require('port.ui.widgets')

local V = {}

V.ZOOM_MAX  = 10
V.CLICK_PX  = 4   -- movement before a press counts as a drag
V.BACK_KEEP = 20

-- Marker look per category; the layer switches use the same order and colours.
V.LAYERS = {
    { key = 'hp', pref = 'map_hp', label = 'Home Points',     color = { 0.25, 0.60, 1.00, 1 } },
    { key = 'sg', pref = 'map_sg', label = 'Survival Guides', color = { 0.20, 0.72, 0.36, 1 } },
    { key = 'sp', pref = 'map_sp', label = 'Gate Crystals',   color = { 0.68, 0.40, 0.95, 1 } },
    { key = 'rp', pref = 'map_rp', label = 'Runic Portals',   color = { 0.95, 0.55, 0.15, 1 } },
}
V.EXITS  = { key = 'exits', pref = 'map_exits', label = 'Exits', color = { 0.10, 0.55, 0.25, 1 } }
V.LOCKED = { 0.52, 0.52, 0.52, 1 }
V.NAMES_PX = 330 -- unscaled: on a smaller map the exits' names show only under the pointer
V.PICKED = { 1.00, 0.85, 0.20, 1 }

local BY_KEY = {}

for _, l in ipairs(V.LAYERS) do
    BY_KEY[l.key] = l
end

local D = {} -- maps, catalog, zone, theme, rows, pref, setPref

local S -- view state, see V.reset

function V.reset()
    S = {
        zone = nil, floor = nil,      -- the map shown
        x = 256, y = 256, zoom = 1,   -- the point in the middle, and the zoom
        follow = true,                -- shows the player's zone until another map is picked
        here = nil,                   -- the zone the player was in last
        back = {},                    -- maps shown before
        press = nil,                  -- { x, y, moved } while the button is down
        note = nil,                   -- text under the tools, e.g. a spot without a map
        zoneFilter = { '' },
        layerBuf = { false },
        names = nil,                  -- zones by name, for the picker
    }
end

V.reset()

function V.init(deps)
    D = deps
end

function V.view()
    return S
end

-----------------------------------------------------------------------------
-- Which map is shown
-----------------------------------------------------------------------------

local function remember()
    if S.zone ~= nil then
        S.back[#S.back + 1] = { S.zone, S.floor }

        if #S.back > V.BACK_KEEP then
            table.remove(S.back, 1)
        end
    end
end

local function place(zone, floor)
    S.zone, S.floor = zone, D.maps.floorOf(zone, floor)
    S.x, S.y, S.zoom = 256, 256, 1
    S.press, S.note = nil, nil
end

-- Another map, picked by the player.
function V.open(zone, floor)
    if zone ~= S.zone or (floor ~= nil and floor ~= S.floor) then
        remember()
    end

    S.follow = false
    place(zone, floor)
end

function V.goBack()
    local last = table.remove(S.back)

    if last ~= nil then
        S.follow = false
        place(last[1], last[2])
    end

    return last ~= nil
end

local function centreOn(x, y, zoom)
    local px, py = D.maps.project(S.zone, S.floor, x, y)

    if px ~= nil then
        S.x, S.y, S.zoom = px, py, math.max(S.zoom, zoom)
    end
end

-- The map of a destination, with the destination in the middle.
function V.show(row)
    local spot = D.maps.spot(row)

    V.open(row.zone, spot and spot.floor)

    if spot ~= nil and spot.floor ~= nil then
        centreOn(spot.x, spot.y, 2)
    elseif S.floor ~= nil then
        S.note = 'The game has no map of the place where ' .. D.rows.displayName(row) .. ' is.'
    end
end

-- The player's own zone and place.
function V.showPlayer()
    local zone = D.zone.current()

    if zone == nil then
        return
    end

    local x, y, h = D.maps.player()
    V.open(zone, x and D.maps.playerFloor(x, y, h))
    S.follow = true

    if x ~= nil then
        centreOn(x, y, 2)
    end
end

-- Shows the zone the player is in until another map is picked. A zone change
-- (a trip, a walk) shows the new zone again, whatever was picked before.
local function followPlayer()
    local zone = D.zone.current()

    if zone ~= nil and zone ~= S.here then
        S.follow = S.follow or S.here ~= nil
        S.here = zone
    end

    if not S.follow or zone == nil then
        return
    end

    local x, y, h = D.maps.player()
    local floor = x and D.maps.playerFloor(x, y, h) or nil

    if zone ~= S.zone or (floor ~= nil and floor ~= S.floor and D.maps.has(zone, floor)) then
        place(zone, floor)
    end
end

-----------------------------------------------------------------------------
-- Tools above the map
-----------------------------------------------------------------------------

local function zonesByName()
    -- Client names can come a little late, so the list is built again until all are there.
    if S.names ~= nil and S.names.complete then
        return S.names
    end

    local list = { complete = true }

    for _, zone in ipairs(D.maps.zones()) do
        local name, fromClient = D.catalog.zoneName(zone)
        list[#list + 1] = { zone = zone, name = name, key = D.catalog.normalize(name) }
        list.complete = list.complete and fromClient
    end

    table.sort(list, function (a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.zone < b.zone
    end)

    S.names = list
    return list
end

local function drawZonePicker(width)
    local s = D.theme.s

    imgui.SetNextItemWidth(width)
    D.rows.guarded(imgui.BeginCombo('##port_map_zone', S.zone and (D.catalog.zoneName(S.zone)) or 'Choose a zone'), function ()
        imgui.SetNextItemWidth(s(190))
        imgui.InputTextWithHint('##port_map_zone_find', 'Find a zone', S.zoneFilter, 32)

        local want = D.catalog.normalize(S.zoneFilter[1])

        for _, z in ipairs(zonesByName()) do
            if want == '' or string.find(z.key, want, 1, true) then
                if imgui.Selectable(z.name .. '##port_map_zone_' .. z.zone, z.zone == S.zone) then
                    V.open(z.zone)
                    S.zoneFilter[1] = ''
                end
            end
        end
    end, imgui.EndCombo)

    local floors = S.zone and D.maps.floors(S.zone) or {}

    if #floors > 1 then
        local at = 1

        for i, f in ipairs(floors) do
            if f == S.floor then at = i end
        end

        D.fits(s(100))
        imgui.SetNextItemWidth(s(100))
        D.rows.guarded(imgui.BeginCombo('##port_map_floor', string.format('Map %d of %d', at, #floors)), function ()
            for i, f in ipairs(floors) do
                if imgui.Selectable(string.format('Map %d##port_map_floor_%d', i, f), f == S.floor) then
                    V.open(S.zone, f)
                end
            end
        end, imgui.EndCombo)
    end
end

local function drawLayers()
    D.rows.guarded(imgui.BeginPopup('##port_map_layers'), function ()
        local function switch(layer)
            S.layerBuf[1] = D.pref(layer.pref) ~= false

            if imgui.Checkbox(layer.label .. '##port_' .. layer.pref, S.layerBuf) then
                D.setPref(layer.pref, S.layerBuf[1] == true)
            end
        end

        for _, layer in ipairs(V.LAYERS) do
            switch(layer)
        end

        switch(V.EXITS)
        imgui.TextDisabled('Grey: locked for this character.')
    end, imgui.EndPopup)
end

local function textSize(text)
    return WG.vec(imgui.CalcTextSize(text))
end

local function zoomAt(zoom, dx, dy, k)
    local next_ = math.max(1, math.min(V.ZOOM_MAX, zoom))
    local k2 = k * next_ / S.zoom

    S.x, S.y = S.x + dx / k - dx / k2, S.y + dy / k - dy / k2
    S.zoom = next_
end

local function tool(label, tip, sameLine)
    if sameLine then
        D.fits(textSize(label) + D.theme.s(12)) -- a narrow map: the rest of the tools on a new line
    end

    local clicked = imgui.Button(label)

    if imgui.IsItemHovered() then
        imgui.SetTooltip(tip)
    end

    return clicked
end

local function drawTools()
    imgui.BeginDisabled(#S.back == 0)
    D.rows.guarded(true, function ()
        if tool('Back##port_map_back', 'The previous map (or right-click the map)') and #S.back > 0 then
            V.goBack()
        end
    end, imgui.EndDisabled)

    -- The zone's name takes the room the other tools leave, so they stay on one line as long as possible.
    local s, gap = D.theme.s, D.theme.s(8)
    local others = 0

    for _, label in ipairs({ 'Me', '-', '+', 'Layers' }) do
        others = others + textSize(label) + s(12) + gap
    end

    if S.zone ~= nil and #D.maps.floors(S.zone) > 1 then
        others = others + s(100) + gap
    end

    imgui.SameLine()

    local width = math.max(s(110), math.min(s(260), WG.vec(imgui.GetContentRegionAvail()) - others - 1))
    D.fits(width)
    drawZonePicker(width)

    if tool('Me##port_map_me', 'The map where you are', true) then
        V.showPlayer()
    end

    if tool('-##port_map_out', 'Zoom out (mouse wheel)', true) then
        zoomAt(S.zoom / 1.35, 0, 0, 1)
    end

    if tool('+##port_map_in', 'Zoom in (mouse wheel)', true) then
        zoomAt(S.zoom * 1.35, 0, 0, 1)
    end

    if tool('Layers##port_map_layers_btn', 'What the map shows', true) then
        imgui.OpenPopup('##port_map_layers')
    end

    drawLayers()
end

-----------------------------------------------------------------------------
-- What is on the map
-----------------------------------------------------------------------------

-- Destinations of this map as { item, x, y } in map coordinates.
function V.markers(list)
    local out = {}

    for _, item in ipairs(list) do
        if item.row.zone == S.zone and D.pref(BY_KEY[item.row.tab].pref) ~= false then
            local spot = D.maps.spot(item.row)

            if spot ~= nil and spot.floor == S.floor and S.floor ~= nil then
                local px, py = D.maps.project(S.zone, S.floor, spot.x, spot.y)
                out[#out + 1] = { item = item, x = px, y = py }
            end
        end
    end

    return out
end

local function drawMarker(dl, x, y, r, tab, color, ring)
    local dark = D.theme.u32({ 0.05, 0.05, 0.05, 1 })
    local col  = D.theme.u32(color)

    if ring ~= nil then
        dl:AddCircle({ x, y }, r * 1.9, dark, 0, math.max(4, r * 0.75)) -- a dark edge: the maps are light
        dl:AddCircle({ x, y }, r * 1.9, D.theme.u32(ring), 0, math.max(2, r * 0.4))
    end

    if tab == 'hp' then -- diamond
        for _, p in ipairs({ { r * 1.35, dark }, { r, col } }) do
            local q = p[1]
            dl:AddTriangleFilled({ x, y - q }, { x + q, y }, { x, y + q }, p[2])
            dl:AddTriangleFilled({ x, y - q }, { x, y + q }, { x - q, y }, p[2])
        end
    elseif tab == 'sg' then -- book
        local q = r * 0.8
        dl:AddRectFilled({ x - q * 1.3, y - q * 1.3 }, { x + q * 1.3, y + q * 1.3 }, dark, 0)
        dl:AddRectFilled({ x - q, y - q }, { x + q, y + q }, col, 0)
        dl:AddLine({ x, y - q }, { x, y + q }, dark, math.max(1, r * 0.2))
    else -- crystal, portal
        dl:AddCircleFilled({ x, y }, r * 1.2, dark)
        dl:AddCircleFilled({ x, y }, r * 0.9, col)

        if tab == 'rp' then
            dl:AddCircleFilled({ x, y }, r * 0.35, dark)
        end
    end
end

-- The player: an arrow in the direction the character faces (0 = east, clockwise on the map).
local function drawPlayer(dl, x, y, r, yaw)
    local function point(angle, length)
        return { x + math.cos(yaw + angle) * length, y + math.sin(yaw + angle) * length }
    end

    for _, p in ipairs({ { 1.45, { 1, 1, 1, 1 } }, { 1, { 0.85, 0.10, 0.10, 1 } } }) do
        local tip, left, right, tail = point(0, r * 1.5 * p[1]), point(2.5, r * p[1]), point(-2.5, r * p[1]), point(math.pi, r * 0.35)
        local col = D.theme.u32(p[2])
        dl:AddTriangleFilled(tip, left, tail, col)
        dl:AddTriangleFilled(tip, tail, right, col)
    end
end

-- A small triangle pointing away from the middle of the map.
local function drawExit(dl, x, y, r, dx, dy, hot)
    local yaw = (dx == 0 and dy == 0) and 0 or math.atan2(dy, dx)

    for _, p in ipairs({ { 1.5, { 1, 1, 1, 1 } }, { 1, hot and D.theme.colors.gold or V.EXITS.color } }) do
        local q = r * p[1]
        dl:AddTriangleFilled({ x + math.cos(yaw) * q, y + math.sin(yaw) * q }, { x + math.cos(yaw + 2.4) * q, y + math.sin(yaw + 2.4) * q },
            { x + math.cos(yaw - 2.4) * q, y + math.sin(yaw - 2.4) * q }, D.theme.u32(p[2]))
    end
end

-- Text on a dark plate; returns true when the pointer is on it.
local function plate(dl, x, y, text, color, mx, my)
    local w, h = textSize(text)
    local over = mx ~= nil and mx >= x - 3 and mx <= x + w + 3 and my >= y - 1 and my <= y + h + 1

    dl:AddRectFilled({ x - 3, y - 1 }, { x + w + 3, y + h + 1 }, D.theme.u32({ 0.05, 0.05, 0.07, over and 0.95 or 0.72 }), 3)
    dl:AddText({ x, y }, D.theme.u32(over and D.theme.colors.gold or color), text)
    return over
end

local function near(ax, ay, bx, by, r)
    return (ax - bx) ^ 2 + (ay - by) ^ 2 <= r * r
end

-----------------------------------------------------------------------------
-- The map
-----------------------------------------------------------------------------

local function statusText(item, here)
    if item.unlocked == false then
        return 'Locked'
    end

    return D.rows.statusOf(item.row, item.unlocked, here).text
end

-- list: every destination that passes the header's filters. selectedKey:
-- '<tab>:<id>' of the list's selection. Returns the row of a destination that
-- was clicked, or nil.
function V.draw(list, selectedKey)
    local th = D.theme

    followPlayer()
    drawTools()

    if S.note ~= nil then
        imgui.TextColored(th.colors.secondary, S.note)
    end

    local w, h = WG.vec(imgui.GetContentRegionAvail())
    w, h = math.max(w, 50), math.max(h, 50)

    imgui.InvisibleButton('##port_map', { w, h })

    local hovered, active = imgui.IsItemHovered() == true, imgui.IsItemActive() == true
    local x, y   = WG.vec(imgui.GetItemRectMin())
    local mx, my = WG.vec(imgui.GetMousePos())
    local cx, cy = x + w / 2, y + h / 2
    local k      = math.min(w, h) / 512 * S.zoom
    local clicked = false

    -- Mouse: drag, click, wheel, right button.
    if active then
        if S.press == nil then
            S.press = { x = mx, y = my, moved = false }
        end

        local dx, dy = mx - S.press.x, my - S.press.y

        if S.press.moved or math.abs(dx) >= V.CLICK_PX or math.abs(dy) >= V.CLICK_PX then
            S.press.moved = true
            S.x, S.y = S.x - dx / k, S.y - dy / k
            S.press.x, S.press.y = mx, my
        end
    elseif S.press ~= nil then
        clicked = hovered and not S.press.moved
        S.press = nil
    end

    if hovered then
        local wheel = imgui.GetIO().MouseWheel

        if type(wheel) == 'number' and wheel ~= 0 then
            zoomAt(S.zoom * 1.2 ^ wheel, mx - cx, my - cy, k)
            k = math.min(w, h) / 512 * S.zoom
        end

        if imgui.IsMouseClicked(1) and V.goBack() then
            k = math.min(w, h) / 512 * S.zoom
        end
    end

    -- The map never leaves the view; a side that fits stays in the middle.
    local function keep(v, half)
        return half >= 256 and 256 or math.max(half - 20, math.min(532 - half, v))
    end

    S.x, S.y = keep(S.x, w / 2 / k), keep(S.y, h / 2 / k)

    local function sx(px) return cx + (px - S.x) * k end
    local function sy(py) return cy + (py - S.y) * k end

    local dl = imgui.GetWindowDrawList()
    local picked, action = nil, nil

    dl:PushClipRect({ x, y }, { x + w, y + h }, true)

    local ok, err = pcall(function ()
        dl:AddRectFilled({ x, y }, { x + w, y + h }, th.u32(th.colors.panel), 0)

        local free = hovered and not (S.press ~= nil and S.press.moved) -- the pointer can pick what is on the map
        local problem = nil

        if S.zone == nil then
            problem = 'Choose a zone, or wait until you are in the game.'
        elseif S.floor == nil then
            problem = 'The game has no map of ' .. D.catalog.zoneName(S.zone) .. '.'
        else
            local tex, why = D.maps.texture(S.zone, S.floor)

            if tex ~= nil then
                dl:AddImage(tex, { sx(0), sy(0) }, { sx(512), sy(512) }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF)
            else
                problem = 'The map picture could not be opened: ' .. tostring(why)
            end
        end

        if S.floor ~= nil then
            local r       = th.s(6) * math.min(1.6, 0.9 + S.zoom * 0.1)
            local markers = V.markers(list)
            local over    = nil

            for _, m in ipairs(markers) do
                m.sx, m.sy = sx(m.x), sy(m.y)

                if free and near(m.sx, m.sy, mx, my, r * 1.5) then
                    over = m
                end
            end

            -- Exits, with the name of the zone they lead to.
            local overExit = nil

            if D.pref(V.EXITS.pref) ~= false then
                local labels = {}

                for _, e in ipairs(D.maps.exits(S.zone, S.floor)) do
                    local px, py = D.maps.project(S.zone, S.floor, e.x, e.y)
                    local ex, ey = sx(px), sy(py)
                    local hot    = free and over == nil and near(ex, ey, mx, my, r * 1.5)

                    if hot then overExit = e end

                    drawExit(dl, ex, ey, r, px - 256, py - 256, hot)

                    if ex > x and ex < x + w and ey > y and ey < y + h and (hot or 512 * k >= th.s(V.NAMES_PX)) then
                        local text   = D.catalog.zoneName(e.to)
                        local tw, tH = textSize(text)
                        local lx     = math.max(x + 6, math.min(ex - tw / 2, x + w - tw - 6))
                        local ly     = ey + r * 1.6

                        if ly + tH > y + h - 3 then ly = ey - r * 1.6 - tH end

                        local busy = false

                        for _, l in ipairs(labels) do
                            busy = busy or (math.abs(l[2] - ly) < tH + 3 and lx < l[1] + l[3] + 8 and l[1] < lx + tw + 8)
                        end

                        if not busy then
                            labels[#labels + 1] = { lx, ly, tw, text, e }
                        end
                    end
                end

                for _, l in ipairs(labels) do
                    local can = free and over == nil

                    if plate(dl, l[1], l[2], l[4], { 0.75, 0.95, 0.78, 1 }, can and mx or nil, my) then
                        overExit = l[5]
                    end
                end
            end

            -- The player, under the markers: a Home Point is often right where one stands.
            if D.zone.current() == S.zone then
                local ux, uy, uh, yaw = D.maps.player()

                if ux ~= nil then
                    local floor = D.maps.playerFloor(ux, uy, uh)

                    if floor == S.floor or floor == nil then
                        local px, py = D.maps.project(S.zone, S.floor, ux, uy)
                        drawPlayer(dl, sx(px), sy(py), r * 1.5, yaw or 0)
                    end
                end
            end

            local here = D.zone.current() == S.zone

            for _, m in ipairs(markers) do
                local row   = m.item.row
                local color = m.item.unlocked == false and V.LOCKED or BY_KEY[row.tab].color
                local ring  = D.rows.key(row) == selectedKey and V.PICKED or (m == over and { 1, 1, 1, 1 } or nil)
                drawMarker(dl, m.sx, m.sy, r, row.tab, color, ring)
            end

            if over ~= nil then
                local row = over.item.row
                imgui.SetTooltip(D.rows.displayName(row) .. '\n' .. D.rows.CATEGORY_LABEL[row.tab] .. ' - ' .. statusText(over.item, here))

                if clicked then
                    picked = row
                end
            elseif overExit ~= nil then
                imgui.SetTooltip('To ' .. D.catalog.zoneName(overExit.to) .. ' (click: its map)')

                if clicked then
                    action = function () V.open(overExit.to, overExit.floor) end
                end
            end
        end

        if problem ~= nil then
            plate(dl, cx - textSize(problem) / 2, cy, problem, th.colors.text)
        end
    end)

    dl:PopClipRect()

    if not ok then
        error(err, 0)
    end

    if action ~= nil then
        action()
    end

    return picked
end

return V
