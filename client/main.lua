local assets = require 'config.client'
local epitaphs = require 'data.epitaphs'
local State = require 'client.state'
local FX = require 'client.fx'
local Scene = require 'client.scene'
local Detect = require 'client.detect'
local Scares = require 'client.scares'
local Mind = require 'client.mind'
require 'client.admin'

local KEY_ACT, KEY_LEAVE = 38, 73 -- INPUT_PICKUP, INPUT_VEH_DUCK

local function notify(key, kind) exports.qbx_core:Notify(locale(key), kind or 'error') end

--------------------------------------------------------------------------------
-- Conditions
--------------------------------------------------------------------------------

local function isNight()
    local general = State.config.general
    if not general.nightOnly or general.nightStart == general.nightEnd then return true end
    local hour = GetClockHours()
    if general.nightStart < general.nightEnd then return hour >= general.nightStart and hour < general.nightEnd end
    return hour >= general.nightStart or hour < general.nightEnd
end

local function incapacitated()
    local meta = QBX.PlayerData.metadata
    return not meta or meta.isdead or meta.inlaststand or meta.ishandcuffed or IsPedDeadOrDying(cache.ped, true)
end

local function hasShovel()
    local item = State.config.general.shovelItem
    return item == '' or (exports.ox_inventory:GetItemCount(item) or 0) > 0
end

local function mayDig()
    return State.config and State.config.general.enabled and not State.session and not State.busy and not State.threat
        and not State.placing and not cache.vehicle and not incapacitated()
end

--------------------------------------------------------------------------------
-- Working at the grave
--------------------------------------------------------------------------------

local function lockControls()
    DisableAllControlActions(0)
    for _, control in ipairs({ 0, 1, 2, KEY_ACT, KEY_LEAVE, 245, 249, 200 }) do EnableControlAction(0, control, true) end
end

local function pressed(control) return IsControlJustPressed(0, control) end

local function interrupted()
    return not State.session or State.threat or incapacitated() or IsPedRagdoll(cache.ped) or not not cache.vehicle
end

local function busy(on)
    State.busy = on
    LocalPlayer.state:set('invBusy', on, false)
end

---Beside the coffin, facing it. The dirt goes on the far side.
local function workSpot()
    local session = State.session
    local _, right = Scene.basis(session.heading)
    local x, y = session.x + right.x * 1.12, session.y + right.y * 1.12
    return vec3(x, y, FX.land(x, y, session.z)), GetHeadingFromVector_2d(-right.x, -right.y)
end

local function takePosition()
    local spot, heading = workSpot()
    local ped = cache.ped
    TaskGoStraightToCoord(ped, spot.x, spot.y, spot.z, 1.0, 3500, heading, 0.05)
    local stop = GetGameTimer() + 3500
    while GetGameTimer() < stop and #(GetEntityCoords(ped).xy - spot.xy) > 0.25 do
        lockControls()
        Wait(0)
    end
    TaskAchieveHeading(ped, heading, 700)
    Wait(550)
    return #(GetEntityCoords(ped).xy - spot.xy) < 2.5
end

local function setTool(inHand)
    if State.session then TriggerServerEvent('cr_graverobbing:server:tool', State.session.token, inHand) end
end

local function endSession(reason)
    local session = State.session
    State.session = nil
    busy(false)
    FX.dread(0)
    if reason then notify(reason) end
    if session and DoesEntityExist(cache.ped) and not incapacitated() then ClearPedTasks(cache.ped) end
end

local function fail(result)
    if not result then return notify('no_reply') end
    if result.error == 'no_session' then endSession() end
    if result.error ~= 'too_fast' then notify(result.error) end
end

local function leave()
    local session = State.session
    if not session then return end
    local result = lib.callback.await('cr_graverobbing:leave', false, session.token)
    endSession()
    if result and result.haunt then
        SetTimeout(9000, function() Scares.haunt(result.haunt) end)
    end
end

local function meters(done, total)
    local session = State.session
    if not session then return end
    FX.bars({
        { label = locale('bar_dread'), value = (session.dread or 0) / 100, color = { 194, 80, 80 } },
        { label = locale('bar_noise'), value = math.min(1.0, (session.noise or 0) / 6), color = { 240, 200, 80 } },
        { label = locale('bar_depth'), text = ('%d/%d'):format(done, total) },
    })
end

---Epitaph for a grave. Based on position, so it never changes.
local function inscription(grave)
    local seed = (math.floor(grave.x * 2) * 73856093 ~ math.floor(grave.y * 2) * 19349663) & 0x7fffffff
    local function pick(list, salt) return list[((seed // salt) % #list) + 1] end
    local born = 1840 + seed % 95
    return ('~s~%s %s, %d-%d~n~~c~"%s"'):format(pick(epitaphs.first, 7), pick(epitaphs.last, 211), born, born + 19 + (seed // 97) % 70, pick(epitaphs.lines, 1009))
end

--------------------------------------------------------------------------------
-- Digging
--------------------------------------------------------------------------------

local function throwDirt()
    local shovel = Scene.shovel()
    if shovel and DoesEntityExist(shovel) then
        FX.burstOn('scr_reburials', 'scr_burial_dirt', shovel, 0.0, 0.0, -0.95, 0.0, 180.0, 0.0)
    end
end

local function dig()
    if not takePosition() then return notify('blocked') end
    local session, ped = State.session, cache.ped
    if not session then return end

    TriggerEvent('ox_inventory:disarm', true)
    SetCurrentPedWeapon(ped, joaat('WEAPON_UNARMED'), true)
    setTool(true)

    local cycle = State.config.general.scoopSeconds * 1000
    local clipLength = FX.dict('random@burial') and GetAnimDuration('random@burial', 'a_burial') * 1000 or cycle
    local hinted = false

    while session.stage == 'scoop' and not interrupted() do
        -- one scoop: the gauge follows the swing, and the zone is where the blade bites
        TaskPlayAnim(ped, 'random@burial', 'a_burial', 4.0, -4.0, -1, 1, 0.0, false, false, false)
        local start = GetGameTimer()
        local width = State.config.general.sweetSpot / 100 * (1.0 - (session.dread or 0) / 300)
        local from = 0.34 + math.random() * math.max(0.0, 0.5 - width)
        local result, thrown = nil, false -- result: nil not pressed, true clean, false hit rock

        while GetGameTimer() - start < cycle do
            Wait(0)
            if interrupted() then break end
            SetEntityAnimSpeed(ped, 'random@burial', 'a_burial', math.max(0.5, math.min(2.5, clipLength / cycle)))
            lockControls()

            local mark = (GetGameTimer() - start) / cycle
            FX.gauge(mark, from, from + width, result)
            meters(session.done, session.total)

            if result == nil then
                FX.help(locale(hinted and 'help_dig_short' or 'help_dig'))
                if pressed(KEY_ACT) then
                    result = mark >= from and mark <= from + width
                    hinted = true
                    if result then
                        FX.sound('dig_' .. math.random(2), { volume = 0.8 })
                        FX.rumble(90, 110)
                    else
                        FX.sound('clang', { volume = 1.0 })
                        FX.rumble(220, 230)
                        FX.shake('SMALL_EXPLOSION_SHAKE', 0.05)
                        FX.say('GENERIC_CURSE_MED')
                    end
                end
            end
            if pressed(KEY_LEAVE) then
                StopAnimTask(ped, 'random@burial', 'a_burial', 2.0)
                return leave()
            end
            if result and not thrown and mark > math.min(0.92, from + width + 0.08) then
                thrown = true
                throwDirt()
                FX.sound('dirt', { volume = 0.45 })
            end
        end

        if interrupted() then break end
        if result ~= nil then
            local reply = lib.callback.await('cr_graverobbing:scoop', false, session.token, result)
            if not reply or reply.error then
                if reply and reply.error == 'too_fast' then goto continue end
                fail(reply)
                break
            end
            session.done, session.noise, session.dread = reply.done, reply.noise, reply.dread
            FX.dread(reply.dread)
            if reply.finished then session.stage = 'open' end
            if reply.scare then Scares.play(reply.scare, { scene = session.scene }) end
        end
        ::continue::
    end

    RemoveAnimDict('random@burial')
    if State.session and session.stage == 'open' and not interrupted() then
        TaskPlayAnim(ped, 'random@burial', 'a_burial_stop', 4.0, -4.0, 900, 0, 0.0, false, false, false)
        FX.sound('knock', { volume = 0.35, rate = 0.8 })
        FX.subtitle(locale('hit_wood'), 3500)
        Wait(900)
    else
        StopAnimTask(ped, 'random@burial', 'a_burial', 2.0)
        setTool(false)
    end
end

--------------------------------------------------------------------------------
-- Breaking the coffin open
--------------------------------------------------------------------------------

local function coffinCamera()
    if not State.config.immersion.cinematic then return end
    local session = State.session
    local forward, right = Scene.basis(session.heading)
    local ground = FX.land(session.x, session.y, session.z)
    local at = vec3(session.x, session.y, ground)
    local from = at - forward * 2.3 - right * 0.9 + vec3(0.0, 0.0, 1.0)
    local clearGround = FX.land(from.x, from.y, session.z)
    if from.z < clearGround + 0.35 then from = vec3(from.x, from.y, clearGround + 0.35) end

    local cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', from.x, from.y, from.z, 0.0, 0.0, 0.0, 46.0, false, 2)
    PointCamAtCoord(cam, at.x + right.x * 0.35, at.y + right.y * 0.35, at.z + 0.65)
    SetCamActive(cam, true)
    RenderScriptCams(true, true, 1400, true, false)
    ShakeCam(cam, 'HAND_SHAKE', 0.35)
    return cam
end

local function dropCamera(cam, ms)
    if not cam then return end
    RenderScriptCams(false, true, ms or 900, true, false)
    DestroyCam(cam, false)
end

---Stands ready with the shovel in both hands, or drives it down. Uses the digging clip, which fits the shovel's grip.
local function shovelPose(ped, strike)
    if not FX.dict('random@burial') then return end
    TaskPlayAnim(ped, 'random@burial', 'a_burial', 6.0, -4.0, -1, 1, 0.0, false, false, false)
    return strike and math.max(1.0, math.min(2.5, GetAnimDuration('random@burial', 'a_burial') * 0.5 / 0.9)) or 0.0
end

local function breakOpen()
    if not takePosition() then return notify('blocked') end
    local session, ped = State.session, cache.ped
    if not session then return end

    TriggerEvent('ox_inventory:disarm', true)
    setTool(true)
    local cam = coffinCamera()
    local hits, needed, nextHit = 0, 4, GetGameTimer() + 500
    local withShovel = State.config.general.crowbarItem == ''
    local speed, striking = withShovel and shovelPose(ped, false), false
    FX.hush(true)

    while hits < needed and not interrupted() do
        Wait(0)
        lockControls()
        FX.help(locale('help_open'))
        if withShovel then
            if striking and GetGameTimer() > nextHit then speed, striking = shovelPose(ped, false), false end
            if speed then SetEntityAnimSpeed(ped, 'random@burial', 'a_burial', speed) end
        end
        FX.bars({ { label = locale('bar_lid'), value = hits / needed, color = { 160, 110, 60 } } })

        if pressed(KEY_LEAVE) then
            dropCamera(cam)
            ClearPedTasks(ped)
            FX.hush(false)
            return leave()
        end

        if pressed(KEY_ACT) and GetGameTimer() > nextHit then
            nextHit = GetGameTimer() + 1050
            hits = hits + 1
            if withShovel then
                speed, striking = shovelPose(ped, true), true
            else
                FX.anim(ped, 'melee@large_wpn@streamed_core', 'ground_attack_on_spot', 0, 1000, 8.0)
            end
            CreateThread(function()
                Wait(380)
                if not State.session then return end
                local at = vec3(session.x, session.y, FX.land(session.x, session.y, session.z) + 0.25)
                FX.sound('smash', { volume = hits >= needed and 1.2 or 0.75, rate = 0.9 + math.random() * 0.2 })
                FX.burst('core', 'ent_dst_wood_splinter', at.x, at.y, at.z, hits >= needed and 1.6 or 0.9)
                FX.rumble(160, 220)
                if cam then ShakeCam(cam, 'SMALL_EXPLOSION_SHAKE', 0.12) end
            end)
        end
    end

    RemoveAnimDict('random@burial')
    if interrupted() then
        if withShovel then StopAnimTask(ped, 'random@burial', 'a_burial', 2.0) end
        dropCamera(cam, 0)
        FX.hush(false)
        setTool(false)
        return
    end

    Wait(1000)
    local reply = lib.callback.await('cr_graverobbing:open', false, session.token)
    if not reply or reply.error then
        dropCamera(cam)
        FX.hush(false)
        ClearPedTasks(ped)
        return fail(reply)
    end

    session.stage, session.left, session.dread = 'search', reply.left, reply.dread
    ClearPedTasks(ped)
    FX.sound('creak', { volume = 1.0 })
    local at = vec3(session.x, session.y, FX.land(session.x, session.y, session.z) + 0.3)
    FX.dust(at.x, at.y, at.z, 1.4)
    Wait(2100)
    if reply.broke then notify('shovel_broke') end

    dropCamera(cam, reply.scare == 'jumpscare' and 0 or 900)
    if reply.scare then
        Scares.play(reply.scare, { scene = session.scene, amount = reply.amount })
    else
        FX.say('GENERIC_CURSE_MED')
        FX.hush(false)
    end
    if State.session then FX.dread(session.dread) end
end

--------------------------------------------------------------------------------
-- Searching
--------------------------------------------------------------------------------

local function search()
    if not takePosition() then return notify('blocked') end
    local session, ped = State.session, cache.ped
    if not session then return end

    FX.anim(ped, 'amb@medic@standing@kneel@base', 'base', 1)
    if FX.dict('anim@gangops@facility@servers@bodysearch@') then
        TaskPlayAnim(ped, 'anim@gangops@facility@servers@bodysearch@', 'player_search', 4.0, -4.0, -1, 48 | 1, 0.0, false, false, false)
        RemoveAnimDict('anim@gangops@facility@servers@bodysearch@')
    end

    -- hold to search; letting go pauses but keeps progress
    local need, held, last = State.config.general.searchSeconds * 1000, 0, GetGameTimer()
    local nextRustle = 0
    while held < need and not interrupted() do
        Wait(0)
        lockControls()
        local now = GetGameTimer()
        if IsControlPressed(0, KEY_ACT) then
            held = held + (now - last)
            if now > nextRustle then
                nextRustle = now + math.random(700, 1400)
                FX.sound(math.random() < 0.3 and 'creak' or 'dirt', { volume = 0.22, rate = 1.2 })
            end
        end
        last = now
        FX.help(locale('help_searching'))
        FX.bars({
            { label = locale('bar_dread'), value = (session.dread or 0) / 100, color = { 194, 80, 80 } },
            { label = locale('bar_search'), value = held / need, color = { 114, 204, 114 } },
        })
        if pressed(KEY_LEAVE) then
            ClearPedTasks(ped)
            return
        end
    end

    if interrupted() then
        ClearPedTasks(ped)
        return
    end

    local reply = lib.callback.await('cr_graverobbing:search', false, session.token)
    if not reply or reply.error then
        ClearPedTasks(ped)
        return fail(reply)
    end

    FX.anim(ped, 'amb@medic@standing@kneel@exit', 'exit', 0, 1800)
    session.left, session.dread = reply.left, reply.dread
    FX.dread(reply.dread)

    if reply.best then
        FX.sound('treasure', { volume = 1.0 })
        FX.shard(locale('legendary'), reply.best)
    elseif reply.found == 0 then
        FX.subtitle(locale('found_nothing'), 3000)
    end
    if reply.dropped then notify('dropped', 'inform') end

    Wait(1200)
    if reply.scare then
        Scares.play(reply.scare, { scene = session.scene, amount = reply.amount })
    elseif reply.left == 0 and State.session then
        FX.subtitle(locale('coffin_bare'), 3000)
        leave()
    end
end

--------------------------------------------------------------------------------
-- Flow
--------------------------------------------------------------------------------

local STEPS = { scoop = dig, open = breakOpen, search = search }

local function runStep()
    local session = State.session
    if not session or State.busy then return end
    busy(true)
    local ok, err = pcall(STEPS[session.stage])
    if not ok then
        lib.print.error(err)
        RenderScriptCams(false, false, 0, true, false)
        ClearPedTasks(cache.ped)
    end
    if State.session then busy(false) end
end

---Between steps the player is free: to fight, to run, to come back, or to walk away.
local function watch(session)
    while State.session == session do
        local sleep = 300
        if not State.busy and not State.threat then
            if incapacitated() then
                endSession()
                break
            end
            local distance = #(GetEntityCoords(cache.ped) - vec3(session.x, session.y, session.z))
            if session.stage == 'search' and session.left == 0 then
                leave()
                break
            elseif distance < 2.6 and not cache.vehicle then
                sleep = 0
                local text = 'resume_' .. session.stage
                if session.stage == 'search' and session.left < State.config.general.maxSearches then text = 'resume_greed' end
                FX.help(locale(text))
                if pressed(KEY_ACT) then runStep()
                elseif pressed(KEY_LEAVE) then leave() end
            elseif distance > 30.0 and session.stage == 'search' then
                leave() -- walked off with the loot
                break
            end
        end
        Wait(sleep)
    end
end

---@param request { id?: string, coords?: vector3 }
local function begin(request)
    if not mayDig() then return end
    if not isNight() then return notify('daytime') end
    if not hasShovel() then return notify('need_shovel') end

    busy(true)
    local result = lib.callback.await('cr_graverobbing:start', false, request)
    if not result or result.error then
        busy(false)
        return notify(result and result.error or 'no_reply')
    end

    local session = {
        token = result.token, scene = result.scene, x = result.x, y = result.y, z = result.z, heading = result.heading,
        total = result.total, stage = 'scoop', done = 0, noise = 0, dread = 0,
    }
    State.session = session
    if State.config.immersion.epitaphs then FX.subtitle(inscription(result.grave), 6000) end
    RequestAmbientAudioBank('CHURCH_BELL', false)
    PlaySoundFromCoord(-1, 'RING', result.x - 40.0, result.y - 40.0, result.z + 12.0, 'CHURCH_BELL_SOUNDSET', false, 120, false)

    busy(false)
    CreateThread(function()
        runStep()
        if State.session == session and session.stage == 'open' and not State.threat then runStep() end
        watch(session)
    end)
end

RegisterNetEvent('cr_graverobbing:client:ended', function(reason)
    if State.session then endSession(reason) end
end)

---Item use: `client = { export = 'cr_graverobbing.useShovel' }` in ox_inventory.
exports('useShovel', function()
    if not State.config or not mayDig() then return end
    local here = GetEntityCoords(cache.ped)
    if not Detect.cemeteryAt(here) then return notify('no_grave') end

    local saved = Detect.savedNear(here, 2.6)
    if saved then return begin({ id = saved.id }) end
    local coords = Detect.ahead()
    if not coords then return notify('no_grave') end
    begin({ coords = coords })
end)

--------------------------------------------------------------------------------
-- Targets
--------------------------------------------------------------------------------

local zones = {}

local function rebuildZones()
    for i = 1, #zones do exports.ox_target:removeZone(zones[i], true) end
    zones = {}
    for _, grave in ipairs(State.config.graves) do
        zones[#zones + 1] = exports.ox_target:addSphereZone({
            coords = vec3(grave.x, grave.y, grave.z + 0.4), radius = 0.9,
            options = { {
                name = 'cr_graverobbing_saved', icon = 'fa-solid fa-person-digging', label = locale('target'), distance = 2.6,
                canInteract = function() return mayDig() and hasShovel() end,
                onSelect = function() begin({ id = grave.id }) end,
            } },
        })
    end
end

exports.ox_target:addModel(assets.gravestones, { {
    name = 'cr_graverobbing', icon = 'fa-solid fa-person-digging', label = locale('target'), distance = 2.6,
    canInteract = function(_, _, coords)
        return mayDig() and hasShovel() and Detect.cemeteryAt(coords) ~= nil and Detect.savedNear(coords, 1.4) == nil
    end,
    onSelect = function(data)
        local grave = Detect.fromEntity(data.entity, data.coords)
        if grave then begin({ coords = grave }) end
    end,
} })

--------------------------------------------------------------------------------
-- Sync
--------------------------------------------------------------------------------

local function applyConfig(config)
    if type(config) ~= 'table' then return end
    State.config = config
    rebuildZones()
    Scene.setStones(config.graves)
end

RegisterNetEvent('cr_graverobbing:client:config', applyConfig)

local function sync()
    local data = lib.callback.await('cr_graverobbing:sync', false)
    if data and data.config then
        applyConfig(data.config)
        Scene.load(data.scenes)
        Mind.set(data.afflicted)
    end
end

RegisterNetEvent('QBCore:Client:OnPlayerLoaded', sync)
RegisterNetEvent('QBCore:Client:OnPlayerUnload', function()
    if State.session then endSession() end
    Mind.set(false)
end)

CreateThread(function()
    if LocalPlayer.state.isLoggedIn then sync() end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == cache.resource and State.busy then
        LocalPlayer.state:set('invBusy', false, false)
        ClearPedTasks(cache.ped)
    end
end)

--------------------------------------------------------------------------------
-- Police
--------------------------------------------------------------------------------

RegisterNetEvent('cr_graverobbing:client:policeAlert', function(data)
    local street = GetStreetNameFromHashKey((GetStreetNameAtCoord(data.coords.x, data.coords.y, data.coords.z)))
    exports.qbx_core:Notify(('%s: %s'):format(data.title, street), 'inform', 8000, data.message)
    PlaySoundFrontend(-1, 'Lose_1st', 'GTAO_FM_Events_Soundset', false)

    local area = AddBlipForRadius(data.coords.x, data.coords.y, data.coords.z, data.radius + 0.0)
    SetBlipColour(area, 1)
    SetBlipAlpha(area, 90)
    local blip = AddBlipForCoord(data.coords.x, data.coords.y, data.coords.z)
    SetBlipSprite(blip, 310)
    SetBlipColour(blip, 1)
    SetBlipAsShortRange(blip, false)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(data.title)
    EndTextCommandSetBlipName(blip)

    SetTimeout(data.seconds * 1000, function()
        RemoveBlip(area)
        RemoveBlip(blip)
    end)
end)

RegisterNetEvent('cr_graverobbing:client:psDispatch', function(data)
    exports['ps-dispatch']:CustomAlert(data)
end)
