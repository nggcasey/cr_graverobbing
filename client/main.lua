local assets = require 'config.client'
local epitaphs = require 'data.epitaphs'
local State = require 'client.state'
local FX = require 'client.fx'
local Scene = require 'client.scene'
local Detect = require 'client.detect'
local Scares = require 'client.scares'
local Selfie = require 'client.selfie'
local Photos = require 'client.photos'
local Corpse = require 'client.corpse'
local Mind = require 'client.mind'
local Insight = require 'client.insight'
require 'client.crucifix'
require 'client.card'
require 'client.brochure'
require 'client.blessing'
require 'client.admin'

local KEY_ACT, KEY_LEAVE, KEY_BODY = 38, 73, 47 -- INPUT_PICKUP, INPUT_VEH_DUCK, INPUT_DETONATE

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
    return State.config and State.config.general.enabled and not State.session and not State.busy and not State.threat and not State.talking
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

-- Everything that loops, or holds its last frame, while the player works. Flag 48 clips sit in a second slot,
-- so starting another animation does not end them.
local WORK = {
    { 'random@burial', 'a_burial' }, { 'melee@large_wpn@streamed_core', 'ground_attack_on_spot' },
    { 'anim@gangops@facility@servers@bodysearch@', 'player_search' }, { 'amb@medic@standing@kneel@base', 'base' },
    { 'mini@repair', 'fixing_a_player' },
}

---Puts the player's hands down, without cutting off a clip that ends by itself, such as standing up.
local function stopWork()
    for i = 1, #WORK do
        local playing = IsEntityPlayingAnim(cache.ped, WORK[i][1], WORK[i][2], 3)
        if playing and playing ~= 0 then StopAnimTask(cache.ped, WORK[i][1], WORK[i][2], 2.0) end
    end
end

local function busy(on)
    State.busy = on
    LocalPlayer.state:set('invBusy', on, false)
end

---Beside the coffin. The dirt goes on the far side.
local function workSpot()
    local session = State.session
    local _, right = Scene.basis(session.heading)
    local x, y = session.x + right.x * 1.12, session.y + right.y * 1.12
    return vec3(x, y, FX.land(x, y, session.z))
end

---Walks to a spot and does not return until the player really faces `target` from wherever they ended up.
---@return number distance how far from the spot they stopped
local function walkTo(x, y, z, target)
    local ped = cache.ped
    local function wanted()
        local here = GetEntityCoords(ped)
        return GetHeadingFromVector_2d(target.x - here.x, target.y - here.y)
    end
    local function off() return math.abs((wanted() - GetEntityHeading(ped) + 180.0) % 360.0 - 180.0) end

    TaskGoStraightToCoord(ped, x, y, z, 1.0, 3500, wanted(), 0.05)
    local stop = GetGameTimer() + 3500
    while GetGameTimer() < stop and #(GetEntityCoords(ped).xy - vec2(x, y)) > 0.25 do
        lockControls()
        Wait(0)
    end

    -- controls stay locked while turning, or a held movement key cancels it
    TaskAchieveHeading(ped, wanted(), 1200)
    stop = GetGameTimer() + 1200
    while GetGameTimer() < stop and off() > 4.0 do
        lockControls()
        Wait(0)
    end
    if off() > 4.0 then SetEntityHeading(ped, wanted()) end
    return #(GetEntityCoords(ped).xy - vec2(x, y))
end

local function takePosition()
    local session, spot = State.session, workSpot()
    return walkTo(spot.x, spot.y, spot.z, session) < 2.5
end

local function setTool(inHand)
    if State.session then TriggerServerEvent('cr_graverobbing:server:tool', State.session.token, inHand) end
end

local function endSession(reason)
    local session = State.session
    State.session = nil
    busy(false)
    FX.dread(0)
    if session and session.bodyZone then
        exports.ox_target:removeZone(session.bodyZone, true)
        session.bodyZone = nil
    end
    stopWork()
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

---True once there is nothing more to do at this coffin.
local function nothingLeft(session)
    if session.left ~= 0 then return false end
    if not State.config.general.bodyEnabled then return true end
    return session.under and session.frisked and session.selfied or false
end

local function meters(done, total, hits)
    local session = State.session
    if not session then return end
    FX.bars({
        { label = locale('bar_dread'), value = (session.dread or 0) / 100, color = { 194, 80, 80 } },
        { label = locale('bar_noise'), value = math.min(1.0, (session.noise or 0) / 6), color = { 240, 200, 80 } },
        { label = locale('bar_depth'), text = ('%d/%d'):format(done, total) },
        hits and { label = locale('bar_hits'), text = hits } or nil,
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

---A green zone somewhere on the bar, away from where the marker is now.
local function newZone(width, mark)
    local from
    for _ = 1, 12 do
        from = 0.15 + math.random() * (0.7 - width)
        if math.abs(from + width / 2 - mark) > 0.22 then break end
    end
    return from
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
        local skill = State.config.difficulty
        local width = skill.sweetSpot / 100 * (1.0 - (session.dread or 0) / 300)
        local from = newZone(width, 0.0)
        local result, thrown, got = nil, false, 0 -- result: nil undecided, true clean, false hit rock

        while GetGameTimer() - start < cycle do
            Wait(0)
            if interrupted() then break end
            SetEntityAnimSpeed(ped, 'random@burial', 'a_burial', math.max(0.5, math.min(2.5, clipLength / cycle)))
            lockControls()

            local swung = (GetGameTimer() - start) / cycle
            local pass = (swung * skill.sweeps) % 2.0
            local mark = pass <= 1.0 and pass or 2.0 - pass -- back and forth
            FX.gauge(mark, from, from + width, result)
            meters(session.done, session.total, skill.hits > 1 and ('%d/%d'):format(got, skill.hits) or nil)

            if result == nil then
                FX.help(locale(hinted and 'help_dig_short' or 'help_dig'))
                if pressed(KEY_ACT) then
                    hinted = true
                    if mark >= from and mark <= from + width then
                        got = got + 1
                        FX.sound('dig_' .. math.random(2), { volume = 0.8 })
                        FX.rumble(90, 110)
                        if got >= skill.hits then result = true else from = newZone(width, mark) end
                    else
                        result = false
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
            if result and not thrown and swung > 0.62 then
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
            if (reply.lost or 0) > 0 then FX.subtitle(locale('soil_back'), 2500) end
            FX.dread(reply.dread)
            if reply.finished then session.stage = 'open' end
            if reply.scare then Scares.play(reply.scare, { scene = session.scene }) end
        end
        ::continue::
    end

    if State.session and session.stage == 'open' and not interrupted() then
        TaskPlayAnim(ped, 'random@burial', 'a_burial_stop', 4.0, -4.0, 900, 0, 0.0, false, false, false)
        FX.sound('knock', { volume = 0.35, rate = 0.8 })
        FX.subtitle(locale('hit_wood'), 3500)
        Wait(900)
    else
        StopAnimTask(ped, 'random@burial', 'a_burial', 2.0)
        setTool(false)
    end
    RemoveAnimDict('random@burial')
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

local SWING, SWING_CLIP = 'melee@large_wpn@streamed_core', 'ground_attack_on_spot'

---Smashes downwards, or waits at the very start of the same swing with the tool ready.
---@return number? speed to keep the clip at
local function swing(ped, strike)
    if not FX.dict(SWING) then return end
    TaskPlayAnim(ped, SWING, SWING_CLIP, strike and 8.0 or 4.0, -4.0, -1, strike and 2 or 1, 0.0, false, false, false)
    return strike and 1.0 or 0.0
end

---Where the end of the tool is right now.
local function toolTip()
    local tool = Scene.shovel()
    if not tool or not DoesEntityExist(tool) then return end
    local min = GetModelDimensions(GetEntityModel(tool))
    return GetOffsetFromEntityInWorldCoords(tool, 0.0, 0.0, min.z)
end

local function lidHeight(session)
    local coffin = Scene.coffin(session.scene)
    if coffin and DoesEntityExist(coffin) then
        local _, max = GetModelDimensions(GetEntityModel(coffin))
        return GetOffsetFromEntityInWorldCoords(coffin, 0.0, 0.0, max.z).z
    end
    return FX.land(session.x, session.y, session.z) + 0.45
end

---True once a swing has come down: the blade reaches the lid or stops falling.
---The animation's own timing is only a fallback.
local function landed(ped, blow, lid)
    local age = GetGameTimer() - blow.at
    if age > 1500 or (age > 200 and GetEntityAnimCurrentTime(ped, SWING, SWING_CLIP) > 0.75) then return true end
    local tip = toolTip()
    if not tip or age < 120 then return false end
    blow.peak = math.max(blow.peak or tip.z, tip.z)
    local hit = blow.peak - tip.z > 0.45 and (tip.z <= lid + 0.1 or tip.z > (blow.low or tip.z) + 0.02)
    blow.low = math.min(blow.low or tip.z, tip.z)
    return hit
end

local function breakOpen()
    if not takePosition() then return notify('blocked') end
    local session, ped = State.session, cache.ped
    if not session then return end

    TriggerEvent('ox_inventory:disarm', true)
    setTool(true)
    local cam = coffinCamera()
    local hits, needed, nextHit = 0, 4, GetGameTimer() + 500
    local speed, striking = swing(ped, false), false
    local blow ---@type table? the swing still on its way down
    FX.hush(true)

    while (hits < needed or blow) and not interrupted() do
        Wait(0)
        lockControls()
        FX.help(locale('help_open'))

        if blow and landed(ped, blow, lidHeight(session)) then
            blow = nil
            hits = hits + 1
            nextHit = math.max(nextHit, GetGameTimer() + 350)
            local tip = toolTip()
            local at = vec3(tip and tip.x or session.x, tip and tip.y or session.y, lidHeight(session))
            FX.sound('smash', { volume = hits >= needed and 1.2 or 0.75, rate = 0.9 + math.random() * 0.2 })
            FX.burst('core', 'ent_dst_wood_splinter', at.x, at.y, at.z, hits >= needed and 1.6 or 0.9)
            FX.rumble(160, 220)
            if cam then ShakeCam(cam, 'SMALL_EXPLOSION_SHAKE', 0.12) end
        end

        if striking and not blow and GetGameTimer() > nextHit then speed, striking = swing(ped, false), false end
        if speed then SetEntityAnimSpeed(ped, SWING, SWING_CLIP, speed) end
        FX.bars({ { label = locale('bar_lid'), value = hits / needed, color = { 160, 110, 60 } } })

        if pressed(KEY_LEAVE) then
            dropCamera(cam)
            ClearPedTasks(ped)
            FX.hush(false)
            return leave()
        end

        if pressed(KEY_ACT) and not blow and hits < needed and GetGameTimer() > nextHit then
            nextHit = GetGameTimer() + 1050
            speed, striking = swing(ped, true), true
            blow = { at = GetGameTimer() }
        end
    end

    RemoveAnimDict(SWING)
    if interrupted() then
        StopAnimTask(ped, SWING, SWING_CLIP, 2.0)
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

    stopWork()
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
        if nothingLeft(session) then leave() end
    end
end

--------------------------------------------------------------------------------
-- The body
--------------------------------------------------------------------------------

---Holds the player at a task. False when they give up or something interrupts.
local function work(ms)
    local stop = GetGameTimer() + ms
    while GetGameTimer() < stop do
        Wait(0)
        lockControls()
        if pressed(KEY_LEAVE) or interrupted() then return false end
    end
    return true
end

---Asks the server to do one thing with the body. Nil when it did not happen.
local function ask(name, session)
    local reply = lib.callback.await('cr_graverobbing:' .. name, false, session.token)
    if not reply or reply.error then
        ClearPedTasks(cache.ped)
        fail(reply)
        return
    end
    session.dread = reply.dread
    FX.dread(reply.dread)
    return reply
end

local function showFinds(reply)
    if reply.best then
        FX.sound('treasure', { volume = 1.0 })
        FX.shard(locale('legendary'), reply.best)
    elseif reply.found == 0 then
        FX.subtitle(locale('found_nothing'), 3000)
    end
    if reply.dropped then notify('dropped', 'inform') end
end

---Plays out how disturbing the dead went: the finds, or the punishment.
---@param name string start of the text keys, such as `frisk` for `frisk_grab`
---@param body? table { body, at, model } when the body itself should do the grabbing
local function settle(name, reply, session, body)
    if not reply.outcome then
        showFinds(reply)
        return Wait(1200)
    end

    Wait(500)
    FX.subtitle(locale(name .. '_' .. reply.outcome), 4500)
    if reply.outcome == 'grab' then
        body = body or {}
        Scares.grab({ scene = session.scene, at = body.at, model = body.model, body = body.body })
    elseif reply.outcome == 'gas' then
        Scares.choke()
    elseif reply.outcome == 'needle' then
        FX.flash('hurt', 0.6)
        FX.warp(4000)
        FX.say('GENERIC_CURSE_HIGH', nil, true)
    elseif reply.outcome == 'zombies' then
        Scares.play('zombies', { scene = session.scene, amount = reply.amount })
    elseif reply.outcome == 'haunt' then
        Scares.haunt(reply.minutes)
    end
end

local function liftBody()
    if not takePosition() then return notify('blocked') end
    local session, ped = State.session, cache.ped
    if not session then return end

    FX.anim(ped, 'mini@repair', 'fixing_a_player', 1)
    FX.sound('creak', { volume = 0.8 })
    FX.say('GENERIC_CURSE_MED')
    local reply = work(3200) and ask('lift', session)
    if not reply then return ClearPedTasks(ped) end

    session.lifted = true
    ClearPedTasks(ped)
    FX.sound('knock', { volume = 0.6, rate = 0.7 })
    FX.subtitle(locale(reply.outcome and 'body_out' or 'lift_reward'), 4000)
    if not reply.outcome then Corpse.retch(ped) end
    Wait(reply.outcome and 1500 or 0)
    settle('lift', reply, session)
    if not reply.outcome then
        SetTimeout(3000, function() -- the nudge towards the pockets comes after the find
            if State.session == session and not State.busy and not State.threat then FX.subtitle(locale('body_out'), 4000) end
        end)
    end
end

---Kneels and goes through something, such as the bottom of the coffin.
local function rummage(name, flag)
    local session, ped = State.session, cache.ped
    FX.anim(ped, 'amb@medic@standing@kneel@base', 'base', 1)
    if FX.dict('anim@gangops@facility@servers@bodysearch@') then
        TaskPlayAnim(ped, 'anim@gangops@facility@servers@bodysearch@', 'player_search', 4.0, -4.0, -1, 48 | 1, 0.0, false, false, false)
        RemoveAnimDict('anim@gangops@facility@servers@bodysearch@')
    end
    FX.sound('dirt', { volume = 0.3, rate = 1.2 })
    if not work(3200) then return ClearPedTasks(ped) end

    local reply = ask(name, session)
    if not reply then return end
    session[flag] = true
    stopWork()
    FX.anim(ped, 'amb@medic@standing@kneel@exit', 'exit', 0, 1800)
    settle(name, reply, session)
end

local function checkUnder()
    if not takePosition() then return notify('blocked') end
    if State.session then rummage('under', 'under') end
end

---Walks up beside the body and turns to it, or away from it for a photo.
local function approachBody(away)
    local body, at = Scene.body(State.session.scene)
    if not body then return end
    local _, right = Scene.basis(State.session.heading)
    local x, y = at.x - right.x * 0.7, at.y - right.y * 0.7
    if not away then return walkTo(x, y, at.z, at) < 2.0 end
    local way
    x, y, way = Selfie.spot(body, x, y)
    way = way or -right
    if walkTo(x, y, at.z, vec3(x + way.x * 5.0, y + way.y * 5.0, at.z)) >= 2.0 then return false end
    Selfie.settle(x, y, way)
    return true
end

local function friskBody()
    if not approachBody() then return notify('blocked') end
    local session, ped = State.session, cache.ped

    FX.anim(ped, 'amb@medic@standing@kneel@base', 'base', 1)
    FX.sound('breath', { volume = 0.5 })
    if not work(3200) then return ClearPedTasks(ped) end

    local reply = ask('frisk', session)
    if not reply then return end
    session.frisked = true
    stopWork()
    FX.anim(ped, 'amb@medic@standing@kneel@exit', 'exit', 0, 1800)

    local body, at, model = Scene.body(session.scene)
    settle('frisk', reply, session, { body = body, at = at, model = model })
end

local TROUBLE = { reward = 'selfie_reward', zombies = 'selfie_zombies', police = 'selfie_police', haunt = 'selfie_haunt' }

---What may happen after the flash when nothing jumps out.
local QUIRKS = { 'whisper', 'knock', 'light', 'steps', 'crows' }

---@param pose table one of `selfies` in config/client.lua
local function selfie(pose)
    if not approachBody(true) then return notify('blocked') end
    local session = State.session
    if not session then return end
    local body, at, model = Scene.body(session.scene)
    if not body then return end

    setTool(true) -- nearby players see the phone too
    local undo, snap = Selfie.strike(pose, body)
    FX.subtitle(locale('selfie_cheese'), 1600)
    local ready = work(1700)
    Corpse.calm(body, true) -- a fly right in front of the lens looks like a bat
    local clear = ready and snap()
    local reply = ready and work(700) and ask('selfie', session)
    if reply then
        session.selfied = true
        if clear and reply.photo then
            Photos.take(function() return lib.callback.await('cr_graverobbing:photo', false, session.token) end)
        end
        PlaySoundFrontend(-1, 'Camera_Shoot', 'Phone_Soundset_Franklin', false)
        FX.flash('scare', 0.35)
        Wait(900)
    end
    undo()
    Corpse.calm(body, false)
    setTool(false)
    if not reply then return end

    if reply.scare then
        Scares.play('jumpscare', { scene = session.scene, at = at, model = model, body = body })
    elseif reply.quirk then
        Scares.play(QUIRKS[math.random(#QUIRKS)], { scene = session.scene })
    end

    FX.subtitle(locale(TROUBLE[reply.outcome]), 4500)
    if reply.outcome == 'zombies' then
        Scares.play('zombies', { scene = session.scene, amount = reply.amount })
    elseif reply.outcome == 'haunt' then
        Scares.haunt(reply.minutes)
    end
end

--------------------------------------------------------------------------------
-- Flow
--------------------------------------------------------------------------------

local STEPS = { scoop = dig, open = breakOpen, search = search }

local function runAction(action)
    if not State.session or State.busy or State.threat or State.talking then return end
    busy(true)
    local ok, err = pcall(action)
    if not ok then
        lib.print.error(err)
        RenderScriptCams(false, false, 0, true, false)
        FreezeEntityPosition(cache.ped, false)
        ClearPedTasks(cache.ped)
    end
    stopWork()
    if State.session then busy(false) end
end

local function runStep()
    local session = State.session
    if session then runAction(STEPS[session.stage]) end
end

---One photo per body, so they get to choose how.
local function choosePose()
    local options = {}
    for i, pose in ipairs(assets.selfies) do
        options[i] = { title = locale(pose.name), icon = pose.icon, onSelect = function() runAction(function() selfie(pose) end) end }
    end
    lib.registerContext({ id = 'cr_graverobbing_selfie', title = locale('selfie'), options = options })
    lib.showContext('cr_graverobbing_selfie')
end

---Third-eye options on the body. Added again if the body is rebuilt after the player wandered off.
---A zone, not the ped itself: the body has no collision, so the third eye looks straight through it.
local function watchBody(session)
    local body, at = Scene.body(session.scene)
    if body == session.targeted then return end
    if session.bodyZone then
        exports.ox_target:removeZone(session.bodyZone, true)
        session.bodyZone = nil
    end
    session.targeted = body
    if not body then return end

    local function free() return State.session == session and not State.busy and not State.threat and not State.talking end
    session.bodyZone = exports.ox_target:addSphereZone({ coords = vec3(at.x, at.y, at.z + 0.2), radius = 1.25, options = {
        {
            name = 'cr_graverobbing_frisk', icon = 'fa-solid fa-hand', label = locale('frisk'), distance = 3.0,
            canInteract = function() return free() and not session.frisked end,
            onSelect = function() runAction(friskBody) end,
        },
        {
            name = 'cr_graverobbing_selfie', icon = 'fa-solid fa-camera', label = locale('selfie'), distance = 3.0,
            canInteract = function() return free() and not session.selfied end,
            onSelect = choosePose,
        },
    } })
end

---The prompt shown beside the coffin.
local function prompt(session)
    if session.stage ~= 'search' then return locale('resume_' .. session.stage) end
    local lines = {}
    if session.left > 0 then
        lines[#lines + 1] = locale(session.left < State.config.general.maxSearches and 'resume_greed' or 'resume_search')
    end
    if State.config.general.bodyEnabled then
        if not session.lifted then lines[#lines + 1] = locale('help_lift')
        elseif not session.under then lines[#lines + 1] = locale('help_under') end
    end
    lines[#lines + 1] = locale('help_walk')
    return table.concat(lines, '~n~')
end

---Between steps the player is free: to fight, to run, to come back, or to walk away.
local function watch(session)
    while State.session == session do
        local sleep = 300
        watchBody(session)
        if not State.busy then stopWork() end
        if not State.busy and not State.threat and not State.talking then
            if incapacitated() then
                endSession()
                break
            end
            local distance = #(GetEntityCoords(cache.ped) - vec3(session.x, session.y, session.z))
            if session.stage == 'search' and nothingLeft(session) then
                leave()
                break
            elseif distance < 2.6 and not cache.vehicle then
                sleep = 0
                FX.help(prompt(session))
                if pressed(KEY_ACT) then
                    if session.stage ~= 'search' or session.left > 0 then runStep() end
                elseif pressed(KEY_BODY) and session.stage == 'search' and State.config.general.bodyEnabled then
                    if not session.lifted then runAction(liftBody)
                    elseif not session.under then runAction(checkUnder) end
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
---@param grave vector3|table where the headstone is
local function begin(request, grave)
    if not mayDig() then return end
    if not isNight() then return notify('daytime') end
    if not hasShovel() then return notify('need_shovel') end

    busy(true)
    local ok, spot = pcall(Detect.spot, grave)
    if ok then request.spot = spot else lib.print.error(('no spot for the coffin: %s'):format(spot)) end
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

---The money for a selfie has arrived. Without a phone on them, the player gets the message on screen instead.
RegisterNetEvent('cr_graverobbing:client:deadText', function(message, texted)
    local ok, hasPhone = pcall(function() return exports.qbx_npwd:HasPhone() end)
    if texted and (not ok or hasPhone) then
        FX.subtitle(locale('dead_text'), 5000)
    else
        exports.qbx_core:Notify(message, 'inform', 10000)
    end
    FX.sound('whisper_2', { volume = 0.5 })
end)

---Item use: `client = { export = 'cr_graverobbing.useShovel' }` in ox_inventory.
exports('useShovel', function()
    if not State.config or not mayDig() then return end
    local here = GetEntityCoords(cache.ped)
    if not Detect.cemeteryAt(here) then return notify('no_grave') end

    local saved = Detect.savedNear(here, 2.6)
    if saved then return begin({ id = saved.id }, saved) end
    local coords = Detect.ahead()
    if not coords then return notify('no_grave') end
    begin({ coords = coords }, coords)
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
                onSelect = function() begin({ id = grave.id }, grave) end,
            } },
        })
    end
end

local function targetStones()
    exports.ox_target:addModel(assets.gravestones, { {
        name = 'cr_graverobbing', icon = 'fa-solid fa-person-digging', label = locale('target'), distance = 2.6,
        canInteract = function(_, _, coords)
            return mayDig() and hasShovel() and Detect.cemeteryAt(coords) ~= nil and Detect.savedNear(coords, 1.4) == nil
        end,
        onSelect = function(data)
            local grave = Detect.fromEntity(data.entity, data.coords)
            if grave then begin({ coords = grave }, grave) end
        end,
    } })
end
targetStones()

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
    local data = lib.callback.await('cr_graverobbing:sync', false, lib.getLocaleKey())
    if data and data.config then
        applyConfig(data.config)
        Scene.load(data.scenes)
        Mind.set(data.afflicted)
        Insight.set(data.tip)
    end
end

---The player picked another language with /ox_lib. ox_lib has already swapped the text; labels that were handed out need doing again.
AddEventHandler('ox_lib:setLocale', function(key)
    TriggerServerEvent('cr_graverobbing:server:language', key)
    targetStones()
    if State.config then rebuildZones() end
    if State.session then State.session.targeted = nil end
    Insight.relabel()
end)

RegisterNetEvent('QBCore:Client:OnPlayerLoaded', sync)
RegisterNetEvent('QBCore:Client:OnPlayerUnload', function()
    if State.session then endSession() end
    Mind.set(false)
    Insight.set(nil)
end)

CreateThread(function()
    if LocalPlayer.state.isLoggedIn then sync() end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == cache.resource and State.busy then
        LocalPlayer.state:set('invBusy', false, false)
        FreezeEntityPosition(cache.ped, false)
        ClearPedTasks(cache.ped)
        if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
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
    if GetResourceState('ps-dispatch') == 'started' then exports['ps-dispatch']:CustomAlert(data) end
end)

RegisterNetEvent('cr_graverobbing:client:customDispatch', function(data)
    if assets.customDispatch then assets.customDispatch(data) end
end)
