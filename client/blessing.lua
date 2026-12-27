--[[
    The thanks for bringing Chris's wallet home: once the reverend is back inside, light falls on the player and
    everything that was wrong with them is gone. The server does the curing and tells everyone close by, so other
    players see the light too.
]]
local State = require 'client.state'
local FX = require 'client.fx'
local Scares = require 'client.scares'

local LENGTH = 12000
local WORSHIP = 'rcmepsilonism8'

-- What drugs and drink leave on the screen, from this resource and from qbx_smallresources.
local TRIPS = { 'DrugsTrevorClownsFight', 'DrugsMichaelAliensFight', 'DrugsDriving' }
local STAGGERS = { `move_m@injured`, `move_m@drunk@slightlydrunk`, `move_m@drunk@moderatedrunk`, `move_m@drunk@verydrunk` }

local function dead() return IsPedDeadOrDying(cache.ped, true) end

--------------------------------------------------------------------------------
-- The cure
--------------------------------------------------------------------------------

---Takes away every bad thing this client is responsible for. Hunger, thirst, stress, wounds and the voices are the server's.
local function cure()
    local ped = cache.ped
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ResetPedVisibleDamage(ped)
    Scares.release()

    StopGameplayCamShaking(true)
    ClearTimecycleModifier()
    SetPedIsDrunk(ped, false)
    SetPedMotionBlur(ped, false)
    local walk = GetPedMovementClipset(ped)
    for i = 1, #STAGGERS do
        if walk == STAGGERS[i] then ResetPedMovementClipset(ped, 0.5) end
    end
    SetPlayerSprint(cache.playerId, true)
    SetRunSprintMultiplierForPlayer(cache.playerId, 1.0)

    -- the scripts behind a trip keep starting it again for a while, so it is kept away until they have given up
    CreateThread(function()
        local stop = GetGameTimer() + 40000
        while GetGameTimer() < stop do
            for i = 1, #TRIPS do
                for _, part in ipairs({ 'In', '', 'Out' }) do
                    if AnimpostfxIsRunning(TRIPS[i] .. part) then AnimpostfxStop(TRIPS[i] .. part) end
                end
            end
            Wait(100)
        end
    end)
end

--------------------------------------------------------------------------------
-- The light
--------------------------------------------------------------------------------

---A shaft of light from the sky that follows a ped, with specks of gold climbing through it.
local function shine(ped)
    local motes = {}
    for i = 1, 22 do
        motes[i] = { angle = math.random() * math.pi * 2, out = 0.35 + math.random() * 1.0, speed = 0.35 + math.random() * 0.5, from = math.random() * 4.0, size = 0.018 + math.random() * 0.03 }
    end
    local start = GetGameTimer()
    while DoesEntityExist(ped) do
        local t = GetGameTimer() - start
        if t > LENGTH then break end
        local k = math.min(1.0, t / 1800, (LENGTH - t) / 2800)
        k = k * k * (3.0 - 2.0 * k)
        local breath = 0.92 + 0.08 * math.sin(t / 420)
        local at = GetEntityCoords(ped)
        local feet = at.z - 1.0

        DrawSpotLight(at.x, at.y, at.z + 16.0, 0.0, 0.0, -1.0, 255, 224, 160, 30.0, 14.0 * k * breath, 0.0, 12.0, 2.0)
        DrawLightWithRange(at.x, at.y, at.z + 1.2, 255, 214, 140, 6.0, 5.0 * k * breath)
        for i = 1, 3 do
            local width = 3.4 - i * 0.85
            DrawMarker(1, at.x, at.y, feet, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, width, width, 32.0, 255, 226, 160, math.floor((14 + i * 12) * k * breath), false, false, 2, false, nil, nil, false)
        end
        for i = 1, #motes do
            local mote = motes[i]
            local height = (mote.from + t / 1000 * mote.speed) % 4.0
            local angle = mote.angle + t / 2600
            DrawMarker(28, at.x + math.cos(angle) * mote.out, at.y + math.sin(angle) * mote.out, feet + height, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                mote.size, mote.size, mote.size, 255, 232, 170, math.floor(210 * k * math.sin(height / 4.0 * math.pi)), false, false, 2, false, nil, nil, false)
        end
        Wait(0)
    end
end

---Arms up to the sky, unless their hands are needed for something else.
local function worship()
    if State.busy or State.threat or State.talking or cache.vehicle or dead() then return end
    State.busy = true
    LocalPlayer.state:set('invBusy', true, false)
    local ok, err = pcall(function()
        local function halt() return State.threat or dead() end
        local function hold(ms)
            local stop = GetGameTimer() + ms
            while GetGameTimer() < stop and not halt() do Wait(50) end
        end
        local ped = cache.ped
        if not FX.dict(WORSHIP) then return end
        local rise = math.floor(GetAnimDuration(WORSHIP, 'worship_enter') * 1000)
        local leave = math.floor(GetAnimDuration(WORSHIP, 'worship_exit') * 1000)
        hold(900)
        if halt() then return end
        FX.anim(ped, WORSHIP, 'worship_enter', 2)
        hold(rise - 200)
        if not halt() then FX.anim(ped, WORSHIP, 'worship_base', 1) end
        hold(5000)
        if halt() then return ClearPedTasks(ped) end
        FX.anim(ped, WORSHIP, 'worship_exit', 0)
        hold(leave)
        ClearPedTasks(ped)
    end)
    State.busy = false
    LocalPlayer.state:set('invBusy', false, false)
    if not ok then lib.print.error(('the blessing failed: %s'):format(err)) end
end

---@param blessed number server id of whoever is being blessed
RegisterNetEvent('cr_graverobbing:client:blessed', function(blessed)
    if blessed == cache.serverId then
        FX.hush(true)
        FX.sound('miracle', { volume = 1.2 })
        FX.glow(LENGTH)
        cure()
        CreateThread(function() shine(cache.ped) end)
        CreateThread(worship)
        SetTimeout(3200, function() FX.subtitle(locale('blessed'), 7000) end)
        return SetTimeout(LENGTH, function() FX.hush(false) end)
    end

    local player = GetPlayerFromServerId(blessed)
    local ped = player ~= -1 and GetPlayerPed(player) or 0
    if ped == 0 or not DoesEntityExist(ped) then return end
    FX.sound('miracle', { volume = 1.0, range = 60.0, coords = function() return DoesEntityExist(ped) and GetEntityCoords(ped) or nil end })
    CreateThread(function() shine(ped) end)
end)
