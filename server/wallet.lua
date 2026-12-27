-- Chris's wallet. Paying the Vinewood Zombie tells a player where it lies; it holds nothing but who he was,
-- and the reverend at the chapel thanks whoever brings it back.
-- Progress is kept in the character's metadata, so it survives restarts.
local config = require 'config.server'
local Store = require 'server.store'
local Security = require 'server.security'
local Mind = require 'server.mind'
local Nearby = require 'server.nearby'
local Language = require 'server.language'

local Wallet = {}

local offers = {} ---@type table<string, number> citizenid -> until when the Vinewood Zombie can be paid

local STAGE = 'graveWallet'
local TOLD, CARRYING = 1, 2
local CARD = 'chris_edwards_card'

local function setStage(src, stage) exports.qbx_core:SetMetadata(src, STAGE, stage) end

local function characterOf(src)
    local player = exports.qbx_core:GetPlayer(src)
    return player, player and player.PlayerData.citizenid
end

---He climbed out of this player's grave, so they may pay him.
function Wallet.offer(cid) offers[cid] = os.time() + 300 end

function Wallet.offered(src)
    local _, cid = characterOf(src)
    return cid ~= nil and (offers[cid] or 0) >= os.time()
end

---Where to go next, for players who are part of it.
function Wallet.tip(src)
    local player = characterOf(src)
    local stage = player and player.PlayerData.metadata[STAGE]
    if stage == TOLD then
        local spot = config.wallet
        return { stage = TOLD, x = spot.coords.x, y = spot.coords.y, z = spot.coords.z, heading = spot.heading }
    elseif stage == CARRYING then
        local door = Store.chapel or config.chapel
        return { stage = CARRYING, x = door.x, y = door.y, z = door.z, heading = door.heading }
    end
end

---Only counts when he really turned up; admins can also use the panel preview.
function Wallet.pay(src)
    local player, cid = characterOf(src)
    if not player or not Store.ready then return { error = 'not_loaded' } end
    local offer = offers[cid]
    if (offer or 0) < os.time() and not IsPlayerAceAllowed(src, 'command.' .. config.adminCommand) then
        return { error = 'bad_request' }
    end

    offers[cid] = nil -- before the money, so one visit cannot be paid twice
    if not exports.qbx_core:RemoveMoney(src, 'cash', 20, 'vinewood-zombie-therapy') then
        offers[cid] = offer
        return { error = 'broke' }
    end
    if player.PlayerData.metadata[STAGE] ~= CARRYING then setStage(src, TOLD) end -- never lose one they already hold
    return { tip = Wallet.tip(src) }
end

---Shared gate for finding the wallet and handing it over.
---@return table? player, string? reason
local function at(src, stage, x, y, z)
    local player = characterOf(src)
    if not player or player.PlayerData.metadata[STAGE] ~= stage then return nil, 'bad_request' end
    local meta = player.PlayerData.metadata
    if meta.isdead or meta.inlaststand or meta.ishandcuffed or GetPlayerRoutingBucket(src) ~= 0 then return nil, 'cannot_now' end
    if #(GetEntityCoords(GetPlayerPed(src)) - vec3(x, y, z)) > config.interactDistance then
        Security.strike(src, 'used the wallet from too far away')
        return nil, 'too_far'
    end
    return player
end

function Wallet.take(src)
    local spot = config.wallet.coords
    local player, reason = at(src, TOLD, spot.x, spot.y, spot.z)
    if not player then return { error = reason } end
    setStage(src, CARRYING)
    return { tip = Wallet.tip(src) }
end

---A keepsake. One each; anyone who lost theirs gets another next time.
local function giveCard(src)
    if not Store.itemExists(CARD) then
        lib.print.warn(('%s is not in ox_inventory yet: see install/items.lua, then restart the whole server'):format(CARD))
        return false
    end
    local inventory = exports.ox_inventory
    if (inventory:GetItemCount(src, CARD) or 0) > 0 or not inventory:CanCarryItem(src, CARD, 1) then return false end
    return inventory:AddItem(src, CARD, 1) and true or false
end

local owed = {} ---@type table<string, boolean> citizenid -> returned the wallet, not blessed yet

---A full cure: fed, healed, calm and clear-headed. It comes once the reverend is back inside.
function Wallet.bless(src)
    local player, cid = characterOf(src)
    if not player or not owed[cid] then return { error = 'bad_request' } end
    local meta = player.PlayerData.metadata
    if meta.isdead or meta.inlaststand then return { error = 'cannot_now' } end
    owed[cid] = nil

    for key, value in pairs({ hunger = 100, thirst = 100, stress = 0 }) do exports.qbx_core:SetMetadata(src, key, value) end
    TriggerClientEvent('hud:client:UpdateStress', src, 0)
    if GetResourceState('qbx_medical') == 'started' then exports.qbx_medical:Heal(src) end -- wounds and bleeding
    Mind.treat(src, true, true)
    Nearby.around(src, 60.0, 'cr_graverobbing:client:blessed', src)
    return {}
end

---The reverend's thanks: cash and a card. The blessing follows when he is gone.
function Wallet.give(src)
    local door = Store.chapel or config.chapel
    local player, reason = at(src, CARRYING, door.x, door.y, door.z)
    if not player then return { error = reason } end

    setStage(src, 0) -- before the money, so it cannot be handed in twice
    local s = Store.settings.general
    local amount = math.random(math.min(s.walletMin, s.walletMax), math.max(s.walletMin, s.walletMax))
    if not exports.qbx_core:AddMoney(src, 'cash', amount, 'grave-wallet') then
        setStage(src, CARRYING)
        return { error = 'cannot_now' }
    end

    local cid = player.PlayerData.citizenid
    owed[cid] = true
    SetTimeout(60000, function() -- they were interrupted before it could happen
        if not owed[cid] then return end
        local now = exports.qbx_core:GetPlayerByCitizenId(cid)
        if now then Wallet.bless(now.PlayerData.source) end
        owed[cid] = nil
    end)

    Security.log(src, 'cr_graverobbing:loot', ('returned the wallet: $%d'):format(amount))
    return { amount = amount, card = giveCard(src) }
end

---Admins set the chapel door by standing at it, facing it.
lib.addCommand('gravechapel', { help = 'Stand at the chapel door, facing it, to set where the wallet is returned', restricted = config.adminGroup }, function(src)
    if src == 0 then return lib.print.info('Run this command in game.') end
    local ped = GetPlayerPed(src)
    local here = GetEntityCoords(ped)
    Store.saveChapel({ x = here.x, y = here.y, z = here.z - 1.0, heading = GetEntityHeading(ped) })
    Security.log(src, 'cr_graverobbing:admin', ('chapel door at %.1f %.1f'):format(here.x, here.y))
    exports.qbx_core:Notify(src, Language.text(src, 'chapel_saved'), 'success')
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        local tip = Wallet.tip(id)
        if tip and tip.stage == CARRYING then TriggerClientEvent('cr_graverobbing:client:tip', id, tip) end
    end
end)

return Wallet
