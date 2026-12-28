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

---Whether nothing solid is between two points. Peds do not count.
local function open(from, to, ped)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 | 16, ped, 4)
    local _, hit = GetShapeTestResult(handle)
    return hit ~= 1 and hit ~= true
end

---Which way somebody looks, measured from their eyes. Nil for a head without eye bones.
local function gaze(ped)
    local head, neck = bone(ped, HEAD), bone(ped, 39317)
    local eyes = (bone(ped, 25260) + bone(ped, 27474)) / 2
    local up, out = head - neck, eyes - head
    if #up < 0.02 or #out < 0.02 or #out > 0.3 then return end
    up = up / #up
    out = out - up * (out.x * up.x + out.y * up.y + out.z * up.z)
    return #out > 0.02 and out / #out or nil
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
-- The first is the only one known where the face looks up. In the others it is turned away from the camera.
local LYING = {
    male = { { 'anim@gangops@morgue@table@', 'body_search' }, { 'amb@world_human_sunbathe@male@back@base', 'base' }, { 'dead', 'dead_a' } },
    female = { { 'anim@gangops@morgue@table@', 'body_search' }, { 'amb@world_human_sunbathe@female@back@base', 'base' }, { 'dead', 'dead_a' } },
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

    -- on the side the body looks to, when there is room
    local looks, head = gaze(body), bone(body, HEAD)
    if looks then
        local side = vec3(-along.y, along.x, 0.0)
        local turned = looks.x * side.x + looks.y * side.y
        if turned < 0.0 then side = -side end
        local high = vec3(head.x, head.y, head.z + 0.35)
        if math.abs(turned) > 0.3 and open(high, high + side * 1.1, ped) and open(high, high + side * 0.9 - along * 1.4, ped) then
            local x, y = head.x + side.x * 0.7, head.y + side.y * 0.7
            from = vec3(x, y, from.z + FX.land(x, y, head.z + 0.35) - FX.land(from.x, from.y, from.z)) -- as high above the ground as before
        end
    end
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

-- The player's body, as lines between bones with a thickness, for what it covers in the picture.
-- Not the arm with the phone: that one is bent for the photo, and the bones do not tell where it goes.
local SOLID = {
    { 31086, 31086, 0.15 }, { 39317, 24818, 0.13 }, { 24818, 11816, 0.21 }, { 45509, 40269, 0.12 },
    { 58271, 63931, 0.12 }, { 51826, 36864, 0.12 }, { 63931, 14201, 0.09 }, { 36864, 52301, 0.09 },
    { 45509, 61163, 0.08 }, { 61163, 18905, 0.07 }, { 18905, 26612, 0.07 },
}
-- The free hand, from the wrist to the tips of the fingers. It may be up for a sign, but not in front of the mouth.
local FINGERS = { { 18905, 26612, 0.05 }, { 26610, 4090, 0.03 }, { 26611, 4138, 0.03 }, { 26612, 4154, 0.03 }, { 26613, 4170, 0.03 }, { 26614, 4186, 0.03 } }
local SHOULDER = 40269 -- of the arm with the phone
local ARM_LENGTH = 0.8 -- metres from there to the lens
local CORPSE_HEAD = 0.13 -- how much around the head bone has to be free

local function clamp(v) return v < 0.0 and 0.0 or v > 1.0 and 1.0 or v end

---How far a line of sight stays clear of these parts. Below zero, one of them is in the way.
local function clearance(from, to, parts)
    local fx, fy, fz = from.x, from.y, from.z
    local ax, ay, az = to.x - fx, to.y - fy, to.z - fz
    local aa, least = ax * ax + ay * ay + az * az, 1.0
    for i = 1, #parts do -- the shortest distance between two lines that both end somewhere
        local p = parts[i]
        local bx, by, bz, rx, ry, rz = p.bx, p.by, p.bz, fx - p.x, fy - p.y, fz - p.z
        local ab, ar, br = ax * bx + ay * by + az * bz, ax * rx + ay * ry + az * rz, bx * rx + by * ry + bz * rz
        local under = aa * p.bb - ab * ab
        local s = under > 1e-6 and clamp((ab * br - ar * p.bb) / under) or 0.0
        local t = (ab * s + br) / p.bb
        if t < 0.0 or t > 1.0 then
            t = clamp(t)
            s = clamp((ab * t - ar) / aa)
        end
        local x, y, z = rx + ax * s - bx * t, ry + ay * s - by * t, rz + az * s - bz * t
        local free = math.sqrt(x * x + y * y + z * z) - p.thick
        if free < least then least = free end
    end
    return least
end

local function part(from, to, thick)
    local x, y, z = to.x - from.x, to.y - from.y, to.z - from.z
    return { x = from.x, y = from.y, z = from.z, bx = x, by = y, bz = z, bb = math.max(1e-6, x * x + y * y + z * z), thick = thick }
end

local function partsOf(ped, list)
    local parts = {}
    for i = 1, #list do parts[i] = part(bone(ped, list[i][1]), bone(ped, list[i][2]), list[i][3]) end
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

local function angle(a, b)
    return math.deg(math.acos(math.max(-1.0, math.min(1.0, (a.x * b.x + a.y * b.y + a.z * b.z) / math.max(0.001, #a * #b)))))
end

---Where the hand with the phone goes: below the edge of the picture, so only the arm shows, like in a real selfie.
---When the body is on the side of that arm, the arm comes up the middle, so it does not cover the body.
local function grip(eye, look, fov, shoulder, dead)
    local ahead = (look - eye) / #(look - eye)
    local flat = math.max(0.001, math.sqrt(ahead.x * ahead.x + ahead.y * ahead.y))
    local right = vec3(ahead.y / flat, -ahead.x / flat, 0.0)
    local up = vec3(right.y * ahead.z, -right.x * ahead.z, right.x * ahead.y - right.y * ahead.x)
    local arm, other = shoulder - eye, dead - eye
    local across, theirs = arm.x * right.x + arm.y * right.y, other.x * right.x + other.y * right.y
    local side = across * theirs > 0.0 and 0.0 or across * 0.7
    local best
    for deep = 0.3, 0.6, 0.05 do -- as far forward as the arm can reach
        local hand = eye + ahead * deep + right * side - up * (math.tan(math.rad(fov / 2)) * deep + 0.32) -- the fingers stick out a good way
        if #(hand - shoulder) < 0.6 then return hand end
        if not best or #(hand - shoulder) < #(best - shoulder) then best = hand end
    end
    return best
end

---Where the phone takes the picture from: at arm's length, looking the player in the face, with the head of the body in view
---too and as much of the rest of it as possible, and never in the ground. Tries the best places first.
---@return vector3? eye, vector3? look, number? fov
local function frame(ped, body, down)
    local face, dead = bone(ped, HEAD) + vec3(0.0, 0.0, 0.03), bone(body, HEAD) + vec3(0.0, 0.0, 0.1)
    local whole, shoulder, fingers = partsOf(ped, SOLID), bone(ped, SHOULDER), partsOf(ped, FINGERS)
    local mouth = (bone(ped, 25260) + bone(ped, 27474)) / 2 - vec3(0.0, 0.0, down and 0.0 or 0.07)
    local chest, hips = bone(body, 24818), bone(body, PELVIS)
    local ahead, looks, theirs, options = GetEntityForwardVector(ped), gaze(ped), gaze(body), {}

    local function consider(eye, cost)
        local arm = #(eye - shoulder)
        if arm > ARM_LENGTH then cost = cost + (arm - ARM_LENGTH) * 400.0 end
        local look, fov = bothIn(eye, face, dead)
        if fov > 75.0 then cost = cost + (fov - 75.0) * 5.0 end
        fov = math.max(45.0, math.min(85.0, fov))
        local clear = clearance(eye, dead, whole)
        if not down then
            local hand = grip(eye, look, fov, shoulder, dead)
            cost = cost + math.max(0.0, #(hand - shoulder) - 0.66) * 400.0 -- the hand has to get out of the picture
            clear = math.min(clear, clearance(eye, dead, { part(shoulder, hand, 0.07) }))
            cost = cost + math.max(0.0, 0.02 - clearance(eye, mouth, fingers)) * 4000.0
        end
        if clear < CORPSE_HEAD then cost = cost + 150.0 + (CORPSE_HEAD - clear) * 1500.0 end -- all of the face, not half of it
        if clearance(eye, chest, whole) < 0.0 then cost = cost + 40.0 end
        if clearance(eye, hips, whole) < 0.0 then cost = cost + 15.0 end
        if looks and not down then cost = cost + math.max(0.0, angle(looks, eye - face) - 25.0) * 4.0 end
        if theirs and not down then cost = cost + math.max(0.0, angle(theirs, eye - dead) - 50.0) * 1.0 end -- the face of the body, not the back of its head
        options[#options + 1] = { eye = eye, look = look, fov = fov, cost = cost + fov * 0.4 + #(eye - dead) * 15.0 }
    end

    if down then
        local middle = (face + dead) / 2
        for back = 3, 7 do -- right between the two of them, so they are upright in the picture
            for height = 6, 11 do
                consider(middle - down * (back / 10) + vec3(0.0, 0.0, height / 10), back * 2)
                options[#options].look = middle
            end
        end
    else
        for turn = -75, 75, 15 do
            local s, c = math.sin(math.rad(turn)), math.cos(math.rad(turn))
            local way = vec3(ahead.x * c - ahead.y * s, ahead.x * s + ahead.y * c, 0.0)
            for tilt = 0, 60, 10 do
                for reach = 5, 9 do
                    local rise = math.rad(tilt)
                    consider(face + way * (reach / 10 * math.cos(rise)) + vec3(0.0, 0.0, reach / 10 * math.sin(rise)), math.abs(turn) * 0.2)
                end
            end
        end
    end
    table.sort(options, function(a, b) return a.cost < b.cost end)

    for i = 1, math.min(#options, 120) do
        local o = options[i]
        if o.eye.z > FX.land(o.eye.x, o.eye.y, o.eye.z) + 0.3 and open(o.eye, face, ped) and open(o.eye, dead, ped) then return o.eye, o.look, o.fov end
    end
end

---Where to stand with their back to the body: a step past its head, so that it lies beside the player in the picture and not
---behind their legs, and turned to where its face looks, so the picture shows that face and not the back of the head.
---Next to the chest when something is in the way there.
---@param x number the place next to the chest
---@param y number
---@return number x, number y
---@return vector3? way where to turn to; nil for straight away from the body
function Selfie.spot(body, x, y)
    local along, head = lies(body), bone(body, HEAD)
    if not along then return x, y end
    local ped, high = cache.ped, vec3(0.0, 0.0, 0.5)

    local looks, side = gaze(body), vec3(-along.y, along.x, 0.0)
    local turned = looks and looks.x * side.x + looks.y * side.y or 0.0
    if turned < 0.0 then side = -side end
    local place, low = head + along * 0.6 + side * 1.2, vec3(0.0, 0.0, 0.3)
    if math.abs(turned) > 0.2 and math.abs(FX.land(place.x, place.y, head.z) - FX.land(head.x, head.y, head.z)) < 0.35
        and open(head + low, place + low, ped) and open(head + high, place + along * 0.4 + high, ped) and open(place + high * 2.0, place + side * 1.0 + high * 2.0, ped) then
        return place.x, place.y, side * 0.94 - along * 0.34 -- 20 degrees towards its feet, so both faces are towards the lens
    end

    local chest = bone(body, 24818)
    local past = (head.x - chest.x) * along.x + (head.y - chest.y) * along.y + 0.6
    local from, to = vec3(x, y, head.z + 0.5), vec3(x + along.x * (past + 0.4), y + along.y * (past + 0.4), head.z + 0.5)
    if not open(from, to, ped) then return x, y end
    return x + along.x * past, y + along.y * past
end

---Puts the player exactly there, turned to `way`. Walking stops up to a step short, and then the picture is another one.
function Selfie.settle(x, y, way)
    local ped = cache.ped
    local heading = GetHeadingFromVector_2d(way.x, way.y)
    local function off()
        local here = GetEntityCoords(ped)
        return math.sqrt((here.x - x) ^ 2 + (here.y - y) ^ 2), math.abs((heading - GetEntityHeading(ped) + 180.0) % 360.0 - 180.0)
    end
    local far, turned = off()
    if far > 1.5 or far < 0.05 and turned < 4.0 then return end
    TaskPedSlideToCoord(ped, x, y, GetEntityCoords(ped).z, heading, 700.0)
    local stop = GetGameTimer() + 1500
    repeat
        hold(50)
        far, turned = off()
    until far < 0.05 and turned < 4.0 or GetGameTimer() >= stop
    ClearPedTasks(ped)
    if turned >= 4.0 then SetEntityHeading(ped, heading) end
end

---Gets the player into a pose, with the phone out. Always call the function it returns, also when it did not work out.
---@param choice table one of `selfies` in config/client.lua
---@return fun() undo, fun(): boolean snap switches to what the phone sees, ready for the photo; false when there is no clear view
function Selfie.strike(choice, body)
    local ped = cache.ped
    local here = GetEntityCoords(ped)
    local down, cam, phone, clip, lens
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

        lens = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', eye.x, eye.y, eye.z, 0.0, 0.0, 0.0, fov, false, 2)
        PointCamAtCoord(lens, look.x, look.y, look.z)
        SetCamNearClip(lens, 0.05)
        SetCamActive(lens, true)
        RenderScriptCams(true, false, 0, true, false)
        if cam then DestroyCam(cam, false) end
        cam = lens
        if phone then SetEntityVisible(phone, false, false) end -- it is the camera now
        if down then StopAnimTask(ped, choice.dict or 'cellphone@self', choice.clip or 'selfie', 4.0) -- or that arm is in the picture
        else TaskLookAtCoord(ped, eye.x, eye.y, eye.z, 6000, 2048, 3) end -- on their back they turn away from it instead
        local face = choice.face and (IsPedMale(ped) and 'facials@gen_male@base' or 'facials@gen_female@base')
        if face and FX.dict(face) then
            PlayFacialAnim(ped, choice.face, face)
            RemoveAnimDict(face)
        end
        ClearPrints()
        TaskLookAtCoord(body, eye.x, eye.y, eye.z, 6000, 2048, 3)

        local dead = bone(body, HEAD)
        local hand = grip(eye, look, fov, bone(ped, SHOULDER), dead)
        local lamp = dead + (eye - dead) * 0.45 + vec3(0.0, 0.0, 0.15)
        CreateThread(function()
            while not over do
                HideHudAndRadarThisFrame()
                SetIkTarget(ped, RIGHT_ARM, 0, -1, hand.x, hand.y, hand.z, 0, 250, 250)
                DrawLightWithRange(eye.x, eye.y, eye.z, 255, 244, 230, 4.0, 0.8) -- the light of the phone
                DrawLightWithRange(lamp.x, lamp.y, lamp.z, 255, 244, 230, 2.5, 1.2) -- as far as the body
                Wait(0)
            end
        end)

        -- once more from where everything really ended up, now that they have moved
        hold(400)
        local done, newEye, newLook, newFov = pcall(frame, ped, body, down)
        if done and newEye and #(newEye - eye) + #(newLook - look) > 0.02 then
            eye, look, fov, dead = newEye, newLook, newFov, bone(body, HEAD)
            hand = grip(eye, look, fov, bone(ped, SHOULDER), dead)
            SetCamCoord(lens, eye.x, eye.y, eye.z)
            SetCamFov(lens, fov)
            PointCamAtCoord(lens, look.x, look.y, look.z)
        end
        hold(400)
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
            FX.anim(ped, 'random@arrests@busted', 'idle_a', 1) -- upright, so the face is up too
        end
        holdPhone(choice.dict, choice.clip) -- only the arms and head, on top of the stance
        hold(700)
        if down then
            if not onBack(ped) then -- it sat them up
                StopAnimTask(ped, choice.dict or 'cellphone@self', choice.clip or 'selfie', 8.0)
                play(ped, clip)
                hold(300)
            end
            if not raised(ped) and phone then SetEntityVisible(phone, false, false) end -- it would lie in the hand the wrong way round
        end
        cam = picture(ped, body, down)
    end)
    if not ok then lib.print.error(('the selfie failed: %s'):format(err)) end
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
    return undo, snap
end

return Selfie
