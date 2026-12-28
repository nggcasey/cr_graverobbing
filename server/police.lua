local config = require 'config.server'
local Store = require 'server.store'
local Language = require 'server.language'

local Police = {}

-- The dispatch scripts this one can talk to, by the name of their resource.
local SUPPORTED = { 'ps-dispatch', 'cd_dispatch', 'qs-dispatch', 'rcore_dispatch', 'core_dispatch', 'tk_dispatch', 'lb-tablet' }

local function started(resource) return GetResourceState(resource) == 'started' end

---What is set, and whether it can work.
---@return { choice: string, problem?: 'choose'|'stopped', found: string[] }
function Police.status()
    local choice, found, known = Store.settings.police.dispatch, {}, false
    for _, name in ipairs(SUPPORTED) do
        if started(name) then found[#found + 1] = name end
        known = known or name == choice
    end
    local problem
    if choice == 'choose' then problem = 'choose' elseif known and not started(choice) then problem = 'stopped' end
    return { choice = choice, problem = problem, found = found }
end

---Reminds the owner in the server console.
function Police.advise()
    local status = Police.status()
    if not status.problem then return end
    local running = #status.found > 0 and (' Running on this server: %s.'):format(table.concat(status.found, ', ')) or ''
    lib.print.warn((status.problem == 'choose' and 'no police dispatch system has been chosen.' or ('the chosen dispatch system "%s" is not running.'):format(status.choice))
        .. running .. (' Officers get the built-in alert until you choose one on the Police page of /%s.'):format(config.adminCommand))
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
    -- https://github.com/Project-Sloth/ps-dispatch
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
    -- https://docs.codesign.pro/paid-scripts/dispatch
    ['cd_dispatch'] = function(data)
        local alert = {
            job_table = { 'police' }, coords = data.coords, title = ('%s - %s'):format(data.code, data.title), message = data.message,
            flash = 0, unique_id = tostring(math.random(1000000, 9999999)), sound = 1,
            blip = { sprite = 310, scale = 1.0, colour = 1, flashes = false, text = data.title, time = math.ceil(data.seconds / 60), radius = data.radius },
        }
        local _, officers = Police.onDuty()
        for i = 1, #officers do TriggerClientEvent('cd_dispatch:AddNotification', officers[i], alert) end
    end,
    -- https://www.quasar-store.com/docs/dispatch-and-mdt/create-dispatch-call
    ['qs-dispatch'] = function(data)
        TriggerEvent('qs-dispatch:server:CreateDispatchCall', {
            job = { 'police' }, callLocation = data.coords, callCode = { code = data.code, snippet = data.title }, message = data.message, flashes = false,
            blip = { sprite = 310, scale = 1.0, colour = 1, flashes = false, text = data.title, time = data.seconds * 1000 },
        })
    end,
    -- https://documentation.rcore.cz/paid-resources/rcore_dispatch/add-alerts
    ['rcore_dispatch'] = function(data)
        TriggerEvent('rcore_dispatch:server:sendAlert', {
            code = data.code, default_priority = 'medium', coords = data.coords, job = 'police', text = ('%s. %s'):format(data.title, data.message),
            type = 'alerts', blip_time = data.seconds,
            blip = { sprite = 310, colour = 1, scale = 1.0, text = data.title, flashes = false, radius = data.radius },
        })
    end,
    -- https://docs.c8re.store/core-dispatch/alerts
    ['core_dispatch'] = function(data)
        exports['core_dispatch']:sendAlert({
            code = data.code, message = ('%s. %s'):format(data.title, data.message), extraInfo = {}, coords = data.coords, priority = false,
            job = 'police', time = data.seconds * 1000, blip = 310, color = 1,
        })
    end,
    -- https://tk-scripts.gitbook.io/docs/tk_dispatch/exports/server
    ['tk_dispatch'] = function(data)
        exports.tk_dispatch:addCall({
            title = data.title, code = data.code, message = data.message, coords = data.coords, jobs = { 'police' }, removeTime = data.seconds * 1000,
            blip = { sprite = 310, scale = 1.0, color = 1, radius = data.radius },
        })
    end,
    -- https://lbscripts.com/docs/tablet/script-integration/server-exports/ does not name the unit of `time`; its examples fit seconds
    ['lb-tablet'] = function(data)
        exports['lb-tablet']:AddDispatch({
            priority = 'medium', code = data.code, title = data.title, description = data.message, job = 'police', time = data.seconds,
            location = { label = data.place, coords = { x = data.coords.x, y = data.coords.y } },
            blip = { type = 'radius', sprite = 310, color = 1, label = data.title, radius = data.radius },
        })
    end,
    custom = function(data)
        local handled = config.customDispatch(data)
        if handled == 'client' then
            local count, officers = Police.onDuty()
            if count > 0 then TriggerClientEvent('cr_graverobbing:client:customDispatch', officers[math.random(#officers)], data) end
        elseif not handled then
            builtin(data)
        end
    end,
    builtin = builtin,
}

---Hands an alert to the dispatch system that is set. Nothing gets lost: when that one cannot take it, the built-in alert does.
---@return string via which one was used
local function send(data)
    local status = Police.status()
    if status.problem then
        builtin(data)
        return 'builtin'
    end
    local ok, err = pcall(handlers[status.choice], data)
    if ok then return status.choice end
    lib.print.error(('dispatch "%s" failed, using the built-in alert: %s'):format(status.choice, err))
    builtin(data)
    return 'builtin'
end

---@param coords vector3 real position of the grave
---@param reason 'start' | 'noise' | 'open' | 'greed' | 'thud' | 'flash'
local function describe(coords, reason)
    local s = Store.settings.police
    local angle, distance = math.random() * math.pi * 2, math.sqrt(math.random()) * s.offset
    local cemetery = Store.cemeteryAt(coords.x, coords.y, coords.z)
    return {
        coords = vec3(coords.x + math.cos(angle) * distance, coords.y + math.sin(angle) * distance, coords.z),
        reason = reason, code = '10-31', radius = s.offset + 15.0, seconds = s.blipSeconds, place = cemetery and cemetery.label or '?',
        title = locale('police_title'), message = locale('police_' .. reason),
    }
end

function Police.alert(coords, reason)
    local data = describe(coords, reason)
    SetTimeout(Store.settings.police.delay * 1000, function() send(data) end)
end

---Sends one straight away, so an admin can see whether it arrives.
---@return string via, number officers on duty to receive it
function Police.test(coords)
    local via = send(describe(coords, 'start'))
    return via, (Police.onDuty())
end

return Police
