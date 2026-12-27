-- What twenty dollars buys from the Vinewood Zombie: the wallet under the bench on the hill.
-- The server remembers who was told, and pays each of them once.
local config = require 'config.server'
local Store = require 'server.store'
local Security = require 'server.security'

local Wallet = {}

local offers = {} ---@type table<string, number> citizenid -> until when the Vinewood Zombie can be paid
local told = {}   ---@type table<string, boolean> citizenid -> knows about the wallet

local function characterOf(src)
    local player = exports.qbx_core:GetPlayer(src)
    return player, player and player.PlayerData.citizenid
end

---He climbed out of this player's grave, so they may pay him.
function Wallet.offer(cid) offers[cid] = os.time() + 300 end

---Where to look, for players who know.
function Wallet.tip(src)
    local _, cid = characterOf(src)
    if not cid or not told[cid] then return end
    local spot = config.wallet
    return { x = spot.coords.x, y = spot.coords.y, z = spot.coords.z, heading = spot.heading }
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
    told[cid] = true
    return { tip = Wallet.tip(src) }
end

function Wallet.take(src)
    local player, cid = characterOf(src)
    if not player or not told[cid] then return { error = 'bad_request' } end

    local meta, ped = player.PlayerData.metadata, GetPlayerPed(src)
    if meta.isdead or meta.inlaststand or meta.ishandcuffed or GetPlayerRoutingBucket(src) ~= 0 then return { error = 'cannot_now' } end
    if #(GetEntityCoords(ped) - config.wallet.coords) > config.interactDistance then
        Security.strike(src, 'took the wallet from too far away')
        return { error = 'too_far' }
    end

    told[cid] = nil -- before the money, so it cannot be taken twice
    local s = Store.settings.general
    local low, high = math.min(s.walletMin, s.walletMax), math.max(s.walletMin, s.walletMax)
    local amount = math.random(low, high)
    if not exports.qbx_core:AddMoney(src, 'cash', amount, 'grave-wallet') then
        told[cid] = true
        return { error = 'cannot_now' }
    end
    Security.log(src, 'cr_graverobbing:loot', ('wallet: $%d'):format(amount))
    return { amount = amount }
end

return Wallet
