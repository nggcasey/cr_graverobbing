-- Works out which grave the player means.
local assets = require 'config.client'
local State = require 'client.state'

local Detect = {}

local isStone = {}
for i = 1, #assets.gravestones do isStone[joaat(assets.gravestones[i]) & 0xffffffff] = true end

local SPACING = 1.7 -- rows of headstones are split into graves this far apart

local function modelOf(entity)
    if not entity or entity == 0 then return end
    local ok, model = pcall(GetEntityModel, entity)
    return ok and model and model ~= 0 and model & 0xffffffff or nil
end

---Snaps a point on a row of headstones to one grave, so every client agrees on where it is.
function Detect.fromEntity(entity, hit)
    local model = modelOf(entity)
    if not model or not isStone[model] then return end

    local offset = GetOffsetFromEntityGivenWorldCoords(entity, hit.x, hit.y, hit.z)
    local min, max = GetModelDimensions(model)
    local width = max.x - min.x
    if width < SPACING * 1.4 then
        return GetOffsetFromEntityInWorldCoords(entity, (min.x + max.x) / 2, 0.0, 0.0)
    end

    local slots = math.max(1, math.floor(width / SPACING + 0.5))
    local slot = math.max(0, math.min(slots - 1, math.floor((offset.x - min.x) / width * slots)))
    return GetOffsetFromEntityInWorldCoords(entity, min.x + (slot + 0.5) * width / slots, 0.0, 0.0)
end

local function probe(from, to)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 | 16 | 256, cache.ped, 4)
    local _, hit, point, normal, entity = GetShapeTestResult(handle)
    return hit == 1 or hit == true, point, normal, entity
end

---Looks for a headstone in front of the player. A known model always counts;
---otherwise anything solid and headstone-sized does, for custom map cemeteries.
---@return vector3?
function Detect.ahead()
    local origin = GetEntityCoords(cache.ped)
    local forward = GetEntityForwardVector(cache.ped)

    for _, height in ipairs({ -0.55, -0.25, 0.1 }) do
        local from = vec3(origin.x, origin.y, origin.z + height)
        local hit, point, normal, entity = probe(from, from + forward * 3.0)
        if hit then
            local grave = Detect.fromEntity(entity, point)
            if grave then return grave end

            local above = vec3(origin.x, origin.y, origin.z + 1.3)
            local tooTall = probe(above, above + forward * 3.2)
            local ok, kind = pcall(GetEntityType, entity)
            if not tooTall and math.abs(normal.z) < 0.5 and not (ok and (kind == 1 or kind == 2)) then
                return vec3(point.x, point.y, origin.z - 1.0)
            end
        end
    end
end

---@return table? cemetery
function Detect.cemeteryAt(coords)
    local list = State.config and State.config.cemeteries or {}
    for i = 1, #list do
        local c = list[i]
        if c.enabled and #(vec2(coords.x, coords.y) - vec2(c.x, c.y)) <= c.radius and math.abs(coords.z - c.z) < 80.0 then return c end
    end
end

---@return table? grave saved grave closest to a point
function Detect.savedNear(coords, range)
    local best, bestDistance
    local list = State.config and State.config.graves or {}
    for i = 1, #list do
        local distance = #(coords - vec3(list[i].x, list[i].y, list[i].z))
        if distance <= range and (not bestDistance or distance < bestDistance) then best, bestDistance = list[i], distance end
    end
    return best
end

return Detect
