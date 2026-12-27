-- Loot rolls. Runs on the server only; clients never see or influence the table.
local Store = require 'server.store'

local Loot = {}

local BONUS = { rare = true, legendary = true }

---@param depth number 1 for the first search of a coffin, 2 for the second...
---@param random? fun(m?: number, n?: number): number
---@return { name: string, count: number, tier: string }[]
function Loot.roll(depth, random)
    random = random or math.random
    local rules = Store.settings.lootRules

    if random() * 100 < rules.emptyChance then return {} end

    local bonus = 1 + (rules.greedBonus / 100) * (depth - 1)
    local pool, total = {}, 0

    for i = 1, #Store.loot do
        local entry = Store.loot[i]
        if entry.weight > 0 and Store.itemExists(entry.item) then
            local weight = entry.weight * (BONUS[entry.tier] and bonus or 1)
            total = total + weight
            pool[#pool + 1] = { entry = entry, weight = weight }
        end
    end

    if total <= 0 then return {} end

    local found, order = {}, {}

    for _ = 1, random(rules.rollsMin, rules.rollsMax) do
        local pick = random() * total

        for i = 1, #pool do
            pick = pick - pool[i].weight
            if pick <= 0 or i == #pool then
                local entry = pool[i].entry
                local count = random(entry.min, entry.max)

                if found[entry.item] then
                    found[entry.item].count = found[entry.item].count + count
                else
                    found[entry.item] = { name = entry.item, count = count, tier = entry.tier }
                    order[#order + 1] = found[entry.item]
                end
                break
            end
        end
    end

    return order
end

---One item of a tier, whatever the odds of finding it would have been.
---@return { name: string, count: number, tier: string }?
local function pickTier(tier)
    local pool, total = {}, 0
    for i = 1, #Store.loot do
        local entry = Store.loot[i]
        if entry.tier == tier and entry.weight > 0 and Store.itemExists(entry.item) then
            pool[#pool + 1] = entry
            total = total + entry.weight
        end
    end
    local pick = math.random() * total
    for i = 1, #pool do
        pick = pick - pool[i].weight
        if pick <= 0 or i == #pool then
            return { name = pool[i].item, count = math.random(pool[i].min, pool[i].max), tier = tier }
        end
    end
end

---What waits in a grave the Vinewood Zombie gave away: always something rare, sometimes a relic as well.
function Loot.prize()
    local items = {}
    if math.random() * 100 < Store.settings.lootRules.tipRelic then items[1] = pickTier('legendary') end
    items[#items + 1] = pickTier('rare')
    if #items == 0 then items[1] = pickTier('legendary') or pickTier('uncommon') or pickTier('common') end
    return items
end

---Gives the items, dropping whatever does not fit at the player's feet.
---@return boolean dropped
function Loot.give(src, items)
    local overflow = {}

    for i = 1, #items do
        local item = items[i]
        local given = exports.ox_inventory:CanCarryItem(src, item.name, item.count)
            and exports.ox_inventory:AddItem(src, item.name, item.count)

        if not given then overflow[#overflow + 1] = { item.name, item.count } end
    end

    if #overflow > 0 then
        exports.ox_inventory:CustomDrop(locale('drop_label'), overflow, GetEntityCoords(GetPlayerPed(src)))
        return true
    end

    return false
end

return Loot
