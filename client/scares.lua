--[[
    The hauntings. Every ped and prop here is created locally and never networked,
    so only the person who disturbed the grave can see, hear or be hurt by them.
    The Vinewood Zombie is the exception: client/show.lua gives everyone nearby their own copy of him.

    Small scares return at once and play in the background.
    Big scares that chase the player set State.threat until they are over.
]]
local assets = require 'config.client'
local FX = require 'client.fx'
local Scene = require 'client.scene'
local State = require 'client.state'
local Insight = require 'client.insight'
local Show = require 'client.show'
local Corpse = require 'client.corpse'

local Scares = {}

local settings = function() return State.config.scares end
local intensity = function() return settings().intensity / 100 end

-- True while the current scare is only in the player's head: it cannot touch them, and pills end it.
local imagined, soothed = false, false

local function dead() return IsEntityDead(cache.ped) or IsPedDeadOrDying(cache.ped, true) end

local function headingTo(from, to) return GetHeadingFromVector_2d(to.x - from.x, to.y - from.y) end

---Damages the player. Unless "hauntings can kill" is on, always leaves a sliver of health.
local function hurt(amount)
    if amount <= 0 or dead() or (imagined and not State.config.mind.hurts) then return end
    local ped = cache.ped
    if not settings().lethal then
        local floor = 100 + math.max(5, (GetEntityMaxHealth(ped) - 100) * 0.08)
        amount = math.min(amount, math.floor(GetEntityHealth(ped) - floor))
        if amount <= 0 then return end
    end
    ApplyDamageToPed(ped, math.floor(amount), false)
end

---A spot on the ground around a point. Prefers places the camera is not looking at when `hidden` is set.
local function spotAround(center, min, max, hidden)
    local pick
    for _ = 1, 14 do
        local angle, distance = math.random() * math.pi * 2, min + math.random() * (max - min)
        local x, y = center.x + math.cos(angle) * distance, center.y + math.sin(angle) * distance
        local z, found = FX.findGround(x, y, center.z)
        if found and math.abs(z - center.z) < 4.0 then
            pick = vec3(x, y, z)
            if not hidden or not IsSphereVisible(x, y, z + 1.0, 0.6) then return pick end
        end
    end
    return pick
end

---@return vector3 spot, table? scene, boolean? coffin whether there is a coffin to look at
local function graveSpot(ctx)
    local coffin, scene = Scene.coffin(ctx.scene)
    if scene then return vec3(scene.data.x, scene.data.y, scene.ground or scene.data.z - 1.0), scene, coffin ~= nil and (scene.shown or 0) > 0.5 end
    local here = GetEntityCoords(cache.ped)
    return vec3(here.x, here.y, here.z - 1.0)
end

--------------------------------------------------------------------------------
-- Small scares
--------------------------------------------------------------------------------

local minor = {}

function minor.whisper()
    CreateThread(function()
        local side = math.random() < 0.5 and -0.95 or 0.95
        FX.sound('whisper_' .. math.random(3), { pan = side, volume = 0.75 })
        Wait(1400)
        if math.random() < 0.5 then FX.sound('breath', { pan = -side, volume = 0.6 }) end
        Wait(700)
        FX.say('GENERIC_SHOCKED_MED')
    end)
end

function minor.knock(ctx)
    CreateThread(function()
        local spot = graveSpot(ctx)
        FX.hush(true)
        Wait(350)
        FX.sound('knock', { coords = spot, range = 14.0, volume = 1.0 })
        Wait(500)
        FX.rumble(120, 90)
        FX.shake('SMALL_EXPLOSION_SHAKE', 0.03)
        Wait(1900)
        FX.hush(false)
        FX.subtitle(locale('knock'), 3500)
        FX.say('GENERIC_CURSE_MED')
    end)
end

function minor.steps()
    CreateThread(function()
        local here = GetEntityCoords(cache.ped)
        local behind = here - GetEntityForwardVector(cache.ped) * 7.0
        local start = GetGameTimer()
        -- the footsteps walk up behind the player and stop
        FX.sound('steps', { range = 18.0, volume = 0.9, coords = function()
            local t = math.min(1.0, (GetGameTimer() - start) / 2400)
            return behind + (here - behind) * t * 0.8
        end })
        Wait(3100)
        FX.sound('breath', { volume = 0.5 })
    end)
end

function minor.crows(ctx)
    CreateThread(function()
        local center = graveSpot(ctx)
        local model = FX.model(assets.peds.crow)
        local flock = {}
        for _ = 1, 6 do
            local spot = spotAround(center, 2.5, 6.0)
            local crow = spot and FX.ped(model, spot.x, spot.y, spot.z + 0.3, math.random(0, 359) + 0.0)
            if crow then
                flock[#flock + 1] = crow
                TaskSmartFleePed(crow, cache.ped, 200.0, -1, false, false)
                SetPedKeepTask(crow, true)
            end
        end
        FX.sound('dirt', { volume = 0.5 })
        FX.say('GENERIC_SHOCKED_HIGH')
        Wait(9000)
        for i = 1, #flock do FX.delete(flock[i]) end
    end)
end

function minor.light(ctx)
    Scene.snuff(ctx.scene, 6500)
    CreateThread(function()
        FX.hush(true)
        FX.sound('breath', { volume = 0.9 })
        Wait(2600)
        FX.sound('steps', { coords = spotAround(GetEntityCoords(cache.ped), 3.0, 4.0), range = 14.0 })
        Wait(3200)
        FX.hush(false)
    end)
end

---Creates a ghost: the DLC ghost props when the build has them, otherwise a see-through corpse.
local function createGhost(spot, heading)
    local models = FX.models(assets.props.ghosts)
    local ghost = { isPed = false }

    if #models > 0 then
        ghost.entity = FX.object(models[math.random(#models)], spot.x, spot.y, spot.z)
        if ghost.entity and FX.dict('anim@scripted@freemode@ig2_ghost@') then
            PlayEntityAnim(ghost.entity, 'float_1', 'anim@scripted@freemode@ig2_ghost@', 1000.0, true, true, false, 0.0, 0)
        end
    end
    if not ghost.entity then
        ghost.isPed = true
        ghost.entity = FX.ped(FX.model(assets.peds.ghostFallback), spot.x, spot.y, spot.z, heading)
        if not ghost.entity then return end
        FX.anim(ghost.entity, 'special_ped@zombie@base', 'base', 1)
        SetEntityAlpha(ghost.entity, 120, false)
        SetEntityInvincible(ghost.entity, true)
        SetPedCanRagdoll(ghost.entity, false)
    end

    local min = GetModelDimensions(GetEntityModel(ghost.entity))
    ghost.lift = (ghost.isPed and 1.0 or math.max(0.0, -min.z)) + 0.18
    SetEntityCollision(ghost.entity, false, false)
    FreezeEntityPosition(ghost.entity, true)
    SetEntityCoordsNoOffset(ghost.entity, spot.x, spot.y, spot.z + ghost.lift, false, false, false)
    SetEntityHeading(ghost.entity, heading)
    ghost.haze = FX.attach('scr_srr_hal', 'scr_srr_hal_ghost_haze', ghost.entity, 1.0)
    return ghost
end

local function removeGhost(ghost, quiet)
    if not ghost then return end
    if DoesEntityExist(ghost.entity) and not quiet then FX.smoke(GetEntityCoords(ghost.entity), 0.6) end
    if ghost.haze then StopParticleFxLooped(ghost.haze, false) end
    FX.delete(ghost.entity)
end

function minor.apparition()
    CreateThread(function()
        local here = GetEntityCoords(cache.ped)
        local forward = GetGameplayCamRot(2).z
        local yaw = math.rad(forward + math.random(-32, 32))
        local x, y = here.x - math.sin(yaw) * 17.0, here.y + math.cos(yaw) * 17.0
        local z, found = FX.findGround(x, y, here.z)
        if not found or math.abs(z - here.z) > 5.0 then return minor.whisper() end

        local spot = vec3(x, y, z)
        local ghost = createGhost(spot, headingTo(spot, here))
        if not ghost then return end

        FX.lightning()
        FX.sound('whisper_3', { coords = spot, range = 45.0, volume = 0.8 })

        -- it stands and stares; it is gone once properly seen or approached
        local seen, stop = 0, GetGameTimer() + 11000
        while GetGameTimer() < stop do
            Wait(50)
            here = GetEntityCoords(cache.ped)
            SetEntityHeading(ghost.entity, headingTo(spot, here))
            if IsEntityOnScreen(ghost.entity) then seen = seen + 50 end
            if seen > 2600 or #(here - spot) < 9.0 then break end
        end
        FX.lightning()
        removeGhost(ghost)
        if seen > 500 then FX.say('GENERIC_FRIGHTENED_MED') end
    end)
end

---Waits until something has been looked at for `need` ms, the player gets within `range`, or `limit` ms pass.
local function untilSeen(entity, spot, need, range, limit)
    local seen, stop = 0, GetGameTimer() + limit
    while GetGameTimer() < stop and not soothed do
        Wait(50)
        if IsEntityOnScreen(entity) and HasEntityClearLosToEntity(cache.ped, entity, 17) then seen = seen + 50 end
        if seen >= need or #(GetEntityCoords(cache.ped) - spot) < range then break end
    end
    return seen
end

---The player's own double, watching from a distance.
function minor.double()
    CreateThread(function()
        local here = GetEntityCoords(cache.ped)
        local spot = spotAround(here, 9.0, 15.0, true)
        local double = spot and FX.double()
        if not double then return minor.whisper() end

        SetEntityInvincible(double, true)
        SetEntityCoordsNoOffset(double, spot.x, spot.y, spot.z + 1.0, false, false, false)
        SetEntityHeading(double, headingTo(spot, here))
        FreezeEntityPosition(double, true)
        SetEntityCollision(double, false, false)
        TaskLookAtEntity(double, cache.ped, -1, 2048, 3)
        FX.sound('breath', { coords = spot, range = 30.0, volume = 1.0 })

        local seen = untilSeen(double, spot, 2200, 5.0, 20000)
        if seen > 300 then
            FX.sound('stinger_1', { volume = 0.4 * intensity() })
            FX.flash('cold', 0.5)
        end
        FX.smoke(spot + vec3(0.0, 0.0, 1.0), 0.6)
        FX.delete(double)
        if seen > 300 then
            FX.subtitle(locale('double'), 3500)
            FX.say('GENERIC_SHOCKED_HIGH')
        end
    end)
end

---A ring of the dead, standing still and staring.
function minor.mourners()
    CreateThread(function()
        local here = GetEntityCoords(cache.ped)
        local models = FX.models(assets.peds.zombies)
        local crowd = {}
        for _ = 1, 5 do
            local spot = #models > 0 and spotAround(here, 7.0, 12.0)
            local ped = spot and FX.ped(models[math.random(#models)], spot.x, spot.y, spot.z, headingTo(spot, here))
            if ped then
                crowd[#crowd + 1] = ped
                SetEntityInvincible(ped, true)
                StopPedSpeaking(ped, true)
                DisablePedPainAudio(ped, true)
                FreezeEntityPosition(ped, true)
                SetEntityCollision(ped, false, false)
                TaskLookAtEntity(ped, cache.ped, -1, 2048, 3)
            end
        end
        if #crowd == 0 then return minor.whisper() end

        FX.sound('whisper_2', { volume = 0.8 })
        FX.warp(5000)
        local stop = GetGameTimer() + 5200
        while GetGameTimer() < stop and not soothed do Wait(50) end
        FX.sound('whisper_1', { volume = 1.0, rate = 0.8 })
        FX.flash('black', 1.0)
        Wait(60)
        for i = 1, #crowd do FX.delete(crowd[i]) end
        FX.say('GENERIC_FRIGHTENED_MED')
    end)
end

---The world bends while something mutters on both sides.
function minor.warp()
    CreateThread(function()
        FX.warp(7000)
        FX.sound('whisper_1', { pan = -0.9, volume = 0.8, rate = 0.85 })
        Wait(900)
        FX.sound('whisper_3', { pan = 0.9, volume = 0.8, rate = 0.8 })
        FX.sound('heartbeat_loop', { volume = 0.9, rate = 1.4 })
        Wait(2500)
        FX.sound('knock', { volume = 0.7, rate = 0.8 })
    end)
end

--------------------------------------------------------------------------------
-- Jump scare
--------------------------------------------------------------------------------

local major = {}

---Where to put the camera: in the player's head, but never lower than somebody standing, because they may still be getting
---up from the grass. Higher when a headstone or a bank of earth is in the way.
local function eyeFor(ped, look)
    local head = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0)
    local ground = FX.land(head.x, head.y, math.max(head.z, GetEntityCoords(ped).z))
    local eye = vec3(head.x, head.y, math.max(head.z, ground + 1.45))
    for step = 0, 2 do
        local at = eye + vec3(0.0, 0.0, step * 0.4)
        local handle = StartExpensiveSynchronousShapeTestLosProbe(at.x, at.y, at.z, look.x, look.y, look.z, 1 | 16, ped, 4)
        local _, hit, point = GetShapeTestResult(handle)
        if not (hit == 1 or hit == true) or #(point - look) < 1.1 then return at end
    end
    return eye
end

---Holds on the coffin in silence, then puts a face in the camera. `ctx.quick` skips the silence and what follows.
---`ctx.body` is the body it belongs to: that stays where it is until the face appears, so there is something to stare at.
function major.jumpscare(ctx)
    local models = ctx.model and { ctx.model } or FX.models(assets.peds.zombies)
    if #models == 0 then return minor.whisper() end

    local ped = cache.ped
    local target, scene, coffin = graveSpot(ctx)
    local height = coffin and 0.4 or 0.15
    if ctx.at then
        target, height = ctx.at, 0.2
    elseif not scene then -- nothing to look at, so straight ahead instead of at their own feet
        local ahead = GetEntityCoords(ped) + GetEntityForwardVector(ped) * 3.0
        target, height = vec3(ahead.x, ahead.y, FX.land(ahead.x, ahead.y, ahead.z)), 1.2
    end
    local look = target + vec3(0.0, 0.0, height)
    local eye = eyeFor(ped, look)
    local direction = look - eye
    direction = direction / math.max(0.01, #direction)

    -- loaded before the pause, so the scare lands on time
    local face = models[math.random(#models)]
    local zombie = Corpse.create(face, target.x, target.y, target.z - 6.0, 0.0)
    if not zombie then return minor.whisper() end
    SetEntityVisible(zombie, false, false)
    SetEntityCollision(zombie, false, false)
    FreezeEntityPosition(zombie, true)
    SetEntityInvincible(zombie, true)
    Corpse.dress(zombie, face)
    FX.anim(zombie, 'melee@unarmed@streamed_core', 'heavy_punch_a', 1, -1, 1000.0, 0.15)

    local cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', eye.x, eye.y, eye.z, 0.0, 0.0, 0.0, 48.0, false, 2)
    PointCamAtCoord(cam, look.x, look.y, look.z)
    SetCamActive(cam, true)
    RenderScriptCams(true, not ctx.quick, 900, true, false)
    ShakeCam(cam, 'HAND_SHAKE', 0.5)

    FX.hush(true)
    if not ctx.quick then FX.sound('creak', { volume = 0.7 }) end
    if scene then Scene.snuff(ctx.scene, 5200) end

    -- the quiet part
    local start, hold = GetGameTimer(), ctx.quick and 0 or 2300 + math.random(0, 1500)
    while GetGameTimer() - start < hold do
        local t = (GetGameTimer() - start) / hold
        SetCamFov(cam, 48.0 - t * 14.0)
        SetEntityLocallyInvisible(ped) -- the camera sits inside the player's own head
        HideHudAndRadarThisFrame()
        DisableAllControlActions(0)
        Wait(0)
    end

    -- the loud part
    local forward = vec3(direction.x, direction.y, 0.0)
    forward = forward / math.max(0.01, #forward)
    local facing = GetHeadingFromVector_2d(-forward.x, -forward.y)
    local camPos = eye
    if ctx.body and DoesEntityExist(ctx.body) then SetEntityVisible(ctx.body, false, false) end -- it is in your face instead
    SetEntityVisible(zombie, true, false)
    StopCamPointing(cam)
    SetCamRot(cam, -4.0, 0.0, GetHeadingFromVector_2d(forward.x, forward.y), 2)
    SetCamFov(cam, 52.0)
    ShakeCam(cam, 'LARGE_EXPLOSION_SHAKE', 0.35 * intensity())
    FX.sound('stinger_' .. math.random(2), { volume = 1.5 * intensity() })
    FX.flash('scare', intensity())
    FX.rumble(700, 250)
    CreateThread(function()
        Wait(250)
        FX.say('GENERIC_FRIGHTENED_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED', true)
    end)

    start = GetGameTimer()
    while GetGameTimer() - start < 950 do
        local t = math.min(1.0, (GetGameTimer() - start) / 190)
        local gap = 1.7 - 1.2 * t + math.random() * 0.03
        -- the ped's root sits about 0.68 m below its eyes
        local x, y = camPos.x + forward.x * gap, camPos.y + forward.y * gap
        SetEntityCoordsNoOffset(zombie, x, y, camPos.z - 0.68 - (1.0 - t) * 0.7, false, false, false)
        SetEntityHeading(zombie, facing)
        DrawLightWithRange(camPos.x, camPos.y, camPos.z + 0.25, 190, 215, 255, 2.4, 6.0)
        SetEntityLocallyInvisible(ped)
        HideHudAndRadarThisFrame()
        DisableAllControlActions(0)
        Wait(0)
    end

    FX.flash('black', 1.0)
    Wait(60)
    FX.delete(zombie)
    if ctx.body and DoesEntityExist(ctx.body) then SetEntityVisible(ctx.body, true, false) end
    RenderScriptCams(false, false, 0, true, false)
    DestroyCam(cam, false)
    if ctx.quick then return FX.hush(false) end
    Wait(350)
    FX.anim(ped, 'reaction@back_away@m', '0', 0, 1600)
    Wait(1300)
    FX.sound('heartbeat_loop', { volume = 0.8, rate = 1.7 })
    FX.hush(false)
end

--------------------------------------------------------------------------------
-- Zombies
--------------------------------------------------------------------------------

local SHAMBLE = 'anim@scripted@surv@ig2_zombie_spawn@shambler@'
local SPRINT = 'anim@scripted@surv@ig2_zombie_spawn@runner@'
local CLIPS = { 'action_01', 'action_02', 'action_03', 'action_04' }

---Digs its way out of the ground using Rockstar's survival-mode animation, or rises straight up without it.
local function climbOut(zombie, spot, heading, runner)
    local dict = runner and SPRINT or SHAMBLE
    local clip = CLIPS[math.random(#CLIPS)]

    CreateThread(function()
        for i = 1, 4 do
            FX.burst('core', 'bang_dirt_dry', spot.x, spot.y, spot.z + 0.1, 1.6)
            FX.dust(spot.x, spot.y, spot.z, 0.8)
            if i == 1 then FX.sound('dirt', { coords = spot, range = 30.0, volume = 1.2 }) end
            Wait(380)
        end
    end)

    if FX.dict(dict) then
        TaskPlayAnimAdvanced(zombie, dict, clip, spot.x, spot.y, spot.z, 0.0, 0.0, heading, 8.0, -4.0, -1, 1792, 0.0, 2, 0)
        Wait(100)
        SetEntityVisible(zombie, true, false)
        local length = math.min(6000, math.floor(GetAnimDuration(dict, clip) * 1000))
        RemoveAnimDict(dict)
        Wait(math.max(1500, length - 250))
    else
        FreezeEntityPosition(zombie, true)
        SetEntityCollision(zombie, false, false)
        SetEntityVisible(zombie, true, false)
        FX.anim(zombie, 'special_ped@zombie@base', 'base', 1)
        for i = 0, 60 do
            SetEntityCoordsNoOffset(zombie, spot.x, spot.y, spot.z - 1.0 + i / 60 * 2.0, false, false, false)
            Wait(25)
        end
    end
    if not DoesEntityExist(zombie) then return end

    ClearPedTasks(zombie)
    FreezeEntityPosition(zombie, false)
    SetEntityCollision(zombie, true, true)
    local now = GetEntityCoords(zombie)
    local ground = FX.ground(now.x, now.y, spot.z)
    if math.abs(now.z - 1.0 - ground) > 0.8 then SetEntityCoordsNoOffset(zombie, now.x, now.y, ground + 1.0, false, false, false) end
end

---True while the player holds a crucifix up at this spot. Once afraid, they stay afraid from further off.
local function warded(it, afraid)
    if not State.cross then return false end
    local me, forward = GetEntityCoords(cache.ped), GetEntityForwardVector(cache.ped)
    local dx, dy = it.x - me.x, it.y - me.y
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance > (afraid and 22.0 or 13.0) then return false end
    local held = distance < 1.5 or (dx * forward.x + dy * forward.y) / distance > 0.4
    if held then State.warding = GetGameTimer() end
    return held
end

local function runZombie(spot, over)
    local models = FX.models(assets.peds.zombies)
    local runner = math.random() * 100 < settings().zombieRunners
    local heading = headingTo(spot, GetEntityCoords(cache.ped))
    local zombie = #models > 0 and FX.ped(models[math.random(#models)], spot.x, spot.y, spot.z - 1.0, heading)
    if not zombie then return end

    SetEntityVisible(zombie, false, false)
    SetEntityMaxHealth(zombie, 100 + settings().zombieHealth)
    SetEntityHealth(zombie, 100 + settings().zombieHealth)
    SetPedSuffersCriticalHits(zombie, true)
    SetPedConfigFlag(zombie, 281, true) -- no writhing on the floor
    SetPedCanRagdollFromPlayerImpact(zombie, false)
    DisablePedPainAudio(zombie, true)
    StopPedSpeaking(zombie, true)
    SetPedDiesInWater(zombie, true)
    if pcall(lib.requestAnimSet, runner and 'move_m@injured' or 'move_m@drunk@verydrunk', 3000) then
        SetPedMovementClipset(zombie, runner and 'move_m@injured' or 'move_m@drunk@verydrunk', 0.0)
    end

    climbOut(zombie, spot, heading, runner)

    local speed = runner and 3.0 or 1.0
    local nextGroan, nextHit, nextPath = 0, 0, 0
    local voice = 0.82 + math.random() * 0.3
    local afraid, fear, limit, banished = false, 0, math.random(1500, 2700), false

    while DoesEntityExist(zombie) and not IsPedDeadOrDying(zombie, true) and not over() do
        local now, me, it = GetGameTimer(), GetEntityCoords(cache.ped), GetEntityCoords(zombie)
        local distance = #(me - it)

        if now > nextGroan then
            nextGroan = now + math.random(2600, 6500)
            FX.sound(distance < 5.0 and 'snarl' or 'groan_' .. math.random(3), { rate = voice, range = 32.0, volume = 1.0, coords = function()
                return DoesEntityExist(zombie) and GetEntityCoords(zombie) or nil
            end })
        end

        if warded(it, afraid) then
            fear = fear + 120
            if fear >= limit then
                banished = true
                break
            end
            if not afraid then
                afraid = true
                FX.sound('snarl', { coords = it, rate = voice * 1.25, range = 32.0, volume = 1.0 })
                TaskSmartFleePed(zombie, cache.ped, 60.0, -1, false, false)
                SetPedKeepTask(zombie, true)
            end
        elseif afraid then
            afraid, nextPath = false, 0 -- the crucifix came down, so it turns round again
        elseif distance < 1.55 and now > nextHit and not IsPedRagdoll(zombie) then
            nextHit = now + math.random(1300, 2100)
            nextPath = now + 950
            TaskTurnPedToFaceEntity(zombie, cache.ped, 300)
            Wait(150)
            FX.anim(zombie, 'melee@unarmed@streamed_core', math.random() < 0.5 and 'heavy_punch_a' or 'short_0_punch', 0, 900, 8.0)
            Wait(330)
            if DoesEntityExist(zombie) and not IsPedDeadOrDying(zombie, true) and #(GetEntityCoords(cache.ped) - GetEntityCoords(zombie)) < 1.9 and not cache.vehicle then
                hurt(settings().zombieDamage)
                FX.sound('snarl', { rate = voice, volume = 0.9 })
                FX.flash('hurt', 0.7)
                FX.shake('SMALL_EXPLOSION_SHAKE', 0.12)
                FX.rumble(180, 180)
                if math.random() < 0.18 and not imagined and not IsPedRagdoll(cache.ped) then SetPedToRagdoll(cache.ped, 900, 1200, 0, false, false, false) end
            end
        elseif now > nextPath and not IsPedRagdoll(zombie) then
            nextPath = now + 1200
            TaskGoToEntity(zombie, cache.ped, -1, 0.8, speed, 1073741824, 0)
            SetPedKeepTask(zombie, true)
        end
        Wait(120)
    end

    if not DoesEntityExist(zombie) then return end
    local killed = IsPedDeadOrDying(zombie, true)
    if killed then Wait(3500) end
    if banished then
        SetResourceKvpInt('crossUsed', 1) -- no more hints needed
        if not imagined then TriggerServerEvent('cr_graverobbing:server:banished') end -- what is not there cannot wear silver down
    end
    -- crumbles away
    local at = GetEntityCoords(zombie)
    FX.smoke(at, 0.8)
    if banished then
        FX.sound('banish', { coords = at, range = 35.0, volume = 0.9 })
        FX.burst('scr_rcbarry1', 'scr_alien_disintegrate', at.x, at.y, at.z, 0.8)
    end
    for alpha = 250, 0, -25 do
        SetEntityAlpha(zombie, alpha, false)
        Wait(40)
    end
    FX.delete(zombie)
    return killed
end

function major.zombies(ctx)
    State.threat, State.risen = true, true
    local origin = graveSpot(ctx)
    local amount = math.max(1, math.min(8, ctx.amount or settings().zombieMin))
    local stopAt, left, cancelled = GetGameTimer() + 180000, amount, false

    FX.lightning()
    FX.sound('groan_3', { volume = 1.0, rate = 0.8 })
    FX.shake('SMALL_EXPLOSION_SHAKE', 0.18)
    FX.music(true)
    FX.subtitle(locale('zombies'), 4500)
    CreateThread(function()
        Wait(900)
        FX.say('GENERIC_FRIGHTENED_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED', true)
    end)

    local function over()
        return cancelled or soothed or dead() or GetGameTimer() > stopAt or #(GetEntityCoords(cache.ped) - origin) > 85.0
    end

    CreateThread(function()
        Wait(7000)
        if left < 1 or over() or State.cross or GetResourceKvpInt('crossUsed') == 1 then return end
        local carrying = (exports.ox_inventory:GetItemCount('silver_crucifix') or 0) > 0
        FX.subtitle(locale(carrying and 'hint_cross_carried' or 'hint_cross_none'), 6000)
    end)

    for i = 1, amount do
        CreateThread(function()
            Wait((i - 1) * math.random(500, 1400))
            local spot = not over() and spotAround(origin, 5.0, 12.0)
            if spot then runZombie(spot, over) end
            left = left - 1
        end)
    end

    CreateThread(function()
        while left > 0 do
            if dead() then cancelled = true end
            Wait(250)
        end
        FX.music(false)
        State.threat, State.risen = false, false
        if not dead() then FX.say(math.random() < 0.5 and 'GENERIC_CURSE_HIGH' or 'GENERIC_CURSE_MED', nil, true) end
    end)
end

--------------------------------------------------------------------------------
-- Ghost hunt
--------------------------------------------------------------------------------

---True while the player holds a flashlight beam on a point.
local function litByPlayer(point)
    if not IsFlashLightOn(cache.ped) then return false end
    local from = GetFinalRenderedCamCoord()
    local rot = GetFinalRenderedCamRot(2)
    local pitch, yaw = math.rad(rot.x), math.rad(rot.z)
    local aim = vec3(-math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), math.sin(pitch))
    local offset = point - from
    local distance = #offset
    if distance > 22.0 or distance < 0.1 then return false end
    return (offset.x * aim.x + offset.y * aim.y + offset.z * aim.z) / distance > 0.97
end

function major.ghost(ctx)
    State.threat = true
    local origin = graveSpot(ctx)

    CreateThread(function()
        local ghost = createGhost(origin, headingTo(origin, GetEntityCoords(cache.ped)))
        if not ghost then
            State.threat = false
            return minor.whisper()
        end

        local pos = origin
        local stopAt = GetGameTimer() + settings().ghostSeconds * 1000
        local burn, nextTouch, nextFlash, last = 0.0, 0, 0, GetGameTimer()
        local wail = FX.sound('wail', { loop = true, range = 48.0, volume = 1.1, coords = function() return pos + vec3(0.0, 0.0, 1.0) end })

        FX.lightning()
        FX.sound('stinger_2', { volume = 0.45 * intensity() })
        FX.music(true)
        FX.subtitle(locale('ghost'), 4500)
        FX.say('GENERIC_FRIGHTENED_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED', true)

        -- rises from the coffin first, giving the player a head start
        for i = 0, 45 do
            SetEntityCoordsNoOffset(ghost.entity, pos.x, pos.y, pos.z - 0.9 + i / 45 * (0.9 + ghost.lift), false, false, false)
            Wait(35)
        end
        last = GetGameTimer()

        local banished = false
        while not dead() and not soothed and GetGameTimer() < stopAt do
            Wait(0)
            local now = GetGameTimer()
            local dt = math.min(0.1, (now - last) / 1000)
            last = now

            local me = GetEntityCoords(cache.ped)
            local offset = vec3(me.x - pos.x, me.y - pos.y, 0.0)
            local distance = #offset
            if #(me - origin) > 90.0 then break end

            local lit = litByPlayer(pos + vec3(0.0, 0.0, 1.0))
            burn = math.max(0.0, burn + (lit and dt or -dt * 0.4))
            if burn >= 2.6 then banished = true break end

            local speed = settings().ghostSpeed * (lit and 0.15 or 1.0) * (cache.vehicle and 1.6 or 1.0)
            if distance > 0.6 then
                local move = math.min(distance, speed * dt)
                pos = pos + offset / distance * move
                -- glides with the ground but never pops
                local ground, found = FX.findGround(pos.x, pos.y, me.z)
                if found then pos = vec3(pos.x, pos.y, pos.z + (ground - pos.z) * math.min(1.0, dt * 6.0)) end
            end

            local sway = math.sin(now / 420) * 0.12
            local jitter = lit and (math.random() - 0.5) * 0.16 or 0.0
            SetEntityCoordsNoOffset(ghost.entity, pos.x + jitter, pos.y + jitter, pos.z + ghost.lift + sway, false, false, false)
            SetEntityHeading(ghost.entity, headingTo(pos, me))
            DrawLightWithRange(pos.x, pos.y, pos.z + 1.2, 140, 190, 255, 6.0, lit and 5.0 * math.random() or 1.6)

            if lit and now > nextFlash then
                nextFlash = now + 500
                FX.burst('scr_rcbarry1', 'scr_alien_disintegrate', pos.x, pos.y, pos.z + 1.0, 0.35)
            end

            FX.help(locale(IsFlashLightOn(cache.ped) and 'ghost_help_light' or 'ghost_help'))
            FX.bars({ { label = locale('bar_ghost'), value = 1.0 - burn / 2.6, color = { 93, 182, 229 } } })

            if distance < 1.3 and now > nextTouch and math.abs(me.z - pos.z) < 3.0 then
                nextTouch = now + 4000
                FX.sound('stinger_1', { volume = 0.7 * intensity() })
                FX.flash('cold', 0.9)
                FX.rumble(400, 200)
                AnimpostfxPlay('DeathFailMPIn', 900, false)
                hurt(settings().ghostDamage)
                if not cache.vehicle and not imagined then SetPedToRagdoll(cache.ped, 1200, 1600, 0, false, false, false) end
                -- passes straight through and comes round again
                local away = spotAround(me, 14.0, 18.0, true)
                if away then
                    FX.smoke(pos + vec3(0.0, 0.0, 1.0), 0.5)
                    pos = away
                end
                CreateThread(function()
                    Wait(1300)
                    AnimpostfxStop('DeathFailMPIn')
                end)
            end
        end

        FX.stopSound(wail, 900)
        if banished then
            FX.sound('banish', { volume = 1.0 })
            FX.lightning()
            FX.burst('scr_rcbarry1', 'scr_alien_disintegrate', pos.x, pos.y, pos.z + 1.0, 1.0)
            FX.subtitle(locale('ghost_gone'), 3500)
        end
        removeGhost(ghost, banished)
        FX.music(false)
        Wait(500)
        State.threat = false
        FX.say('GENERIC_CURSE_HIGH', nil, true)
    end)
end

--------------------------------------------------------------------------------
-- Pulled under
--------------------------------------------------------------------------------

---Something grabs the player. They come round a few metres away, on their back.
function major.blackout(ctx)
    local ped = cache.ped
    local center = graveSpot(ctx)

    FX.hush(true)
    FX.sound('dirt', { volume = 1.0 })
    FX.sound('snarl', { volume = 1.0, rate = 0.7 })
    FX.say('GENERIC_SHOCKED_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED', true)
    FX.shake('LARGE_EXPLOSION_SHAKE', 0.2)
    SetPedToRagdoll(ped, 2500, 2500, 0, false, false, false)
    Wait(550)
    DoScreenFadeOut(250)
    Wait(300)

    -- buried: only sound
    local heart = FX.sound('heartbeat_loop', { loop = true, volume = 1.2, rate = 1.5 })
    for i = 1, 4 do
        FX.sound('dig_' .. (i % 2 + 1), { volume = 0.9 - i * 0.12, rate = 0.7 })
        Wait(280)
        FX.sound('dirt', { volume = 0.95 - i * 0.15, rate = 0.65 })
        Wait(650)
    end
    FX.sound('whisper_2', { volume = 0.9 })
    Wait(1700)
    FX.sound('breath', { volume = 1.2, rate = 1.3 })
    Wait(600)

    if not dead() then
        local spot = spotAround(center, 3.5, 5.0)
        ClearPedTasksImmediately(ped)
        if spot then SetEntityCoordsNoOffset(ped, spot.x, spot.y, spot.z + 1.0, false, false, false) end
        FX.anim(ped, 'dead', 'dead_d', 1, -1, 1000.0)
    end

    FX.stopSound(heart, 2500)
    FX.lightning()
    DoScreenFadeIn(1800)
    FX.flash('cold', 0.6)
    Wait(2600)
    if not dead() then
        FX.anim(ped, 'get_up@standard', 'back', 0, -1, 2.0)
        Wait(500)
        FX.subtitle(locale('blackout'), 4000)
        Wait(2200)
        FX.say('GENERIC_CURSE_MED', nil, true)
        ClearPedTasks(ped)
    end
    FX.hush(false)
end

--------------------------------------------------------------------------------
-- The Vinewood Zombie
--------------------------------------------------------------------------------

-- His real recordings. The clip names are the game's, the words are what he says in them.
local SESSIONS = {
    { -- "I hate myself at a level you cannot even possibly come close to understanding."
        act = 1, clip = 'iamundead', parts = 9,
        lines = { 'PBZB_AAAA1', 'PBZB_AAAA3', 'PBZB_AAAA6', 'PBZB_AAAA4', 'PBZB_AAAB1', 'PBZB_AAAB2' },
    },
    { -- his mother rings: "Of course it's a job, I get paid, don't I?"
        act = 4, clip = 'iamtheundead', parts = 14, phone = true,
        lines = { 'PBZB_ADAA1', 'PBZB_ADAE', 'PBZB_ADAA2', 'PBZB_ADAA3', 'PBZB_ADAF', 'PBZB_ADAG', 'PBZB_ADAA4', 'PBZB_ADAB',
            'PBZB_ADAC1', 'PBZB_ADAC2', 'PBZB_ADAH', 'PBZB_ADAD', 'PBZB_ADAI' },
    },
    { -- the philosophy degree: "...because I didn't go to law school."
        act = 5, clip = 'brainsitsbrains', parts = 8,
        lines = { 'PBZB_AEAA1', 'PBZB_AEAA2', 'PBZB_AEAB', 'PBZB_AEAC1', 'PBZB_AEAD', 'PBZB_AEAE' },
    },
    { -- "I serve no purpose. I eat brains and I have none."
        act = 3, clip = 'careful', parts = 7,
        lines = { 'PBZB_ACAA1', 'PBZB_ACAA2', 'PBZB_ACAB1', 'PBZB_AHAC1', 'PBZB_AHAC2' },
    },
    { -- "I'm riddled with self doubt and I still think I'm better than everyone!"
        act = 8, clip = 'whosayscosplayisa', parts = 7,
        lines = { 'PBZB_ANAI', 'PBZB_ANAN', 'PBZB_ANAJ' },
    },
}

local REPLIES = {
    refuse = {
        { 'GENERIC_INSULT_MED', 'GENERIC_INSULT_HIGH' },
        { 'GENERIC_INTERRUPT_HIGH', 'GENERIC_INSULT_HIGH' },
        { 'PBZB_ARAH', 'GENERIC_INSULT_HIGH' }, -- "Pfft. Okay."
    },
    broke = { { 'PBZB_AHAB2', 'GENERIC_INSULT_MED' } }, -- "I won't give it to charity. I am a charity."
    sorry = { -- no insults for good manners
        { 'PBZB_ARAH' }, -- "Pfft. Okay."
        { 'PBZB_AHAB2' }, -- "I won't give it to charity. I am a charity."
        { 'PBZB_AHAC1', 'PBZB_AHAC2' }, -- "I am a very sad and lonely man named... Graham."
    },
    ignore = {
        { 'GENERIC_WHATEVER', 'GENERIC_INSULT_MED' },
        { 'GENERIC_INTERRUPT_ANNOYED', 'GENERIC_INSULT_MED' },
    },
}

local KEY_PAY, KEY_REFUSE = 38, 47 -- INPUT_PICKUP, INPUT_DETONATE
local PRICE = 20 -- what server/wallet.lua charges

---Waits for the player to answer his offer.
---Without the money he can't offer it, only say sorry. The server checks the cash again when he pays.
---@param hit fun(): boolean the player attacked him
---@return 'pay'|'sorry'|'refuse'|'ignore' choice, boolean broke
local function answer(actor, hit)
    local broke = false
    local stop = GetGameTimer() + 20000
    while GetGameTimer() < stop do
        Wait(0)
        if hit() or State.threat or dead() or not DoesEntityExist(actor) then break end
        if #(GetEntityCoords(cache.ped) - GetEntityCoords(actor)) > 9.0 then break end
        local money = QBX.PlayerData.money
        broke = money ~= nil and (money.cash or 0) < PRICE
        FX.help(locale(broke and 'actor_help_broke' or 'actor_help'))
        if IsControlJustPressed(0, KEY_PAY) then return broke and 'sorry' or 'pay', broke end
        if IsControlJustPressed(0, KEY_REFUSE) then return 'refuse', broke end
    end
    return 'ignore', broke
end

local EARSHOT = 20.0

---@return fun(): boolean true once there is nobody left to talk to
local function lostAudience(actor, hit)
    return function()
        return hit() or State.threat or dead() or not DoesEntityExist(actor)
            or #(GetEntityCoords(cache.ped) - GetEntityCoords(actor)) > EARSHOT
    end
end

---One of his recordings, heard by everyone nearby.
local function voiced(actor, line, stop)
    if stop and stop() then return end
    Show.tell('line', line)
    FX.recorded(actor, 'ZOMBIE', line, stop)
end

local function speak(actor, lines, stop)
    for i = 1, #lines do
        if stop() then return end
        voiced(actor, lines[i], stop)
    end
end

---The gestures recorded for a monologue, one after the other, until `done()`.
local function perform(actor, session, done)
    local phone
    for i = 0, session.parts - 1 do
        if done() then break end
        local dict = ('special_ped@zombie@monologue_%d@monologue_%d%s'):format(session.act, session.act, string.char(97 + i))
        local clip = ('%s_%d'):format(session.clip, i)
        if FX.anim(actor, dict, clip, 0) then
            local start, length = GetGameTimer(), GetAnimDuration(dict, clip) * 1000
            while GetGameTimer() - start < length and not done() do
                local at = (GetGameTimer() - start) / length
                -- he takes the call and hangs up at the same moments as on the boulevard
                if session.phone and not phone and i == 3 and at >= 0.773 then
                    phone = FX.object(`prop_npc_phone`, GetEntityCoords(actor))
                    if phone then
                        AttachEntityToEntity(phone, actor, GetPedBoneIndex(actor, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
                    end
                elseif phone and i == 12 and at >= 0.116 then
                    FX.delete(phone)
                    phone = nil
                end
                Wait(0)
            end
        end
    end
    FX.delete(phone)
end

---Twenty dollars of therapy: he only ever talks about himself.
local function therapy(actor, hit)
    local lost, over = lostAudience(actor, hit), false
    voiced(actor, 'PBZB_AQAF', lost) -- "Thank you."
    local pick = math.random(#SESSIONS)
    local session = SESSIONS[pick]
    Show.tell('act', pick)
    CreateThread(function()
        perform(actor, session, function() return over or lost() end)
    end)
    speak(actor, session.lines, lost)
    over = true
    local stop = GetGameTimer() + 1500 -- let the last words sink in, also for whoever is listening in
    while GetGameTimer() < stop and not lost() do Wait(0) end
    Show.tell('quiet')
    FX.quiet(actor)
end

local function emerge(actor, spot, heading)
    SetEntityVisible(actor, false, false)
    FX.sound('groan_1', { coords = spot, range = 25.0 })
    climbOut(actor, spot, heading, false)
end

---Off he goes, and a puff of smoke once he is out of sight.
local function runOff(actor, from, scared)
    ClearPedTasks(actor)
    TaskSmartFleePed(actor, from, 150.0, -1, false, false)
    if scared then CreateThread(function() FX.recorded(actor, 'ZOMBIE', 'GENERIC_FRIGHTENED_HIGH') end) end
    Wait(9000)
    if DoesEntityExist(actor) then FX.smoke(GetEntityCoords(actor), 0.6) end
end

---Everyone braces for an attack. It is an actor, and he has a side business.
---@param hit fun(): boolean the player attacked him, so he wants nothing more to do with them
local function meetActor(actor, spot, heading, hit)
    Show.protect(actor)
    Show.begin('zombie', spot, heading)
    FX.hush(true)
    FX.music(true)
    emerge(actor, spot, heading)
    TaskTurnPedToFaceEntity(actor, cache.ped, 1200)
    Wait(1300)
    FX.music(false)

    voiced(actor, 'GENERIC_HI', hit)
    FX.say('GENERIC_SHOCKED_HIGH', nil, true)
    Wait(1500)

    local answered = false
    CreateThread(function() voiced(actor, 'GENERIC_HOWS_IT_GOING', function() return answered or hit() end) end)
    local choice, broke = answer(actor, hit)
    answered = true
    Wait(100) -- lets the offer stop before the reply starts
    if hit() then return end
    if choice == 'pay' then
        local reply = lib.callback.await('cr_graverobbing:therapy', false)
        if reply and reply.tip then
            if DoesEntityExist(actor) then therapy(actor, hit) end
            return Insight.reveal(reply.tip) -- paid for, so it arrives even if they walked off
        end
        if not reply or reply.error ~= 'broke' then return end
        choice, broke = 'broke', true
    elseif choice == 'sorry' then
        FX.say('APOLOGY_NO_TROUBLE', nil, true)
        Wait(1800)
    end

    if DoesEntityExist(actor) then
        TaskTurnPedToFaceEntity(actor, cache.ped, 800)
        local replies = REPLIES[choice]
        speak(actor, replies[math.random(#replies)], function() return hit() or not DoesEntityExist(actor) end)
        Wait(500)
    end
    if hit() or State.threat or dead() then return end
    if choice == 'sorry' then return FX.subtitle(locale('sorry_hint'), 8000) end
    FX.sound('whisper_2', { volume = 0.6 })
    FX.subtitle(locale(broke and 'regret_broke' or 'regret_' .. math.random(3)), 8000)
end

function major.actor(ctx)
    local origin = graveSpot(ctx)
    local spot = spotAround(origin, 2.5, 3.5) or origin
    local heading = headingTo(spot, GetEntityCoords(cache.ped))
    local actor = FX.ped(FX.model(assets.peds.actor), spot.x, spot.y, spot.z - 1.0, heading)
    if not actor then return minor.knock(ctx) end

    State.talking = true
    CreateThread(function()
        local struck, over = false, false
        CreateThread(function()
            while not over and not struck and DoesEntityExist(actor) do
                struck = Show.struck(actor)
                Wait(0)
            end
        end)
        local ok, err = pcall(meetActor, actor, spot, heading, function() return struck end)
        over = true
        State.talking = false -- whatever happened, the player gets their keys back
        FX.hush(false)
        if not ok then
            lib.print.error(('the Vinewood Zombie failed: %s'):format(err))
            FX.music(false)
        end
        Show.finish(struck)
        if struck then FX.subtitle(locale('actor_hit'), 7000) end
        if DoesEntityExist(actor) then runOff(actor, cache.ped, struck) end
        FX.delete(actor)
    end)
    Wait(6000)
end

local LIMBS = { 18905, 57005, 14201, 52301 } -- hands and feet
local shocked = false

---For whoever attacks him while he is with somebody else: his face, then ten seconds on the floor.
---One flash at the start and none after it, because real seizures can be set off by flashing lights.
local function shock(actor)
    if shocked or dead() then return end
    shocked = true
    local claimed = not State.busy
    State.busy = true
    local ok, err = pcall(function()
        if cache.vehicle then
            TaskLeaveVehicle(cache.ped, cache.vehicle, 4160)
            Wait(900)
        end
        if not State.threat and not State.talking then
            Scares.play('jumpscare', { quick = true, model = GetEntityModel(actor), at = GetEntityCoords(actor) })
        end
        FX.subtitle(locale('seizure'), 10000)
        local heart = FX.sound('heartbeat_loop', { loop = true, volume = 0.8, rate = 1.7 })
        local stop, spark = GetGameTimer() + 10000, 0
        while GetGameTimer() < stop and not dead() do
            local ped, now = cache.ped, GetGameTimer()
            if not IsPedRagdoll(ped) then SetPedToRagdoll(ped, 2500, 2500, 0, false, false, false) end
            ApplyForceToEntity(ped, 1, math.random() * 3.0 - 1.5, math.random() * 3.0 - 1.5, math.random() * 1.2, 0.0, 0.0, 0.0,
                GetPedBoneIndex(ped, LIMBS[math.random(#LIMBS)]), false, true, true, false, true)
            if now > spark then
                spark = now + 900
                FX.burstOn('core', 'ent_dst_elec_fire_sp', ped, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7)
                FX.shake('SMALL_EXPLOSION_SHAKE', 0.06)
                FX.rumble(500, 200)
            end
            Wait(120)
        end
        FX.stopSound(heart, 800)
    end)
    if claimed then State.busy = false end
    if not ok then lib.print.error(('the shock failed: %s'):format(err)) end
    Wait(1500) -- long enough to get up and think about it
    shocked = false
end

Show.kinds.zombie = {
    models = assets.peds.actor,
    voice = 'ZOMBIE',
    enter = emerge,
    act = function(ped, index, done)
        if SESSIONS[index] then perform(ped, SESSIONS[index], done) end
    end,
    leave = runOff,
    struck = function(ped) CreateThread(function() shock(ped) end) end,
}

--------------------------------------------------------------------------------
-- Taken home
--------------------------------------------------------------------------------

local haunting, haunt = 0, 0

---Someone is in the car. They are gone before the player can do anything about it.
local function passenger()
    local vehicle = cache.vehicle
    if not vehicle or cache.seat ~= -1 or not IsVehicleSeatFree(vehicle, 0) then return false end
    if GetVehicleModelNumberOfSeats(GetEntityModel(vehicle)) < 2 or GetVehicleClass(vehicle) == 8 then return false end

    local models = FX.models(assets.peds.zombies)
    if #models == 0 then return false end
    local at = GetEntityCoords(vehicle)
    local rider = FX.ped(models[math.random(#models)], at.x, at.y, at.z - 8.0, 0.0)
    if not rider then return false end

    SetEntityInvincible(rider, true)
    SetEntityCollision(rider, false, false)
    SetPedIntoVehicle(rider, vehicle, 0)
    TaskLookAtEntity(rider, cache.ped, -1, 2048, 3)
    FX.sound('breath', { pan = 0.8, volume = 1.0 })

    local stop = GetGameTimer() + 4200
    while GetGameTimer() < stop and cache.vehicle == vehicle do Wait(50) end

    FX.sound('stinger_1', { volume = 0.9 * intensity() })
    FX.flash('scare', 0.6 * intensity())
    FX.say('GENERIC_FRIGHTENED_HIGH', 'SPEECH_PARAMS_FORCE_SHOUTED', true)
    Wait(350)
    FX.delete(rider)
    return true
end

function Scares.haunt(minutes)
    local running = haunting > GetGameTimer()
    haunting = GetGameTimer() + minutes * 60000
    FX.subtitle(locale('haunted'), 5000)
    if running then return end
    haunt = haunt + 1
    local id = haunt

    CreateThread(function()
        local rode = false
        Wait(20000)
        while haunt == id and GetGameTimer() < haunting and not dead() do
            if not State.threat and not State.busy and not State.talking and not IsPauseMenuActive() then
                if cache.vehicle and not rode and GetEntitySpeed(cache.vehicle) > 11.0 then
                    rode = passenger()
                elseif not cache.vehicle and GetInteriorFromEntity(cache.ped) == 0 then
                    local pick = math.random()
                    if pick < 0.35 then minor.apparition()
                    elseif pick < 0.7 then minor.steps()
                    else minor.whisper() end
                else
                    minor.whisper()
                end
            end
            Wait(math.random(35000, 80000))
        end
        if haunt == id then haunting = 0 end
    end)
end

---Whatever followed the player home lets go of them, and so does anything they are imagining.
function Scares.release()
    haunting, haunt = 0, haunt + 1
    Scares.soothe()
end

---Something that is not there. Picks what suits where the player is.
function Scares.hallucinate()
    if cache.vehicle then
        if GetEntitySpeed(cache.vehicle) > 4.0 and math.random() < 0.6 then
            imagined, soothed = true, false
            if passenger() then return end
        end
        return Scares.play('whisper', { imagined = true })
    end

    local outside = GetInteriorFromEntity(cache.ped) == 0
    if outside and math.random() * 100 < State.config.mind.chaseChance then
        return Scares.play(math.random() < 0.5 and 'zombies' or 'ghost', { imagined = true, amount = math.random(1, 2) })
    end
    local list = outside and { 'double', 'double', 'mourners', 'mourners', 'apparition', 'warp', 'steps', 'whisper' } or { 'warp', 'steps', 'whisper' }
    Scares.play(list[math.random(#list)], { imagined = true })
end

---Ends whatever the player is imagining right now.
function Scares.soothe()
    if imagined then soothed = true end
end

---Foul air from the coffin: blurred sight and a little damage.
function Scares.choke()
    imagined = false
    FX.sound('breath', { volume = 1.0, rate = 1.2 })
    FX.warp(6000)
    FX.flash('hurt', 0.4)
    hurt(12)
    FX.say('GENERIC_CURSE_HIGH', nil, true)
end

---The body takes hold of the player: it is suddenly in their face, and it hurts.
function Scares.grab(ctx)
    if settings().enabled then Scares.play('jumpscare', ctx) end
    hurt(math.max(10, settings().zombieDamage * 2))
    FX.flash('hurt', 0.9)
    FX.rumble(500, 220)
end

function Scares.hauntedPassenger()
    if not passenger() then exports.qbx_core:Notify(locale('need_car'), 'error') end
end

--------------------------------------------------------------------------------

---@param name string
---@param ctx { scene?: string, amount?: number, imagined?: boolean, at?: vector3, model?: number|string|table, body?: number }
function Scares.play(name, ctx)
    local scare = minor[name] or major[name]
    if not scare then return end
    imagined, soothed = ctx ~= nil and ctx.imagined == true, false
    local ok, err = pcall(scare, ctx or {})
    if not ok then
        -- a missing asset must never leave the player stuck behind a scripted camera
        lib.print.error(('scare "%s" failed: %s'):format(name, err))
        RenderScriptCams(false, false, 0, true, false)
        if ctx and ctx.body and DoesEntityExist(ctx.body) then SetEntityVisible(ctx.body, true, false) end
        if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
        FX.music(false)
        State.threat, State.risen = false, false
    end
end

function Scares.isMajor(name) return major[name] ~= nil end

return Scares
