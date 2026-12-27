--[[
    The two actors other people may see: the Vinewood Zombie and the reverend.

    The player they came for runs the scene. The server passes on what happens to everyone close by, and each of
    them gets their own copy, so nobody can push, kill or steal the one somebody else is talking to.
]]
local FX = require 'client.fx'

---@class ShowKind
---@field models string[]
---@field voice string
---@field enter fun(ped: number, spot: vector3, heading: number)
---@field leave fun(ped: number, owner: number, scared: boolean) returns once they are gone
---@field act? fun(ped: number, index: number, done: fun(): boolean)
---@field struck? fun(ped: number) this player attacked them

local Show = { kinds = {} } ---@type { kinds: table<string, ShowKind> }

local GONE = 90.0
local puppets = {} ---@type table<number, table> whose scene it is -> the copy on this screen
local live = false -- this player is running a scene

--------------------------------------------------------------------------------
-- Attacks
--------------------------------------------------------------------------------

local function yes(value) return value and value ~= 0 end

---True on the frame this player attacks a ped. They are invincible, so this looks at the attacker and not the damage.
function Show.struck(target)
    local me = cache.ped
    if not DoesEntityExist(target) or IsPedDeadOrDying(me, true) then return false end
    if yes(HasEntityBeenDamagedByEntity(target, me, true)) then
        ClearEntityLastDamageEntity(target)
        return true
    end

    local at, here = GetEntityCoords(target), GetEntityCoords(me)
    if yes(IsPedShooting(me)) and yes(IsPlayerFreeAimingAtEntity(cache.playerId, target)) then return true end
    local landed, where = GetPedLastWeaponImpactCoord(me)
    if yes(landed) and #(where - at) < 1.2 then return true end

    if yes(IsPedPerformingMeleeAction(me)) and #(here - at) < 2.2 then
        local forward, dx, dy = GetEntityForwardVector(me), at.x - here.x, at.y - here.y
        if GetMeleeTargetForPed(me) == target or dx * forward.x + dy * forward.y > 0.3 then return true end
    end
    local vehicle = cache.vehicle
    return vehicle and cache.seat == -1 and GetEntitySpeed(vehicle) > 4.0 and yes(IsEntityTouchingEntity(vehicle, target)) or false
end

---Nothing hurts them, moves them or knocks them over.
function Show.protect(ped)
    SetEntityInvincible(ped, true)
    SetPedCanRagdoll(ped, false)
end

--------------------------------------------------------------------------------
-- Running a scene
--------------------------------------------------------------------------------

function Show.begin(kind, spot, heading)
    live = true
    TriggerServerEvent('cr_graverobbing:server:show', 'enter', { kind = kind, x = spot.x, y = spot.y, z = spot.z, heading = heading })
end

---@param what 'line'|'act'|'quiet'|'gesture'|'give'
function Show.tell(what, detail)
    if live then TriggerServerEvent('cr_graverobbing:server:show', what, detail) end
end

function Show.finish(scared)
    if live then TriggerServerEvent('cr_graverobbing:server:show', 'leave', scared == true) end
    live = false
end

--------------------------------------------------------------------------------
-- Watching one
--------------------------------------------------------------------------------

local function ownerPed(owner)
    local player = GetPlayerFromServerId(owner)
    return player ~= -1 and GetPlayerPed(player) or cache.ped
end

local function forget(owner, puppet)
    puppet.over = true
    if puppets[owner] == puppet then puppets[owner] = nil end
    FX.delete(puppet.ped)
end

local function appear(owner, show, entrance)
    local kind = Show.kinds[show.kind]
    if not kind then return end
    local puppet = { kind = kind, turn = 0 }
    puppets[owner] = puppet

    CreateThread(function()
        local spot = vec3(show.x, show.y, show.z)
        local ped = FX.ped(FX.model(kind.models), spot.x, spot.y, FX.ground(spot.x, spot.y, spot.z), show.heading)
        puppet.ped = ped
        if not ped or puppet.over then return forget(owner, puppet) end
        Show.protect(ped)
        if entrance then
            local ok, err = pcall(kind.enter, ped, spot, show.heading)
            if not ok then lib.print.error(('the %s could not make an entrance: %s'):format(show.kind, err)) end
        end
        if not DoesEntityExist(ped) then return forget(owner, puppet) end
        TaskTurnPedToFaceEntity(ped, ownerPed(owner), 1200)
        puppet.ready = true

        while DoesEntityExist(ped) do
            if #(GetEntityCoords(cache.ped) - GetEntityCoords(ped)) > GONE then return forget(owner, puppet) end
            if kind.struck and Show.struck(ped) then kind.struck(ped) end
            Wait(0)
        end
    end)
    return puppet
end

---Runs `what_` on the copy, once it has finished arriving.
local function direct(puppet, what_)
    CreateThread(function()
        local limit = GetGameTimer() + 9000
        while not puppet.ready and not puppet.over and GetGameTimer() < limit do Wait(50) end
        if puppet.ready and DoesEntityExist(puppet.ped) then what_(puppet.ped) end
    end)
end

RegisterNetEvent('cr_graverobbing:client:show', function(owner, show, what, detail)
    local puppet = puppets[owner]
    if what == 'enter' and puppet then
        forget(owner, puppet)
        puppet = nil
    end
    if what == 'leave' then
        if not puppet then return end
        puppets[owner] = nil
        puppet.turn = puppet.turn + 1
        return CreateThread(function()
            local limit = GetGameTimer() + 9000
            while not puppet.ready and not puppet.over and GetGameTimer() < limit do Wait(50) end
            if puppet.ready and DoesEntityExist(puppet.ped) then
                pcall(puppet.kind.leave, puppet.ped, ownerPed(owner), detail == true)
            end
            forget(owner, puppet)
        end)
    end

    puppet = puppet or appear(owner, show, what == 'enter')
    if not puppet then return end
    if what == 'line' then
        puppet.turn = puppet.turn + 1
        local turn = puppet.turn
        direct(puppet, function(ped)
            if puppet.turn == turn then FX.recorded(ped, puppet.kind.voice, detail, function() return puppet.turn ~= turn end) end
        end)
    elseif what == 'act' and puppet.kind.act then
        puppet.acting = detail
        direct(puppet, function(ped)
            puppet.kind.act(ped, detail, function() return puppet.acting ~= detail or puppet.over or puppets[owner] ~= puppet end)
        end)
    elseif what == 'quiet' then
        puppet.turn, puppet.acting = puppet.turn + 1, nil
        direct(puppet, FX.quiet)
    elseif what == 'gesture' then
        direct(puppet, FX.gesture)
    elseif what == 'give' then
        direct(puppet, FX.give)
    end
end)

return Show
