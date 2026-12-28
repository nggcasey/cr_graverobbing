-- The poses for a photo with the body: how the player stands, kneels or lies, the phone, and the picture itself.
-- client/main.lua decides when, and the server decides what comes of it.
local assets = require 'config.client'
local FX = require 'client.fx'

local Selfie = {}

local HEAD, PELVIS, HAND = 31086, 11816, 28422
local RIGHT_ARM = 4 -- for SetIkTarget
local BESIDE = 0.65 -- metres between the two heads when lying down

local function bone(ped, id) return GetPedBoneCoords(ped, id, 0.0, 0.0, 0.0) end

---Which way a ped lies, seen from above: from the hips to the head. Nil for somebody who is upright.
local function lies(ped)
    local head, hips = bone(ped, HEAD), bone(ped, PELVIS)
    local x, y = head.x - hips.x, head.y - hips.y
    local size = math.sqrt(x * x + y * y)
    if size < 0.3 then return end
    return vec3(x / size, y / size, 0.0)
end

---Waits without letting the player move out of the pose.
local function hold(ms)
    local stop = GetGameTimer() + ms
    repeat
        DisableAllControlActions(0)
        Wait(0)
    until GetGameTimer() >= stop
end

local function pose(ped)
    ForcePedAiAndAnimationUpdate(ped, false, false)
    hold(50)
end

-- Tried in this order, until one of them really has the player flat on their back.
local LYING = {
    male = { { 'amb@world_human_sunbathe@male@back@base', 'base' }, { 'dead', 'dead_a' } },
    female = { { 'amb@world_human_sunbathe@female@back@base', 'base' }, { 'dead', 'dead_a' } },
}

local function playing(ped, clip)
    local on = IsEntityPlayingAnim(ped, clip[1], clip[2], 3)
    return on and on ~= 0
end

local function play(ped, clip) return FX.anim(ped, clip[1], clip[2], 1, -1, 1000.0) end

---Which way they lie, if they are flat on their back on the ground, and otherwise nil.
local function onBack(ped)
    local along, head = lies(ped), bone(ped, HEAD)
    if not along or head.z - FX.land(head.x, head.y, head.z + 1.0) > 0.5 then return end
    local left, right = bone(ped, 45509), bone(ped, 40269) -- upper arms: the right one is on this side when the face is up
    if (right.x - left.x) * -along.y + (right.y - left.y) * along.x <= 0.0 then return end
    return along
end

---Moves without ending the clip. By default the game takes a ped's tasks away when it is moved.
local function shift(ped, x, y, z)
    local now = GetEntityCoords(ped)
    SetEntityCoordsNoOffset(ped, now.x + x, now.y + y, now.z + z, true, true, false)
end

---Turns and moves the player so both heads are side by side and both pairs of feet point the same way.
---Measured from the bones, because every clip and every corpse lies its own way.
local function lineUp(ped, body, along, mine, from)
    local heading = (GetEntityHeading(ped) + GetHeadingFromVector_2d(along.x, along.y) - GetHeadingFromVector_2d(mine.x, mine.y)) % 360.0
    SetEntityHeading(ped, heading)
    SetPedDesiredHeading(ped, heading)
    pose(ped)

    local theirs, head = bone(body, HEAD), bone(ped, HEAD)
    local side = vec3(-along.y, along.x, 0.0)
    if (from.x - theirs.x) * side.x + (from.y - theirs.y) * side.y < 0.0 then side = -side end
    shift(ped, theirs.x + side.x * BESIDE - head.x, theirs.y + side.y * BESIDE - head.y, 0.0)
    pose(ped)

    -- on top of the grass, also where the ground slopes
    local lift
    for _, id in ipairs({ HEAD, PELVIS, 63931, 36864 }) do
        local at = bone(ped, id)
        local short = FX.land(at.x, at.y, at.z + 1.0) + 0.09 - at.z
        if math.abs(short) < 0.6 then lift = math.max(lift or short, short) end -- more than that is the top of a headstone
    end
    shift(ped, 0.0, 0.0, lift or 0.0)
    pose(ped)
end

---Whether the player lies the way the body does, right next to it.
local function linedUp(ped, body, along)
    local mine = onBack(ped)
    if not mine or mine.x * along.x + mine.y * along.y < 0.95 then return false end
    local a, b = bone(ped, HEAD), bone(body, HEAD)
    return math.abs(math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) - BESIDE) < 0.2
end

---Lies down next to the body, on their back, head next to head. The screen is dark meanwhile.
---@param from vector3 the side the player comes from, so they do not end up inside the coffin or on the body
---@return vector3? along from the hips to the head, or nil when they could not lie down
---@return table? clip
local function lieDown(ped, body, from)
    local along = lies(body)
    if not along then return end
    DoScreenFadeOut(250)
    hold(300)
    FreezeEntityPosition(ped, true)

    for _, clip in ipairs(IsPedMale(ped) and LYING.male or LYING.female) do
        ClearPedTasksImmediately(ped)
        SetEntityCoordsNoOffset(ped, from.x, from.y, from.z, false, false, false)
        play(ped, clip)
        for _ = 1, 20 do -- the clip can take a moment to start
            pose(ped)
            if onBack(ped) then break end
        end
        for _ = 1, 3 do
            local mine = onBack(ped)
            if not mine then break end
            lineUp(ped, body, along, mine, from)
            if not playing(ped, clip) then
                play(ped, clip)
                hold(150)
            end
            hold(150)
            if linedUp(ped, body, along) then return along, clip end
        end
    end
end

---Whether the hand with the phone is up in front of the face of somebody who lies down.
local function raised(ped) return bone(ped, HAND).z - bone(ped, HEAD).z > 0.2 end

---Lifts the arm with the phone over the face without any clip, until `done` says so.
local function reach(ped, along, done)
    CreateThread(function()
        while not done() do
            local head = bone(ped, HEAD)
            SetIkTarget(ped, RIGHT_ARM, 0, -1, head.x - along.x * 0.25, head.y - along.y * 0.25, head.z + 0.55, 0, 250, 250)
            Wait(0)
        end
    end)
end

---What the picture shows. Nil when something is in the way, and then the normal view stays.
---@param down? vector3 which way they lie
local function picture(ped, body, down)
    local head, chest = bone(ped, HEAD), bone(body, 24818)
    local eye, look
    if down then
        look = (head + bone(body, HEAD)) / 2
        eye = look - down * 1.1 + vec3(0.0, 0.0, 1.2) -- from above their feet, so the phone does not cover the face
    else
        eye = head + GetEntityForwardVector(ped) * 1.1 + vec3(0.0, 0.0, 0.45)
        look = (head + chest) / 2
    end
    if eye.z < FX.land(eye.x, eye.y, head.z) + 0.6 then return end
    local handle = StartExpensiveSynchronousShapeTestLosProbe(head.x, head.y, head.z, eye.x, eye.y, eye.z, 1 | 16, ped, 4)
    local _, hit = GetShapeTestResult(handle)
    if hit == 1 or hit == true then return end

    local cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', eye.x, eye.y, eye.z, 0.0, 0.0, 0.0, down and 52.0 or 58.0, false, 2)
    PointCamAtCoord(cam, look.x, look.y, look.z)
    SetCamActive(cam, true)
    ShakeCam(cam, 'HAND_SHAKE', 0.3)
    RenderScriptCams(true, not down, 700, true, false)
    return cam
end

-- What of the player can get in the way of the body behind them: bone and thickness.
local THICK = { { 31086, 0.15 }, { 24818, 0.24 }, { 11816, 0.2 }, { 58271, 0.12 }, { 51826, 0.12 }, { 63931, 0.09 }, { 36864, 0.09 }, { 28422, 0.1 }, { 28252, 0.08 } }
-- What can get in the way of their own face: the hand and the arm that hold the phone.
local ARM = { { 28422, 0.1 }, { 28252, 0.08 } }

---How far a line of sight stays clear of these parts. Below zero, one of them is in the way.
local function clearance(from, to, parts)
    local line, least = to - from, 1.0
    local size = line.x * line.x + line.y * line.y + line.z * line.z
    for i = 1, #parts do
        local off = parts[i].at - from
        local t = math.max(0.0, math.min(1.0, (off.x * line.x + off.y * line.y + off.z * line.z) / size))
        least = math.min(least, #(off - line * t) - parts[i].thick)
    end
    return least
end

local function partsOf(ped, list)
    local parts = {}
    for i = 1, #list do parts[i] = { at = bone(ped, list[i][1]), thick = list[i][2] } end
    return parts
end

---The view that shows both heads, seen from `eye`.
---@return vector3 look, number fov
local function bothIn(eye, face, dead)
    local a, b = face - eye, dead - eye
    local far, near = #b, #a
    local ahead = a / near + b / far
    ahead = ahead / #ahead
    local flat = math.max(0.001, math.sqrt(ahead.x * ahead.x + ahead.y * ahead.y))
    local right = vec3(ahead.y / flat, -ahead.x / flat, 0.0)
    local up = vec3(right.y * ahead.z, -right.x * ahead.z, right.x * ahead.y - right.y * ahead.x)
    local half = 0.0
    for _, v in ipairs({ a, b }) do
        local deep = math.max(0.05, v.x * ahead.x + v.y * ahead.y + v.z * ahead.z)
        local x, y = math.abs(v.x * right.x + v.y * right.y) / deep, math.abs(v.x * up.x + v.y * up.y + v.z * up.z) / deep
        local room = 0.24 / deep -- a head, and some air around it
        half = math.max(half, y + room, (x + room) / 1.6)
    end
    return eye + ahead, math.deg(math.atan(half)) * 2.0
end

---Where the phone takes the picture from: at arm's length, with the face of the player and that of the body both in view,
---nothing in between, and never in the ground. Tries the best places first.
---@return vector3? eye, vector3? look, number? fov
local function frame(ped, body, down)
    local face, dead = bone(ped, HEAD) + vec3(0.0, 0.0, 0.03), bone(body, HEAD) + vec3(0.0, 0.0, 0.1)
    local whole, arm = partsOf(ped, THICK), partsOf(ped, ARM)
    local ahead, options = GetEntityForwardVector(ped), {}

    local function consider(eye, cost)
        local look, fov = bothIn(eye, face, dead)
        if fov > 85.0 then cost = cost + (fov - 85.0) * 5.0 end
        if clearance(eye, dead, whole) < 0.0 then cost = cost + 400.0 end
        if clearance(eye, face, arm) < 0.0 then cost = cost + 200.0 end
        options[#options + 1] = { eye = eye, look = look, fov = math.max(38.0, math.min(85.0, fov)), cost = cost + fov * 0.6 }
    end

    if down then
        local middle, side = (face + dead) / 2, vec3(-down.y, down.x, 0.0)
        for back = 2, 8, 2 do
            for across = -4, 4, 2 do
                for height = 8, 12, 2 do
                    consider(middle - down * (back / 10) + side * (across / 10) + vec3(0.0, 0.0, height / 10), back * 2 + math.abs(across) * 3)
                end
            end
        end
    else
        for turn = -60, 60, 15 do
            local s, c = math.sin(math.rad(turn)), math.cos(math.rad(turn))
            local way = vec3(ahead.x * c - ahead.y * s, ahead.x * s + ahead.y * c, 0.0)
            for tilt = 10, 60, 10 do
                for reach = 7, 11, 2 do
                    local rise = math.rad(tilt)
                    consider(face + way * (reach / 10 * math.cos(rise)) + vec3(0.0, 0.0, reach / 10 * math.sin(rise)), math.abs(turn) * 0.5 + math.abs(tilt - 30) * 0.5)
                end
            end
        end
    end
    table.sort(options, function(a, b) return a.cost < b.cost end)

    local function seen(eye, to)
        local handle = StartExpensiveSynchronousShapeTestLosProbe(eye.x, eye.y, eye.z, to.x, to.y, to.z, 1 | 16, ped, 4)
        local _, hit = GetShapeTestResult(handle)
        return hit ~= 1 and hit ~= true
    end
    for i = 1, math.min(#options, 40) do
        local o = options[i]
        if o.eye.z > FX.land(o.eye.x, o.eye.y, o.eye.z) + 0.3 and seen(o.eye, face) and seen(o.eye, dead) then return o.eye, o.look, o.fov end
    end
end

---Gets the player into a pose, with the phone out. Always call the function it returns, also when it did not work out.
---@param choice table one of `selfies` in config/client.lua
---@return fun() undo, fun(): boolean snap switches to what the phone sees, ready for the photo; false when there is no clear view
function Selfie.strike(choice, body)
    local ped = cache.ped
    local here = GetEntityCoords(ped)
    local down, cam, phone, clip
    local over = false

    local function stand()
        FreezeEntityPosition(ped, false)
        ClearPedTasksImmediately(ped)
        SetEntityCoordsNoOffset(ped, here.x, here.y, here.z, false, false, false) -- where they stood before
    end

    local function holdPhone(dict, name)
        phone = FX.object(FX.model(assets.props.phone), here.x, here.y, here.z - 3.0)
        if phone then
            SetEntityCollision(phone, false, false)
            AttachEntityToEntity(phone, ped, GetPedBoneIndex(ped, HAND), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
        end
        if not FX.anim(ped, dict or 'cellphone@self', name or 'selfie', 49) then FX.anim(ped, 'cellphone@self', 'selfie', 49) end
    end

    local function undo()
        over = true
        if cam then
            RenderScriptCams(false, false, 0, true, false)
            DestroyCam(cam, false)
        end
        FX.delete(phone)
        TaskClearLookAt(ped)
        if IsPedDeadOrDying(ped, true) then return FreezeEntityPosition(ped, false) end
        if down then return stand() end
        FreezeEntityPosition(ped, false)
        ClearPedTasks(ped)
    end

    local function snap()
        if over then return false end
        local ok, eye, look, fov = pcall(frame, ped, body, down)
        if not ok then lib.print.error(('no picture: %s'):format(eye)) end
        if not ok or not eye then return false end

        local lens = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', eye.x, eye.y, eye.z, 0.0, 0.0, 0.0, fov, false, 2)
        PointCamAtCoord(lens, look.x, look.y, look.z)
        SetCamNearClip(lens, 0.05)
        SetCamActive(lens, true)
        RenderScriptCams(true, false, 0, true, false)
        if cam then DestroyCam(cam, false) end
        cam = lens
        if phone then SetEntityVisible(phone, false, false) end -- it is the camera now
        TaskLookAtCoord(ped, eye.x, eye.y, eye.z, 6000, 2048, 3)
        ClearPrints()
        CreateThread(function()
            while not over do
                HideHudAndRadarThisFrame()
                DrawLightWithRange(eye.x, eye.y, eye.z, 255, 244, 230, 4.0, 1.2) -- the light of the phone
                Wait(0)
            end
        end)
        hold(500)
        return true
    end

    local ok, err = pcall(function()
        if choice.stance == 'lie' then
            down, clip = lieDown(ped, body, here)
            if not down then
                lib.print.warn('could not lie down next to the body, so this selfie is taken standing up')
                stand()
            else
                CreateThread(function() -- whatever else ends the clip, they stay down until the picture is taken
                    while not over do
                        if not playing(ped, clip) and not IsPedDeadOrDying(ped, true) then play(ped, clip) end
                        Wait(100)
                    end
                end)
            end
        elseif choice.stance == 'kneel' then
            FX.anim(ped, 'amb@medic@standing@kneel@base', 'base', 1)
        end
        holdPhone(choice.dict, choice.clip) -- only the arms and head, on top of the stance
        hold(700)
        if down then
            if not onBack(ped) then -- it sat them up
                StopAnimTask(ped, choice.dict or 'cellphone@self', choice.clip or 'selfie', 8.0)
                play(ped, clip)
                hold(300)
            end
            if not raised(ped) then
                reach(ped, down, function() return over end)
                hold(400)
            end
        end
        cam = picture(ped, body, down)
    end)
    if not ok then lib.print.error(('the selfie failed: %s'):format(err)) end
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
    return undo, snap
end

return Selfie
