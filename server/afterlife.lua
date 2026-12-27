-- Money and a text message from someone who should not have a phone.
local Security = require 'server.security'
local Language = require 'server.language'

local Afterlife = {}

local NUMBER = '0000000' -- never a real player's number, and always the same, so the messages form one conversation
local MESSAGES = 6
local DELAY = 12000

---@return boolean sent through npwd
local function text(player, message)
    local phone = player.PlayerData.charinfo and player.PlayerData.charinfo.phone
    if not phone or GetResourceState('npwd') ~= 'started' then return false end
    return (pcall(function()
        exports.npwd:emitMessage({ senderNumber = NUMBER, targetNumber = tostring(phone), message = message })
    end))
end

---Pays into the bank a little later, with a message. Follows the character, so it also arrives after a relog.
function Afterlife.pay(cid, amount)
    SetTimeout(DELAY, function()
        if not exports.qbx_core:AddMoney(cid, 'bank', amount, 'grave-selfie') then return end
        local player = exports.qbx_core:GetPlayerByCitizenId(cid)
        if not player then return end

        local src = player.PlayerData.source
        local message = Language.text(src, 'dead_text_' .. math.random(MESSAGES), amount)
        Security.log(src, 'cr_graverobbing:loot', ('selfie: $%d'):format(amount))
        TriggerClientEvent('cr_graverobbing:client:deadText', src, message, text(player, message))
    end)
end

return Afterlife
