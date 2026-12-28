-- Everything seen and heard: assets, sounds, particles, screen effects, on-screen meters and voice lines.
local assets = require 'config.client'
local State = require 'client.state'
local Lines = require 'client.lines'

local FX = {}

local owned = {}      ---@type table<number, boolean> local entities to delete if the resource stops
local modelCache = {} ---@type table<table, number|false>
local soundId = 0
local tracked = {}    ---@type table<number, { coords: vector3|function, range: number, volume: number }>

--------------------------------------------------------------------------------
-- Assets
--------------------------------------------------------------------------------

---First model from the list that exists in this game build, or nil.
function FX.model(list)
    if modelCache[list] == nil then
        modelCache[list] = false
        for i = 1, #list do
            local hash = joaat(list[i])
            if IsModelInCdimage(hash) and IsModelValid(hash) then
                modelCache[list] = hash
                break
            end
        end
    end
    return modelCache[list] or nil
end

---Every model from the list that exists in this game build.
function FX.models(list)
    local found = {}
    for i = 1, #list do
        local hash = joaat(list[i])
        if IsModelInCdimage(hash) and IsModelValid(hash) then found[#found + 1] = hash end
    end
    return found
end

function FX.dict(name)
    if not DoesAnimDictExist(name) then return false end
    return (pcall(lib.requestAnimDict, name, 5000))
end

---@return boolean played
function FX.anim(ped, dict, clip, flag, duration, blendIn, startAt, blendOut)
    if not FX.dict(dict) then return false end
    TaskPlayAnim(ped, dict, clip, blendIn or 4.0, blendOut or -4.0, duration or -1, flag or 0, startAt or 0.0, false, false, false)
    RemoveAnimDict(dict)
    return true
end

function FX.object(model, x, y, z)
    if not model or not pcall(lib.requestModel, model, 5000) then return end
    local object = CreateObjectNoOffset(model, x, y, z, false, false, false)
    SetModelAsNoLongerNeeded(model)
    if object == 0 then return end
    owned[object] = true
    return object
end

---A copy of the player that only exists on this client.
function FX.double()
    local double = ClonePed(cache.ped, false, false, true)
    if not double or double == 0 then return end
    owned[double] = true
    SetEntityAsMissionEntity(double, true, true)
    SetBlockingOfNonTemporaryEvents(double, true)
    RemoveAllPedWeapons(double, true)
    return double
end

---Creates a ped that only exists on this client. Nobody else can see, hear or hit it.
function FX.ped(model, x, y, z, heading)
    if not model or not pcall(lib.requestModel, model, 5000) then return end
    local ped = CreatePed(4, model, x, y, z, heading or 0.0, false, false)
    SetModelAsNoLongerNeeded(model)
    if ped == 0 then return end
    owned[ped] = true
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedDropsWeaponsWhenDead(ped, false)
    return ped
end

function FX.delete(entity)
    if not entity then return end
    owned[entity] = nil
    if DoesEntityExist(entity) then
        SetEntityAsMissionEntity(entity, true, true)
        DeleteEntity(entity)
    end
end

function FX.deleteAll()
    for entity in pairs(owned) do
        if DoesEntityExist(entity) then DeleteEntity(entity) end
    end
    owned = {}
end

---Ground height below a point, and whether any ground was found there.
---@return number height, boolean found
function FX.findGround(x, y, z)
    for _, lift in ipairs({ 1.5, 4.0, 10.0 }) do
        local found, height = GetGroundZFor_3dCoord(x, y, z + lift, false)
        if found then return height, true end
    end
    return z, false
end

---Ground height only. Returns exactly one value, so it is safe as the last argument of vec3() or a native.
---@return number
function FX.ground(x, y, z)
    local height = FX.findGround(x, y, z)
    return height
end

---Height of the terrain itself, ignoring props, peds and vehicles. FX.ground can report the top of whatever
---stands there, so anything placed on a grave uses this instead.
---@param z number roughly waist height of someone standing there
---@return number
function FX.land(x, y, z)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(x, y, z + 0.6, x, y, z - 5.0, 1, 0, 4)
    local _, hit, point = GetShapeTestResult(handle)
    if hit == 1 or hit == true then return point.z end
    local height, found = FX.findGround(x, y, z)
    return found and height or z - 1.0
end

--------------------------------------------------------------------------------
-- Sound. Rockstar's own banks where possible, bundled effects for the rest.
--------------------------------------------------------------------------------

local function hearing(coords, range)
    if type(coords) == 'function' then coords = coords() end
    if not coords then return 0.0, 0.0 end

    local offset = coords - GetFinalRenderedCamCoord()
    local distance = #offset
    if distance >= range then return 0.0, 0.0 end

    local yaw = math.rad(GetFinalRenderedCamRot(2).z)
    local pan = distance > 0.5 and (offset.x * math.cos(yaw) + offset.y * math.sin(yaw)) / distance or 0.0
    return (1.0 - distance / range) ^ 1.6, math.max(-1.0, math.min(1.0, pan)) * 0.85
end

---@param name string file in web/sounds without extension
---@param options? { volume?: number, coords?: vector3|function, range?: number, loop?: boolean, rate?: number, pan?: number, fade?: number }
---@return number id
function FX.sound(name, options)
    options = options or {}
    soundId = soundId + 1

    local master = State.config and State.config.immersion.volume / 100 or 0.6
    local volume, range = (options.volume or 1.0) * master, options.range or 30.0
    local gain, pan = 1.0, options.pan or 0.0
    if options.coords then gain, pan = hearing(options.coords, range) end

    SendNUIMessage({ action = 'play', id = soundId, name = name, volume = volume * gain, pan = pan, loop = options.loop or false, rate = options.rate or 1.0, fade = options.fade or 0 })
    if options.coords then tracked[soundId] = { coords = options.coords, range = range, volume = volume, expires = not options.loop and GetGameTimer() + 8000 or nil } end
    return soundId
end

function FX.setSound(id, volume, rate)
    local master = State.config and State.config.immersion.volume / 100 or 0.6
    SendNUIMessage({ action = 'update', id = id, volume = volume * master, rate = rate })
end

function FX.stopSound(id, fade)
    if not id then return end
    tracked[id] = nil
    SendNUIMessage({ action = 'stop', id = id, fade = fade or 300 })
end

CreateThread(function()
    while true do
        local any = next(tracked) ~= nil
        if any then
            local now = GetGameTimer()
            for id, sound in pairs(tracked) do
                if sound.expires and now > sound.expires then
                    tracked[id] = nil
                else
                    local gain, pan = hearing(sound.coords, sound.range)
                    SendNUIMessage({ action = 'update', id = id, volume = sound.volume * gain, pan = pan })
                end
            end
        end
        Wait(any and 80 or 400)
    end
end)

function FX.music(on)
    if on and not (State.config and State.config.immersion.music) then return end
    if on then
        PrepareMusicEvent('HALLOWEEN_START_MUSIC')
        TriggerMusicEvent('HALLOWEEN_START_MUSIC')
    else
        TriggerMusicEvent('HALLOWEEN_FAST_STOP_MUSIC')
    end
end

--------------------------------------------------------------------------------
-- Voice lines
--------------------------------------------------------------------------------

local lastSpoke = 0

---Makes the player's character react using a Rockstar ped voice.
function FX.say(line, params, force)
    if not (State.config and State.config.immersion.voices) then return end
    local now = GetGameTimer()
    if not force and now - lastSpoke < 4500 then return end
    lastSpoke = now

    local ped = cache.ped
    local pool = IsPedMale(ped) and assets.voices.male or assets.voices.female
    local cid = QBX and QBX.PlayerData and QBX.PlayerData.citizenid or tostring(cache.serverId)
    local voice = pool[(joaat(cid) & 0x7fffffff) % #pool + 1]
    PlayPedAmbientSpeechWithVoiceNative(ped, line, voice, params or 'SPEECH_PARAMS_FORCE_NORMAL_CLEAR', false)
end

local function yes(value)
    return value and value ~= 0
end

---Waits for a ped to start speaking, then to finish.
---@param stop? fun(): boolean gives up as soon as this is true
---@param during? fun() runs every frame of the speech
---@return boolean heard
local function listen(ped, talking, stop, during)
    local limit = GetGameTimer() + 1200
    while not talking() do
        if stop and stop() then return true end
        if GetGameTimer() > limit or not DoesEntityExist(ped) then return false end
        Wait(0)
    end
    -- Speech can drop out for a moment: the end of the line before it is still fading, or the recording is loading.
    -- It is only over after some silence, and a line that seems to end at once has probably not begun.
    local began, heard = GetGameTimer(), GetGameTimer()
    limit = began + 30000
    while DoesEntityExist(ped) and GetGameTimer() < limit do
        if stop and stop() then break end
        local now = GetGameTimer()
        if talking() then heard = now
        elseif now - heard > (heard - began < 600 and 900 or 250) then break end
        if during then during() end
        Wait(0)
    end
    return true
end

local SUBTITLE_RANGE = 25.0

---Shows what a recording says for as long as it is heard.
---@return fun() during, fun() done
local function captions(ped, voice, line)
    if not (State.config and State.config.immersion.subtitles) then return function() end, function() end end
    Lines.prepare(voice)
    local mine
    return function()
        if mine or #(GetEntityCoords(cache.ped) - GetEntityCoords(ped)) > SUBTITLE_RANGE then return end
        local text = Lines.text(line) -- may still be on its way
        if text then mine = FX.subtitle(text, 15000) end
    end, function()
        if mine then FX.clearSubtitle(mine) end
    end
end

---Plays one of the game's own recordings and waits for it to end.
---Names like PBZB_AAAA1 or RECGF_BHAB are single scripted lines, anything else is a voice's everyday chatter.
---@param voice string 'ZOMBIE' (the Vinewood Zombie, PBZB) or 'JESSE' (PBJS)
---@param line string
---@param stop? fun(): boolean
---@return boolean heard
function FX.recorded(ped, voice, line, stop)
    local scripted = line:match('^(%u%u%u%u%u?)_%u%u%u%u%d?$')
    local during, done = captions(ped, voice, line)
    StopCurrentPlayingSpeech(ped)
    Wait(50)
    PlayPedAmbientSpeechWithVoiceNative(ped, line, scripted or voice, 'SPEECH_PARAMS_FORCE_SHOUTED', false)
    if listen(ped, function() return yes(IsAnySpeechPlaying(ped)) end, stop, during) then
        done()
        return true
    end

    -- the way the game itself plays the monologues, with its subtitles switched off because we show our own
    if scripted and DoesEntityExist(ped) and not yes(IsScriptedConversationOngoing()) then
        StopCurrentPlayingSpeech(ped)
        CreateNewScriptedConversation()
        AddPedToConversation(3, ped, voice)
        AddLineToConversation(3, line, line, 9, 1, false, false, false, false, 0, false, false, false)
        StartScriptConversation(false, false, false, false)
        local heard = listen(ped, function() return yes(IsScriptedConversationOngoing()) end, stop, during)
        StopScriptedConversation(false)
        done()
        if heard then return true end
    end
    lib.print.warn(('the %s line %s did not play'):format(voice, line))
    return false
end

---Something to do with the hands while talking.
function FX.gesture(ped)
    FX.anim(ped, 'gestures@m@standing@casual', math.random() < 0.5 and 'gesture_hand_down' or 'gesture_easy_now', 48)
end

function FX.give(ped) FX.anim(ped, 'mp_common', 'givetake1_a', 48, 1800) end

function FX.quiet(ped)
    if DoesEntityExist(ped) then StopCurrentPlayingSpeech(ped) end
end

--------------------------------------------------------------------------------
-- Particles
--------------------------------------------------------------------------------

local function ptfx(asset)
    if not pcall(lib.requestNamedPtfxAsset, asset, 3000) then return false end
    UseParticleFxAsset(asset)
    return true
end

function FX.burst(asset, effect, x, y, z, scale, rx, ry, rz)
    if ptfx(asset) then
        StartParticleFxNonLoopedAtCoord(effect, x, y, z, rx or 0.0, ry or 0.0, rz or 0.0, scale or 1.0, false, false, false)
        RemoveNamedPtfxAsset(asset)
    end
end

function FX.burstOn(asset, effect, entity, ox, oy, oz, rx, ry, rz, scale)
    if ptfx(asset) then
        StartParticleFxNonLoopedOnEntity(effect, entity, ox, oy, oz, rx, ry, rz, scale or 1.0, false, false, false)
        RemoveNamedPtfxAsset(asset)
    end
end

function FX.attach(asset, effect, entity, scale, oz)
    if not ptfx(asset) then return end
    local handle = StartParticleFxLoopedOnEntity(effect, entity, 0.0, 0.0, oz or 0.0, 0.0, 0.0, 0.0, scale or 1.0, false, false, false)
    RemoveNamedPtfxAsset(asset)
    return handle
end

---Keeps going until StopParticleFxLooped.
function FX.linger(asset, effect, at, scale, alpha)
    if not ptfx(asset) then return end
    local handle = StartParticleFxLoopedAtCoord(effect, at.x, at.y, at.z, 0.0, 0.0, 0.0, scale or 1.0, false, false, false, false)
    RemoveNamedPtfxAsset(asset)
    if handle == 0 then return end
    SetParticleFxLoopedAlpha(handle, alpha or 1.0)
    return handle
end

---Puff used whenever something appears or vanishes.
function FX.smoke(coords, scale)
    FX.burst('scr_rcbarry2', 'scr_clown_appears', coords.x, coords.y, coords.z, scale or 0.7)
end

function FX.dust(x, y, z, scale)
    FX.burst('core', 'ent_dst_dust', x, y, z, scale or 1.0)
end

--------------------------------------------------------------------------------
-- Screen
--------------------------------------------------------------------------------

local shownDread = 0

---Vignette, drone and heartbeat that build with the dread meter (0-100).
local drone, heart
function FX.dread(value)
    value = math.max(0, math.min(100, value or 0))
    shownDread = value
    SendNUIMessage({ action = 'dread', value = value / 100 })

    if value > 0 and not drone then drone = FX.sound('drone_loop', { loop = true, volume = 0.0 }) end
    if value >= 45 and not heart then heart = FX.sound('heartbeat_loop', { loop = true, volume = 0.0 }) end
    if drone then
        if value <= 0 then FX.stopSound(drone, 2500) drone = nil else FX.setSound(drone, 0.12 + value / 100 * 0.4) end
    end
    if heart then
        if value < 45 then FX.stopSound(heart, 1200) heart = nil else FX.setSound(heart, 0.25 + value / 100 * 0.5, 0.85 + value / 100 * 0.9) end
    end
end

---Cuts the ambience dead for a moment. Silence is what makes the next sound work.
function FX.hush(on)
    if drone then FX.setSound(drone, on and 0.0 or 0.12 + shownDread / 100 * 0.4) end
    if heart then FX.setSound(heart, on and 0.0 or 0.25 + shownDread / 100 * 0.5, 0.85 + shownDread / 100 * 0.9) end
end

function FX.flash(kind, strength)
    SendNUIMessage({ action = 'flash', kind = kind, strength = strength or 1.0 })
end

local WARP = 'DrugsMichaelAliensFight'

---Bends the player's vision for a moment.
function FX.warp(ms)
    AnimpostfxPlay(WARP, 0, true)
    SetTimeout(ms, function()
        AnimpostfxStop(WARP)
        AnimpostfxPlay(WARP .. 'Out', 0, false)
    end)
end

---Warm light around the edges of the screen, for the one pleasant thing out here. 0 ends it early.
function FX.glow(ms) SendNUIMessage({ action = 'glow', ms = ms }) end

function FX.lightning()
    if State.config and State.config.immersion.lightning then ForceLightningFlash() end
end

function FX.shake(name, amount) ShakeGameplayCam(name, amount) end

---Controller rumble; harmless on keyboard.
function FX.rumble(ms, strength) SetPadShake(0, ms, strength) end

-- Text goes through AddTextEntry because plain text components are cut at 99 characters.
local entries = {}
local function entry(key, value)
    if entries[key] ~= value then
        entries[key] = value
        AddTextEntry(key, value)
    end
end

local printed = 0
---@return number id for FX.clearSubtitle
function FX.subtitle(text, ms)
    entry('GRAVEROB_SUBTITLE', text)
    BeginTextCommandPrint('GRAVEROB_SUBTITLE')
    EndTextCommandPrint(ms or 4000, true)
    printed = printed + 1
    return printed
end

---Takes a subtitle away early, unless another one has replaced it.
function FX.clearSubtitle(id)
    if printed == id then ClearPrints() end
end

---Words over everything else, even a black screen. The game drops its own subtitles while the screen is faded out.
---@param text? string nil takes them away
function FX.caption(text, ms)
    SendNUIMessage({ action = 'caption', text = text and text:gsub('~.-~', '') or nil, ms = ms })
end

---Rockstar-style help box in the top left. Call every frame while it should show.
function FX.help(text)
    entry('GRAVEROB_HELP', text)
    BeginTextCommandDisplayHelp('GRAVEROB_HELP')
    EndTextCommandDisplayHelp(0, false, false, -1)
end

---Big gold banner, used for legendary finds.
function FX.shard(title, subtitle)
    CreateThread(function()
        local movie = lib.requestScaleformMovie('MP_BIG_MESSAGE_FREEMODE', 5000)
        if not movie then return end
        BeginScaleformMovieMethod(movie, 'SHOW_SHARD_WASTED_MP_MESSAGE')
        ScaleformMovieMethodAddParamTextureNameString(title)
        ScaleformMovieMethodAddParamTextureNameString(subtitle)
        ScaleformMovieMethodAddParamInt(5)
        EndScaleformMovieMethod()
        local stop = GetGameTimer() + 4500
        while GetGameTimer() < stop do
            DrawScaleformMovieFullscreen(movie, 255, 255, 255, 255, 0)
            Wait(0)
        end
        SetScaleformMovieAsNoLongerNeeded(movie)
    end)
end

local function text(value, x, y, scale, r, g, b, a, justify, font)
    SetTextFont(font or 0)
    SetTextScale(0.0, scale)
    SetTextColour(r, g, b, a)
    SetTextJustification(justify or 1)
    if justify == 2 then SetTextWrap(0.0, x) end
    SetTextDropshadow(1, 0, 0, 0, 160)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(value)
    EndTextCommandDisplayText(x, y)
end

---Bottom-right timer bars, laid out like GTA Online's.
---@param rows { label: string, value?: number, text?: string, color?: number[] }[]
function FX.bars(rows)
    if not HasStreamedTextureDictLoaded('timerbars') then
        RequestStreamedTextureDict('timerbars', false)
        return
    end
    local safe = GetSafeZoneSize()
    local right = 0.5 + safe * 0.5 - 0.004
    local bottom = 0.5 + safe * 0.5 - 0.024
    HideHudComponentThisFrame(6) HideHudComponentThisFrame(7) HideHudComponentThisFrame(8) HideHudComponentThisFrame(9)

    for i = 1, #rows do
        local row, y = rows[i], bottom - (i - 1) * 0.038
        DrawSprite('timerbars', 'all_black_bg', right - 0.079, y, 0.158, 0.034, 0.0, 255, 255, 255, 150)
        text(row.label, right - 0.078, y - 0.0105, 0.29, 240, 240, 240, 255, 2)
        if row.text then
            text(row.text, right - 0.006, y - 0.0165, 0.42, 240, 240, 240, 255, 2)
        else
            local c, w = row.color or { 224, 50, 50 }, 0.066
            DrawRect(right - 0.039, y, w, 0.011, c[1], c[2], c[3], 70)
            local fill = w * math.max(0.0, math.min(1.0, row.value))
            if fill > 0.0 then DrawRect(right - 0.039 - w / 2 + fill / 2, y, fill, 0.011, c[1], c[2], c[3], 255) end
        end
    end
end

---The digging gauge. `mark`, `from` and `to` run 0-1.
function FX.gauge(mark, from, to, hit)
    local x, y, w, h = 0.5, 0.86, 0.17, 0.012
    DrawRect(x, y, w + 0.004, h + 0.007, 0, 0, 0, 170)
    DrawRect(x, y, w, h, 255, 255, 255, 38)
    local cr, cg, cb = 114, 204, 114
    if hit == false then cr, cg, cb = 224, 50, 50 end
    DrawRect(x - w / 2 + (from + to) / 2 * w, y, (to - from) * w, h, cr, cg, cb, hit and 255 or 190)
    DrawRect(x - w / 2 + mark * w, y, 0.0022, h + 0.012, 255, 255, 255, 255)
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then return end
    FX.deleteAll()
    AnimpostfxStop(WARP)
    FX.music(false)
    RenderScriptCams(false, false, 0, true, false)
    if IsScreenFadedOut() then DoScreenFadeIn(0) end
end)

return FX
