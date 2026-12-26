--[[
* Port - 1.3.0: the character's shared theme (XI: Forever Offline)
* Project: XI: Forever Offline
* Copyright (C) 2026 wildthing
* SPDX-License-Identifier: GPL-3.0-only
* Licensed under the GNU General Public License v3.0 only; see LICENSE.
*
* The XI: Forever Offline windows (Squads menu, Gambits) keep ONE theme per character in
*   <Ashita>/config/addons/xiforever/<Name>_<ServerId>/ui.cfg     ("theme=<classic|squad|crimson>")
* (the kit's xifo_ui.lua). Port follows the same file with the same rules:
*   - it is written ONLY when the player picks a theme (here: a theme dot); loading never makes it;
*   - while it does not exist (or names no known theme) Port keeps its own saved theme;
*   - other lines in the file are kept as they are (only the theme line is replaced);
*   - one file per character, read at most once per POLL_MS and again at once when the character changes.
* Nothing here talks to the server. Every file error means "no shared theme".
--]]

local U = {}

U.POLL_MS = 1000
U.THEMES  = { classic = true, squad = true, crimson = true }

local S = { at = nil, id = false, theme = nil }

-- "<Name>_<ServerId>" as xifo_ui.lua builds it, or nil
function U.identity(name, id)
    name = tostring(name or ''):gsub('%z', ''):match('^%s*(.-)%s*$') or ''
    id = tonumber(id) or 0

    if name == '' or id <= 0 then
        return nil
    end

    return (name:gsub('[^%w_]', '_')) .. '_' .. string.format('%d', id)
end

function U.currentIdentity()
    local ok, name, id = pcall(function ()
        local party = AshitaCore:GetMemoryManager():GetParty()
        return party:GetMemberName(0), party:GetMemberServerId(0)
    end)

    if not ok then
        return nil
    end

    return U.identity(name, id)
end

local function installPath()
    local ok, p = pcall(function () return AshitaCore:GetInstallPath() end)

    if not ok or type(p) ~= 'string' or p == '' then
        return nil
    end

    if not p:match('[/\\]$') then
        p = p .. '/'
    end

    return p
end

function U.dir(install, identity)
    if type(install) ~= 'string' or identity == nil then
        return nil
    end

    return install .. 'config/addons/xiforever/' .. identity .. '/'
end

-- the folder of the character logged in now, or nil (1.4.0: also for the marks of port/presence.lua)
function U.folder()
    return U.dir(installPath(), U.currentIdentity())
end

-- the theme named in a ui.cfg, or nil
function U.read(path)
    local f = path and io.open(path, 'r')

    if not f then
        return nil
    end

    local found = nil

    for line in f:lines() do
        local k, v = line:match('^%s*([%w_]+)%s*=%s*(.-)%s*$')

        if k == 'theme' and U.THEMES[v] then
            found = v
        end
    end

    f:close()
    return found
end

-- writes the theme line, keeping every other line (a temporary file, then renamed over the old one)
function U.write(install, identity, theme, mkdir)
    local dir = U.dir(install, identity)

    if dir == nil or not U.THEMES[theme] then
        return false
    end

    if type(mkdir) == 'function' then
        pcall(mkdir, install .. 'config/addons/xiforever/')
        pcall(mkdir, dir)
    end

    local path, tmp = dir .. 'ui.cfg', dir .. 'ui.cfg.tmp'
    local lines = {}
    local old = io.open(path, 'r')

    if old then
        for line in old:lines() do
            if not line:match('^%s*theme%s*=') then
                lines[#lines + 1] = line
            end
        end

        old:close()
    end

    table.insert(lines, 1, 'theme=' .. theme)

    local f = io.open(tmp, 'w')

    if not f then
        return false
    end

    f:write(table.concat(lines, '\n') .. '\n')
    f:close()
    os.remove(path)

    if not os.rename(tmp, path) then
        os.remove(tmp)
        return false
    end

    return true
end

-- The shared theme of the character logged in now, or nil (none chosen: use Port's own). Reads the file at most
-- once per POLL_MS, and again at once when the character changes.
function U.poll(now, identityFn, install)
    local id = (identityFn or U.currentIdentity)()

    if id ~= S.id then
        S.id, S.at, S.theme = id, nil, nil
    end

    if id == nil then
        return nil
    end

    if S.at == nil or type(now) ~= 'number' or (now - S.at) >= U.POLL_MS then
        S.at    = now
        S.theme = U.read(U.dir(install or installPath(), id) and (U.dir(install or installPath(), id) .. 'ui.cfg'))
    end

    return S.theme
end

-- The player picked a theme: the character's shared choice from now on (also for the Squads menu and Gambits)
function U.pick(theme, identityFn, install, mkdir)
    local id = (identityFn or U.currentIdentity)()

    if id == nil or not U.THEMES[theme] then
        return false
    end

    mkdir = mkdir or function (p)
        if ashita and ashita.fs and ashita.fs.create_directory then
            ashita.fs.create_directory(p)
        end
    end

    local ok = U.write(install or installPath(), id, theme, mkdir)

    if ok then
        S.id, S.theme, S.at = id, theme, S.at
    end

    return ok
end

-- the shared theme read last for the current character (no file access)
function U.current()
    return S.theme
end

function U.reset()
    S.at, S.id, S.theme = nil, false, nil
end

return U
