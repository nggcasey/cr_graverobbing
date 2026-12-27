-- Wears the silver crucifix down. The client reports each zombie it destroyed; lying about it gains nothing worth having.
local Store = require 'server.store'

local ITEM = 'silver_crucifix'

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
