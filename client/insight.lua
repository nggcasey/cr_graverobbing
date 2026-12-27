-- What the Vinewood Zombie leaves in the player's head: which grave is worth opening.
-- The server picks the grave and decides what is in it. This only shows the way.
local State = require 'client.state'
local FX = require 'client.fx'
local Detect = require 'client.detect'

local Insight = {}

local run, blip = 0, nil
local GLOW_RANGE = 45.0

local function dead() return IsPedDeadOrDying(cache.ped, true) end

---A faint light on the headstone, only on this client.
local function glow(tip, id)
    while run == id do
        if #(GetEntityCoords(cache.ped) - vec3(tip.x, tip.y, tip.z)) < GLOW_RANGE then
            local pulse = 0.5 + 0.5 * math.sin(GetGameTimer() / 700)
            DrawLightWithRange(tip.x, tip.y, tip.z + 0.9, 110, 255, 150, 3.5, 0.6 + pulse * 1.8)
            Wait(0)
        else
            Wait(1000)
        end
    end
end

---@param tip? { x?: number, y?: number, z?: number, any?: boolean } nil forgets it
function Insight.set(tip)
    run = run + 1
    if blip then RemoveBlip(blip) end
    blip = nil
    if not tip or not tip.x then return end

    blip = AddBlipForCoord(tip.x, tip.y, tip.z)
    SetBlipSprite(blip, 1)
    SetBlipColour(blip, 2)
    SetBlipScale(blip, 0.8)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(locale('tip_blip'))
    EndTextCommandSetBlipName(blip)

    local id = run
    CreateThread(function() glow(tip, id) end)
end

---Shows the grave through somebody else's eyes for a few seconds.
local function vision(tip)
    local here, at = GetEntityCoords(cache.ped), vec3(tip.x, tip.y, tip.z)
    local away = #(here - at)
    if cache.vehicle or away < 1.0 or away > 200.0 then return end

    local toward = (here - at) / away
    local cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', at.x + toward.x * 5.0, at.y + toward.y * 5.0, at.z + 2.2, 0.0, 0.0, 0.0, 50.0, false, 2)
    PointCamAtCoord(cam, at.x, at.y, at.z + 0.5)
    SetCamActive(cam, true)
    RenderScriptCams(true, true, 700, true, false)
    ShakeCam(cam, 'HAND_SHAKE', 0.6)

    local start, length = GetGameTimer(), 5000
    while GetGameTimer() - start < length and not State.threat and not dead() do
        DisableAllControlActions(0)
        SetCamFov(cam, 50.0 - 18.0 * (GetGameTimer() - start) / length)
        Wait(0)
    end
    RenderScriptCams(false, true, 700, true, false)
    DestroyCam(cam, false)
end

---The moment the thought arrives.
function Insight.reveal(tip)
    if not tip then return end
    Insight.set(tip)
    if State.threat or dead() then return end -- the marker is enough while running for your life
    FX.sound('whisper_1', { volume = 0.9 })
    FX.warp(5000)
    FX.subtitle(locale(tip.x and 'tip_vision' or 'tip_any'), 8000)
    if tip.x then vision(tip) end
end

---@param why? 'found'|'moved'
RegisterNetEvent('cr_graverobbing:client:tip', function(tip, why)
    Insight.set(tip)
    if not why then return end
    Wait(2500)
    if State.threat then return end
    FX.sound('whisper_2', { volume = 0.6 })
    FX.subtitle(locale('tip_' .. why), 6000)
end)

---Headstones around the player for the server to choose from.
---@return vector3[]
function Insight.candidates()
    local ok, found = pcall(Detect.scan)
    if ok then return found end
    lib.print.warn(('could not look for headstones: %s'):format(found))
    return {}
end

return Insight
