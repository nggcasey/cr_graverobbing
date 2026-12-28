-- Settings, loot, cemeteries and saved graves. Kept in memory, written to the database on change.
local defaults = require 'data.defaults'
local config = require 'config.server'
local Validate = require 'server.validate'

local Store = {
    settings = nil,   ---@type table
    loot = {},        ---@type table[]
    cemeteries = {},  ---@type table<string, table>
    graves = {},      ---@type table<string, table>
    chapel = nil,     ---@type table? the chapel door, once an admin has set it
    ready = false,
}

function Store.itemExists(name)
    return exports.ox_inventory:Items(name) ~= nil
end

local function save(name, data)
    MySQL.prepare('INSERT INTO `graverobbing_store` (`name`, `data`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `data` = VALUES(`data`)', {
        name, json.encode(data),
    })
end

local function values(map)
    local list = {}
    for _, entry in pairs(map) do list[#list + 1] = entry end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

function Store.cemeteryList() return values(Store.cemeteries) end
function Store.graveList() return values(Store.graves) end

function Store.graveCount()
    local count = 0
    for _ in pairs(Store.graves) do count = count + 1 end
    return count
end

-- The settings a player's game works with. All others, such as the odds of loot, police, scares and falling ill, stay here.
local PUBLIC = {
    general = { 'enabled', 'nightOnly', 'nightStart', 'nightEnd', 'shovelItem', 'scoopSeconds', 'searchSeconds', 'maxSearches', 'bodyEnabled' },
    difficulty = { 'sweetSpot', 'sweeps', 'hits' },
    scares = { 'enabled', 'intensity', 'lethal', 'zombieMin', 'zombieMax', 'zombieHealth', 'zombieDamage', 'zombieRunners', 'ghostSpeed', 'ghostDamage', 'ghostSeconds', 'hauntMinutes' },
    mind = { 'enabled', 'everyMin', 'everyMax', 'chaseChance', 'hurts' },
}

local function shared(section)
    local out = {}
    for _, key in ipairs(PUBLIC[section]) do out[key] = Store.settings[section][key] end
    return out
end

---What clients need to run the activity.
function Store.public()
    local s = Store.settings
    return {
        general = shared('general'),
        difficulty = shared('difficulty'),
        immersion = s.immersion,
        scares = shared('scares'),
        mind = shared('mind'),
        cemeteries = Store.cemeteryList(),
        graves = Store.graveList(),
    }
end

function Store.broadcast()
    TriggerClientEvent('cr_graverobbing:client:config', -1, Store.public())
end

function Store.saveSettings() save('settings', Store.settings) Store.broadcast() end
function Store.saveChapel(door)
    Store.chapel = door
    save('chapel', door)
end
function Store.saveLoot() save('loot', Store.loot) end
function Store.saveCemeteries() save('cemeteries', Store.cemeteryList()) Store.broadcast() end
function Store.saveGraves() save('graves', Store.graveList()) Store.broadcast() end

local function toMap(list)
    local map = {}
    for i = 1, #list do map[list[i].id] = list[i] end
    return map
end

function Store.cemeteryAt(x, y, z)
    for _, cemetery in pairs(Store.cemeteries) do
        if cemetery.enabled then
            local dx, dy = x - cemetery.x, y - cemetery.y
            if dx * dx + dy * dy <= cemetery.radius * cemetery.radius and math.abs(z - cemetery.z) < 80.0 then
                return cemetery
            end
        end
    end
end

---Loads everything. Falls back to defaults for anything missing or unreadable.
function Store.load()
    local rows = {}
    local ok, err = pcall(function()
        MySQL.query.await([[
            CREATE TABLE IF NOT EXISTS `graverobbing_store` (
                `name` VARCHAR(50) NOT NULL,
                `data` LONGTEXT NOT NULL,
                PRIMARY KEY (`name`)
            )
        ]])
        MySQL.query.await([[
            CREATE TABLE IF NOT EXISTS `graverobbing_minds` (
                `citizenid` VARCHAR(50) NOT NULL,
                `torment` FLOAT NOT NULL DEFAULT 0,
                `afflicted` TINYINT NOT NULL DEFAULT 0,
                `updated_at` BIGINT NOT NULL DEFAULT 0,
                PRIMARY KEY (`citizenid`)
            )
        ]])
        rows = MySQL.query.await('SELECT `name`, `data` FROM `graverobbing_store`') or {}
    end)

    if not ok then
        lib.print.error(('could not read the database, using default settings and nothing will be saved: %s'):format(err))
    end

    local saved = {}
    for i = 1, #rows do
        local decoded, data = pcall(json.decode, rows[i].data)
        if decoded and type(data) == 'table' then saved[rows[i].name] = data end
    end

    local always = function() return true end -- an item removed later must not wipe the settings
    Store.settings = Validate.settings(saved.settings, nil, always)
    Store.loot = saved.loot and Validate.loot(saved.loot, always, config.maxLootEntries) or defaults.loot
    Store.cemeteries = toMap(saved.cemeteries or defaults.cemeteries)
    Store.graves = toMap(saved.graves or defaults.graves)

    local door = saved.chapel
    if door and Validate.coords(door) and Validate.number(door.heading) then Store.chapel = door end

    local missing = {}
    for i = 1, #Store.loot do
        if not Store.itemExists(Store.loot[i].item) then missing[#missing + 1] = Store.loot[i].item end
    end
    for _, key in ipairs({ 'shovelItem', 'crowbarItem' }) do
        local item = Store.settings.general[key]
        if item ~= '' and not Store.itemExists(item) then missing[#missing + 1] = item end
    end
    if #missing > 0 then
        lib.print.warn(('these items are not in ox_inventory and will be skipped: %s (see install/items.lua)'):format(table.concat(missing, ', ')))
    end

    Store.ready = true
end

return Store
