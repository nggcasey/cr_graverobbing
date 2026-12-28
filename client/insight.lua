-- What the Vinewood Zombie leaves in the player's head: a bench on the hill, what is under it, and who it
-- should go back to. The server keeps track of who is where in this. The client only shows the way.
local assets = require 'config.client'
local State = require 'client.state'
local FX = require 'client.fx'
local Show = require 'client.show'
local Wallet = require 'client.wallet'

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

---Runs something that needs the player's hands, and always gives them back.
local function occupied(what, run_)
    if State.busy or State.threat or State.talking or cache.vehicle or dead() then return end
    State.busy = true
    LocalPlayer.state:set('invBusy', true, false)
    local ok, err = pcall(run_)
    State.busy = false
    LocalPlayer.state:set('invBusy', false, false)
    if not ok then lib.print.error(('%s failed: %s'):format(what, err)) end
end

local function refused(reply)
    exports.qbx_core:Notify(locale(reply and reply.error or 'no_reply'), 'error')
end

local function take(at)
    local found
    occupied('taking the wallet', function()
        local ped = cache.ped
        TaskTurnPedToFaceCoord(ped, at.x, at.y, at.z, 900)
        Wait(900)
        FX.anim(ped, 'amb@medic@standing@kneel@base', 'base', 1)
        Wait(1800)
        local reply = lib.callback.await('cr_graverobbing:wallet', false)
        FX.anim(ped, 'amb@medic@standing@kneel@exit', 'exit', 0, 1800)
        if not reply or reply.error then return refused(reply) end
        Insight.set(reply.tip)
        Wait(1500)
        found = true
    end)
    if not found then return end
    Wallet.look()
    FX.subtitle(locale('wallet_hint'), 9000)
end

-- The priest has no recordings of his own, so he borrows Jesse's: the man who plays the Messiah on Vinewood Boulevard.
local VOICE = 'JESSE'
local RIGHT_THING = 'PBJS_AEAB' -- "Hey, you know, you gotta do the right things."
local GIFT = 'RECGF_BHAB'       -- "This is for you, you earned it." Another man's voice, but nobody says it better.
local BLESS = 'PBJS_ABAC'       -- "Oh, bless you all. Bless you."
local FAREWELL = 'PBJS_ACAB'    -- "Everything's gonna be okay. Like the therapist above says."

local door, LEASH = nil, 4.5 ---@type vector3? where the reverend is talking to them

local function strayed() return door ~= nil and #(GetEntityCoords(cache.ped) - door) > LEASH end
local function halt() return State.threat or dead() or strayed() end

---One of the reverend's recordings, heard by everyone nearby.
local function voiced(ped, line)
    if halt() then return end
    Show.tell('line', line)
    FX.recorded(ped, VOICE, line, halt)
end

---He talks with his hands, and only in recordings.
local function say(ped, line)
    if halt() then return end
    FX.gesture(ped)
    Show.tell('gesture')
    voiced(ped, line)
end

local function goTo(x, y, z, heading, ms)
    TaskGoStraightToCoord(cache.ped, x, y, z, 1.0, ms, heading, 0.1)
    local stop = GetGameTimer() + ms
    while GetGameTimer() < stop and #(GetEntityCoords(cache.ped).xy - vec2(x, y)) > 0.3 and not halt() do Wait(0) end
    TaskAchieveHeading(cache.ped, heading, 900)
    Wait(900)
end

local function fadeIn(ped)
    for alpha = 0, 250, 25 do
        SetEntityAlpha(ped, alpha, false)
        Wait(50)
    end
    ResetEntityAlpha(ped)
end

local function fadeOut(ped)
    for alpha = 250, 0, -25 do
        if DoesEntityExist(ped) then SetEntityAlpha(ped, alpha, false) end
        Wait(50)
    end
end

Show.kinds.reverend = {
    models = assets.peds.reverend,
    voice = VOICE,
    enter = function(ped, spot)
        FX.sound('creak', { coords = spot, range = 25.0, volume = 0.7 })
        fadeIn(ped)
    end,
    leave = function(ped)
        FX.sound('creak', { coords = GetEntityCoords(ped), range = 25.0, volume = 0.5 })
        fadeOut(ped)
    end,
}

local function knock(tip)
    local reverend, thanked
    occupied('returning the wallet', function()
        local a = math.rad(tip.heading)
        local ahead = vec3(-math.sin(a), math.cos(a), 0.0)
        local step = vec3(tip.x, tip.y, tip.z)
        goTo(step.x, step.y, step.z, tip.heading, 3000)
        door = step
        if halt() then return end
        FX.anim(cache.ped, 'timetable@jimmy@doorknock@', 'knockdoor_idle', 48, 2600)
        FX.sound('knock', { volume = 0.8 })
        Wait(2800)

        local back = step - ahead * 1.6
        goTo(back.x, back.y, back.z, tip.heading, 3000)
        FX.sound('creak', { volume = 0.7 })
        local spot = step + ahead * 0.2
        local z = FX.findGround(spot.x, spot.y, spot.z)
        reverend = FX.ped(FX.model(assets.peds.reverend), spot.x, spot.y, z, (tip.heading + 180.0) % 360.0)
        if reverend then
            Show.protect(reverend)
            Show.begin('reverend', vec3(spot.x, spot.y, z), (tip.heading + 180.0) % 360.0)
            fadeIn(reverend)
            TaskTurnPedToFaceEntity(reverend, cache.ped, 1000)
            Wait(600)
            say(reverend, 'GENERIC_HI')
            if not halt() then
                FX.give(cache.ped) -- the wallet
                Wait(1800)
            end
            say(reverend, BLESS)
            say(reverend, RIGHT_THING)
            say(reverend, FAREWELL)
            voiced(reverend, GIFT)
        end
        if strayed() then return refused({ error = 'chapel_left' }) end
        if halt() then return end -- they still have the wallet and can knock again

        -- the money comes last, as he holds it out
        if reverend then
            FX.give(reverend)
            FX.give(cache.ped)
            Show.tell('give')
            Wait(900)
        end
        local reply = lib.callback.await('cr_graverobbing:returnWallet', false)
        if not reply or reply.error then return refused(reply) end
        thanked = true
        Insight.set(nil)
        Wait(1200)
    end)
    door = nil
    if reverend then
        FX.sound('creak', { volume = 0.5 })
        Show.finish()
        fadeOut(reverend)
        FX.delete(reverend)
    end
    if not thanked then return end
    Wait(1200) -- the door closes, and for a moment that seems to be all
    lib.callback.await('cr_graverobbing:blessing', false) -- client/blessing.lua plays it
end

local current ---@type table? the tip being followed

local function free() return not State.busy and not State.threat and not State.talking end

local function chapelZone(tip)
    local a = math.rad(tip.heading)
    local at = vec3(tip.x - math.sin(a) * 0.5, tip.y + math.cos(a) * 0.5, tip.z + 1.1)
    return exports.ox_target:addSphereZone({ coords = at, radius = 1.3, options = {
        { name = 'cr_graverobbing:knock', icon = 'fa-solid fa-hand-fist', label = locale('chapel_knock'), distance = 3.0,
            canInteract = free, onSelect = function() knock(tip) end },
        { name = 'cr_graverobbing:read', icon = 'fa-solid fa-wallet', label = locale('wallet_read'), distance = 3.0,
            canInteract = free, onSelect = function() CreateThread(Wallet.look) end },
    } })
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
                    canInteract = free,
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

---@param tip? { stage: 1|2, x: number, y: number, z: number, heading: number } nil forgets it
function Insight.set(tip)
    run, current = run + 1, tip
    if blip then RemoveBlip(blip) end
    blip = nil
    putAway()
    if not tip then return end

    blip = AddBlipForCoord(tip.x, tip.y, tip.z)
    SetBlipSprite(blip, 1)
    SetBlipColour(blip, 2)
    SetBlipScale(blip, 0.8)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(locale(tip.stage == 2 and 'chapel_blip' or 'tip_blip'))
    EndTextCommandSetBlipName(blip)

    if tip.stage == 2 then
        zone = chapelZone(tip)
        return
    end
    local id = run
    CreateThread(function() watch(tip, id) end)
end

---Writes the marker and the options again, after the player picked another language.
function Insight.relabel()
    if current and not State.talking and not State.busy then Insight.set(current) end
end

local KEY_LEAVE = 73 -- INPUT_VEH_DUCK, the key that walks away from everything else here
local VISION, READING = 15000, 6000 -- ms on the hill, and for the text to stay up afterwards

---Shows the bench through somebody else's eyes. The hill is too far away to be loaded, so the game is told to look
---there while the screen is dark, and the player is held still meanwhile. They can come back early.
---@param shown fun() called once the hill is in view
---@return boolean seen false when there was no vision, or something went wrong before it began
local function vision(tip, shown)
    if cache.vehicle or #(GetEntityCoords(cache.ped) - vec3(tip.x, tip.y, tip.z)) > 600.0 then return false end

    local ped, cam, seen = cache.ped, nil, false
    local health = GetEntityHealth(ped)
    local function stop() return State.threat or dead() or GetEntityHealth(ped) < health end -- somebody is hurting them
    away = true
    FreezeEntityPosition(ped, true)
    local function dark(ms)
        DoScreenFadeOut(ms)
        local limit = GetGameTimer() + ms + 200
        while GetGameTimer() < limit and not IsScreenFadedOut() and not stop() do Wait(0) end
    end

    local ok, err = pcall(function()
        dark(900)
        SetFocusPosAndVel(tip.x, tip.y, tip.z, 0.0, 0.0, 0.0)
        NewLoadSceneStartSphere(tip.x, tip.y, tip.z, 40.0, 0)
        local limit = GetGameTimer() + 2500
        while GetGameTimer() < limit and not stop() do
            local loaded = IsNewLoadSceneLoaded()
            if loaded and loaded ~= 0 then break end
            Wait(0)
        end
        if stop() then return end

        local eye = vec3(tip.x, tip.y, tip.z) + axes(tip) * 3.6
        cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', eye.x, eye.y, eye.z + 1.3, 0.0, 0.0, 0.0, 55.0, false, 2)
        PointCamAtCoord(cam, tip.x, tip.y, tip.z + 0.4)
        SetCamActive(cam, true)
        RenderScriptCams(true, false, 0, true, false)
        ShakeCam(cam, 'HAND_SHAKE', 0.4)
        DoScreenFadeIn(1500)
        seen = true
        shown()

        local start = GetGameTimer()
        while GetGameTimer() - start < VISION and not stop() do
            DisableAllControlActions(0)
            local at = (GetGameTimer() - start) / VISION
            SetCamFov(cam, 55.0 - 20.0 * at * at * (3.0 - 2.0 * at)) -- drifts in, slowly at both ends
            DrawLightWithRange(tip.x, tip.y, tip.z + 2.2, 255, 214, 140, 7.0, 5.0 * math.sin(at * math.pi))
            if at > 0.07 then -- not with a key they were still pressing
                FX.help(locale('vision_leave'))
                if IsDisabledControlJustPressed(0, KEY_LEAVE) then break end
            end
            Wait(0)
        end
        if not stop() then dark(700) end
    end)
    RenderScriptCams(false, false, 0, true, false)
    if cam then DestroyCam(cam, false) end
    NewLoadSceneStop()
    ClearFocus()
    Wait(stop() and 0 or 300)
    DoScreenFadeIn(stop() and 0 or 900)
    FreezeEntityPosition(ped, false)
    away = false
    if not ok then lib.print.error(('the vision failed: %s'):format(err)) end
    return seen
end

---The moment the thought arrives.
function Insight.reveal(tip)
    if not tip then return end
    Insight.set(tip)
    if State.threat or dead() then return end -- the marker is enough while running for your life
    if tip.stage == 2 then return FX.subtitle(locale('wallet_hint'), 9000) end -- already carrying it

    local text = locale('tip_vision')
    local song = FX.sound('heaven', { volume = 0.9 }) -- something good is up there
    local function shown()
        FX.glow(VISION)
        FX.caption(text, VISION + READING)
    end
    if vision(tip, shown) then
        FX.glow(0)
        FX.stopSound(song, 1500)
        if State.threat or dead() then FX.caption() else FX.caption(text, READING) end
    else
        FX.glow(9000)
        FX.caption(text, 12000)
    end
end

RegisterNetEvent('cr_graverobbing:client:tip', Insight.set)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource or not away then return end
    ClearFocus()
    DoScreenFadeIn(0)
    FreezeEntityPosition(cache.ped, false)
end)

return Insight
