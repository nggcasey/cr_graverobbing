--[[
    The dead that come out of the coffins. An entry of `peds.bodies` in config/client.lua is either the name of a ped,
    or a look: a freemode character with its own face, eyes, paint and burial clothes.
]]
local assets = require 'config.client'
local FX = require 'client.fx'

local Corpse = {}

local MODELS = { male = 'mp_m_freemode_01', female = 'mp_f_freemode_01' }
local BLEMISHES, EYEBROWS, AGEING, PAINT, COMPLEXION = 0, 2, 3, 4, 6

-- hollow cheeks, thin lips and a thin neck; see SetPedFaceFeature
local GAUNT = { [0] = -0.6, [8] = -0.4, [9] = 0.5, [10] = 1.0, [12] = 1.0, [13] = -0.4, [19] = -1.0 }

local gray

---The palette differs per game build, so this looks for the colour closest to a dull gray.
local function grayHair()
    if gray then return gray end
    local best = math.huge
    for i = 0, GetNumHairColors() - 1 do
        local r, g, b = GetPedHairRgbColor(i)
        local off = math.max(r, g, b) - math.min(r, g, b) + math.abs((r + g + b) / 3 - 130) * 0.5
        if off < best then gray, best = i, off end
    end
    return gray or 0
end

---@return number model
local function modelOf(entry)
    return joaat(type(entry) == 'table' and MODELS[entry.body] or entry)
end

---The corpses this game build has. The order is the same for everybody, so a number means the same corpse to all.
function Corpse.list()
    local found = {}
    for _, entry in ipairs(assets.peds.bodies) do
        local model = modelOf(entry)
        if IsModelInCdimage(model) and IsModelValid(model) then found[#found + 1] = entry end
    end
    return found
end

---@param number number the one the server picked
function Corpse.pick(number)
    local list = Corpse.list()
    return #list > 0 and list[number % #list + 1] or nil
end

---Turns a freemode character into the look. Does nothing to other peds. Can take a moment, so keep the ped hidden.
function Corpse.dress(ped, look)
    if type(look) ~= 'table' then return end
    SetPedDefaultComponentVariation(ped)
    SetPedHeadBlendData(ped, look.mother, look.father, 0, look.mother, look.father, 0, look.body == 'male' and 0.8 or 0.2, 0.5, 0.0, false)
    local limit = GetGameTimer() + 3000
    while DoesEntityExist(ped) and not HasPedHeadBlendFinished(ped) and GetGameTimer() < limit do Wait(0) end
    if not DoesEntityExist(ped) then return end

    for feature, scale in pairs(GAUNT) do SetPedFaceFeature(ped, feature, scale) end
    SetPedEyeColor(ped, look.eyes)
    SetPedHeadOverlay(ped, BLEMISHES, 15, 0.9)                  -- dark around the eyes
    SetPedHeadOverlay(ped, AGEING, look.old and 14 or 13, 1.0)  -- lines, or sunken eyes
    SetPedHeadOverlay(ped, COMPLEXION, 11, 1.0)                 -- no blood left in the face
    SetPedHeadOverlay(ped, EYEBROWS, 255, 0.0)
    SetPedHeadOverlay(ped, PAINT, look.paint[1], look.paint[2])

    for component, piece in pairs(look.clothes) do SetPedComponentVariation(ped, component, piece[1], piece[2], 0) end
    SetPedComponentVariation(ped, 2, look.hair, 0, 0)
    local colour = grayHair()
    SetPedHairColor(ped, colour, colour)
    ApplyPedDamagePack(ped, 'SCR_Dumpster', 0.0, 1.0) -- filth
end

---@param entry string|table|number a corpse from the list, or any ped model
---@return number? ped not dressed yet
function Corpse.create(entry, x, y, z, heading)
    return FX.ped(type(entry) == 'number' and entry or modelOf(entry), x, y, z, heading)
end

return Corpse
