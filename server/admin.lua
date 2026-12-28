-- Admin panel back end. Every handler checks the ACE again; the panel being open proves nothing.
local config = require 'config.server'
local schema = require 'data.schema'
local Store = require 'server.store'
local Validate = require 'server.validate'
local Security = require 'server.security'
local Sessions = require 'server.sessions'
local Mind = require 'server.mind'
local Police = require 'server.police'
local Photos = require 'server.photos'
local Wallet = require 'server.wallet'
local Language = require 'server.language'

local BROCHURE = 'cemetery_brochure'

local ace = ('command.%s'):format(config.adminCommand)

local function isAdmin(src) return IsPlayerAceAllowed(src, ace) end

---Registers an admin-only callback with a permission check, rate limit and audit log.
local function register(name, audit, handler)
    lib.callback.register('cr_graverobbing:admin:' .. name, function(src, ...)
        if not isAdmin(src) then
            Security.strike(src, ('admin request without permission: %s'):format(name))
            return { error = 'no_permission' }
        end
        if not Security.allow(src, 'admin', 10000, 60) then return { error = 'too_fast' } end
        local result = handler(src, ...)
        if audit and not (result and result.error) then
            Security.log(src, 'cr_graverobbing:admin', ('%s: %s'):format(name, result and result.audit or 'done'))
        end
        return result
    end)
end

local function itemList()
    local list = {}
    for name, item in pairs(exports.ox_inventory:Items()) do
        list[#list + 1] = { name = name, label = item.label or name }
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function snapshot()
    local perCemetery = {}
    for _, grave in pairs(Store.graves) do perCemetery[grave.cemetery] = (perCemetery[grave.cemetery] or 0) + 1 end
    return {
        settings = Store.settings, loot = Store.loot, cemeteries = Store.cemeteryList(), graveCounts = perCemetery,
        chapel = Store.chapel ~= nil, overview = Sessions.overview(), police = exports.qbx_core:GetDutyCountType('leo') or 0, dispatch = Police.status(), gallery = Photos.status(),
    }
end

register('open', false, function()
    local data = snapshot()
    data.schema, data.items = schema, itemList()
    return data
end)

register('refresh', false, snapshot)

register('saveSection', true, function(_, section, values)
    if type(section) ~= 'string' or type(values) ~= 'table' then return { error = 'bad_request' } end
    local known = false
    for i = 1, #schema do known = known or schema[i].id == section end
    if not known then return { error = 'bad_request' } end

    local rejected
    Store.settings, rejected = Validate.settings({ [section] = values }, Store.settings, Store.itemExists, section)
    Store.saveSettings()
    return { values = Store.settings[section], rejected = rejected, audit = section }
end)

register('saveLoot', true, function(_, loot)
    local clean, err, detail = Validate.loot(loot, Store.itemExists, config.maxLootEntries)
    if not clean then return { error = err, detail = detail } end
    Store.loot = clean
    Store.saveLoot()
    return { loot = clean, audit = ('%d entries'):format(#clean) }
end)

local function newId(prefix, map)
    local id
    repeat id = ('%s_%x'):format(prefix, math.random(0x100000, 0xffffff)) until not map[id]
    return id
end

register('addCemetery', true, function(src, label, radius)
    if #Store.cemeteryList() >= config.maxCemeteries then return { error = 'too_many' } end
    label = Validate.text(label, 40, nil)
    if not label or not Validate.number(radius) then return { error = 'bad_request' } end

    local pos = GetEntityCoords(GetPlayerPed(src)) -- always the admin's real position
    local id = newId('cem', Store.cemeteries)
    Store.cemeteries[id] = {
        id = id, label = label, x = Validate.round(pos.x, 2), y = Validate.round(pos.y, 2), z = Validate.round(pos.z, 2),
        radius = Validate.clamp(Validate.round(radius, 1), 5, 400) + 0.0, enabled = true, locked = false,
    }
    Store.saveCemeteries()
    return { cemeteries = Store.cemeteryList(), audit = label }
end)

register('editCemetery', true, function(_, id, changes)
    local cemetery = type(id) == 'string' and Store.cemeteries[id]
    if not cemetery or type(changes) ~= 'table' then return { error = 'bad_request' } end

    if changes.label ~= nil then cemetery.label = Validate.text(changes.label, 40, cemetery.label) end
    if Validate.number(changes.radius) then cemetery.radius = Validate.clamp(Validate.round(changes.radius, 1), 5, 400) + 0.0 end
    if type(changes.enabled) == 'boolean' then cemetery.enabled = changes.enabled end
    if type(changes.locked) == 'boolean' then cemetery.locked = changes.locked end

    Store.saveCemeteries()
    return { cemeteries = Store.cemeteryList(), audit = cemetery.label }
end)

register('deleteCemetery', true, function(_, id)
    local cemetery = type(id) == 'string' and Store.cemeteries[id]
    if not cemetery then return { error = 'bad_request' } end

    Store.cemeteries[id] = nil
    for graveId, grave in pairs(Store.graves) do
        if grave.cemetery == id then Store.graves[graveId] = nil end
    end
    Store.saveCemeteries()
    Store.saveGraves()
    return { cemeteries = Store.cemeteryList(), audit = cemetery.label }
end)

register('addGrave', true, function(src, data)
    if type(data) ~= 'table' then return { error = 'bad_request' } end
    if Store.graveCount() >= config.maxSavedGraves then return { error = 'too_many' } end

    local x, y, z = Validate.coords(data.coords)
    if not x or not Validate.number(data.heading) then return { error = 'bad_request' } end
    if #(GetEntityCoords(GetPlayerPed(src)) - vec3(x, y, z)) > 30.0 then return { error = 'too_far' } end

    local cemetery = Store.cemeteryAt(x, y, z)
    if not cemetery then return { error = 'outside_cemetery' } end

    for _, grave in pairs(Store.graves) do
        local dx, dy = grave.x - x, grave.y - y
        if dx * dx + dy * dy < 1.44 and math.abs(grave.z - z) < 3 then return { error = 'grave_exists' } end
    end

    -- only headstones from the client config's list are ever sent; keep the format strict regardless
    local model = type(data.model) == 'string' and #data.model <= 50 and data.model:match('^[%w_]*grave[%w_]*$') or nil
    local id = newId('grave', Store.graves)
    Store.graves[id] = {
        id = id, cemetery = cemetery.id, model = model, x = Validate.round(x, 2), y = Validate.round(y, 2),
        z = Validate.round(z, 2), heading = Validate.round(data.heading % 360, 1),
    }
    Store.saveGraves()
    return { id = id, audit = ('%s at %.1f %.1f'):format(cemetery.label, x, y) }
end)

register('deleteGrave', true, function(_, id)
    if type(id) ~= 'string' or not Store.graves[id] then return { error = 'bad_request' } end
    Store.graves[id] = nil
    Store.saveGraves()
    return { audit = id }
end)

register('resetCooldowns', true, function()
    Sessions.resetCooldowns()
    return {}
end)

---Checks, causes or cures one player's hallucinations.
register('mind', true, function(_, target, action)
    if math.type(target) ~= 'integer' or not exports.qbx_core:GetPlayer(target) then return { error = 'no_player' } end
    if action == 'cure' then Mind.treat(target, true)
    elseif action == 'afflict' then Mind.afflict(target)
    elseif action ~= 'check' then return { error = 'bad_request' } end

    local mind = Mind.read(target)
    if not mind then return { error = 'no_player' } end
    return { name = GetPlayerName(target), torment = mind.torment, afflicted = mind.afflicted, audit = ('%s player %d'):format(action, target) }
end)

---The Vinewood Zombie comes to the admin who asked for him, and can be paid like any other time.
register('meet', true, function(src)
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return { error = 'no_player' } end
    Wallet.offer(player.PlayerData.citizenid, GetEntityCoords(GetPlayerPed(src)))
    return {}
end)

---Sends the police a call from where the admin stands, through whatever dispatch system is set.
register('testAlert', true, function(src)
    local via, officers = Police.test(GetEntityCoords(GetPlayerPed(src)))
    return { via = via, officers = officers, audit = via }
end)

---Puts brochures in the pockets of one player, or of the admin when no player is given.
register('brochure', true, function(src, amount, target)
    if math.type(amount) ~= 'integer' or amount < 1 or amount > 50 then return { error = 'bad_request' } end
    target = target or src
    if math.type(target) ~= 'integer' or not exports.qbx_core:GetPlayer(target) then return { error = 'no_player' } end
    if not Store.itemExists(BROCHURE) then return { error = 'brochure_missing' } end

    local inventory = exports.ox_inventory
    if not inventory:CanCarryItem(target, BROCHURE, amount) or not inventory:AddItem(target, BROCHURE, amount) then return { error = 'brochure_full' } end
    return { name = GetPlayerName(target), audit = ('%d to player %d'):format(amount, target) }
end)

lib.addCommand('brochure', { help = locale('command_brochure') }, function(src)
    if src == 0 or not Security.allow(src, 'brochure', 5000, 3) then return end
    if not Store.settings.general.brochureCommand and not isAdmin(src) then
        return exports.qbx_core:Notify(src, Language.text(src, 'cannot_now'), 'error')
    end
    TriggerClientEvent('cr_graverobbing:client:brochure', src)
end)

lib.addCommand(config.adminCommand, { help = 'Configure grave robbing', restricted = config.adminGroup }, function(src)
    if src == 0 then return lib.print.info('Run this command in game.') end
    TriggerClientEvent('cr_graverobbing:client:openPanel', src)
end)
