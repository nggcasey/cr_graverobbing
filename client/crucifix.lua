-- The silver crucifix: held up, it drives the dead back and unmakes them. See runZombie in client/scares.lua.
local State = require 'client.state'
local FX = require 'client.fx'

local ITEM = 'silver_crucifix'
local POSE, POSE_CLIP = 'amb@world_human_mobile_film_shocking@male@base', 'base' -- one arm raised in front
local HOLD, IDLE_HOLD = 12000, 3500 -- ms, with and without zombies around
local readyAt = 0

-- The game has no hand-sized crucifix, so it is drawn: two bars, each { half width, half depth, half height, centre height }.
local BARS = { { 0.012, 0.007, 0.15, 0.09 }, { 0.08, 0.007, 0.012, 0.145 } }
local FACES = { -- corners as signs along right, forward, up; then brightness
    { { -1, 1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { -1, 1, 1 }, 1.0 }, { { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 }, { -1, -1, 1 }, 0.85 },
    { { 1, -1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { 1, -1, 1 }, 0.65 }, { { -1, -1, -1 }, { -1, 1, -1 }, { -1, 1, 1 }, { -1, -1, 1 }, 0.65 },
    { { -1, -1, 1 }, { 1, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 }, 0.95 }, { { -1, -1, -1 }, { 1, -1, -1 }, { 1, 1, -1 }, { -1, 1, -1 }, 0.5 },
}

local function triangle(a, b, c, r, g, bl)
    DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, r, g, bl, 255)
    DrawPoly(c.x, c.y, c.z, b.x, b.y, b.z, a.x, a.y, a.z, r, g, bl, 255) -- polys only show from one side
end

local function draw(ped, glow)
    local hand = GetPedBoneCoords(ped, 28422, 0.0, 0.0, 0.0)
    local forward = GetEntityForwardVector(ped)
    local right, up = vec3(forward.y, -forward.x, 0.0), vec3(0.0, 0.0, 1.0)

    for _, bar in ipairs(BARS) do
        local middle = hand + up * bar[4]
        for _, face in ipairs(FACES) do
            local p = {}
            for i = 1, 4 do
                p[i] = middle + right * (face[i][1] * bar[1]) + forward * (face[i][2] * bar[2]) + up * (face[i][3] * bar[3])
            end
            local r, g, b = math.floor(225 * face[5]), math.floor(225 * face[5]), math.floor(235 * face[5])
            triangle(p[1], p[2], p[3], r, g, b)
            triangle(p[1], p[3], p[4], r, g, b)
        end
    end
    local light = hand + forward * 0.25 + up * 0.15
    DrawLightWithRange(light.x, light.y, light.z, 255, 236, 190, 4.0 + glow * 6.0, 1.0 + glow * 3.0)
end

local function mayHold()
    local meta = QBX.PlayerData.metadata or {}
    return not State.busy and not State.placing and not cache.vehicle and not meta.isdead and not meta.inlaststand and not meta.ishandcuffed
        and not IsPedDeadOrDying(cache.ped, true) and not IsPedRagdoll(cache.ped)
end

local function hold()
    local ped = cache.ped
    TriggerEvent('ox_inventory:disarm', true)
    SetCurrentPedWeapon(ped, joaat('WEAPON_UNARMED'), true)
    FX.anim(ped, POSE, POSE_CLIP, 49)
    State.cross = true
    FX.sound('banish', { volume = State.risen and 0.6 or 0.25, rate = 0.8 })
    if not State.risen then FX.subtitle(locale('cross_quiet'), 4500) end

    local start, met = GetGameTimer(), State.risen
    while State.cross and mayHold() do
        Wait(0)
        local now = GetGameTimer()
        met = met or State.risen
        if now - start > (met and HOLD or IDLE_HOLD) then break end
        if met and not State.risen then break end -- the last of them is gone
        for _, control in ipairs({ 24, 25, 140, 141, 142, 257 }) do DisableControlAction(0, control, true) end
        draw(ped, State.risen and 0.75 + 0.25 * math.sin(now / 110) or 0.1)
    end
end

---Item use: `client = { export = 'cr_graverobbing.useCrucifix' }` in ox_inventory.
exports('useCrucifix', function()
    if State.cross or not State.config or GetGameTimer() < readyAt or not mayHold() then return end
    CreateThread(function()
        local ok, err = pcall(hold)
        if not ok then lib.print.error(('crucifix failed: %s'):format(err)) end
        State.cross = false
        readyAt = GetGameTimer() + 1500
        StopAnimTask(cache.ped, POSE, POSE_CLIP, 3.0)
    end)
end)

RegisterNetEvent('cr_graverobbing:client:crossBroke', function()
    State.cross = false -- ends the hold; any zombies left come back
    FX.sound('clang', { volume = 0.7, rate = 1.6 })
    FX.subtitle(locale('cross_broke'), 5000)
end)

-- A nudge when one turns up in a grave, until the player has worked out what it does.
local had
AddEventHandler('ox_inventory:itemCount', function(name, count)
    if name ~= ITEM then return end
    local more = count > (had or 0)
    had = count
    if not more or not State.session or GetResourceKvpInt('crossUsed') == 1 then return end
    SetTimeout(5000, function()
        if not State.threat then FX.subtitle(locale('hint_cross_found'), 6000) end
    end)
end)
