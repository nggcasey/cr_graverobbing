-- The poses for a photo with the body: how the player stands, kneels or lies, the phone, and the picture itself.
-- client/main.lua decides when, and the server decides what comes of it.
local assets = require 'config.client'
local FX = require 'client.fx'

local Selfie = {}

local HEAD, PELVIS = 31086, 11816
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

---Lies down next to the body, heads side by side, whichever way it ended up. The screen is dark meanwhile.
---@param from vector3 the side the player comes from, so they do not end up inside the coffin or on the body
---@return vector3? along from the hips to the head, or nil when they could not lie down
local function lieDown(ped, body, from)
    local along = lies(body)
    if not along then return end
    DoScreenFadeOut(250)
    hold(300)

    local dict = IsPedMale(ped) and 'amb@world_human_sunbathe@male@back@base' or 'amb@world_human_sunbathe@female@back@base'
    FreezeEntityPosition(ped, true)
    FX.anim(ped, dict, 'base', 1, -1, 1000.0)
    local mine
    for _ = 1, 20 do -- the clip can take a moment to start
        pose(ped)
        mine = lies(ped)
        if mine then break end
    end
    if not mine then return end

    -- measured, because every clip and every corpse lies its own way
    local heading = (GetEntityHeading(ped) + GetHeadingFromVector_2d(along.x, along.y) - GetHeadingFromVector_2d(mine.x, mine.y)) % 360.0
    SetEntityHeading(ped, heading)
    SetPedDesiredHeading(ped, heading)
    pose(ped)
    local theirs = bone(body, HEAD)
    local side = vec3(-along.y, along.x, 0.0)
    if (from.x - theirs.x) * side.x + (from.y - theirs.y) * side.y < 0.0 then side = -side end
    local head, now = bone(ped, HEAD), GetEntityCoords(ped)
    SetEntityCoordsNoOffset(ped, now.x + theirs.x + side.x * BESIDE - head.x, now.y + theirs.y + side.y * BESIDE - head.y, now.z, false, false, false)
    pose(ped)

    -- on top of the grass, also where the ground slopes
    local lift = 0.0
    for _, id in ipairs({ HEAD, PELVIS, 63931, 36864 }) do
        local at = bone(ped, id)
        local short = FX.land(at.x, at.y, now.z) + 0.09 - at.z
        if short < 0.5 then lift = math.max(lift, short) end -- more than that is the top of a headstone
    end
    now = GetEntityCoords(ped)
    SetEntityCoordsNoOffset(ped, now.x, now.y, now.z + lift, false, false, false)
    pose(ped)
    return along
end

---What the phone sees. Nil when something is in the way, and then the normal view stays.
---@param down? vector3 which way they lie
local function picture(ped, body, down)
    local head, chest = bone(ped, HEAD), bone(body, 24818)
    local eye, look
    if down then
        look = (head + bone(body, HEAD)) / 2
        eye = look - down * 0.4 + vec3(0.0, 0.0, 1.25)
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

---Gets the player into a pose, with the phone out. Always call the function it returns, also when it did not work out.
---@param choice table one of `selfies` in config/client.lua
---@return fun() undo
function Selfie.strike(choice, body)
    local ped = cache.ped
    local here = GetEntityCoords(ped)
    local down, cam, phone

    local function stand()
        FreezeEntityPosition(ped, false)
        ClearPedTasksImmediately(ped)
        SetEntityCoordsNoOffset(ped, here.x, here.y, here.z, false, false, false) -- where they stood before
    end

    local function holdPhone(dict, clip)
        phone = FX.object(FX.model(assets.props.phone), here.x, here.y, here.z - 3.0)
        if phone then
            SetEntityCollision(phone, false, false)
            AttachEntityToEntity(phone, ped, GetPedBoneIndex(ped, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
        end
        if not FX.anim(ped, dict or 'cellphone@self', clip or 'selfie', 49) then FX.anim(ped, 'cellphone@self', 'selfie', 49) end
    end

    local function undo()
        if cam then
            RenderScriptCams(false, false, 0, true, false)
            DestroyCam(cam, false)
        end
        FX.delete(phone)
        if IsPedDeadOrDying(ped, true) then return FreezeEntityPosition(ped, false) end
        if down then return stand() end
        FreezeEntityPosition(ped, false)
        ClearPedTasks(ped)
    end

    local ok, err = pcall(function()
        if choice.stance == 'lie' then
            down = lieDown(ped, body, here)
            if not down then
                lib.print.warn('could not lie down next to the body, so this selfie is taken standing up')
                stand()
            end
        elseif choice.stance == 'kneel' then
            FX.anim(ped, 'amb@medic@standing@kneel@base', 'base', 1)
        end
        -- no phone clip while lying down: it straightens the back, so they would sit up. The picture is what the phone sees.
        if not down then holdPhone(choice.dict, choice.clip) end
        hold(down and 200 or 700)
        cam = picture(ped, body, down)
    end)
    if not ok then lib.print.error(('the selfie failed: %s'):format(err)) end
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
    return undo
end

return Selfie
