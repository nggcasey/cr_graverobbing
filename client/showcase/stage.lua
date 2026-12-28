--[[
    The film set: night and weather, the robber, his shovel, the cameras, the lights and the grave.

    The grave is drawn by client/scene.lua, from the same event the server sends for a real one. Everything is local,
    so other players see nothing but the admin disappearing for a few minutes.
]]
local config = require 'config.showcase'
local assets = require 'config.client'
local State = require 'client.state'
local Scene = require 'client.scene'
local Detect = require 'client.detect'
local Effects = require 'client.fx'
local Hole = require 'client.hole'

-- The usual effects, but these remember what the film set made, so that only that is cleared away afterwards.
local made = {}
local FX = setmetatable({}, { __index = Effects })
for _, name in ipairs({ 'object', 'ped' }) do
    FX[name] = function(...)
        local entity = Effects[name](...)
        if entity then made[entity] = true end
        return entity
    end
end
function FX.delete(entity)
    if entity then made[entity] = nil end
    Effects.delete(entity)
end

local Stage = { FX = FX, assets = assets, playing = false, lead = nil }

local SCENE = 'showcase' -- the grave's id in client/scene.lua
local SAVED = 'showcase_grave'

local grave ---@type table? { x, y, z, heading }
local forward, right, ground
local extras = {} ---@type number[] peds that fx.lua does not know about
local before ---@type table? how the player was before the shoot
local aborted = false

function Stage.ui(name, data)
    data = data or {}
    data.show = name
    SendNUIMessage(data)
end

--------------------------------------------------------------------------------
-- Time
--------------------------------------------------------------------------------

function Stage.abort() aborted = true end

---Waits, and ends the shoot if it was called off meanwhile.
function Stage.hold(ms, each)
    local stop = GetGameTimer() + ms
    repeat
        if aborted then error('called off', 0) end
        if each then each(1.0 - (stop - GetGameTimer()) / ms) end
        Wait(0)
    until GetGameTimer() >= stop
end

--------------------------------------------------------------------------------
-- Places. r and f are metres to the right of the grave and towards its headstone.
--------------------------------------------------------------------------------

local function useGrave(data)
    grave = { x = data.x + 0.0, y = data.y + 0.0, z = data.z + 0.0, heading = data.heading + 0.0 }
    local h = math.rad(data.heading)
    forward = vec3(-math.sin(h), math.cos(h), 0.0)
    right = vec3(forward.y, -forward.x, 0.0)
    ground = nil
end

---@param h? number height above the ground at the grave
function Stage.at(r, f, h)
    ground = ground or FX.land(grave.x, grave.y, grave.z)
    return vec3(grave.x, grave.y, ground + (h or 0.0)) + right * r + forward * f
end

local function hits(from, to, flags)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, flags, cache.ped, 4)
    local _, hit, point = GetShapeTestResult(handle)
    if hit == 1 or hit == true then return point end
end

---The closest open ground to a spot: not on a headstone, not inside a tree.
function Stage.open(r, f)
    local first
    for ring = 0, 4 do
        for step = 0, ring == 0 and 0 or 7 do
            local a = step / 8 * math.pi * 2
            local at = Stage.at(r + math.cos(a) * ring * 0.45, f + math.sin(a) * ring * 0.45)
            local z = FX.land(at.x, at.y, at.z + 1.0)
            local spot = vec3(at.x, at.y, z)
            first = first or spot
            local clear = math.abs(z - at.z) < 2.0
            for _, side in ipairs({ { 0.0, 0.0 }, { 0.3, 0.0 }, { -0.3, 0.0 }, { 0.0, 0.3 }, { 0.0, -0.3 } }) do
                local x, y = at.x + side[1], at.y + side[2]
                local top = clear and hits(vec3(x, y, z + 2.0), vec3(x, y, z - 1.0), 1 | 16 | 256)
                if not top or top.z - z > 0.25 then clear = false break end
            end
            if clear then return spot end
        end
    end
    return first
end

function Stage.heading(from, to) return GetHeadingFromVector_2d(to.x - from.x, to.y - from.y) end

function Stage.put(ped, spot, target)
    ClearPedTasksImmediately(ped)
    SetEntityCoordsNoOffset(ped, spot.x, spot.y, spot.z + 1.0, false, false, false)
    if target then SetEntityHeading(ped, Stage.heading(spot, target)) end
end

function Stage.chest(ped, up)
    return function() return GetEntityCoords(ped) + vec3(0.0, 0.0, up or 0.35) end
end

--------------------------------------------------------------------------------
-- Choosing the grave
--------------------------------------------------------------------------------

---Uses the headstone in front of the player, and remembers it.
---@return boolean
function Stage.choose()
    local stone = Detect.ahead()
    if not stone then return false end
    local spot = Detect.spot(stone)
    if not spot then return false end
    local dx, dy = spot.x - stone.x, spot.y - stone.y
    local length = math.max(0.01, math.sqrt(dx * dx + dy * dy))
    local here = GetEntityCoords(cache.ped)
    local data = { x = spot.x, y = spot.y, z = here.z, heading = math.deg(math.atan(dx / length, -dy / length)) % 360 }
    SetResourceKvp(SAVED, json.encode(data))
    useGrave(data)
    return true
end

function Stage.remembered()
    local saved = GetResourceKvpString(SAVED)
    local data = saved and json.decode(saved)
    if not data then return false end
    useGrave(data)
    return true
end

--------------------------------------------------------------------------------
-- The grave
--------------------------------------------------------------------------------

local dug

---@param data? table progress, peak, loose, opened, body. Leaves out what does not change. Nil fills the grave in
function Stage.grave(data)
    if not data then
        dug = nil
        return TriggerEvent('cr_graverobbing:client:scene', SCENE, nil)
    end
    local new = { id = SCENE, x = grave.x, y = grave.y, z = grave.z, heading = grave.heading, progress = 0.0, opened = false }
    for key, value in pairs(dug or {}) do new[key] = value end
    for key, value in pairs(data) do new[key] = value end
    if not data.loose then new.loose = nil end -- a clean scoop clears it
    new.peak = math.max(new.peak or 0.0, new.progress)
    dug = new
    TriggerEvent('cr_graverobbing:client:scene', SCENE, new)
end

---A body is hidden until it lies right, and models take a moment the first time.
local function untilLaid()
    local limit = GetGameTimer() + 3000
    repeat
        Stage.hold(50)
        local _, scene = Scene.coffin(SCENE)
    until scene and scene.laid or GetGameTimer() > limit
end

---Starts over, and waits until it is built. Only while the screen is black.
---@param reuse? boolean carry on with the grave that is there, as long as it is dug at most this far. A body may stay
function Stage.regrave(data, reuse)
    if reuse and dug then
        if not data then return end
        if (data.opened or false) == (dug.opened or false) and data.progress >= dug.progress then
            Stage.grave(data)
            return data.body and untilLaid() or Stage.hold(100)
        end
    end
    Stage.grave(nil)
    Stage.hold(100)
    if data then
        Stage.grave(data)
        Stage.hold(1500)
        if data.body then untilLaid() end
    end
end

--------------------------------------------------------------------------------
-- Cameras
--------------------------------------------------------------------------------

local cam, shot

---Keeps a camera out of the headstones and above the grass.
local function reachable(look, from)
    local point = hits(look, from, 1 | 16)
    if point then from = look + (point - look) * 0.86 end
    local floor = FX.land(from.x, from.y, math.max(from.z, look.z))
    if from.z < floor + 0.22 then from = vec3(from.x, from.y, floor + 0.22) end
    return from
end

local function resolve(what) return type(what) == 'function' and what() or what end

---Cuts to a new shot, which goes on by itself.
---@param new { from: vector3, to?: vector3, look: vector3|function, lookTo?: vector3, fov?: number, fovTo?: number, ms?: number, shake?: number, free?: boolean }
function Stage.shot(new)
    local look = resolve(new.look)
    if not new.free then
        new.from = reachable(look, new.from)
        new.to = new.to and reachable(new.lookTo or look, new.to)
    end
    new.fov, new.ms, new.at = new.fov or 42.0, new.ms or 1000, GetGameTimer()
    if not cam then
        cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', new.from.x, new.from.y, new.from.z, 0.0, 0.0, 0.0, new.fov, false, 2)
        SetCamActive(cam, true)
        RenderScriptCams(true, false, 0, true, false)
    end
    ShakeCam(cam, 'HAND_SHAKE', new.shake or 0.25)
    shot = new
end

function Stage.jolt(amount) if cam then ShakeCam(cam, 'SMALL_EXPLOSION_SHAKE', amount) end end

local function film()
    if not cam or not shot then return end
    local t = math.max(0.0, math.min(1.0, (GetGameTimer() - shot.at) / shot.ms))
    t = t * 0.5 + t * t * (3.0 - 2.0 * t) * 0.5 -- eases a little at both ends, but is already moving on the cut
    local at = shot.to and shot.from + (shot.to - shot.from) * t or shot.from
    local look = resolve(shot.look)
    if shot.lookTo then look = look + (shot.lookTo - look) * t end
    SetCamCoord(cam, at.x, at.y, at.z)
    PointCamAtCoord(cam, look.x, look.y, look.z)
    SetCamFov(cam, shot.fovTo and shot.fov + (shot.fovTo - shot.fov) * t or shot.fov)
end

--------------------------------------------------------------------------------
-- The robber
--------------------------------------------------------------------------------

local function dress(ped)
    local look = config.lead
    SetPedDefaultComponentVariation(ped)
    local face = look.face
    SetPedHeadBlendData(ped, face.mother, face.father, 0, face.mother, face.father, 0, face.looksLikeFather, face.skin, 0.0, false)
    local limit = GetGameTimer() + 3000
    while not HasPedHeadBlendFinished(ped) and GetGameTimer() < limit do Wait(0) end
    SetPedEyeColor(ped, look.eyes)
    SetPedComponentVariation(ped, 2, look.hair.style, 0, 0)
    SetPedHairColor(ped, look.hair.colour, look.hair.highlight)
    for id, overlay in pairs(look.overlays) do
        SetPedHeadOverlay(ped, id, overlay[1], overlay[2])
        if overlay[3] then SetPedHeadOverlayColor(ped, id, 1, overlay[3], overlay[3]) end
    end
    for id, piece in pairs(look.clothes) do SetPedComponentVariation(ped, id, piece[1], piece[2], 0) end
    if look.hat then SetPedPropIndex(ped, 0, look.hat[1], look.hat[2], true) else ClearPedProp(ped, 0) end
end

---@return number? ped
function Stage.cast(spot, heading)
    local ped = FX.ped(joaat(config.lead.model), spot.x, spot.y, spot.z, heading)
    if not ped then return end
    dress(ped)
    SetEntityInvincible(ped, true)
    SetPedCanRagdoll(ped, false)
    DisablePedPainAudio(ped, true)
    SetPedConfigFlag(ped, 32, false) -- PCF_CanFlyThruWindscreen, off like the rest of what could move him
    return ped
end

---A copy of the robber, for when he sees himself.
function Stage.double()
    local ped = ClonePed(Stage.lead, false, false, true)
    if not ped or ped == 0 then return end
    extras[#extras + 1] = ped
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityInvincible(ped, true)
    return ped
end

function Stage.say(line)
    PlayPedAmbientSpeechWithVoiceNative(Stage.lead, line, config.lead.voice, 'SPEECH_PARAMS_FORCE_NORMAL_CLEAR', false)
end

--------------------------------------------------------------------------------
-- His shovel. Held the way client/scene.lua holds it for players.
--------------------------------------------------------------------------------

local HAND, OTHER_HAND, BACK, TILT = 28422, 60309, 24818, 70.0
local shovel, dirt, grip

local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

local function attach(object, bone, offset, turn)
    DetachEntity(object, false, false)
    AttachEntityToEntity(object, Stage.lead, GetPedBoneIndex(Stage.lead, bone), offset.x, offset.y, offset.z, turn.x, turn.y, turn.z, true, true, false, true, 2, true)
end

---Lines the handle up with both fists, as they are in this frame.
local function swingGrip()
    local ped = Stage.lead
    local hand = GetPedBoneCoords(ped, HAND, 0.0, 0.0, 0.0)
    local along = hand - GetPedBoneCoords(ped, OTHER_HAND, 0.0, 0.0, 0.0)
    local gap = #along
    if gap < 0.04 or gap > 0.7 then return end
    local aim = vec3(
        dot(along, GetPedBoneCoords(ped, HAND, 1.0, 0.0, 0.0) - hand),
        dot(along, GetPedBoneCoords(ped, HAND, 0.0, 1.0, 0.0) - hand),
        dot(along, GetPedBoneCoords(ped, HAND, 0.0, 0.0, 1.0) - hand)
    ) / gap
    local _, top = GetModelDimensions(GetEntityModel(shovel))
    local roll = math.deg(math.asin(math.max(-1.0, math.min(1.0, -aim.x))))
    attach(shovel, HAND, aim * math.max(0.0, top.z - 0.35), vec3(math.deg(math.atan(aim.y, -aim.z)), roll, 0.0))
end

---@param how 'dig'|'swing'|'back'|nil nil puts it away
function Stage.shovel(how)
    grip = how
    if not how then
        FX.delete(shovel)
        FX.delete(dirt)
        shovel, dirt = nil, nil
        return
    end
    local at = GetEntityCoords(Stage.lead)
    shovel = shovel or FX.object(FX.model(assets.props.shovel), at.x, at.y, at.z - 5.0)
    dirt = dirt or FX.object(FX.model(assets.props.shovelDirt), at.x, at.y, at.z - 5.0)
    if not shovel then return end
    SetEntityCollision(shovel, false, false)
    if dirt then
        SetEntityCollision(dirt, false, false)
        SetEntityVisible(dirt, how == 'dig', false)
    end
    if how == 'dig' then
        attach(shovel, HAND, vec3(0.0, 0.0, 0.24), vec3(0.0, 0.0, 0.0))
        if dirt then attach(dirt, HAND, vec3(0.0, 0.0, 0.24), vec3(0.0, 0.0, 0.0)) end
    elseif how == 'back' then
        local min, max = GetModelDimensions(GetEntityModel(shovel))
        local tilt, cx, cz = math.rad(TILT), (min.x + max.x) / 2, (min.z + max.z) / 2
        attach(shovel, BACK, vec3(-0.05 - cz * math.sin(tilt) - cx * math.cos(tilt), -0.16 - max.y, cx * math.sin(tilt) - cz * math.cos(tilt)), vec3(0.0, TILT, 0.0))
    end
end

function Stage.throwDirt()
    if shovel then FX.burstOn('scr_reburials', 'scr_burial_dirt', shovel, 0.0, 0.0, -0.95, 0.0, 180.0, 0.0) end
end

---Height of the end of the blade.
function Stage.blade()
    if not shovel then return end
    local min = GetModelDimensions(GetEntityModel(shovel))
    return GetOffsetFromEntityInWorldCoords(shovel, 0.0, 0.0, min.z)
end

--------------------------------------------------------------------------------
-- What is drawn every frame
--------------------------------------------------------------------------------

Stage.lights = {} ---@type table<string, fun()> by name, so a scene can take one away again

---A soft light on somebody, so they do not vanish into the night.
function Stage.light(name, where, red, green, blue, range, strength)
    if not where then
        Stage.lights[name] = nil
        return
    end
    Stage.lights[name] = function()
        local at = resolve(where)
        DrawLightWithRange(at.x, at.y, at.z, red, green, blue, range, strength * config.extraLight)
    end
end

---The moon from behind him and a little from the front, whichever way he turns.
function Stage.moonlight()
    local function near(r, f, h) return function() return GetEntityCoords(Stage.lead) + right * r + forward * f + vec3(0.0, 0.0, h) end end
    Stage.light('moon', near(-1.8, 1.8, 2.4), 120, 150, 210, 6.5, 1.5)
    Stage.light('fill', near(1.6, -2.6, 1.9), 150, 165, 200, 7.0, 0.7)
end

local function everyFrame()
    HideHudAndRadarThisFrame()
    ThefeedHideThisFrame()
    DisableAllControlActions(0)
    SetPedDensityMultiplierThisFrame(0.0)
    SetScenarioPedDensityMultiplierThisFrame(0.0, 0.0)
    SetVehicleDensityMultiplierThisFrame(0.0)
    for _, player in ipairs(GetActivePlayers()) do
        local ped = GetPlayerPed(player)
        if ped ~= 0 then SetEntityLocallyInvisible(ped) end
    end
    if IsDisabledControlJustPressed(0, 73) then aborted = true end -- X
    if grip == 'swing' and shovel then swingGrip() end
    film()
    Hole.spare = Stage.lights.crucifix and 12 or 0 -- it is painted too, and all of that together has a limit
    for _, draw in pairs(Stage.lights) do draw() end
end

--------------------------------------------------------------------------------
-- Beginning and end
--------------------------------------------------------------------------------

local function night()
    LocalPlayer.state:set('playerWeather', config.weather, false)
    LocalPlayer.state:set('syncWeather', false, false) -- Renewed-Weathersync leaves this player alone
    SetWeatherTypeNowPersist(config.weather)
    CreateThread(function()
        while Stage.playing do
            NetworkOverrideClockTime(config.hour, config.minute, 0)
            Wait(500)
        end
    end)
end

local function morning()
    if GetResourceState('Renewed-Weathersync') == 'started' then
        LocalPlayer.state:set('syncWeather', true, false)
    else
        ClearOverrideWeather()
        ClearWeatherTypePersist()
        NetworkClearClockTimeOverride()
    end
end

---Moves the hidden player, because the game only loads what is around them, and the Vinewood Zombie looks at them.
function Stage.standIn(spot)
    SetEntityCoordsNoOffset(cache.ped, spot.x, spot.y, spot.z + 1.0, false, false, false)
end

function Stage.begin()
    local ped = cache.ped
    aborted = false
    before = { coords = GetEntityCoords(ped), heading = GetEntityHeading(ped), busy = LocalPlayer.state.invBusy, config = State.config }
    Stage.playing = true
    State.busy = true -- nothing else in this script starts while it films
    -- the film's own sound levels, over the settings of this server
    local immersion = setmetatable({ volume = config.volume, voices = false, subtitles = false, music = true, lightning = true }, { __index = before.config.immersion })
    before.filming = setmetatable({ immersion = immersion }, { __index = before.config })
    State.config = before.filming
    LocalPlayer.state:set('invBusy', true, false)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    night()

    SetEntityCoordsNoOffset(ped, grave.x, grave.y, grave.z, false, false, false)
    RequestCollisionAtCoord(grave.x, grave.y, grave.z)
    local limit = GetGameTimer() + 8000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < limit do Wait(50) end
    Wait(500)
    ground = FX.land(grave.x, grave.y, grave.z)

    Stage.lead = Stage.cast(Stage.open(1.6, -2.0), grave.heading)
    if not Stage.lead then error('the robber could not be created', 0) end
    CreateThread(function()
        while Stage.playing do
            local ok, err = pcall(everyFrame)
            if not ok then lib.print.error(err) end
            Wait(0)
        end
    end)
end

---Holds the picture that is on screen while the next scene is built behind it. Text on the page still moves.
function Stage.still(on)
    if on == Stage.held then return end
    Stage.held = on
    TogglePausedRenderphases(not on)
end

---Puts everything back. Safe to call twice, and does not wait, so it also works while the resource stops.
function Stage.finish()
    if not before then return end
    local was = before
    before, Stage.playing, Stage.lights, shot, grip = nil, false, {}, nil, nil
    Hole.spare = 0
    Stage.still(false)
    Stage.grave(nil)
    TriggerEvent('cr_graverobbing:client:show', -1, { kind = 'zombie', x = 0.0, y = 0.0, z = 0.0, heading = 0.0 }, 'leave', false)
    FX.dread(0)
    FX.music(false)
    for entity in pairs(made) do Effects.delete(entity) end
    made = {}
    for i = 1, #extras do if DoesEntityExist(extras[i]) then DeleteEntity(extras[i]) end end
    extras, shovel, dirt, Stage.lead = {}, nil, nil, nil
    RenderScriptCams(false, false, 0, true, false)
    if cam then DestroyCam(cam, false) end
    cam = nil
    NewLoadSceneStop()
    ClearFocus()
    morning()

    local ped = cache.ped
    SetEntityCoordsNoOffset(ped, was.coords.x, was.coords.y, was.coords.z, false, false, false)
    SetEntityHeading(ped, was.heading)
    SetEntityCollision(ped, true, true)
    SetEntityVisible(ped, true, false)
    SetEntityInvincible(ped, false)
    FreezeEntityPosition(ped, false)
    LocalPlayer.state:set('invBusy', was.busy or false, false)
    if State.config == was.filming then State.config = was.config end -- unless an admin saved new settings meanwhile
    State.busy = false
    Stage.ui('end')
end

return Stage
