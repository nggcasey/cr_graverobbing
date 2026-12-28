--[[
    The dead that come out of the coffins. An entry of `peds.bodies` in config/client.lua is either the name of a ped,
    or a look: a freemode character in burial clothes with a rotten head. Paint on the face only made them look like
    clowns with healthy hands, so the head is one of the game's own masks, and gloves and sleeves hide the rest.
]]
local assets = require 'config.client'
local FX = require 'client.fx'

local Corpse = {}

local MODELS = { male = 'mp_m_freemode_01', female = 'mp_f_freemode_01' }
local MASK, HAIR = 1, 2

---@return number model
local function modelOf(entry)
    return joaat(type(entry) == 'table' and MODELS[entry.body] or entry)
end

function Corpse.exists(entry)
    local model = modelOf(entry)
    return IsModelInCdimage(model) and IsModelValid(model)
end

---The corpses this game build has. The order is the same for everybody, so a number means the same corpse to all.
function Corpse.list()
    local found = {}
    for _, entry in ipairs(assets.peds.bodies) do
        if Corpse.exists(entry) then found[#found + 1] = entry end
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
    SetPedHeadBlendData(ped, 0, 0, 0, 0, 0, 0, 0.0, 0.0, 0.0, false) -- the plain head, which every mask fits
    local limit = GetGameTimer() + 3000
    while DoesEntityExist(ped) and not HasPedHeadBlendFinished(ped) and GetGameTimer() < limit do Wait(0) end
    if not DoesEntityExist(ped) then return end

    SetPedEyeColor(ped, 31) -- zombie, for the masks with open eyes
    SetPedComponentVariation(ped, HAIR, 0, 0, 0)
    SetPedComponentVariation(ped, MASK, look.head[1], look.head[2], 0)
    for component, piece in pairs(look.clothes) do SetPedComponentVariation(ped, component, piece[1], piece[2], 0) end
    ApplyPedDamagePack(ped, 'Dirt_Mud', 0.0, 1.0) -- years underground
    ApplyPedDamagePack(ped, 'SCR_Dumpster', 0.0, 1.0)
end

---Gives them the face of the dead, so they do not blink.
function Corpse.still(ped)
    SetFacialIdleAnimOverride(ped, 'dead_1', 0)
end

---@param entry string|table|number a corpse from the list, or any ped model
---@return number? ped not dressed yet
function Corpse.create(entry, x, y, z, heading)
    return FX.ped(type(entry) == 'number' and entry or modelOf(entry), x, y, z, heading)
end

return Corpse
