-- Admin panel window, live scare previews and the in-world grave placement tool.
local assets = require 'config.client'
local State = require 'client.state'
local FX = require 'client.fx'
local Detect = require 'client.detect'
local Scares = require 'client.scares'
local Brochure = require 'client.brochure'

local panelOpen = false

local function call(name, ...)
    return lib.callback.await('cr_graverobbing:admin:' .. name, false, ...) or { error = 'no_reply' }
end

local function openPanel()
    if panelOpen or State.placing then return end
    local data = call('open')
    if data.error then return exports.qbx_core:Notify(locale(data.error), 'error') end
    panelOpen = true
    SetNuiFocus(true, true)
    data.minorScares = { 'whisper', 'knock', 'apparition', 'crows', 'light', 'steps' }
    SendNUIMessage({ action = 'open', data = data })
end

local function closePanel()
    panelOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

RegisterNetEvent('cr_graverobbing:client:openPanel', openPanel)

RegisterNUICallback('close', function(_, reply)
    closePanel()
    reply({})
end)

-- The page can only reach these server requests, and the server checks the ACE on every one of them.
local ALLOWED = {
    refresh = true, saveSection = true, saveLoot = true, addCemetery = true, editCemetery = true,
    deleteCemetery = true, resetCooldowns = true, mind = true, brochure = true, testAlert = true,
}

RegisterNUICallback('request', function(body, reply)
    if type(body) ~= 'table' or not ALLOWED[body.name] then return reply({ error = 'bad_request' }) end
    local args = type(body.args) == 'table' and body.args or {}
    local result = call(body.name, args[1], args[2])
    if result.error then result.message = locale(result.error, result.detail) end
    reply(result)
end)

---Shows the brochure as players see it, then brings the panel back.
RegisterNUICallback('previewBrochure', function(_, reply)
    reply({})
    if State.threat or State.busy or State.talking then return end
    closePanel()
    CreateThread(function()
        Brochure.read()
        openPanel()
    end)
end)

---Plays a scare on the admin only. The one exception is the Vinewood Zombie, whom everyone nearby can see, and whom the
---server has to send before he can be paid.
local function preview(name)
    if State.session or State.threat or State.busy or State.talking then return end
    if name == 'actor' then
        local result = call('meet')
        if result.error then return exports.qbx_core:Notify(locale(result.error), 'error') end
    end
    if name == 'passenger' then return Scares.hauntedPassenger() end
    if name == 'haunt' then return Scares.haunt(State.config.scares.hauntMinutes) end
    State.busy = Scares.isMajor(name)
    Scares.play(name, { amount = State.config.scares.zombieMax })
    State.busy = false
end

RegisterNUICallback('preview', function(body, reply)
    reply({})
    if State.session or State.threat or State.busy or State.talking then return end
    closePanel()
    Wait(700)
    preview(body.name)
end)

-- Films the showcase videos. Loaded the first time an admin opens that page, because nobody else needs it.
RegisterNUICallback('showcase', function(body, reply)
    local Showcase = require 'client.showcase.shoot'
    if body.action == 'info' then return reply(Showcase.info()) end
    if body.action == 'options' then return reply(Showcase.setOptions(body.options)) end
    if body.action == 'grave' then return reply({ grave = Showcase.chooseGrave() }) end
    reply({})
    if State.session or State.threat or State.busy or State.talking or State.placing then
        return Showcase.tell('Finish what you are doing first.', 'error')
    end
    closePanel()
    CreateThread(function()
        Wait(500)
        if body.action == 'film' then return Showcase.film(body.video, body.scene) end -- the panel stays shut, or it would be in the recording
        Showcase.look()
        openPanel()
    end)
end)

--------------------------------------------------------------------------------
-- Placement tool
--------------------------------------------------------------------------------

local function cameraRay(range)
    local from, rot = GetGameplayCamCoord(), GetGameplayCamRot(2)
    local pitch, yaw = math.rad(rot.x), math.rad(rot.z)
    local to = from + vec3(-math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), math.sin(pitch)) * range
    local handle = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 | 16 | 256, cache.ped, 4)
    local _, hit, point, _, entity = GetShapeTestResult(handle)
    if hit == 1 or hit == true then return point, entity end
end

local function placeTool()
    if State.placing or State.session then return end
    closePanel()
    State.placing = true

    local index, heading, ghost, ghostModel = 0, 0.0, nil, nil -- index 0: mark what is already on the map
    local function clear()
        FX.delete(ghost)
        ghost, ghostModel = nil, nil
    end

    while State.placing do
        Wait(0)
        for _, control in ipairs({ 14, 15, 16, 17, 24, 25, 37, 44, 45, 47, 74, 140, 141, 142, 257, 263 }) do DisableControlAction(0, control, true) end

        local here = GetEntityCoords(cache.ped)
        local point, entity = cameraRay(18.0)
        local stone = index == 0 and point and Detect.fromEntity(entity, point)
        local target = stone or point
        local near = target and Detect.savedNear(target, 1.2)
        local inside = target and Detect.cemeteryAt(target)
        local modelName = assets.placeable[index]

        for _, grave in ipairs(State.config.graves) do
            if #(here - vec3(grave.x, grave.y, grave.z)) < 40.0 then
                local chosen = near and near.id == grave.id
                DrawMarker(28, grave.x, grave.y, grave.z + 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.22, 0.22, 0.22,
                    chosen and 224 or 93, chosen and 50 or 182, chosen and 50 or 229, 170, false, false, 2, false, nil, nil, false)
            end
        end

        if modelName and target then
            local model = joaat(modelName)
            if ghostModel ~= model then
                clear()
                ghost = IsModelInCdimage(model) and FX.object(model, target.x, target.y, target.z) or nil
                ghostModel = model
                if ghost then
                    SetEntityAlpha(ghost, 170, false)
                    SetEntityCollision(ghost, false, false)
                end
            end
            if ghost then
                SetEntityCoordsNoOffset(ghost, target.x, target.y, target.z, false, false, false)
                SetEntityHeading(ghost, heading)
            end
        elseif target then
            clear()
            DrawMarker(28, target.x, target.y, target.z + 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.18, 0.18, 0.18,
                inside and 114 or 224, inside and 204 or 50, inside and 114 or 50, 200, false, false, 2, false, nil, nil, false)
        end

        local title = modelName and modelName:gsub('^prop_', '') or locale('place_existing')
        FX.help(locale('place_help'))
        FX.bars({
            { label = locale('place_mode'), text = title },
            { label = locale('place_where'), text = inside and inside.label or locale('place_outside') },
            { label = locale('place_saved'), text = tostring(#State.config.graves) },
        })

        if IsDisabledControlJustPressed(0, 15) then heading = (heading + 7.5) % 360 end
        if IsDisabledControlJustPressed(0, 14) then heading = (heading - 7.5) % 360 end
        if IsDisabledControlJustPressed(0, 47) then -- G
            index = (index + 1) % (#assets.placeable + 1)
            if index == 0 then clear() end
        end

        if IsControlJustPressed(0, 38) and target then
            local result = call('addGrave', { coords = { x = target.x, y = target.y, z = target.z }, heading = heading, model = modelName })
            if result.error then exports.qbx_core:Notify(locale(result.error), 'error') else PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false) end
        elseif IsDisabledControlJustPressed(0, 74) and near then -- H
            local result = call('deleteGrave', near.id)
            if result.error then exports.qbx_core:Notify(locale(result.error), 'error') else PlaySoundFrontend(-1, 'BACK', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false) end
        elseif IsControlJustPressed(0, 73) or IsEntityDead(cache.ped) then -- X
            State.placing = false
        end
    end

    clear()
    openPanel()
end

RegisterNUICallback('place', function(_, reply)
    reply({})
    CreateThread(placeTool)
end)
