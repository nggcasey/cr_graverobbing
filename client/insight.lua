-- What the Vinewood Zombie leaves in the player's head: a bench on the hill, and what is under it.
-- The server decides who knows and what the wallet holds. This only shows the way.
local assets = require 'config.client'
local State = require 'client.state'
local FX = require 'client.fx'

local Insight = {}

local run, blip, zone, wallet = 0, nil, nil, nil
local away = false -- the camera is on the hill and the player is held still
local SHOW_RANGE = 60.0

local function dead() return IsPedDeadOrDying(cache.ped, true) end

---Directions of the bench: `out` is where someone sitting on it looks.
local function axes(tip)
    local a = math.rad(tip.heading)
    return vec3(math.sin(a), -math.cos(a), 0.0), vec3(math.cos(a), math.sin(a), 0.0)
end

---A point on the ground under the seat, between two of the legs. Measured from the real bench when it is there.
local function underSeat(tip)
    local out, along = axes(tip)
    local at = vec3(tip.x, tip.y, tip.z) + along * 0.6
    local from, to = at + out * 2.5 + vec3(0.0, 0.0, 0.45), at - out * 1.5 + vec3(0.0, 0.0, 0.45)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 | 16, cache.ped, 4)
    local _, hit, edge = GetShapeTestResult(handle)
    if hit == 1 or hit == true then at = vec3(edge.x, edge.y, tip.z) - out * 0.2 end
    local grounded, z = GetGroundZFor_3dCoord(at.x, at.y, tip.z + 0.25, false)
    if grounded and math.abs(z - tip.z) < 0.6 then at = vec3(at.x, at.y, z) end
    return at
end

local function putAway()
    if zone then exports.ox_target:removeZone(zone, true) end
    FX.delete(wallet)
    zone, wallet = nil, nil
end

local function take(at)
    if State.busy or State.threat or State.talking or cache.vehicle or dead() then return end
    State.busy = true
    LocalPlayer.state:set('invBusy', true, false)
    local ok, err = pcall(function()
        local ped = cache.ped
        TaskTurnPedToFaceCoord(ped, at.x, at.y, at.z, 900)
        Wait(900)
        FX.anim(ped, 'amb@medic@standing@kneel@base', 'base', 1)
        Wait(1800)
        local reply = lib.callback.await('cr_graverobbing:wallet', false)
        FX.anim(ped, 'amb@medic@standing@kneel@exit', 'exit', 0, 1800)
        if not reply or reply.error then
            return exports.qbx_core:Notify(locale(reply and reply.error or 'no_reply'), 'error')
        end
        Insight.set(nil)
        FX.sound('treasure', { volume = 0.7 })
        FX.subtitle(locale('wallet_found', reply.amount), 8000)
    end)
    State.busy = false
    LocalPlayer.state:set('invBusy', false, false)
    if not ok then lib.print.error(('taking the wallet failed: %s'):format(err)) end
end

---Lays the wallet out when the player is near the bench, and lights it faintly.
local function watch(tip, id)
    local at
    while run == id do
        if #(GetEntityCoords(cache.ped) - vec3(tip.x, tip.y, tip.z)) < SHOW_RANGE then
            if not zone then
                at = underSeat(tip)
                local object = FX.object(FX.model(assets.props.wallet), at.x, at.y, at.z + 0.02)
                if run ~= id then return FX.delete(object) end
                wallet = object
                if wallet then
                    SetEntityCollision(wallet, false, false)
                    FreezeEntityPosition(wallet, true)
                end
                zone = exports.ox_target:addSphereZone({ coords = at + vec3(0.0, 0.0, 0.2), radius = 0.9, options = { {
                    name = 'cr_graverobbing:wallet', icon = 'fa-solid fa-wallet', label = locale('wallet_take'), distance = 2.5,
                    canInteract = function() return not State.busy and not State.threat and not State.talking end,
                    onSelect = function() take(at) end,
                } } })
            end
            local pulse = 0.5 + 0.5 * math.sin(GetGameTimer() / 700)
            DrawLightWithRange(at.x, at.y, at.z + 0.25, 110, 255, 150, 1.6, 0.5 + pulse * 1.2)
            Wait(0)
        else
            if zone then putAway() end
            Wait(1000)
        end
    end
end

---@param tip? { x: number, y: number, z: number, heading: number } nil forgets it
function Insight.set(tip)
    run = run + 1
    if blip then RemoveBlip(blip) end
    blip = nil
    putAway()
    if not tip then return end

    blip = AddBlipForCoord(tip.x, tip.y, tip.z)
    SetBlipSprite(blip, 1)
    SetBlipColour(blip, 2)
    SetBlipScale(blip, 0.8)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(locale('tip_blip'))
    EndTextCommandSetBlipName(blip)

    local id = run
    CreateThread(function() watch(tip, id) end)
end

---Shows the bench through somebody else's eyes for a few seconds. The hill is too far away to be loaded,
---so the game is told to look there, and the player is held still meanwhile.
local function vision(tip)
    if cache.vehicle or #(GetEntityCoords(cache.ped) - vec3(tip.x, tip.y, tip.z)) > 600.0 then return end

    local ped, cam = cache.ped, nil
    local function stop() return State.threat or dead() end
    away = true
    FreezeEntityPosition(ped, true)
    local ok, err = pcall(function()
        SetFocusPosAndVel(tip.x, tip.y, tip.z, 0.0, 0.0, 0.0)
        NewLoadSceneStartSphere(tip.x, tip.y, tip.z, 40.0, 0)
        local limit = GetGameTimer() + 2500
        while GetGameTimer() < limit and not stop() do
            local loaded = IsNewLoadSceneLoaded()
            if loaded and loaded ~= 0 then break end
            Wait(0)
        end

        local eye = vec3(tip.x, tip.y, tip.z) + axes(tip) * 3.6
        cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', eye.x, eye.y, eye.z + 1.3, 0.0, 0.0, 0.0, 55.0, false, 2)
        PointCamAtCoord(cam, tip.x, tip.y, tip.z + 0.4)
        SetCamActive(cam, true)
        RenderScriptCams(true, false, 0, true, false)
        ShakeCam(cam, 'HAND_SHAKE', 0.5)

        local start, length = GetGameTimer(), 5500
        while GetGameTimer() - start < length and not stop() do
            DisableAllControlActions(0)
            SetCamFov(cam, 55.0 - 20.0 * (GetGameTimer() - start) / length)
            Wait(0)
        end
    end)
    RenderScriptCams(false, false, 0, true, false)
    if cam then DestroyCam(cam, false) end
    NewLoadSceneStop()
    ClearFocus()
    Wait(300)
    FreezeEntityPosition(ped, false)
    away = false
    if not ok then lib.print.error(('the vision failed: %s'):format(err)) end
end

---The moment the thought arrives.
function Insight.reveal(tip)
    if not tip then return end
    Insight.set(tip)
    if State.threat or dead() then return end -- the marker is enough while running for your life
    FX.sound('whisper_1', { volume = 0.9 })
    FX.warp(7000)
    FX.subtitle(locale('tip_vision'), 9000)
    vision(tip)
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource or not away then return end
    ClearFocus()
    FreezeEntityPosition(cache.ped, false)
end)

return Insight
