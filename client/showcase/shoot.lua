--[[
    Films the two showcase videos, from the Showcase page of the admin panel. It only plays them; the admin records
    the screen. client/admin.lua loads this the first time somebody opens that page.
]]
local config = require 'config.showcase'
local Stage = require 'client.showcase.stage'
local cuts = require 'client.showcase.scenes'

local Showcase = {}

local ready ---@type table? what the page said once it had started

RegisterNUICallback('showcaseReady', function(body, reply)
    ready = body
    reply({})
end)

local function tell(text, kind) lib.notify({ title = locale('showcase_title'), description = text, type = kind or 'inform', duration = 7000 }) end
Showcase.tell = tell

--------------------------------------------------------------------------------
-- Options, kept on this admin's own computer. What they leave alone comes from config/showcase.lua.
--------------------------------------------------------------------------------

local SAVED = 'showcase_options'
local WEATHER = { 'FOGGY', 'OVERCAST', 'CLEARING', 'THUNDER', 'HALLOWEEN', 'CLEAR' }

local function line(value) return type(value) == 'string' and value:sub(1, 80) or nil end
local function between(low, high, whole)
    return function(value)
        value = tonumber(value)
        if not value then return end
        value = math.max(low, math.min(high, value))
        return whole and math.floor(value) or value + 0.0
    end
end

local CHECKS = {
    serverName = line, playersOutro = line, link = line,
    hour = between(0, 23, true), countdown = between(3, 20, true), volume = between(0, 100, true), extraLight = between(0, 3),
    weather = function(value) for i = 1, #WEATHER do if WEATHER[i] == value then return value end end end,
    softCuts = function(value) if type(value) == 'boolean' then return value end end,
}

local function use(options)
    if type(options) ~= 'table' then return end
    for key, check in pairs(CHECKS) do
        local value = check(options[key])
        if value ~= nil then config[key] = value end
    end
end

local function options()
    local list = {}
    for key in pairs(CHECKS) do list[key] = config[key] end
    return list
end

local saved = GetResourceKvpString(SAVED)
if saved then use(json.decode(saved)) end

function Showcase.setOptions(new)
    use(new)
    SetResourceKvp(SAVED, json.encode(options()))
    return { options = options() }
end

---What the page needs to draw itself.
function Showcase.info()
    local videos = {}
    for i, id in ipairs({ 'owners', 'players' }) do
        local cut, scenes = cuts[id], {}
        for n, scene in ipairs(cut.scenes) do scenes[n] = scene.name end
        videos[i] = { id = id, name = cut.name, about = cut.about, scenes = scenes }
    end
    return { videos = videos, options = options(), weather = WEATHER, grave = Stage.remembered() }
end

--------------------------------------------------------------------------------
-- Filming
--------------------------------------------------------------------------------

---Counts down on a black screen, so the recording can be started and the start cut off cleanly.
local function countdown(name)
    for left = config.countdown, 1, -1 do
        Stage.ui('slate', { number = left, text = ('%s. Start recording now. X stops the shoot.'):format(name) })
        Stage.hold(1000)
    end
    Stage.ui('slate')
    Stage.hold(1200)
end

---@param which 'owners'|'players'
---@param only? number just this scene
function Showcase.film(which, only)
    local cut = cuts[which]
    if not cut or Stage.playing then return end
    if cache.vehicle then return tell('Get out of the vehicle first.', 'error') end
    if not Stage.remembered() and not Stage.choose() then
        return tell('Stand close to a headstone with open ground in front of it, face it and try again.', 'error')
    end

    only = only and math.max(1, math.min(#cut.scenes, math.floor(only)))
    ready = nil
    Stage.ui('start')
    Stage.ui('black', { on = true })
    local ok, err = pcall(function()
        Stage.begin()
        local limit = GetGameTimer() + 10000
        while not ready and GetGameTimer() < limit do Stage.hold(50) end
        if not ready or not ready.alone then lib.print.warn('the other HUDs could not be hidden, so hide them yourself before recording') end
        countdown(cut.name)
        Stage.ui('wide', { on = true })
        local last = only or #cut.scenes
        for i = only or 1, last do
            cut.scenes[i].run()
            if i == last or not cut.joined or not config.softCuts then Stage.ui('black', { on = true, ms = Stage.held and 500 or nil }) end
            Stage.lights = {}
        end
        Stage.hold(1500)
    end)
    Stage.finish()
    if ok then return tell('That\'s a wrap. Stop recording.', 'success') end
    if err == 'called off' then return tell('Stopped.') end
    lib.print.error(('the showcase stopped: %s'):format(err))
    tell('Something went wrong. The error is in the F8 console.', 'error')
end

---Uses the headstone in front of the admin from now on.
function Showcase.chooseGrave() return not Stage.playing and Stage.choose() end

---Shows the robber in front of the player for a while.
function Showcase.look()
    if Stage.playing then return end
    local at = GetOffsetFromEntityInWorldCoords(cache.ped, 0.0, 2.2, 0.0)
    local spot = vec3(at.x, at.y, Stage.FX.land(at.x, at.y, at.z))
    local ped = Stage.cast(spot, (GetEntityHeading(cache.ped) + 180.0) % 360.0)
    if not ped then return tell('The robber could not be created.', 'error') end
    local stop = GetGameTimer() + 15000
    while GetGameTimer() < stop and not Stage.playing do
        DrawLightWithRange(at.x, at.y, at.z + 1.2, 255, 240, 220, 5.0, 1.5)
        SetEntityHeading(ped, GetEntityHeading(ped) + GetFrameTime() * 24.0)
        Wait(0)
    end
    Stage.FX.delete(ped)
end

AddEventHandler('onResourceStop', function(resource)
    if resource == cache.resource then Stage.finish() end
end)

return Showcase
