-- Chris's wallet. Paying the Vinewood Zombie tells a player where it lies; it holds nothing but who he was,
-- and the reverend at the chapel thanks whoever brings it back.
-- Progress is kept in the character's metadata, so it survives restarts. Every step needs the one before it, the player on
-- the spot, and at least as long as the way there takes, so nobody can jump to the reward.
local config = require 'config.server'
local Store = require 'server.store'
local Security = require 'server.security'
local Mind = require 'server.mind'
local Nearby = require 'server.nearby'
local Language = require 'server.language'

local Wallet = {}

local offers = {} ---@type table<string, table> citizenid -> the Vinewood Zombie who can be paid: { from, till, x, y, z }
local OFFER, LISTENS, EARSHOT = 300, 4, 40.0 -- seconds he can be paid, seconds he needs to climb out, metres

local STAGE = 'graveWallet'
local TOLD, CARRYING = 1, 2
local CARD = 'chris_edwards_card'

---Remembers the step together with when and where it was reached.
local function setStage(src, stage)
    local here = GetEntityCoords(GetPlayerPed(src))
    exports.qbx_core:SetMetadata(src, STAGE, stage ~= 0 and { stage = stage, at = os.time(), x = here.x, y = here.y } or 0)
end

---@return table? { stage, at?, x?, y? } the time and place are missing when an older version saved it
local function progressOf(player)
    local saved = player and player.PlayerData.metadata[STAGE]
    if type(saved) == 'number' then return { stage = saved } end
    return type(saved) == 'table' and saved or nil
end

---The fastest anybody gets somewhere: slowly up to speed, then as fast as a helicopter.
local function fastest(distance) return 10 + math.min(distance, 300.0) / 15 + math.max(0.0, distance - 300.0) / 60 end

local function tooSoon(progress, x, y)
    if not (progress.at and progress.x and progress.y) then return false end
    local passed = os.time() - progress.at
    if passed < 0 then return false end -- the clock of the server was changed
    local dx, dy = progress.x - x, progress.y - y
    return passed < fastest(math.sqrt(dx * dx + dy * dy))
end

local function characterOf(src)
    local player = exports.qbx_core:GetPlayer(src)
    return player, player and player.PlayerData.citizenid
end

---He climbed out of this player's grave, so they may pay him.
---@param place vector3
function Wallet.offer(cid, place)
    local now = os.time()
    offers[cid] = { from = now + LISTENS, till = now + OFFER, x = place.x, y = place.y, z = place.z }
end

function Wallet.offered(src)
    local _, cid = characterOf(src)
    return cid ~= nil and offers[cid] ~= nil and offers[cid].till >= os.time()
end

---Where to go next, for players who are part of it.
function Wallet.tip(src)
    local player = characterOf(src)
    local progress = progressOf(player)
    local stage = progress and progress.stage
    if stage == TOLD then
        local spot = config.wallet
        return { stage = TOLD, x = spot.coords.x, y = spot.coords.y, z = spot.coords.z, heading = spot.heading }
    elseif stage == CARRYING then
        local door = Store.chapel or config.chapel
        return { stage = CARRYING, x = door.x, y = door.y, z = door.z, heading = door.heading }
    end
end

---@return string? reason why this player cannot do anything right now
local function unable(src, player)
    local meta, ped = player.PlayerData.metadata, GetPlayerPed(src)
    if meta.isdead or meta.inlaststand or meta.ishandcuffed or GetPlayerRoutingBucket(src) ~= 0 then return 'cannot_now' end
    if not ped or ped == 0 or GetEntityHealth(ped) <= 0 or GetVehiclePedIsIn(ped, false) ~= 0 then return 'cannot_now' end
end

---Only counts when he really turned up, next to where he did. That goes for admins too: the preview sends him for real.
function Wallet.pay(src)
    local player, cid = characterOf(src)
    if not player or not Store.ready then return { error = 'not_loaded' } end
    local offer = offers[cid]
    local now = os.time()
    if not offer or now < offer.from or now > offer.till then return { error = 'bad_request' } end
    local reason = unable(src, player)
    if reason then return { error = reason } end
    if #(GetEntityCoords(GetPlayerPed(src)) - vec3(offer.x, offer.y, offer.z)) > EARSHOT then return { error = 'cannot_now' } end

    offers[cid] = nil -- before the money, so one visit cannot be paid twice
    if not exports.qbx_core:RemoveMoney(src, 'cash', 20, 'vinewood-zombie-therapy') then
        offers[cid] = offer
        return { error = 'broke' }
    end
    local progress = progressOf(player)
    if not progress or progress.stage ~= CARRYING then setStage(src, TOLD) end -- never lose one they already hold
    return { tip = Wallet.tip(src) }
end

---Shared gate for finding the wallet and handing it over.
---@return table? player, string? reason
local function at(src, stage, x, y, z)
    local player = characterOf(src)
    local progress = progressOf(player)
    if not progress or progress.stage ~= stage then return nil, 'bad_request' end
    local reason = unable(src, player)
    if reason then return nil, reason end
    if #(GetEntityCoords(GetPlayerPed(src)) - vec3(x, y, z)) > config.interactDistance then
        Security.strike(src, 'used the wallet from too far away')
        return nil, 'too_far'
    end
    if tooSoon(progress, x, y) then -- nothing is lost: they can come back at a human pace
        Security.strike(src, ('reached step %d of the wallet faster than anybody can travel'):format(stage))
        return nil, 'too_fast'
    end
    return player, nil, progress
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
    local player, reason, progress = at(src, CARRYING, door.x, door.y, door.z)
    if not player then return { error = reason } end

    setStage(src, 0) -- before the money, so it cannot be handed in twice
    local s = Store.settings.general
    local amount = math.random(math.min(s.walletMin, s.walletMax), math.max(s.walletMin, s.walletMax))
    if not exports.qbx_core:AddMoney(src, 'cash', amount, 'grave-wallet') then
        exports.qbx_core:SetMetadata(src, STAGE, progress)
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
lib.addCommand('gravechapel', { help = locale('command_gravechapel'), restricted = config.adminGroup }, function(src)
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
