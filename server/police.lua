local config = require 'config.server'
local Store = require 'server.store'
local Language = require 'server.language'

local Police = {}

local function started(resource) return GetResourceState(resource) == 'started' end

local function detect()
    for _, name in ipairs({ 'ps-dispatch', 'cd_dispatch', 'qs-dispatch' }) do
        if started(name) then return name end
    end
    return 'builtin'
end

function Police.onDuty()
    local count, players = exports.qbx_core:GetDutyCountType('leo')
    return count or 0, players or {}
end

local function builtin(data)
    local _, officers = Police.onDuty()
    for i = 1, #officers do
        TriggerClientEvent('cr_graverobbing:client:policeAlert', officers[i], {
            coords = data.coords, radius = data.radius, seconds = data.seconds,
            title = Language.text(officers[i], 'police_title'), message = Language.text(officers[i], 'police_' .. data.reason),
        })
    end
end

local handlers = {
    -- ps-dispatch builds alerts on a client, so one on-duty officer's game files the call for everyone.
    -- The robber's own client is never asked: it could simply not send it.
    ['ps-dispatch'] = function(data)
        local count, officers = Police.onDuty()
        if count == 0 then return end
        TriggerClientEvent('cr_graverobbing:client:psDispatch', officers[math.random(#officers)], {
            coords = data.coords, message = data.title, information = data.message, code = data.code,
            dispatchCode = 'cr_graverobbing', icon = 'fas fa-cross', priority = 2, jobs = { 'leo' },
            radius = data.radius, sprite = 310, color = 1, scale = 1.0, length = math.ceil(data.seconds / 60),
        })
    end,
    ['cd_dispatch'] = function(data)
        local alert = {
            job_table = { 'police' }, coords = data.coords, title = ('%s - %s'):format(data.code, data.title), message = data.message,
            flash = 0, unique_id = tostring(math.random(1000000, 9999999)), sound = 1,
            blip = { sprite = 310, scale = 1.0, colour = 1, flashes = false, text = data.title, time = math.ceil(data.seconds / 60), radius = data.radius },
        }
        local _, officers = Police.onDuty()
        for i = 1, #officers do TriggerClientEvent('cd_dispatch:AddNotification', officers[i], alert) end
    end,
    ['qs-dispatch'] = function(data)
        TriggerEvent('qs-dispatch:server:CreateDispatchCall', {
            job = { 'police' }, callLocation = data.coords, callCode = { code = data.code, snippet = data.title }, message = data.message, flashes = false,
            blip = { sprite = 310, scale = 1.0, colour = 1, flashes = false, text = data.title, time = data.seconds * 1000 },
        })
    end,
    custom = function(data) if not config.customDispatch(data) then builtin(data) end end,
    builtin = builtin,
}

---@param coords vector3 real position of the grave
---@param reason 'start' | 'noise' | 'open' | 'greed'
function Police.alert(coords, reason)
    local s = Store.settings.police
    local angle, distance = math.random() * math.pi * 2, math.sqrt(math.random()) * s.offset
    local blurred = vec3(coords.x + math.cos(angle) * distance, coords.y + math.sin(angle) * distance, coords.z)

    local data = {
        coords = blurred, reason = reason, code = '10-31', radius = s.offset + 15.0, seconds = s.blipSeconds,
        title = locale('police_title'), message = locale('police_' .. reason),
    }

    SetTimeout(s.delay * 1000, function()
        local choice = s.dispatch == 'auto' and detect() or s.dispatch
        local ok, err = pcall(handlers[choice] or builtin, data)
        if not ok then
            lib.print.error(('dispatch "%s" failed, using the built-in alert: %s'):format(choice, err))
            builtin(data)
        end
    end)
end

return Police
