-- Shows a raised crucifix to the players nearby, and wears it down. The client reports each zombie it destroyed; lying
-- about it gains nothing worth having.
local Store = require 'server.store'
local Security = require 'server.security'
local Nearby = require 'server.nearby'

local ITEM = 'silver_crucifix'

local EVENT = 'cr_graverobbing:client:cross'
local raised = {} ---@type table<number, NearbyThing> by the player holding it

local function lower(src)
    local thing = raised[src]
    if not thing then return end
    raised[src] = nil
    Nearby.remove(thing)
    Nearby.send(thing, EVENT, src, false)
end

RegisterNetEvent('cr_graverobbing:server:cross', function(up)
    local src = source
    if up ~= true then return lower(src) end
    if raised[src] or not Security.allow(src, 'cross', 10000, 6) then return end
    if GetPlayerRoutingBucket(src) ~= 0 or (exports.ox_inventory:GetItemCount(src, ITEM) or 0) < 1 then return end

    local at = GetEntityCoords(GetPlayerPed(src))
    raised[src] = {
        x = at.x, y = at.y, z = at.z, see = 40.0, forget = 55.0, skip = src, follow = src,
        arrive = function(id) TriggerClientEvent(EVENT, id, src, true) end,
        depart = function(id) TriggerClientEvent(EVENT, id, src, false) end,
    }
    Nearby.add(raised[src])
end)

AddEventHandler('playerDropped', function() lower(source) end)

local function durabilityOf(slot)
    return type(slot.metadata) == 'table' and tonumber(slot.metadata.durability) or 100
end

---Takes wear off the most worn crucifix the player has, so they go one at a time.
return function(src)
    local wear = Store.ready and Store.settings.scares.crucifixWear or 0
    if wear <= 0 then return end

    local worst
    for _, slot in pairs(exports.ox_inventory:Search(src, 'slots', ITEM) or {}) do
        if not worst or durabilityOf(slot) < durabilityOf(worst) then worst = slot end
    end
    if not worst then return end

    local inventory, left = exports.ox_inventory, durabilityOf(worst) - wear
    if left <= 0 then
        if inventory:RemoveItem(src, ITEM, 1, nil, worst.slot) then TriggerClientEvent('cr_graverobbing:client:crossBroke', src) end
    elseif worst.count > 1 then
        -- durability belongs to a whole stack, so the one in use is split off first
        if inventory:AddItem(src, ITEM, 1, { durability = left }) then inventory:RemoveItem(src, ITEM, 1, nil, worst.slot) end
    else
        inventory:SetDurability(src, worst.slot, left)
    end
end
