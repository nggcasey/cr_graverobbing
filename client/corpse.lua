--[[
    The dead that come out of the coffins. An entry of `peds.bodies` in config/client.lua is either the name of a ped,
    or a look: a freemode character in burial clothes with a rotten head. Paint on the face only made them look like
    clowns with healthy hands, so the head is one of the game's own masks, and gloves and sleeves hide the rest.
]]
local assets = require 'config.client'
local State = require 'client.state'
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

local stinking = {} ---@type table<number, { effects: number[], flies: table<number, number> }> by ped

---Single flies passing by, now and then, each from its own side to the other. On, off and how loud is under Immersion.
local function buzz(ped, stench)
    CreateThread(function()
        while stinking[ped] == stench and DoesEntityExist(ped) do
            local at = GetPedBoneCoords(ped, 24818, 0.0, 0.0, 0.0)
            local set = State.config and State.config.immersion
            local near = set and set.flies and set.fliesVolume > 0 and #(GetEntityCoords(cache.ped) - at) < 12.0
            if near then
                local angle, start = math.random() * 2 * math.pi, GetGameTimer()
                local way, height = vec3(math.cos(angle), math.sin(angle), 0.0), 0.3 + math.random() * 0.9
                FX.sound('fly_' .. math.random(5), {
                    volume = set.fliesVolume / 100 * (0.7 + math.random() * 0.5), rate = 0.9 + math.random() * 0.25, range = 12.0,
                    coords = function()
                        local along = math.min(1.0, (GetGameTimer() - start) / 1100) * 2.4 - 1.2
                        return vec3(at.x + way.x * along - way.y * 0.4, at.y + way.y * along + way.x * 0.4, at.z + height)
                    end,
                })
            end
            Wait(near and math.random(300, 1500) or 1000)
        end
    end)
end

---Flies, bad air and buzzing around a body that lies where it will stay.
function Corpse.reek(ped)
    if not assets.smell or stinking[ped] then return end
    local stench = { effects = {}, flies = {} }
    stinking[ped] = stench
    for _, effect in ipairs(assets.smell) do
        local at = GetPedBoneCoords(ped, effect[3], 0.0, 0.0, 0.0)
        local handle = FX.linger(effect[1], effect[2], vec3(at.x, at.y, at.z + effect[4]), effect[5], effect[6])
        stench.effects[#stench.effects + 1] = handle
        if handle and effect[2]:find('fly') then stench.flies[handle] = effect[5] end
    end
    if stinking[ped] ~= stench then -- taken away while the effects were loading
        for _, handle in ipairs(stench.effects) do StopParticleFxLooped(handle, false) end
        return
    end
    buzz(ped, stench)
end

---Keeps the flies small and close to the body for a photo, or lets them go again.
function Corpse.calm(ped, on)
    local stench = ped and stinking[ped]
    if not stench then return end
    for handle, scale in pairs(stench.flies) do SetParticleFxLoopedScale(handle, scale * (on and 0.4 or 1.0)) end
end

---Call this before the body goes.
function Corpse.air(ped)
    local stench = ped and stinking[ped]
    if not stench then return end
    stinking[ped] = nil
    for _, handle in ipairs(stench.effects) do StopParticleFxLooped(handle, false) end
    stench.effects, stench.flies = {}, {}
end

---The smell hits the player. Others see it too.
function Corpse.retch(ped)
    if not assets.smell then return end
    FX.anim(ped, 'timetable@gardener@smoking_joint', 'idle_cough', 48, 2800)
    FX.sound('breath', { volume = 0.5, rate = 1.3 })
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then return end
    for ped in pairs(stinking) do Corpse.air(ped) end
end)

---@param entry string|table|number a corpse from the list, or any ped model
---@return number? ped not dressed yet
function Corpse.create(entry, x, y, z, heading)
    return FX.ped(type(entry) == 'number' and entry or modelOf(entry), x, y, z, heading)
end

return Corpse
