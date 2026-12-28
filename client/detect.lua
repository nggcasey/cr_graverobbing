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

local HALF_LONG, HALF_WIDE = 1.2, 0.5 -- the coffin and the edge of its hole

---What is in the way of a coffin here: plinths, neighbouring stones, walls, trees. 0 is open ground.
---@param dx number direction from the headstone to the coffin
---@param limit number stops counting once it is this bad
local function clutter(x, y, z, dx, dy, limit)
    local score, grid = 0, {}
    local function at(long, wide) return x + dx * long - dy * wide, y + dy * long + dx * wide end

    -- from above: anything that is an object, or that sticks out of the slope the ground makes here
    local mean, long, wide, longSum, wideSum = 0.0, 0.0, 0.0, 0.0, 0.0
    for i = -2, 2 do
        for j = -1, 1 do
            local l, w = i / 2 * HALF_LONG, j * HALF_WIDE
            local px, py = at(l, w)
            local hit, point, _, entity = probe(vec3(px, py, z + 1.8), vec3(px, py, z - 4.0))
            local ok, kind = pcall(GetEntityType, entity)
            if not hit or (ok and kind == 3) then score = score + 10 end
            local height = hit and point.z or z - 1.0
            grid[#grid + 1] = { l, w, height }
            mean, long, wide = mean + height / 15, long + height * l, wide + height * w
            longSum, wideSum = longSum + l * l, wideSum + w * w
        end
    end
    if score >= limit then return score end
    long, wide = long / longSum, wide / wideSum
    local function plane(l, w) return mean + long * l + wide * w end
    for i = 1, #grid do
        if math.abs(grid[i][3] - plane(grid[i][1], grid[i][2])) > 0.09 then score = score + 10 end
    end
    if math.abs(mean - (z - 1.0)) > 1.2 or math.abs(long) > 0.6 or math.abs(wide) > 0.6 then score = score + 30 end
    if score >= limit then return score end

    -- from the side: thin things that stand between those points
    local function across(l1, w1, l2, w2, height, cost)
        local ax, ay = at(l1, w1)
        local bx, by = at(l2, w2)
        local a, b = vec3(ax, ay, plane(l1, w1) + height), vec3(bx, by, plane(l2, w2) + height)
        if probe(a, b) or probe(b, a) then score = score + cost end
    end
    for j = -1, 1 do across(-HALF_LONG, j * HALF_WIDE, HALF_LONG, j * HALF_WIDE, 0.3, 10) end
    for i = -2, 2 do across(i / 2 * HALF_LONG, -HALF_WIDE, i / 2 * HALF_LONG, HALF_WIDE, 0.3, 10) end
    -- room for the digger on one side and the dirt on the other is nice to have
    across(0.0, HALF_WIDE, 0.0, 1.4, 0.4, 1)
    across(0.0, -HALF_WIDE, 0.0, -1.4, 0.4, 1)
    return score
end

---Finds open ground for the coffin, as close to the headstone as it fits. The server only accepts it near the grave.
---@param grave vector3|table
---@return { x: number, y: number }?
function Detect.spot(grave)
    local here = GetEntityCoords(cache.ped)
    local dx, dy = here.x - grave.x, here.y - grave.y
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.3 then return end
    dx, dy = dx / length, dy / length

    -- straight out from the face of the stone, whatever angle the player stands at
    for _, height in ipairs({ -0.5, -0.1, 0.3 }) do
        local hit, _, normal = probe(vec3(here.x, here.y, here.z + height), vec3(grave.x, grave.y, here.z + height))
        local flat = hit and math.sqrt(normal.x * normal.x + normal.y * normal.y) or 0.0
        if flat > 0.7 and (normal.x * dx + normal.y * dy) / flat > 0.5 then
            dx, dy = normal.x / flat, normal.y / flat
            break
        end
    end

    local tries = {}
    for step = 0, 10 do
        for _, angle in ipairs({ 0, 15, -15, 30, -30, 50, -50, 75, -75 }) do
            tries[#tries + 1] = { distance = 1.35 + step * 0.25, angle = math.rad(angle), cost = step * 0.5 + math.abs(angle) / 30 }
        end
    end
    table.sort(tries, function(a, b) return a.cost < b.cost end)

    local best, bestScore
    for i = 1, #tries do
        local try = tries[i]
        if bestScore and try.cost >= bestScore then break end
        local c, s = math.cos(try.angle), math.sin(try.angle)
        local tx, ty = dx * c - dy * s, dx * s + dy * c
        local x, y = grave.x + tx * try.distance, grave.y + ty * try.distance
        local score = try.cost + clutter(x, y, here.z, tx, ty, (bestScore or math.huge) - try.cost)
        if not bestScore or score < bestScore then best, bestScore = { x = x, y = y }, score end
        if i % 6 == 0 then Wait(0) end
    end
    return best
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
