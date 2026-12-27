-- Lets everyone nearby see and hear the Vinewood Zombie and the reverend. The player they came for reports what
-- happens. Only somebody who really has one of them in front of them can, and only from a fixed list of things.
local config = require 'config.server'
local Wallet = require 'server.wallet'
local Security = require 'server.security'

local Show = {}

local SEE, FORGET, LONGEST = 60.0, 80.0, 240
local shows = {} ---@type table<number, table> by the player it belongs to

local LINES = {
    zombie = { '^PBZB_%u%u%u%u%d?$', '^GENERIC_[%u_]+$' },
    reverend = { '^PBJS_%u%u%u%u$', '^GENERIC_[%u_]+$', '^RECGF_BHAB$' },
}

local function number(value) return type(value) == 'number' and value == value and math.abs(value) < 20000.0 end

local function near(src, x, y, z, range)
    return #(GetEntityCoords(GetPlayerPed(src)) - vec3(x, y, z)) <= range
end

local function allowed(src, kind)
    if GetPlayerRoutingBucket(src) ~= 0 then return false end
    if kind == 'zombie' then
        return Wallet.offered(src) or IsPlayerAceAllowed(src, 'command.' .. config.adminCommand)
    end
    local tip = Wallet.tip(src)
    return kind == 'reverend' and tip ~= nil and tip.stage == 2 and near(src, tip.x, tip.y, tip.z, 10.0)
end

local VALID = {
    line = function(show, line)
        if type(line) ~= 'string' or #line > 40 then return false end
        for _, pattern in ipairs(LINES[show.public.kind]) do
            if line:find(pattern) then return true end
        end
        return false
    end,
    act = function(show, index) return show.public.kind == 'zombie' and math.type(index) == 'integer' and index >= 1 and index <= 20 end,
    quiet = function(_, detail) return detail == nil end,
    gesture = function(_, detail) return detail == nil end,
    give = function(_, detail) return detail == nil end,
    leave = function(_, scared) return type(scared) == 'boolean' end,
}

---@param only? boolean just the players who came close enough since the last time
local function tell(owner, show, what, detail, only)
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if id ~= owner then
            local spot, before = show.public, show.seen[id]
            local ped = GetPlayerPed(id)
            local inside = ped ~= 0 and GetPlayerRoutingBucket(id) == 0
            if inside and near(id, spot.x, spot.y, spot.z, SEE) then
                show.seen[id] = true
            elseif not inside or not near(id, spot.x, spot.y, spot.z, FORGET) then
                show.seen[id] = nil
            end
            if (only and show.seen[id] and not before) or (not only and (show.seen[id] or (before and what == 'leave'))) then
                TriggerClientEvent('cr_graverobbing:client:show', id, owner, spot, what, detail)
            end
        end
    end
end

function Show.stop(src, scared)
    local show = shows[src]
    if not show then return end
    shows[src] = nil
    tell(src, show, 'leave', scared == true)
end

local ticking = false

---Shows them to whoever walks up later, and ends scenes that never reported an end.
local function tick()
    if ticking then return end
    ticking = true
    CreateThread(function()
        while next(shows) do
            Wait(2000)
            for owner, show in pairs(shows) do
                if os.time() > show.stop then Show.stop(owner) else tell(owner, show, 'here', nil, true) end
            end
        end
        ticking = false
    end)
end

local function begin(src, at)
    if type(at) ~= 'table' or not LINES[at.kind] or not (number(at.x) and number(at.y) and number(at.z) and number(at.heading)) then return end
    if not allowed(src, at.kind) or not near(src, at.x, at.y, at.z, 15.0) then return end
    Show.stop(src)
    local show = { seen = {}, stop = os.time() + LONGEST, public = { kind = at.kind, x = at.x + 0.0, y = at.y + 0.0, z = at.z + 0.0, heading = at.heading + 0.0 } }
    shows[src] = show
    tell(src, show, 'enter')
    tick()
end

RegisterNetEvent('cr_graverobbing:server:show', function(what, detail)
    local src = source
    if not Security.allow(src, 'show', 5000, 20) then return end
    if what == 'enter' then return begin(src, detail) end
    local show = shows[src]
    if not show or not VALID[what] or not VALID[what](show, detail) then return end
    if what == 'leave' then return Show.stop(src, detail) end
    tell(src, show, what, detail)
end)

return Show
