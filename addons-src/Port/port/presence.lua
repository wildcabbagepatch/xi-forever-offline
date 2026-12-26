--[[
* Port - 1.4.0: the button beside Squads, Gambits and Trove
* Project: XI: Forever Offline
* Copyright (C) 2026 wildthing
* SPDX-License-Identifier: GPL-3.0-only
* Licensed under the GNU General Public License v3.0 only; see LICENSE.
*
* The Squads menu (servermenu 1.93) draws the row of buttons. As Gambits and XITrove do, Port tells it what to draw with
* small files in the character's folder, config/addons/xiforever/<Name>_<ServerId>/ :
*   port.loaded   while Port is loaded
*   port.row      while its button belongs in the row
*   port.open     while its window is shown
* Each holds the game process's id, so a file left behind by a crash counts as absent. "/xifoport" says that one of them
* changed. The menu keeps menu.port there itself while it is loaded (a menu that knows Port's button): without it nobody
* would draw the button, and nobody would stop the "/xifoport" line, so that line is sent only while the menu is there.
* Every file error means "not there". Nothing here talks to the server.
--]]

local P = {}

P.SIGNAL  = '/xifoport'
P.POLL_MS = 1000
P.WAIT_MS = 10000 -- how long the menu may take to load before Port shows the button itself

local NAMES = { 'port.loaded', 'port.row', 'port.open' }

local S = { dir = nil, at = nil, said = {}, menu = false, missingSince = nil }

function P.pid()
    if S.pid == nil then
        S.pid = false

        pcall(function ()
            local ffi = require('ffi')
            pcall(ffi.cdef, 'unsigned long GetCurrentProcessId(void);')
            S.pid = tonumber(ffi.C.GetCurrentProcessId()) or false
        end)
    end

    return S.pid or nil
end

-- a mark of THIS game process
function P.valid(path)
    local f = io.open(path, 'r')

    if f == nil then
        return false
    end

    local text = f:read('*a') or ''
    f:close()

    local pid, mine = tonumber(text:match('pid=(%d+)')), P.pid()
    return pid == nil or mine == nil or pid == mine
end

local function write(path, version)
    local f = io.open(path, 'w')

    if f == nil then
        return
    end

    local pid = P.pid()
    f:write('Port ' .. tostring(version or '') .. '\n' .. (pid and string.format('pid=%d\n', pid) or ''))
    f:close()
end

local function clear()
    if S.dir ~= nil then
        for _, name in ipairs(NAMES) do
            os.remove(S.dir .. name)
        end
    end

    S.said = {}
end

-- opts: dir() -> the character's folder or nil, mkdir(path), send(line), version
function P.init(opts)
    P.opts = opts
end

-- Every frame. row = the button belongs in the row, open = the window is shown.
function P.tick(now, row, open)
    if S.at == nil or now - S.at >= P.POLL_MS or now < S.at then
        S.at = now
        local dir = P.opts.dir()

        if dir ~= S.dir then
            clear()
            S.dir, S.missingSince = dir, nil

            if dir ~= nil then
                pcall(P.opts.mkdir, (dir:gsub('[^/\\]+[/\\]$', ''))) -- the folder above first (a new installation)
                pcall(P.opts.mkdir, dir)
            end
        end

        S.menu = S.dir ~= nil and P.valid(S.dir .. 'menu.port')

        if S.menu or S.dir == nil then
            S.missingSince = nil
        elseif S.missingSince == nil then
            S.missingSince = now
        end
    end

    if S.dir == nil then
        return
    end

    local changed = false

    for name, on in pairs({ ['port.loaded'] = true, ['port.row'] = row == true, ['port.open'] = open == true }) do
        if S.said[name] ~= on then
            S.said[name], changed = on, true

            if on then
                write(S.dir .. name, P.opts.version)
            else
                os.remove(S.dir .. name)
            end
        end
    end

    if changed and S.menu then
        pcall(P.opts.send, P.SIGNAL)
    end
end

-- The button belongs in the row, but no Squads menu is there to draw it.
function P.alone(now)
    return S.missingSince ~= nil and now - S.missingSince >= P.WAIT_MS
end

function P.release()
    clear()
    S.dir, S.at, S.menu, S.missingSince = nil, nil, false, nil
end

return P
