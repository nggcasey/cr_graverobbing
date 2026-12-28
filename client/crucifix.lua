-- The silver crucifix. It can be held up at any time, and everyone nearby sees it. It only glows, and only does anything,
-- while there are zombies: then it drives them back and unmakes them. See runZombie in client/scares.lua.
local State = require 'client.state'
local FX = require 'client.fx'
local Hole = require 'client.hole'

local ITEM = 'silver_crucifix'
local POSE, POSE_CLIP = 'amb@world_human_mobile_film_shocking@male@base', 'base' -- one arm raised in front
local HOLD = 12000             -- ms the arm can keep it up against zombies before it needs a moment's rest
local SEEN, MOST = 25.0, 4     -- metres; crucifixes drawn at once, the closest first
local LOWER = 73               -- X
local readyAt = 0
local others = {} ---@type table<number, boolean> server ids of players nearby who hold one up
local theirs = 0 -- how many of those are being drawn

-- The game has no hand-sized crucifix, so it is drawn: two bars, each { half width, half depth, half height, centre height }.
local BARS = { { 0.012, 0.007, 0.15, 0.09 }, { 0.08, 0.007, 0.012, 0.145 } }
local FACES = { -- the way a side faces along right, forward, up; its corners as signs; then brightness
    { 0, 1, 0, { -1, 1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { -1, 1, 1 }, 1.0 }, { 0, -1, 0, { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 }, { -1, -1, 1 }, 0.85 },
    { 1, 0, 0, { 1, -1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { 1, -1, 1 }, 0.65 }, { -1, 0, 0, { -1, -1, -1 }, { -1, 1, -1 }, { -1, 1, 1 }, { -1, -1, 1 }, 0.65 },
    { 0, 0, 1, { -1, -1, 1 }, { 1, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 }, 0.95 }, { 0, 0, -1, { -1, -1, -1 }, { 1, -1, -1 }, { 1, 1, -1 }, { -1, 1, -1 }, 0.5 },
}
local TRIANGLES = 12 -- the most one takes: three sides of each bar can be seen at a time

---Polys only show from one side, so the corners are put in the order that faces the camera.
local function triangle(eye, a, b, c, red, green, blue)
    local u, v, e = b - a, c - a, eye - a
    if (u.y * v.z - u.z * v.y) * e.x + (u.z * v.x - u.x * v.z) * e.y + (u.x * v.y - u.y * v.x) * e.z < 0.0 then b, c = c, b end
    DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, red, green, blue, 255)
end

---@param shine number 0 is plain metal, 1 is blazing
local function draw(ped, shine)
    local eye = GetFinalRenderedCamCoord()
    local hand = GetPedBoneCoords(ped, 28422, 0.0, 0.0, 0.0)
    local forward = GetEntityForwardVector(ped)
    local right, up = vec3(forward.y, -forward.x, 0.0), vec3(0.0, 0.0, 1.0)
    -- painted things ignore the game's lights, so plain metal has to darken by itself at night
    local hour = GetClockHours()
    local sky = (hour >= 21 or hour < 5) and 0.4 or (hour >= 20 or hour < 7) and 0.65 or 0.85
    local bright = sky + (1.0 - sky) * shine

    for _, bar in ipairs(BARS) do
        local middle = hand + up * bar[4]
        for _, face in ipairs(FACES) do
            local out = right * face[1] + forward * face[2] + up * face[3]
            local e = eye - (middle + right * (face[1] * bar[1]) + forward * (face[2] * bar[2]) + up * (face[3] * bar[3]))
            if out.x * e.x + out.y * e.y + out.z * e.z > 0.0 then
                local p = {}
                for i = 1, 4 do
                    local corner = face[i + 3]
                    p[i] = middle + right * (corner[1] * bar[1]) + forward * (corner[2] * bar[2]) + up * (corner[3] * bar[3])
                end
                local light = 215 * face[8] * bright
                local red, green, blue = math.floor(light + 30 * shine), math.floor(light + 18 * shine), math.floor(light * (1.04 - 0.2 * shine))
                triangle(eye, p[1], p[2], p[3], red, green, blue)
                triangle(eye, p[1], p[3], p[4], red, green, blue)
            end
        end
    end
    if shine > 0.01 then
        local light = hand + forward * 0.25 + up * 0.15
        DrawLightWithRange(light.x, light.y, light.z, 255, 236, 190, 3.0 + shine * 7.0, shine * 4.0)
    end
end

local function mayHold()
    local meta = QBX.PlayerData.metadata or {}
    return not State.busy and not State.placing and not cache.vehicle and not meta.isdead and not meta.inlaststand and not meta.ishandcuffed
        and not IsPedDeadOrDying(cache.ped, true) and not IsPedRagdoll(cache.ped)
end

---True when another player stands in front of this one, watching all of it.
local function audience()
    local here, forward = GetEntityCoords(cache.ped), GetEntityForwardVector(cache.ped)
    for _, player in ipairs(GetActivePlayers()) do
        local ped = GetPlayerPed(player)
        if ped ~= cache.ped and ped ~= 0 then
            local to = GetEntityCoords(ped) - here
            local distance = #to
            if distance < 7.0 and distance > 0.1 and (to.x * forward.x + to.y * forward.y) / distance > 0.5 then return true end
        end
    end
    return false
end

local function hold()
    local ped = cache.ped
    State.cross = true -- first, because loading the pose takes a moment and it may be used again meanwhile
    TriggerEvent('ox_inventory:disarm', true)
    SetCurrentPedWeapon(ped, joaat('WEAPON_UNARMED'), true)
    FX.anim(ped, POSE, POSE_CLIP, 49)
    TriggerServerEvent('cr_graverobbing:server:cross', true)
    if State.risen then
        FX.sound('banish', { volume = 0.6, rate = 0.8 })
    else
        FX.subtitle(locale(audience() and 'cross_silly' or 'cross_quiet'), 4500)
    end

    local shine, risenAt, posed = 0.0, nil, GetGameTimer()
    while State.cross and mayHold() do
        Wait(0)
        local now = GetGameTimer()
        if State.risen then
            if not risenAt then
                risenAt = now
                FX.sound('banish', { volume = 0.6, rate = 0.8 }) -- also when they rise while it is already up
            end
            if now - risenAt > HOLD then break end
        elseif risenAt then
            break -- the last of them is gone
        end

        if IsEntityPlayingAnim(ped, POSE, POSE_CLIP, 3) then
            posed = now
        elseif now - posed > 700 then -- something else moved the arm
            if not State.risen then break end
            posed = now
            FX.anim(ped, POSE, POSE_CLIP, 49)
        end
        if IsPedArmed(ped, 7) or ped ~= cache.ped then break end

        for _, control in ipairs({ 24, 25, 140, 141, 142, 257, LOWER }) do DisableControlAction(0, control, true) end
        if IsDisabledControlJustPressed(0, LOWER) then break end
        FX.help(locale('cross_lower'))

        -- a glimmer while they are about, and the full light once it is turned on them
        local wanted = not State.risen and 0.0 or now - State.warding < 400 and 0.85 + 0.15 * math.sin(now / 110) or 0.2
        shine = shine + (wanted - shine) * math.min(1.0, GetFrameTime() * 6.0)
        Hole.spare = TRIANGLES * (theirs + 1)
        draw(ped, shine)
    end
end

---Item use: `client = { export = 'cr_graverobbing.useCrucifix' }` in ox_inventory. Using it again puts it away.
exports('useCrucifix', function()
    if State.cross then
        State.cross = false
        return
    end
    if not State.config or GetGameTimer() < readyAt or not mayHold() then return end
    CreateThread(function()
        local ok, err = pcall(hold)
        if not ok then lib.print.error(('crucifix failed: %s'):format(err)) end
        State.cross = false
        readyAt = GetGameTimer() + 1500
        StopAnimTask(cache.ped, POSE, POSE_CLIP, 3.0)
        TriggerServerEvent('cr_graverobbing:server:cross', false)
        Hole.spare = TRIANGLES * theirs
    end)
end)

--------------------------------------------------------------------------------
-- Other people's. It never glows for the rest of us: the zombies are only in the holder's head.
--------------------------------------------------------------------------------

local watching = false

local function watch()
    while next(others) do
        local here, near = GetEntityCoords(cache.ped), {}
        for serverId in pairs(others) do
            local player = GetPlayerFromServerId(serverId)
            local ped = player ~= -1 and GetPlayerPed(player) or 0
            if ped ~= 0 and ped ~= cache.ped then
                local distance = #(GetEntityCoords(ped) - here)
                if distance < SEEN and IsEntityPlayingAnim(ped, POSE, POSE_CLIP, 3) then near[#near + 1] = { ped = ped, distance = distance } end
            end
        end
        table.sort(near, function(a, b) return a.distance < b.distance end)
        local mine = State.cross and 1 or 0
        theirs = math.min(#near, MOST - mine)
        Hole.spare = TRIANGLES * (theirs + mine)
        for i = 1, theirs do draw(near[i].ped, 0.0) end
        Wait(#near > 0 and 0 or 300)
    end
    theirs = 0
    if not State.cross then Hole.spare = 0 end
    watching = false
end

RegisterNetEvent('cr_graverobbing:client:cross', function(serverId, up)
    if serverId == cache.serverId then return end
    others[serverId] = up and true or nil
    if up and not watching then
        watching = true
        CreateThread(watch)
    end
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
    if count < 1 then State.cross = false end -- given away or dropped while holding it up
    if not more or not State.session or GetResourceKvpInt('crossUsed') == 1 then return end
    SetTimeout(5000, function()
        if not State.threat then FX.subtitle(locale('hint_cross_found'), 6000) end
    end)
end)
