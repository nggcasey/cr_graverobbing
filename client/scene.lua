--[[
    The part everyone nearby sees: tools in hands, dug-up graves, coffins, bodies, dirt and light.
    The server sends plain numbers to players close by and each client builds its own props
    from them, so no networked objects are created and entity lockdown can stay on.
]]
local assets = require 'config.client'
local State = require 'client.state'
local FX = require 'client.fx'
local Hole = require 'client.hole'
local Corpse = require 'client.corpse'

local Scene = { list = {} }

local VIEW = 60.0
local TOOLS = {
    shovel = { { assets.props.shovel, 28422, 0.0, 0.0, 0.24 }, { assets.props.shovelDirt, 28422, 0.0, 0.0, 0.24 } },
    crowbar = { { assets.props.crowbar, 28422, 0.0, 0.0, 0.0 } },
    phone = { { assets.props.phone, 28422, 0.0, 0.0, 0.0 } }, -- for the others; client/selfie.lua gives the player their own
}

--------------------------------------------------------------------------------
-- Tools
--------------------------------------------------------------------------------

local held = {} ---@type table<number, { tool: string, ped: number, props: number[] }> by server id

local function removeTool(serverId)
    local entry = held[serverId]
    if not entry then return end
    held[serverId] = nil
    for i = 1, #entry.props do FX.delete(entry.props[i]) end
end

local BACK_BONE, BACK_TILT = 24818, 70.0 -- upper spine; degrees, 90 is straight up and down

---How the shovel should be held for what the ped is doing. In any other pose it would stick out sideways.
---@return 'dig'|'swing'|'back'
local function gripFor(ped)
    if IsEntityPlayingAnim(ped, 'melee@large_wpn@streamed_core', 'ground_attack_on_spot', 3) then return 'swing' end
    if IsEntityPlayingAnim(ped, 'random@burial', 'a_burial', 3) or IsEntityPlayingAnim(ped, 'random@burial', 'a_burial_stop', 3) then return 'dig' end
    return 'back'
end

local RIGHT_HAND, LEFT_HAND = 28422, 60309

local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

---Which way the shaft runs, from the left fist through the right one, as the right hand's bone sees it.
---Measured from the pose itself, so both hands are always on the handle. Nil while the hands are too close or too far apart.
local function shaftAim(ped)
    local hand = GetPedBoneCoords(ped, RIGHT_HAND, 0.0, 0.0, 0.0)
    local along = hand - GetPedBoneCoords(ped, LEFT_HAND, 0.0, 0.0, 0.0)
    local gap = #along
    if gap < 0.04 or gap > 0.7 then return end
    return vec3(
        dot(along, GetPedBoneCoords(ped, RIGHT_HAND, 1.0, 0.0, 0.0) - hand),
        dot(along, GetPedBoneCoords(ped, RIGHT_HAND, 0.0, 1.0, 0.0) - hand),
        dot(along, GetPedBoneCoords(ped, RIGHT_HAND, 0.0, 0.0, 1.0) - hand)
    ) / gap
end

---Offset and rotation that put the handle through both hands with the blade pointing along `aim`.
local function swingGrip(object, aim)
    local _, top = GetModelDimensions(GetEntityModel(object))
    local offset = aim * math.max(0.0, top.z - 0.35) -- the right hand sits this far below the top of the handle
    -- the model's own up axis runs from blade to handle, so it has to end up opposite to the aim
    local roll = math.deg(math.asin(math.max(-1.0, math.min(1.0, -aim.x))))
    return offset, vec3(math.deg(math.atan(aim.y, -aim.z)), roll, 0.0)
end

---Puts a tool in the hands, or slings the shovel across the back.
local function carry(entry, grip)
    local aim = grip == 'swing' and shaftAim(entry.ped) or nil
    if grip == 'swing' then
        if not aim then return end -- hands not on the handle yet; tried again in a moment
        if entry.grip == 'swing' and dot(aim, entry.aim) > 0.996 then return end -- still lined up
    end
    entry.grip, entry.aim = grip, aim
    local parts = TOOLS[entry.tool]
    for i = 1, #entry.props do
        local object, part = entry.props[i], parts[i]
        local bone, offset, rotation = part[2], vec3(part[3], part[4], part[5]), vec3(0.0, 0.0, 0.0)
        if grip == 'swing' then
            offset, rotation = swingGrip(entry.props[1], aim)
        elseif grip == 'back' then
            -- the middle of the shaft goes between the shoulder blades, wherever the model keeps its origin
            local min, max = GetModelDimensions(GetEntityModel(object))
            local tilt, cx, cz = math.rad(BACK_TILT), (min.x + max.x) / 2, (min.z + max.z) / 2
            bone, rotation = BACK_BONE, vec3(0.0, BACK_TILT, 0.0)
            offset = vec3(-0.05 - cz * math.sin(tilt) - cx * math.cos(tilt), -0.16 - max.y, cx * math.sin(tilt) - cz * math.cos(tilt))
        end
        DetachEntity(object, false, false)
        AttachEntityToEntity(object, entry.ped, GetPedBoneIndex(entry.ped, bone), offset.x, offset.y, offset.z, rotation.x, rotation.y, rotation.z, true, true, false, true, 2, true)
        if i > 1 then SetEntityVisible(object, grip == 'dig', false) end -- the dirt on the blade
    end
end

local function giveTool(serverId, tool, ped)
    removeTool(serverId)
    local parts = TOOLS[tool]
    if not parts then return end

    local entry = { tool = tool, ped = ped, props = {} }
    held[serverId] = entry
    if tool == 'phone' and serverId == cache.serverId then return end
    local pos = GetEntityCoords(ped)

    for i = 1, #parts do
        local part = parts[i]
        local object = FX.object(FX.model(part[1]), pos.x, pos.y, pos.z - 5.0)
        if object then
            if held[serverId] ~= entry then FX.delete(object) return end
            SetEntityCollision(object, false, false)
            entry.props[#entry.props + 1] = object
        end
    end
    carry(entry, tool == 'shovel' and gripFor(ped) or 'dig')
end

function Scene.shovel()
    local entry = held[cache.serverId]
    return entry and entry.props[1]
end

local wanted = {} ---@type table<number, string>

---Works out who should be holding what, from the graves this client knows about.
local function readTools()
    wanted = {}
    for _, scene in pairs(Scene.list) do
        local data = scene.data
        if data.owner and TOOLS[data.tool] then wanted[data.owner] = data.tool end
    end
end

CreateThread(function()
    while true do
        local sleep = 700
        for serverId, tool in pairs(wanted) do
            sleep = 50
            local player = GetPlayerFromServerId(serverId)
            local ped = player ~= -1 and GetPlayerPed(player) or 0
            local entry = held[serverId]
            if ped == 0 or not DoesEntityExist(ped) then
                removeTool(serverId)
            elseif not entry or entry.tool ~= tool or entry.ped ~= ped then
                giveTool(serverId, tool, ped)
            elseif tool == 'shovel' then
                local grip = gripFor(ped)
                if grip == 'swing' then sleep = 0 end
                if grip == 'swing' or entry.grip ~= grip then carry(entry, grip) end
            end
        end
        for serverId in pairs(held) do
            if not wanted[serverId] then removeTool(serverId) end
        end
        Wait(sleep)
    end
end)

--------------------------------------------------------------------------------
-- Graves
--------------------------------------------------------------------------------

local function basis(heading)
    local r = math.rad(heading)
    local forward = vec3(-math.sin(r), math.cos(r), 0.0)
    return forward, vec3(forward.y, -forward.x, 0.0)
end
Scene.basis = basis

local function clear(scene)
    Corpse.air(scene.body)
    for _, key in ipairs({ 'coffin', 'pile', 'light', 'body' }) do
        FX.delete(scene[key])
        scene[key] = nil
    end
    scene.built, scene.coffinModel, scene.shown, scene.speed, scene.up, scene.hole, scene.loose, scene.widest, scene.laid = false, nil, nil, nil, nil, nil, nil, nil, nil
end

local SINK = 0.06        -- how deep the finished coffin sits in the grass, so no edge shows a gap
local RISE_TIME = 0.55   -- seconds; higher is slower and softer
local REACH_LONG, REACH_WIDE = 0.85, 0.35

---Slope between two ground heights either side of the middle. A side that hit a headstone or a kerb is ignored.
local function slope(middle, ahead, behind, reach)
    local a, b = ahead - middle, middle - behind
    local okA, okB = math.abs(a) < reach * 0.6, math.abs(b) < reach * 0.6
    if okA and okB then return (a + b) / (2 * reach) end
    return okA and a / reach or okB and b / reach or 0.0
end

---How high the ground is and how it leans, as three axes and the rotation that goes with them.
local function lean(x, y, z, heading)
    local f, r = basis(heading)
    local ground = FX.land(x, y, z)
    local function at(axis, reach) return FX.land(x + axis.x * reach, y + axis.y * reach, z) end

    local long = slope(ground, at(f, REACH_LONG), at(f, -REACH_LONG), REACH_LONG)
    local wide = slope(ground, at(r, REACH_WIDE), at(r, -REACH_WIDE), REACH_WIDE)

    local size = math.sqrt(1.0 + long * long)
    local forward = vec3(f.x / size, f.y / size, long / size)
    local up = vec3(-f.x * long - r.x * wide, -f.y * long - r.y * wide, 1.0)
    size = math.sqrt(up.x * up.x + up.y * up.y + 1.0)
    up = vec3(up.x / size, up.y / size, 1.0 / size)
    local right = vec3(forward.y * up.z - forward.z * up.y, forward.z * up.x - forward.x * up.z, forward.x * up.y - forward.y * up.x)

    local pitch = math.asin(forward.z)
    return ground, forward, right, up, math.deg(pitch), math.deg(-math.asin(right.z / math.cos(pitch)))
end

---Measures the plot once, so the coffin can be lined up with it.
local function survey(scene)
    local data = scene.data
    scene.ground, scene.forward, scene.right, scene.up, scene.pitch, scene.roll = lean(data.x, data.y, data.z, data.heading)
end

-- bones that touch the ground when somebody lies on their back, and how much body there is below each
local LIES_ON = {
    { 11816, 0.12 }, { 24818, 0.13 }, { 31086, 0.09 },              -- pelvis, chest, head
    { 58271, 0.09 }, { 51826, 0.09 }, { 63931, 0.06 }, { 36864, 0.06 }, -- thighs, calves
}

---Puts the body on top of the ground. Every corpse model lies at its own height, and no cemetery is quite flat, so
---this leans it with the slope and then measures where its bones ended up. It stays hidden until it lies right.
local function layOut(scene)
    local body, at, heading = scene.body, scene.bodyAt, scene.data.heading
    CreateThread(function()
        Corpse.dress(body, scene.bodyLook)
        if not DoesEntityExist(body) then return end
        Corpse.still(body)
        local _, _, _, up, pitch, roll = lean(at.x, at.y, at.z + 1.0, heading)
        SetEntityCoordsNoOffset(body, at.x + up.x, at.y + up.y, at.z + up.z, false, false, false)
        SetEntityRotation(body, pitch, roll, heading, 2, true)
        for _ = 1, 4 do
            ForcePedAiAndAnimationUpdate(body, false, false)
            Wait(50)
            if not DoesEntityExist(body) then return end
            local lift
            for i = 1, #LIES_ON do
                local bone = GetPedBoneCoords(body, LIES_ON[i][1], 0.0, 0.0, 0.0)
                local ground = FX.land(bone.x, bone.y, at.z + 1.0)
                if math.abs(ground - at.z) < 0.6 then -- not the top of a headstone
                    local short = ground + LIES_ON[i][2] - bone.z
                    lift = math.max(lift or short, short)
                end
            end
            if lift and math.abs(lift) < 1.5 then
                local now = GetEntityCoords(body)
                SetEntityCoordsNoOffset(body, now.x, now.y, now.z + lift, false, false, false)
            end
        end
        SetEntityVisible(body, true, false)
        if scene.body ~= body then return end
        scene.laid = true
        Corpse.reek(body)
    end)
end

local DUG, RISES = 0.5, 0.5 -- the hole is finished at this much progress, and the coffin starts to come up at this much

---Moves the coffin and the dirt pile to a point between buried (0) and fully up (1).
local function lift(scene, amount)
    if scene.coffin then
        local min, max = scene.coffinMin, scene.coffinMax
        local depth = SINK + math.min(1.0, (1.0 - amount) / (1.0 - RISES)) * (max.z - min.z + 0.05)
        -- the middle of the model's underside goes on the plot, wherever the model keeps its origin
        local pos = vec3(scene.data.x, scene.data.y, scene.ground)
            - scene.right * ((min.x + max.x) / 2) - scene.forward * ((min.y + max.y) / 2) - scene.up * (min.z + depth)
        SetEntityCoordsNoOffset(scene.coffin, pos.x, pos.y, pos.z, false, false, false)
    end
    if scene.pile then
        local height = math.min(scene.pileTop, 0.5) * (0.12 + amount * 0.88)
        SetEntityCoordsNoOffset(scene.pile, scene.pileSpot.x, scene.pileSpot.y, scene.pileGround - scene.pileTop + height, false, false, false)
    end
end

---The sides give way: earth slides back in, with a cloud of dirt and the sound of it.
local function slide(scene)
    local x, y, z, right, forward = scene.data.x, scene.data.y, scene.ground, scene.right, scene.forward
    CreateThread(function()
        for i, side in ipairs({ { 0.4, 0.5 }, { -0.4, -0.3 }, { 0.1, -0.9 }, { -0.3, 0.8 } }) do
            local at = vec3(x, y, z) + right * side[1] + forward * side[2]
            if i % 2 == 1 then FX.sound('dirt', { coords = at, range = 22.0, volume = 0.9, rate = 0.7 + i * 0.05 }) end
            FX.burst('scr_reburials', 'scr_burial_dirt', at.x, at.y, at.z + 0.1, 0.8)
            Wait(170)
        end
    end)
end

---Eases towards the current progress without ever changing speed suddenly.
---@return boolean moving
local function rise(scene, dt)
    if scene.settled then return false end
    local offset = scene.shown - scene.target
    local omega = 2.0 / RISE_TIME
    local decay = math.exp(-omega * dt)
    local push = (scene.speed + omega * offset) * dt
    scene.speed = (scene.speed - omega * push) * decay
    scene.shown = scene.target + (offset + push) * decay

    if math.abs(scene.shown - scene.target) < 0.002 and math.abs(scene.speed) < 0.01 then
        scene.shown, scene.speed, scene.settled = scene.target, 0.0, true
        -- solid only once it has stopped, so it never shoves anyone on the way up
        if scene.coffin and scene.target >= 1.0 then SetEntityCollision(scene.coffin, true, true) end
    end
    lift(scene, scene.shown)
    return not scene.settled
end

---Builds the props for a grave and sets where they should rise to. rise() does the moving.
local function pose(scene)
    local data = scene.data
    local forward, right = basis(data.heading)
    local x, y = data.x, data.y
    if not scene.up then survey(scene) end
    local ground = scene.ground

    local caved = scene.built and (data.loose or 0) > (scene.loose or 0)
    scene.target = data.opened and 1.0 or data.progress
    scene.shown, scene.speed, scene.settled = scene.shown or scene.target, scene.speed or 0.0, false

    local model = FX.model(data.opened and assets.props.coffinBroken or assets.props.coffinClosed)
    if model and scene.coffinModel ~= model then
        local coffin = FX.object(model, x, y, ground - 3.0)
        if coffin then
            FreezeEntityPosition(coffin, true)
            SetEntityCollision(coffin, false, false)
            SetEntityRotation(coffin, scene.pitch, scene.roll, data.heading, 2, true)
            local old = scene.coffin
            scene.coffin, scene.coffinModel = coffin, model
            scene.coffinMin, scene.coffinMax = GetModelDimensions(model)
            if not scene.hole then
                local min, max = scene.coffinMin, scene.coffinMax
                scene.hole = Hole.new(x, y, (max.x - min.x) / 2, (max.y - min.y) / 2)
            end
            lift(scene, scene.shown)
            FX.delete(old) -- the new one is already in place, so the swap never blinks
        end
    end

    if not scene.pile then
        local pileModel = FX.model(assets.props.dirtPile)
        if pileModel and pcall(lib.requestModel, pileModel, 5000) then
            local min, max = GetModelDimensions(pileModel)
            local half = math.min(max.x - min.x, max.y - min.y) / 2
            scene.pileTop = max.z
            -- a big pile sits further out and shows only its crown
            scene.pileSpot = vec3(x, y, 0.0) - right * (0.55 + math.min(half, 1.0))
            scene.pileGround = FX.land(scene.pileSpot.x, scene.pileSpot.y, data.z)
            scene.pile = FX.object(pileModel, scene.pileSpot.x, scene.pileSpot.y, ground - 3.0)
            if scene.pile then
                FreezeEntityPosition(scene.pile, true)
                SetEntityCollision(scene.pile, false, false)
            end
        end
    end
    lift(scene, scene.shown)
    if scene.hole then Hole.cave(scene.hole, data.loose or 0, scene.built) end
    if caved then slide(scene) end
    scene.loose = data.loose

    if data.body and not scene.body then
        -- laid out beside the coffin, on the side the robber works from
        local look = Corpse.pick(data.body)
        local spot = vec3(x, y, 0.0) + right * 2.1
        local land = FX.land(spot.x, spot.y, data.z)
        local body = look and Corpse.create(look, spot.x, spot.y, land, data.heading)
        if body then
            SetEntityCoordsNoOffset(body, spot.x, spot.y, land + 1.0, false, false, false)
            SetEntityInvincible(body, true)
            SetPedCanRagdoll(body, false)
            StopPedSpeaking(body, true)
            DisablePedPainAudio(body, true)
            FreezeEntityPosition(body, true)
            SetEntityCollision(body, false, false)
            SetEntityVisible(body, false, false)
            FX.anim(body, 'dead', 'dead_a', 1, -1, 1000.0)
            scene.body, scene.bodyLook, scene.bodyAt = body, look, vec3(spot.x, spot.y, land)
            layOut(scene)
        end
    end

    if not scene.light then
        local spot = vec3(x, y, 0.0) + forward * 0.75 + right * 0.75
        local lightGround = FX.land(spot.x, spot.y, data.z)
        scene.lightAt = vec3(spot.x, spot.y, lightGround + 0.32)
        scene.light = FX.object(FX.model(assets.props.light), spot.x, spot.y, lightGround)
        if scene.light then
            local min = GetModelDimensions(GetEntityModel(scene.light))
            SetEntityCoordsNoOffset(scene.light, spot.x, spot.y, lightGround - min.z, false, false, false)
            FreezeEntityPosition(scene.light, true)
            SetEntityCollision(scene.light, false, false)
        end
    end

    scene.built = true
end

local function update(id, data)
    local scene = Scene.list[id]
    if not data then
        if scene then
            clear(scene)
            Scene.list[id] = nil
            readTools()
        end
        return
    end
    if not scene then
        scene = {}
        Scene.list[id] = scene
    end
    scene.data, scene.dirty = data, true
    readTools()
end

RegisterNetEvent('cr_graverobbing:client:scene', update)

function Scene.load(list)
    for id in pairs(Scene.list) do update(id, nil) end
    for i = 1, #list do update(list[i].id, list[i]) end
end

---World position of the coffin lid for a scene this client can see.
function Scene.coffin(id)
    local scene = Scene.list[id]
    return scene and scene.coffin, scene
end

---The body lifted out of a grave, if this client can see it.
---@return number? ped, vector3? at, string|table|nil look an entry of `peds.bodies`
function Scene.body(id)
    local scene = Scene.list[id]
    if not scene or not scene.body then return end
    return scene.body, scene.bodyAt, scene.bodyLook
end

---Kills the lantern for a while (one of the small scares).
function Scene.snuff(id, ms)
    local scene = Scene.list[id]
    if scene then scene.darkUntil = GetGameTimer() + ms end
end

CreateThread(function()
    while true do
        local sleep, here = 800, GetEntityCoords(cache.ped)

        -- building props waits on models, and graves can come and go meanwhile, so walk a copy
        local nearby = {}
        for id, scene in pairs(Scene.list) do nearby[id] = scene end

        -- only the closest hole is drawn in full, and it goes first: all of them share one limit
        local holes = {}
        for id, scene in pairs(nearby) do
            local distance = #(here - vec3(scene.data.x, scene.data.y, scene.data.z))
            if distance < VIEW then
                if scene.dirty or not scene.built then
                    scene.dirty = false
                    pose(scene)
                    if Scene.list[id] ~= scene then clear(scene) end -- removed while it was being built
                end
                if scene.built and rise(scene, math.min(GetFrameTime(), 0.05)) then sleep = 0 end
                local glow = 0.0 -- what the lantern gives the painted earth, which the game does not light
                if scene.light and distance < 35.0 then
                    sleep = 0
                    local now = GetGameTimer()
                    if now > (scene.darkUntil or 0) then
                        local flicker = 0.75 + 0.25 * math.sin(now / 90) * math.sin(now / 233) + (math.random() - 0.5) * 0.08
                        DrawLightWithRange(scene.lightAt.x, scene.lightAt.y, scene.lightAt.z, 255, 147, 58, 5.5, 2.6 * flicker)
                        glow = flicker
                    elseif scene.darkUntil - now < 900 and math.random() < 0.35 then
                        DrawLightWithRange(scene.lightAt.x, scene.lightAt.y, scene.lightAt.z, 255, 147, 58, 4.0, 1.5)
                        glow = 0.4
                    end
                end
                if scene.hole and scene.shown and State.config and State.config.immersion.hole then
                    sleep = 0
                    -- the hole stays as wide as it has ever been; only how deep it is can go back
                    scene.widest = math.max(scene.widest or (scene.data.loose and scene.data.peak) or 0.0, scene.shown)
                    holes[#holes + 1] = { scene = scene, distance = distance, glow = glow }
                end
            elseif scene.built then
                clear(scene)
            end
        end

        table.sort(holes, function(a, b) return a.distance < b.distance end)
        for i = 1, #holes do
            local scene = holes[i].scene
            if scene.hole and scene.shown and scene.widest then
                Hole.draw(scene.hole, scene, math.max(0.0, math.min(1.0, scene.widest / DUG)), math.max(0.0, math.min(1.0, scene.shown / DUG)),
                    math.max(0.0, math.min(1.0, (scene.shown - RISES) / (1.0 - RISES))), holes[i].glow, i == 1)
            end
        end

        Wait(sleep)
    end
end)

--------------------------------------------------------------------------------
-- Headstones placed by admins
--------------------------------------------------------------------------------

local stones = {} ---@type table<string, table>

function Scene.setStones(graves)
    local keep = {}
    for i = 1, #graves do
        local grave = graves[i]
        if grave.model then
            keep[grave.id] = true
            if not stones[grave.id] then
                stones[grave.id] = lib.points.new({
                    coords = vec3(grave.x, grave.y, grave.z), distance = 110.0,
                    onEnter = function(self)
                        local model = joaat(grave.model)
                        if not IsModelInCdimage(model) then return end
                        self.object = FX.object(model, grave.x, grave.y, grave.z)
                        if self.object then
                            SetEntityHeading(self.object, grave.heading)
                            FreezeEntityPosition(self.object, true)
                        end
                    end,
                    onExit = function(self)
                        FX.delete(self.object)
                        self.object = nil
                    end,
                })
            end
        end
    end
    for id, point in pairs(stones) do
        if not keep[id] then
            FX.delete(point.object)
            point:remove()
            stones[id] = nil
        end
    end
end

return Scene
