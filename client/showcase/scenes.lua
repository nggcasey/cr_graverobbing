--[[
    The two videos, scene by scene.

    Every scene builds what it needs from nothing, so one can be filmed again without the ones before it. In the owners'
    video the last picture is held while the next scene is built, so it cuts from one to the other. The players' video
    fades to black instead.
]]
local config = require 'config.showcase'
local Stage = require 'client.showcase.stage'
local FX, assets = Stage.FX, Stage.assets
local at, open, hold, ui = Stage.at, Stage.open, Stage.hold, Stage.ui

local UP = vec3(0.0, 0.0, 1.0)

local function up(point, h) return point + UP * h end
-- The owners' video explains things: its captions stay long enough to be read, and nothing cuts them short.
-- It also cuts from scene to scene. The teaser fades to black between them.
local explains = false
local readBy = 0 -- game time at which the caption on screen has been read

local function wordsIn(text) return text and select(2, text:gsub('%S+', '')) or 0 end
local function readingTime(title, text) return math.max(6500, 2600 + (wordsIn(title) + wordsIn(text)) * 450) end

---A camera move. The long ones go slower when the captions stay up longer.
local function shot(options)
    if explains and options.ms >= 4000 then options.ms = math.floor(options.ms * 1.35) end
    Stage.shot(options)
end

---Lets the caption on screen be read to the end.
local function settle() hold(math.max(0, readBy - GetGameTimer())) end

local function fadeIn(ms)
    ms = ms or 600
    if Stage.held then
        hold(50) -- the new camera is in place before anybody sees it
        Stage.still(false)
    end
    ui('black', { on = false, ms = explains and math.min(ms, 300) or ms })
end

local function fadeOut(ms)
    ms = ms or 600
    settle()
    if explains then ms = math.min(ms, 250) end
    if explains and config.softCuts then Stage.still(true) else ui('black', { on = true, ms = ms }) end
    ui('caption')
    hold(ms + 30)
end

local function caption(title, text, ms)
    if explains then
        settle()
        ms = readingTime(title, text)
    else
        ms = math.max(ms or 4500, 1800 + (wordsIn(title) + wordsIn(text)) * 340)
    end
    readBy = GetGameTimer() + ms
    ui('caption', { title = title, text = text, ms = ms })
end

---Gets the grave ready for a scene. Goes on with the one that is there when it will do, because building one takes a moment.
local function plot(data) Stage.regrave(data, explains) end

---Runs something beside the scene. It ends quietly when the shoot does.
local function meanwhile(what)
    CreateThread(function()
        local ok, err = pcall(what)
        if not ok and err ~= 'called off' then lib.print.error(err) end
    end)
end

local function later(ms, what)
    meanwhile(function()
        hold(ms)
        if Stage.playing then what() end
    end)
end

local function bell()
    local spot = at(-30.0, 30.0, 12.0)
    RequestAmbientAudioBank('CHURCH_BELL', false)
    PlaySoundFromCoord(-1, 'RING', spot.x, spot.y, spot.z, 'CHURCH_BELL_SOUNDSET', false, 120, false)
end

local function workSpot()
    local spot = at(1.12, 0.0)
    return vec3(spot.x, spot.y, FX.land(spot.x, spot.y, spot.z + 1.0))
end

---Puts the robber beside the grave with his shovel.
local function toWork(grip)
    Stage.put(Stage.lead, workSpot(), at(0.0, 0.0))
    Stage.shovel(grip)
    Stage.moonlight()
end

--------------------------------------------------------------------------------
-- Shared by both videos
--------------------------------------------------------------------------------

---High over the graves, and down towards the one it is all about.
---@param longer? number extra milliseconds for the words to be read
local function establish(title, text, small, longer)
    plot(nil)
    Stage.shovel(nil)
    local away = open(3.0, -14.0)
    Stage.put(Stage.lead, away, at(0.0, 0.0))
    shot({ from = at(9.0, -26.0, 17.0), to = at(4.0, -13.0, 5.5), look = at(0.0, 2.0, 0.5), fov = 50.0, fovTo = 40.0, ms = 11000 + (longer or 0), free = true })
    FX.dread(35)
    bell()
    fadeIn(2500)
    hold(1800)
    local extra = longer or (explains and 1500 or 0)
    ui('title', { title = title, text = text, small = small, ms = 5000 + extra })
    hold(3500 + extra)
    FX.lightning()
    hold(3700)
    fadeOut(700)
end

local function arrive(title, text)
    plot(nil)
    local lead, from, to = Stage.lead, open(2.6, -8.5), open(1.3, -1.2)
    Stage.put(lead, from, to)
    Stage.shovel('back')
    Stage.moonlight()
    FX.dread(40)
    TaskFollowNavMeshToCoord(lead, to.x, to.y, to.z, 1.0, 20000, 0.3, 0, Stage.heading(to, at(0.0, 1.4)))
    shot({ from = at(-1.7, -1.0, 0.5), to = at(-1.2, -0.7, 0.8), look = Stage.chest(lead, 0.2), fov = 38.0, ms = 7000 })
    fadeIn(700)
    hold(900)
    caption(title, text)
    hold(3600)
    -- from behind him, with the headstone in front
    shot({ from = at(2.9, -5.2, 1.5), to = at(2.3, -3.8, 1.4), look = Stage.chest(lead, 0.4), fov = 44.0, ms = 4200 })
    hold(3600)
    fadeOut(600)
end

---Before anything is given away.
local function warning()
    plot(nil)
    Stage.shovel(nil)
    Stage.put(Stage.lead, open(3.0, -14.0), at(0.0, 0.0))
    shot({ from = at(-3.4, -8.0, 1.0), to = at(-2.4, -6.4, 1.1), look = at(0.0, 1.0, 0.9), fov = 44.0, ms = 17000 })
    Stage.light('stones', at(-1.8, -3.0, 2.6), 120, 150, 210, 9.0, 1.4)
    FX.dread(25)
    fadeIn(300)
    ui('title', { title = 'Spoiler warning', text = 'This video is for server owners and developers, to help you decide if you want this script. It is not for players: it gives away the scares and most of the secrets.',
        small = 'Playing on a server that might add it? Stop here and keep the surprise.', dim = true, ms = 20000 })
    hold(21200)
    fadeOut(250)
end

local SCOOP = 2900

---One scoop of the shovel.
---@param options { progress: number, loose?: number, clean?: boolean, each?: fun(t: number) }
local function scoop(options)
    local lead = Stage.lead
    TaskPlayAnim(lead, 'random@burial', 'a_burial', 4.0, -4.0, -1, 1, 0.0, false, false, false)
    local speed = math.max(0.5, math.min(2.5, GetAnimDuration('random@burial', 'a_burial') * 1000 / SCOOP))
    local thrown, bitten = false, false
    hold(SCOOP, function(t)
        SetEntityAnimSpeed(lead, 'random@burial', 'a_burial', speed)
        if options.each then options.each(t)
        elseif t > 0.3 and not bitten then
            bitten = true
            FX.sound('dig_' .. math.random(2), { volume = 0.8 })
        end
        if t > 0.62 and not thrown and options.clean ~= false then
            thrown = true
            Stage.throwDirt()
            FX.sound('dirt', { volume = 0.45 })
        end
    end)
    Stage.grave({ progress = options.progress, loose = options.loose })
end

---Three short looks at the hole getting deeper.
local function montage(first)
    toWork('dig')
    FX.dict('random@burial')
    shot({ from = at(-1.9, -2.2, 0.55), to = at(-1.6, -1.9, 0.75), look = at(0.7, 0.1, 0.7), fov = 40.0, ms = SCOOP * 2 })
    fadeIn(500)
    if first then first() end
    scoop({ progress = 0.2 })
    scoop({ progress = 0.32 })
    shot({ from = at(0.5, -3.0, 2.7), to = at(0.2, -2.4, 2.3), look = at(0.0, 0.0, 0.0), fov = 44.0, ms = SCOOP })
    scoop({ progress = 0.42 })
    shot({ from = at(1.9, -1.7, 1.3), to = at(1.7, -1.4, 1.5), look = at(0.2, 0.1, 0.3), fov = 42.0, ms = SCOOP })
    scoop({ progress = 0.5 })
end

local function hitWood()
    TaskPlayAnim(Stage.lead, 'random@burial', 'a_burial_stop', 4.0, -4.0, 900, 0, 0.0, false, false, false)
    FX.sound('knock', { volume = 0.6, rate = 0.8 })
end

--------------------------------------------------------------------------------
-- Breaking the lid
--------------------------------------------------------------------------------

local SWING, CLIP = 'melee@large_wpn@streamed_core', 'ground_attack_on_spot'

local struck = false -- the shovel is still down on the lid from the last blow

local function raiseShovel()
    struck = false
    Stage.shovel('swing')
    FX.dict(SWING)
    TaskPlayAnim(Stage.lead, SWING, CLIP, 4.0, -4.0, -1, 1, 0.0, false, false, false)
end

---Holds the raised shovel for a moment, then brings it down. Returns when the blade lands.
local function strike(wait)
    local lead = Stage.lead
    if struck then
        -- let the blow finish, then lift the shovel again. Stopping the clip here would freeze him on the lid
        hold(350, function() SetEntityAnimSpeed(lead, SWING, CLIP, 1.0) end)
        raiseShovel()
    end
    struck = true
    hold(wait, function() SetEntityAnimSpeed(lead, SWING, CLIP, 0.0) end)
    TaskPlayAnim(lead, SWING, CLIP, 8.0, -4.0, -1, 2, 0.0, false, false, false)
    local start, peak, low = GetGameTimer(), nil, nil
    local lid = at(0.0, 0.0, 0.45).z
    while true do
        hold(0)
        SetEntityAnimSpeed(lead, SWING, CLIP, 1.0)
        local age, tip = GetGameTimer() - start, Stage.blade()
        if age > 1300 then break end
        if tip and age > 120 then
            peak = math.max(peak or tip.z, tip.z)
            if peak - tip.z > 0.45 and (tip.z <= lid + 0.1 or tip.z > (low or tip.z) + 0.02) then break end
            low = math.min(low or tip.z, tip.z)
        end
    end
end

local function splinters(big)
    local tip = Stage.blade() or at(0.0, 0.0, 0.45)
    FX.sound('smash', { volume = big and 1.2 or 0.8, rate = 0.9 + math.random() * 0.2 })
    FX.burst('core', 'ent_dst_wood_splinter', tip.x, tip.y, at(0.0, 0.0, 0.45).z, big and 1.6 or 0.9)
    Stage.jolt(0.12)
end

--------------------------------------------------------------------------------
-- The dead
--------------------------------------------------------------------------------

local CLIMB, CLIMBS = 'anim@scripted@surv@ig2_zombie_spawn@shambler@', { 'action_01', 'action_02', 'action_03', 'action_04' }

---A zombie of our own, that only does what the scene says.
local function zombie(spot, target, index)
    local models = FX.models(assets.peds.zombies)
    local ped = #models > 0 and FX.ped(models[(index - 1) % #models + 1], spot.x, spot.y, spot.z, Stage.heading(spot, target))
    if not ped then return end
    SetEntityInvincible(ped, true)
    SetPedCanRagdoll(ped, false)
    DisablePedPainAudio(ped, true)
    StopPedSpeaking(ped, true)
    if pcall(lib.requestAnimSet, 'move_m@drunk@verydrunk', 3000) then SetPedMovementClipset(ped, 'move_m@drunk@verydrunk', 0.0) end
    return ped
end

---Digs its way out, the way it does in game, and then comes for the robber.
local function rise(ped, spot, index)
    meanwhile(function()
        local heading = GetEntityHeading(ped)
        meanwhile(function()
            for i = 1, 4 do
                FX.burst('core', 'bang_dirt_dry', spot.x, spot.y, spot.z + 0.1, 1.6)
                FX.dust(spot.x, spot.y, spot.z, 0.8)
                if i == 1 then FX.sound('dirt', { coords = spot, range = 30.0, volume = 1.2 }) end
                hold(380)
            end
        end)
        local clip = CLIMBS[(index - 1) % #CLIMBS + 1]
        if FX.dict(CLIMB) then
            TaskPlayAnimAdvanced(ped, CLIMB, clip, spot.x, spot.y, spot.z, 0.0, 0.0, heading, 8.0, -4.0, -1, 1792, 0.0, 2, 0)
            hold(100)
            SetEntityVisible(ped, true, false)
            hold(math.max(1500, math.min(6000, math.floor(GetAnimDuration(CLIMB, clip) * 1000)) - 250))
        else
            SetEntityVisible(ped, true, false)
        end
        if not DoesEntityExist(ped) then return end
        local now = GetEntityCoords(ped)
        local land = FX.land(now.x, now.y, spot.z + 1.0)
        ClearPedTasks(ped)
        if math.abs(now.z - 1.0 - land) > 0.6 then SetEntityCoordsNoOffset(ped, now.x, now.y, land + 1.0, false, false, false) end
        TaskGoToEntity(ped, Stage.lead, -1, 2.6, 1.0, 1073741824, 0)
        SetPedKeepTask(ped, true)
    end)
end

local function groan(ped, index)
    FX.sound('groan_' .. (index - 1) % 3 + 1, { rate = 0.82 + index * 0.06, range = 32.0, volume = 1.0, coords = function()
        return DoesEntityExist(ped) and GetEntityCoords(ped) or nil
    end })
end

---What a crucifix does to them.
local function unmake(ped)
    meanwhile(function()
        if not DoesEntityExist(ped) then return end
        ClearPedTasks(ped)
        local where = GetEntityCoords(ped)
        FX.smoke(where, 0.8)
        FX.sound('banish', { coords = where, range = 35.0, volume = 0.9 })
        FX.burst('scr_rcbarry1', 'scr_alien_disintegrate', where.x, where.y, where.z, 0.8)
        for alpha = 250, 0, -25 do
            SetEntityAlpha(ped, alpha, false)
            hold(40)
        end
        FX.delete(ped)
    end)
end

-- The crucifix is painted, the same way as in client/crucifix.lua: two bars of { half width, half depth, half height, height }.
local BARS = { { 0.012, 0.007, 0.15, 0.09 }, { 0.08, 0.007, 0.012, 0.145 } }
local SIDES = {
    { 0, 1, 0, { -1, 1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { -1, 1, 1 }, 1.0 }, { 0, -1, 0, { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 }, { -1, -1, 1 }, 0.85 },
    { 1, 0, 0, { 1, -1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { 1, -1, 1 }, 0.65 }, { -1, 0, 0, { -1, -1, -1 }, { -1, 1, -1 }, { -1, 1, 1 }, { -1, -1, 1 }, 0.65 },
    { 0, 0, 1, { -1, -1, 1 }, { 1, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 }, 0.95 }, { 0, 0, -1, { -1, -1, -1 }, { 1, -1, -1 }, { 1, 1, -1 }, { -1, 1, -1 }, 0.5 },
}

local function triangle(eye, a, b, c, red, green, blue)
    local u, v, e = b - a, c - a, eye - a
    if (u.y * v.z - u.z * v.y) * e.x + (u.z * v.x - u.x * v.z) * e.y + (u.x * v.y - u.y * v.x) * e.z < 0.0 then b, c = c, b end
    DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, red, green, blue, 255)
end

local function crucifix(shine)
    local ped, eye = Stage.lead, GetFinalRenderedCamCoord()
    local hand, ahead = GetPedBoneCoords(ped, 28422, 0.0, 0.0, 0.0), GetEntityForwardVector(ped)
    local side = vec3(ahead.y, -ahead.x, 0.0)
    local bright = 0.4 + 0.6 * shine
    for _, bar in ipairs(BARS) do
        local middle = hand + UP * bar[4]
        for _, face in ipairs(SIDES) do
            local out = side * face[1] + ahead * face[2] + UP * face[3]
            local e = eye - (middle + side * (face[1] * bar[1]) + ahead * (face[2] * bar[2]) + UP * (face[3] * bar[3]))
            if out.x * e.x + out.y * e.y + out.z * e.z > 0.0 then
                local p = {}
                for i = 1, 4 do
                    local corner = face[i + 3]
                    p[i] = middle + side * (corner[1] * bar[1]) + ahead * (corner[2] * bar[2]) + UP * (corner[3] * bar[3])
                end
                local light = 215 * face[8] * bright
                local red, green, blue = math.floor(light + 30 * shine), math.floor(light + 18 * shine), math.floor(light * (1.04 - 0.2 * shine))
                triangle(eye, p[1], p[2], p[3], red, green, blue)
                triangle(eye, p[1], p[3], p[4], red, green, blue)
            end
        end
    end
    local glow = hand + ahead * 0.25 + UP * 0.15
    DrawLightWithRange(glow.x, glow.y, glow.z, 255, 236, 190, 3.0 + shine * 7.0, shine * 4.0)
end

local RAISED, RAISED_CLIP = 'amb@world_human_mobile_film_shocking@male@base', 'base' -- one arm held out in front

---The ghost models of the newer game builds, or a see-through corpse.
local function ghost(spot, heading)
    local models, entity = FX.models(assets.props.ghosts), nil
    local lift = 0.18
    if #models > 0 then
        entity = FX.object(models[1], spot.x, spot.y, spot.z - 3.0)
        if entity then
            if FX.dict('anim@scripted@freemode@ig2_ghost@') then
                PlayEntityAnim(entity, 'float_1', 'anim@scripted@freemode@ig2_ghost@', 1000.0, true, true, false, 0.0, 0)
            end
            local min = GetModelDimensions(GetEntityModel(entity))
            lift = lift + math.max(0.0, -min.z)
        end
    end
    if not entity then
        entity = FX.ped(FX.model(assets.peds.ghostFallback), spot.x, spot.y, spot.z - 3.0, heading)
        if not entity then return end
        FX.anim(entity, 'special_ped@zombie@base', 'base', 1)
        SetEntityAlpha(entity, 120, false)
        lift = lift + 1.0
    end
    SetEntityCollision(entity, false, false)
    FreezeEntityPosition(entity, true)
    SetEntityHeading(entity, heading)
    return entity, lift, FX.attach('scr_srr_hal', 'scr_srr_hal_ghost_haze', entity, 1.0)
end

--------------------------------------------------------------------------------
-- The server owners' video
--------------------------------------------------------------------------------

---The digging test, played by itself. The bars and the gauge are the ones players see.
local function skillTest()
    toWork('dig')
    plot({ progress = 0.14 })
    FX.dict('random@burial')
    ui('wide', { on = false }) -- the bars at the bottom right would be behind the black
    shot({ from = at(-1.8, -2.4, 1.1), to = at(-1.5, -2.0, 1.2), look = at(0.5, 0.1, 0.6), fov = 44.0, ms = 18500 })

    local noise = 0
    ---@param done number scoops so far
    ---@param zones number[] where the green starts, one for each hit
    ---@param miss? boolean
    local function round(done, zones, miss)
        local width, got, result, pressed = 0.12, 0, nil, 0.0
        return function(t)
            local pass = t * 2.0 % 2.0
            local mark = pass <= 1.0 and pass or 2.0 - pass
            local from = zones[math.min(got + 1, #zones)]
            if not result and t > pressed + 0.04 then
                local centre = from + width / 2
                if miss and math.abs(mark - (centre - 0.16)) < 0.02 then
                    result = 'miss'
                    noise = noise + 1
                    FX.sound('clang', { volume = 1.0 })
                    Stage.jolt(0.08)
                    Stage.say('GENERIC_CURSE_MED')
                elseif not miss and math.abs(mark - centre) < width / 3 then
                    got, pressed = got + 1, t
                    FX.sound('dig_' .. math.random(2), { volume = 0.8 })
                    if got >= #zones then result = 'clean' end
                end
            end
            local shown -- gauge() wants true for a good scoop, false for a bad one and nil until then
            if result then shown = result == 'clean' end
            FX.gauge(mark, from, from + width, shown)
            FX.bars({
                { label = 'DREAD', value = 0.1 + noise * 0.09, color = { 194, 80, 80 } },
                { label = 'NOISE', value = noise / 6, color = { 240, 200, 80 } },
                { label = 'DEPTH', text = ('%d/7'):format(done) },
                { label = 'HITS', text = ('%d/%d'):format(got, #zones) },
            })
        end
    end

    FX.dread(20)
    fadeIn(500)
    caption('Digging takes timing', 'Hit the green to sink the shovel. Difficulty is yours to set.', 5000)
    scoop({ progress = 0.2, each = round(0, { 0.35, 0.65 }) })
    scoop({ progress = 0.28, each = round(1, { 0.55, 0.25 }) })
    scoop({ progress = 0.42, each = round(2, { 0.3, 0.62 }) })
    later(400, function() caption('Miss, and the soil slides back in', 'Hitting rock makes noise, and somebody may call the police.', 5200) end)
    scoop({ progress = 0.28, loose = 1, clean = false, each = round(3, { 0.6 }, true) })
    FX.dread(40)
    scoop({ progress = 0.42, each = round(2, { 0.45, 0.2 }) })
    scoop({ progress = 0.5, each = round(3, { 0.25, 0.6 }) })
    fadeOut(400)
    ui('wide', { on = true })
end

local function toTheLid()
    toWork('dig')
    plot({ progress = 0.5 })
    FX.dict('random@burial')
    shot({ from = at(0.4, -3.3, 1.9), to = at(0.2, -2.7, 1.6), look = at(0.0, 0.0, 0.1), fov = 44.0, ms = SCOOP * 2 })
    fadeIn(400)
    scoop({ progress = 0.7 })
    scoop({ progress = 1.0 })
    hitWood()
    caption('Then the shovel hits wood', nil, 3000)
    hold(1500)
    raiseShovel()
    shot({ from = at(-0.9, -2.3, 1.0), to = at(-0.8, -2.0, 1.0), look = at(0.35, 0.0, 0.65), fov = 46.0, ms = 7000 })
    strike(500)
    splinters()
    strike(500)
    splinters()
    strike(600)
    splinters(true)
    FX.hush(true)
    hold(900)
    Stage.shovel(nil)
    ClearPedTasks(Stage.lead)
    Stage.grave({ opened = true })
    FX.sound('creak', { volume = 1.0 })
    local dust = at(0.0, 0.0, 0.3)
    FX.dust(dust.x, dust.y, dust.z, 1.4)
    shot({ from = at(-0.7, -1.7, 1.7), to = at(-0.4, -1.2, 1.5), look = at(0.0, 0.1, 0.2), fov = 46.0, fovTo = 38.0, ms = 3500 })
    hold(3000)
    FX.hush(false)
    fadeOut(500)
end

local function kneel(target, spot)
    local lead = Stage.lead
    Stage.put(lead, spot, target)
    FX.anim(lead, 'amb@medic@standing@kneel@base', 'base', 1)
    if FX.dict('anim@gangops@facility@servers@bodysearch@') then
        TaskPlayAnim(lead, 'anim@gangops@facility@servers@bodysearch@', 'player_search', 4.0, -4.0, -1, 49, 0.0, false, false, false)
    end
end

local function greed()
    Stage.shovel(nil)
    plot({ progress = 1.0, opened = true })
    Stage.moonlight()
    kneel(at(0.0, 0.0), workSpot())
    shot({ from = at(-1.6, -1.5, 1.0), to = at(-1.3, -1.0, 1.1), look = at(0.9, 0.0, 0.6), fov = 44.0, ms = 9000 })
    fadeIn(500)
    FX.sound('dirt', { volume = 0.4, rate = 1.2 })
    caption('How greedy are you?', 'Every search pays better than the last, and wakes more of them.', 6500)
    hold(1200)
    ui('loot', { items = config.loot })
    hold(#config.loot * 420)
    FX.sound('treasure', { volume = 0.9 })
    FX.dread(65)
    hold(3600)
    fadeOut(500)
    ui('loot')
end

local function theBody()
    Stage.shovel(nil)
    plot({ progress = 1.0, opened = true, body = 2 })
    Stage.moonlight()
    local lead = Stage.lead
    local body = at(2.1, 0.0)
    body = vec3(body.x, body.y, FX.land(body.x, body.y, body.z + 1.0))
    local beside = open(2.9, -0.2)
    kneel(body, beside)
    shot({ from = at(1.0, -2.6, 0.7), to = at(1.3, -2.2, 0.8), look = up(body, 0.45), fov = 46.0, ms = 7800 })
    fadeIn(500)
    FX.sound('breath', { volume = 0.5 })
    caption('Lift the body out. Frisk it.', 'It pays, or it punishes. Needles, grave gas, or a hand around your wrist.', 4600)
    hold(4800)
    settle()

    -- the selfie
    Stage.put(lead, beside, body)
    local here = GetEntityCoords(lead)
    local phone = FX.object(FX.model(assets.props.phone), here.x, here.y, here.z - 3.0)
    if phone then
        SetEntityCollision(phone, false, false)
        AttachEntityToEntity(phone, lead, GetPedBoneIndex(lead, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
    end
    FX.anim(lead, 'cellphone@self', 'selfie', 49)
    shot({ from = at(1.1, -2.4, 1.3), to = at(1.3, -2.1, 1.3), look = up(beside, 1.1), fov = 46.0, ms = 7500 })
    caption('Or take a selfie with it', 'Sometimes the dead write back.', 6500)
    hold(2100)
    PlaySoundFrontend(-1, 'Camera_Shoot', 'Phone_Soundset_Franklin', false)
    FX.flash('scare', 0.35)
    hold(1200)
    FX.sound('whisper_2', { volume = 0.5 })
    ui('phone', { text = 'nobody has taken my picture in years. sent you $420. i won\'t be needing it', ms = 4300 })
    hold(4400)
    fadeOut(500)
    FX.delete(phone)
    ClearPedTasksImmediately(lead)
end

local function theDeadRise()
    Stage.shovel(nil)
    plot({ progress = 1.0, opened = true })
    Stage.moonlight()
    local lead = Stage.lead
    local stand = open(1.7, -1.6)
    local middle = open(1.2, -7.5)
    Stage.put(lead, stand, middle)
    local spots = { middle, open(-2.2, -6.0), open(4.4, -6.4), open(-1.0, -9.0), open(3.2, -9.2) }
    local horde = {}
    for i, spot in ipairs(spots) do
        local ped = zombie(spot, stand, i)
        if ped then
            SetEntityVisible(ped, false, false)
            horde[#horde + 1] = { ped = ped, spot = spot }
        end
    end
    Stage.light('dead', up(middle, 2.8), 110, 140, 190, 12.0, 1.6)

    FX.dread(75)
    local toLead = stand - middle
    toLead = toLead / math.max(0.01, #toLead)
    shot({ from = up(middle + toLead * 2.6, 0.55), to = up(middle + toLead * 3.0, 0.9), look = up(middle, 0.4), lookTo = up(middle, 1.0), fov = 48.0, ms = 4200 })
    fadeIn(400)
    FX.lightning()
    FX.sound('groan_3', { volume = 1.0, rate = 0.8 })
    FX.music(true)
    hold(500)
    for i, one in ipairs(horde) do later((i - 1) * 550, function() rise(one.ped, one.spot, i) end) end
    caption('They do not like being robbed', nil, 3600)
    hold(3600)

    shot({ from = up(stand + toLead * 1.9, 1.75), to = up(stand + toLead * 1.4, 1.65), look = up(middle, 0.9), fov = 50.0, ms = 4000 })
    Stage.say('GENERIC_FRIGHTENED_HIGH')
    for i, one in ipairs(horde) do later(i * 700, function() groan(one.ped, i) end) end
    hold(4000)

    -- he holds it up
    FX.anim(lead, RAISED, RAISED_CLIP, 49)
    local shine = { now = 0.0, to = 0.25 }
    Stage.lights.crucifix = function()
        shine.now = shine.now + (shine.to - shine.now) * math.min(1.0, GetFrameTime() * 4.0)
        crucifix(shine.now * (0.92 + 0.08 * math.sin(GetGameTimer() / 110)))
    end
    shot({ from = up(stand - toLead * 2.0, 1.3), to = up(stand - toLead * 1.6, 1.45), look = Stage.chest(lead, 0.55), fov = 40.0, ms = 3600 })
    FX.sound('banish', { volume = 0.6, rate = 0.8 })
    caption('Unless you find what they fear', 'Players only get hints. They have to work it out.', 5200)
    hold(1400)
    shine.to = 1.0
    hold(2000)

    shot({ from = up(stand + toLead * 2.4, 1.9), to = up(stand + toLead * 1.7, 1.8), look = up(middle, 0.9), fov = 52.0, ms = 5200 })
    for i, one in ipairs(horde) do later(300 + (i - 1) * 650, function() unmake(one.ped) end) end
    hold(4600)
    FX.music(false)
    fadeOut(600)
    Stage.lights.crucifix = nil
    ClearPedTasksImmediately(lead)
    for _, one in ipairs(horde) do FX.delete(one.ped) end
end

local function theGhost()
    Stage.shovel(nil)
    plot({ progress = 1.0, opened = true })
    Stage.moonlight()
    local lead, stand = Stage.lead, open(1.6, -4.4)
    local origin = at(0.0, 0.0)
    Stage.put(lead, stand, origin)
    local entity, lift, haze = ghost(origin, Stage.heading(origin, stand))
    local where, burning = origin - UP * 1.2, false
    if entity then
        Stage.lights.ghost = function()
            if not DoesEntityExist(entity) then return end
            local shake = burning and (math.random() - 0.5) * 0.16 or 0.0
            SetEntityCoordsNoOffset(entity, where.x + shake, where.y + shake, where.z + lift + math.sin(GetGameTimer() / 420) * 0.12, false, false, false)
            DrawLightWithRange(where.x, where.y, where.z + 1.2, 140, 190, 255, 6.0, burning and 5.0 * math.random() or 2.2)
        end
    end

    shot({ from = at(-2.4, -2.0, 0.7), to = at(-2.1, -2.6, 1.1), look = at(0.0, 0.0, 0.5), lookTo = at(0.0, 0.0, 1.3), fov = 48.0, ms = 4600 })
    fadeIn(400)
    FX.lightning()
    local wail = FX.sound('wail', { loop = true, range = 48.0, volume = 1.0, coords = function() return where end })
    caption('Some of them cannot be shot', nil, 3400)
    hold(3600, function(t) where = origin + UP * (-1.2 + 1.2 * t) end)

    -- he finds his torch
    FX.anim(lead, RAISED, RAISED_CLIP, 49)
    local torch = FX.object(FX.model({ 'prop_cs_police_torch', 'w_me_flashlight' }), stand.x, stand.y, stand.z - 3.0)
    if torch then
        SetEntityCollision(torch, false, false)
        AttachEntityToEntity(torch, lead, GetPedBoneIndex(lead, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
    end
    local towards = origin - stand
    towards = towards / math.max(0.01, #towards)
    shot({ from = up(stand - towards * 2.2, 1.9), to = up(stand - towards * 1.7, 1.75), look = up(origin, 1.1), fov = 46.0, ms = 6000 })
    local near = stand + towards * 2.3
    hold(1700, function(t) where = origin + (near - origin) * t * 0.7 end)
    local held = where
    PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false)
    Stage.lights.torch = function()
        local hand = GetPedBoneCoords(lead, 28422, 0.0, 0.0, 0.0)
        local aim = up(where, 1.1) - hand
        aim = aim / math.max(0.01, #aim)
        DrawSpotLight(hand.x, hand.y, hand.z, aim.x, aim.y, aim.z, 255, 244, 214, 22.0, 9.0, 0.0, 13.0, 8.0)
    end
    burning = true
    caption('Keep the light on her', 'Or run.', 3600)
    local sparks = 0
    hold(3400, function(t)
        where = held + (near - held) * t * 0.5
        if GetGameTimer() > sparks then
            sparks = GetGameTimer() + 500
            FX.burst('scr_rcbarry1', 'scr_alien_disintegrate', where.x, where.y, where.z + 1.0, 0.35)
        end
    end)
    FX.stopSound(wail, 200)
    FX.sound('banish', { volume = 0.9 })
    FX.smoke(up(where, 1.0), 0.8)
    Stage.lights.ghost = nil
    if haze then StopParticleFxLooped(haze, false) end
    FX.delete(entity)
    hold(1000)
    fadeOut(500)
    Stage.lights.torch = nil
    FX.delete(torch)
    ClearPedTasksImmediately(lead)
end

---Through his own eyes: the coffin, the quiet, and then not.
local function theFright()
    Stage.shovel(nil)
    plot({ progress = 1.0, opened = true })
    local lead = Stage.lead
    Stage.put(lead, workSpot(), at(0.0, 0.0))
    hold(200)
    local eye = GetEntityCoords(lead) + UP * 0.68
    local look = at(0.0, 0.0, 0.15)
    local models = FX.models(assets.peds.zombies)
    local face = FX.ped(models[2] or models[1], look.x, look.y, look.z - 6.0, 0.0)
    if face then
        SetEntityVisible(face, false, false)
        SetEntityCollision(face, false, false)
        FreezeEntityPosition(face, true)
        SetEntityInvincible(face, true)
        FX.anim(face, 'melee@unarmed@streamed_core', 'heavy_punch_a', 1, -1, 1000.0, 0.15)
    end
    SetEntityVisible(lead, false, false) -- the camera is inside his head
    FX.hush(true)
    shot({ from = eye, look = look, fov = 50.0, fovTo = 34.0, ms = 3300, shake = 0.5, free = true })
    fadeIn(500)
    FX.sound('creak', { volume = 0.7 })
    hold(3300)

    local flat = vec3(look.x - eye.x, look.y - eye.y, 0.0)
    flat = flat / math.max(0.01, #flat)
    shot({ from = eye, look = eye + flat * 3.0 - UP * 0.2, fov = 52.0, ms = 1000, free = true })
    Stage.jolt(0.35)
    FX.sound('stinger_1', { volume = 1.3 })
    FX.flash('scare', 0.8)
    if face then SetEntityVisible(face, true, false) end
    hold(950, function(t)
        if not face then return end
        local close = math.min(1.0, t * 5.0)
        local spot = eye + flat * (1.7 - 1.2 * close + math.random() * 0.03)
        SetEntityCoordsNoOffset(face, spot.x, spot.y, eye.z - 0.68 - (1.0 - close) * 0.7, false, false, false)
        SetEntityHeading(face, GetHeadingFromVector_2d(-flat.x, -flat.y))
        DrawLightWithRange(eye.x, eye.y, eye.z + 0.25, 190, 215, 255, 2.4, 6.0)
    end)
    if explains and config.softCuts then Stage.still(true) else ui('black', { on = true }) end
    if explains then ui('caption') end
    FX.delete(face)
    SetEntityVisible(lead, true, false)
    FX.sound('heartbeat_loop', { volume = 0.8, rate = 1.7 })
    hold(400)
    FX.hush(false)
end

local function theMind()
    Stage.shovel(nil)
    plot(nil)
    Stage.moonlight()
    local lead, stand = Stage.lead, open(1.8, -4.0)
    Stage.put(lead, stand, at(1.8, -12.0))
    local crowd, models = {}, FX.models(assets.peds.zombies)
    for i = 1, 6 do
        local a = i / 6 * math.pi * 2 + 0.4
        local spot = #models > 0 and open(1.8 + math.cos(a) * 5.0, -4.0 + math.sin(a) * 5.0)
        local ped = spot and zombie(spot, stand, i)
        if ped then
            Stage.put(ped, spot, stand)
            FreezeEntityPosition(ped, true)
            SetEntityVisible(ped, false, false)
            crowd[#crowd + 1] = ped
        end
    end

    local front = at(1.8, -12.0) - stand
    front = front / math.max(0.01, #front)
    local double = Stage.double()
    if double then
        Stage.put(double, stand - vec3(front.x, front.y, 0.0) * 1.5, stand)
        SetEntityVisible(double, false, false)
    end
    FX.dread(50)
    shot({ from = up(stand + front * 2.5, 1.5), to = up(stand + front * 2.0, 1.55), look = Stage.chest(lead, 0.5), fov = 38.0, ms = 8500 })
    fadeIn(600)
    FX.sound('whisper_1', { pan = -0.9, volume = 0.8, rate = 0.85 })
    caption('Rob too many graves and it stays with you', 'The dread follows the character through relogs and restarts.', 5200)
    hold(2600)
    if double then SetEntityVisible(double, true, false) end
    FX.sound('breath', { volume = 1.0 })
    FX.flash('cold', 0.5)
    hold(2600)

    settle()

    if double then SetEntityVisible(double, false, false) end
    for i = 1, #crowd do SetEntityVisible(crowd[i], true, false) end
    FX.warp(8500)
    FX.sound('whisper_2', { volume = 0.9 })
    shot({ from = up(stand + front * 2.6, 3.4), to = up(stand + front * 1.0 - vec3(front.y, -front.x, 0.0) * 2.6, 3.0), look = up(stand, 0.8), fov = 62.0, ms = 9000 })
    caption('Then they start seeing things', 'Hallucinations follow them all over the map, and only they can see them. It does not wear off by itself.')
    hold(4000)
    FX.sound('whisper_3', { volume = 0.8, pan = 0.8 })
    settle()

    -- the cure, and who decides where it is sold
    for i = 1, #crowd do FX.delete(crowd[i]) end
    FX.dread(0)
    shot({ from = up(stand + front * 2.3, 1.5), to = up(stand + front * 1.8, 1.55), look = Stage.chest(lead, 0.5), fov = 40.0, ms = 19000 })
    caption('The cure is antipsychotics', 'Players have to get hold of the pills. One stops the hallucinations.')
    ui('loot', { items = { { 'antipsychotics', 'Antipsychotics', 'uncommon', 'Stops hallucinations' } } })
    hold(1400)
    local here = GetEntityCoords(lead)
    local bottle = FX.object(FX.model(assets.props.pills), here.x, here.y, here.z - 3.0)
    if bottle then
        SetEntityCollision(bottle, false, false)
        AttachEntityToEntity(bottle, lead, GetPedBoneIndex(lead, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
    end
    FX.anim(lead, 'mp_suicide', 'pill', 48, 2500)
    SetTimeout(2600, function() FX.delete(bottle) end)
    settle()
    caption('Where they get them is up to you', 'Pharmacies, shops, loot, EMS, anywhere you like. Nothing sells them until you set it up.')
    ui('loot', { items = config.pillSources })
    fadeOut(500)
    ui('loot')
    if double and DoesEntityExist(double) then DeleteEntity(double) end
end

---client/show.lua brings him out, the way it does for somebody who walks up to another player's scene.
local function theActor()
    Stage.shovel(nil)
    plot({ progress = 1.0, opened = true })
    Stage.moonlight()
    local lead = Stage.lead
    local stand, spot = open(1.8, -1.8), open(1.0, -5.0)
    Stage.put(lead, stand, spot)
    Stage.standIn(stand) -- he talks to whoever this is
    local show = { kind = 'zombie', x = spot.x, y = spot.y, z = spot.z, heading = Stage.heading(spot, stand) }
    local function tell(what, detail) TriggerEvent('cr_graverobbing:client:show', -1, show, what, detail) end

    local across = stand - spot
    local reach = math.max(0.01, #across)
    across = across / reach
    local side = vec3(across.y, -across.x, 0.0)
    Stage.light('him', up(spot + across * 1.4 + side * 1.2, 2.0), 170, 185, 215, 6.0, 1.6)
    FX.dread(0)
    FX.hush(true)
    shot({ from = up(spot + across * 2.6, 0.8), to = up(spot + across * 2.3, 1.1), look = up(spot, 0.3), lookTo = up(spot, 1.2), fov = 46.0, ms = 6000 })
    tell('enter')
    hold(500)
    fadeIn(300)
    caption('Not everything that climbs out wants to eat you', nil, 4500)
    hold(5600)
    tell('line', 'GENERIC_HI')
    shot({ from = up(spot + across * (reach / 2) + side * 3.1, 1.5), to = up(spot + across * (reach / 2) + side * 2.7, 1.5), look = up(spot + across * (reach / 2), 1.15), fov = 46.0, ms = 7000 })
    hold(1900)
    Stage.say('GENERIC_SHOCKED_HIGH')
    hold(1300)
    caption('The Vinewood Zombie wants $20', 'Pay him, or refuse. The choice is the player\'s.', 5500)
    hold(900)
    ui('choice', { options = { { 'E', 'Give him $20' }, { 'G', 'Refuse' } } })
    hold(4600)
    shot({ from = up(spot + across * 1.7 + side * 0.9, 1.55), to = up(spot + across * 1.4 + side * 0.6, 1.6), look = up(spot, 1.4), fov = 40.0, ms = 9000 })
    -- the video stops here on purpose: what either answer leads to is kept as a surprise, for owners too
    caption('What happens next? We\'re not telling', 'Try him yourself from the admin panel, and try both answers.', 5500)
    hold(6500)
    settle()
    ui('choice', {})
    tell('quiet')
    fadeOut(500)
    tell('leave', false)
    FX.hush(false)
end

---The real admin panel, with this server's own settings in it.
local function thePanel()
    plot(nil)
    local data = lib.callback.await('cr_graverobbing:admin:open', false)
    if not data or data.error then
        return lib.print.warn('the admin panel did not open, so that scene was left out')
    end
    data.minorScares = { 'whisper', 'knock', 'apparition', 'crows', 'light', 'steps' }
    ui('wide', { on = false })
    shot({ from = at(4.0, -9.0, 2.2), to = at(3.0, -8.0, 2.0), look = at(0.0, 0.0, 0.8), fov = 44.0, ms = 42000 })
    SendNUIMessage({ action = 'open', data = data })
    ui('page', { id = 'general', ms = 3400 })
    hold(300)
    fadeIn(500)
    local tour = {
        { 'general', 'Everything is set in game', 'No config editing, no restarts' },
        { 'loot', 'Your loot, your odds', 'Any item in ox_inventory' },
        { 'scares', 'As gentle or as cruel as you like', 'Every scare has its own chance, and can be switched off' },
        { 'scares', 'Try the scares yourself', 'Type /graveadmin, open Scares and press one. It plays on you straight away.', demo = 'Jump scare', ms = 10500 },
        { 'scares', 'Start with the Vinewood Zombie', 'Press his button, then see what he does when you pay and when you refuse.', demo = 'Vinewood Zombie', ms = 10500 },
        { 'cemeteries', 'Works on custom maps', 'Add cemeteries, and mark or place the graves yourself' },
    }
    for _, stop in ipairs(tour) do
        local ms = stop.ms or 7500
        if stop.demo then ui('demo', { id = stop[1], button = stop.demo }) else ui('page', { id = stop[1], ms = ms - 300 }) end
        ui('caption', { title = stop[2], text = stop[3], ms = ms, low = true })
        hold(ms)
    end
    fadeOut(500)
    SendNUIMessage({ action = 'close' })
    hold(100)
    ui('wide', { on = true })
end

local function credits()
    plot(nil)
    Stage.shovel(nil)
    shot({ from = at(4.0, -12.0, 4.0), to = at(8.0, -22.0, 12.0), look = at(0.0, 1.0, 0.5), fov = 44.0, ms = 13000, free = true })
    Stage.light('stones', at(1.0, -3.0, 3.0), 120, 150, 210, 10.0, 1.4)
    FX.dread(30)
    fadeIn(300)
    bell()
    ui('title', { title = 'Grave robbing', text = 'Free and open source.', small = config.link, dim = true, ms = 11000 })
    hold(12300)
    fadeOut(250)
    FX.dread(0)
end

--------------------------------------------------------------------------------
-- The players' video. Nothing that lives in the ground is seen.
--------------------------------------------------------------------------------

local function teaserDig()
    plot({ progress = 0.05 })
    montage(function() caption('Bring a shovel and a flashlight', 'It gets very dark out there. Somebody you trust helps too.', 6500) end)
    fadeOut(500)
end

---What there is to be had. The coffin is open, but nobody looks in.
local function finds()
    Stage.shovel(nil)
    plot({ progress = 1.0, opened = true })
    Stage.moonlight()
    kneel(at(0.0, 0.0), workSpot())
    shot({ from = at(-1.6, -1.5, 1.0), to = at(-1.3, -1.0, 1.1), look = at(0.9, 0.0, 0.6), fov = 44.0, ms = 10000 })
    fadeIn(500)
    FX.sound('dirt', { volume = 0.4, rate = 1.2 })
    caption('Some people were buried with nice things', 'Old coins, gold, keepsakes. What you dig up, you keep.', 6500)
    hold(1200)
    ui('loot', { items = config.playerLoot })
    hold(#config.playerLoot * 420)
    FX.sound('treasure', { volume = 0.9 })
    hold(3600)
    fadeOut(700)
    ui('loot')
end

---He is not alone, and that is all anybody gets to know.
local function watched()
    toWork('dig')
    plot({ progress = 0.5 })
    FX.dict('random@burial')
    local lead = Stage.lead
    shot({ from = at(-1.5, -1.9, 0.9), to = at(-1.2, -1.6, 1.0), look = at(0.9, 0.0, 0.8), fov = 40.0, ms = 7000 })
    FX.dread(55)
    fadeIn(400)
    scoop({ progress = 0.5 })
    hitWood()
    hold(900)
    Stage.shovel('back')
    FX.hush(true)
    hold(1700)
    -- something answers from below
    for _ = 1, 3 do
        FX.sound('knock', { volume = 1.0 })
        Stage.jolt(0.04)
        hold(620)
    end
    caption('Something knocked back', nil, 3000)
    FX.anim(lead, 'reaction@back_away@m', '0', 0, 1600)
    hold(2600)

    -- and from out here, somebody is looking at him
    ClearPedTasks(lead)
    Stage.put(lead, open(1.7, -1.4), at(0.0, 0.0))
    local spot = open(2.4, -11.0)
    local toward = GetEntityCoords(lead) - spot
    toward = vec3(toward.x, toward.y, 0.0) / math.max(0.01, #vec3(toward.x, toward.y, 0.0))
    local from = GetGameTimer()
    shot({ from = up(spot, 1.2), to = up(spot + toward * 6.4, 1.45), look = Stage.chest(lead, 0.4), fov = 44.0, ms = 6200, shake = 0.9 })
    FX.sound('steps', { volume = 0.9, range = 18.0, coords = function()
        return up(spot + toward * (6.0 * math.min(1.0, (GetGameTimer() - from) / 6200)), 0.5)
    end })
    hold(2600)
    FX.sound('breath', { volume = 0.9 })
    hold(1700)
    TaskTurnPedToFaceCoord(lead, spot.x, spot.y, spot.z, 1200) -- he turns round
    hold(1400)
    FX.sound('whisper_3', { volume = 0.9 })
    ui('black', { on = true }) -- before he sees it, and before anybody else does
    hold(1500)
    FX.hush(false)
end

local function theLastBlow()
    Stage.put(Stage.lead, workSpot(), at(0.0, 0.0))
    Stage.moonlight()
    plot({ progress = 1.0 })
    raiseShovel()
    shot({ from = at(-0.9, -2.4, 0.9), to = at(-0.8, -2.0, 1.0), look = at(0.4, 0.0, 0.75), fov = 46.0, ms = 6000 })
    FX.dread(80)
    fadeIn(400)
    caption('Some lids are shut for a reason', nil, 3000)
    strike(900)
    splinters()
    strike(700)
    splinters()
    strike(900)
    splinters(true)
    ui('black', { on = true }) -- on the blow, so what is inside stays a question
    ui('caption')
    FX.dread(0)
    Stage.shovel(nil)
    ClearPedTasksImmediately(Stage.lead)
    hold(1300)
    FX.sound('creak', { volume = 1.0 })
    hold(2300)
    FX.sound('whisper_2', { volume = 0.8, pan = 0.7 })
    hold(1700)
end

local function invitation()
    bell()
    hold(400)
    ui('title', { title = 'What will you dig up?', text = config.playersOutro, small = config.serverName, ms = 6000 })
    hold(7400)
end

---Marks the owners' scenes, so they take the time to explain.
local function explained(scenes, on)
    for _, scene in ipairs(scenes) do
        local run = scene.run
        scene.run = function()
            explains, readBy = on, 0
            run()
        end
    end
    return scenes
end

return {
    owners = {
        joined = true,
        name = 'For server owners', about = 'Shows the scares, the secrets and the admin panel, and how to try them',
        scenes = explained({
            { name = 'Spoiler warning', run = warning },
            { name = 'Title', run = function() establish('Grave robbing', 'A horror script for FiveM roleplay servers') end },
            { name = 'He arrives', run = function() arrive('Pick a grave, any grave', 'Any headstone in the cemetery will do, once it is dark.') end },
            { name = 'Digging', run = skillTest },
            { name = 'Breaking the lid', run = toTheLid },
            { name = 'Loot', run = greed },
            { name = 'The body and the selfie', run = theBody },
            { name = 'Zombies and the crucifix', run = theDeadRise },
            { name = 'The ghost', run = theGhost },
            { name = 'Jump scare', run = theFright },
            { name = 'Hallucinations', run = theMind },
            { name = 'The Vinewood Zombie', run = theActor },
            { name = 'Admin panel', run = thePanel },
            { name = 'End title', run = credits },
        }, true),
    },
    players = {
        name = 'For players', about = 'A short teaser that gives nothing away',
        scenes = explained({
            { name = 'Title', run = function() establish('Introducing grave robbing', 'Looking for some great finds? The dead don\'t need them anymore... or do they?', nil, 3000) end },
            { name = 'He arrives', run = function() arrive('Visit in daylight', 'After dark, management takes no responsibility for what you see, or for what sees you.') end },
            { name = 'Digging', run = teaserDig },
            { name = 'The finds', run = finds },
            { name = 'Not alone', run = watched },
            { name = 'The lid', run = theLastBlow },
            { name = 'End title', run = invitation },
        }, false),
    },
}
