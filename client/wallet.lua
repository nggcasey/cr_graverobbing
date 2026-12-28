-- The wallet from under the bench: opened with a click, and everything in it can be taken out and read.
-- What the things say is all true: this is the real Chris Edwards the bench is dedicated to. Please keep it that way.
local State = require 'client.state'

local Wallet = {}
local open = false

local function close()
    if not open then return end
    open = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'wallet' })
end

RegisterNUICallback('closeWallet', function(_, reply)
    close()
    reply({})
end)

---The text is one paragraph per thing: "**Name.** What it says." The last one, without a name, is what is missing.
local function contents()
    local items, rest = {}, ''
    for paragraph in (locale('wallet_content') .. '\n\n'):gmatch('(.-)\n\n') do
        local name, text = paragraph:match('^%*%*(.-)%.?%*%*%s*(.*)$')
        if name then items[#items + 1] = { name = name, text = text } elseif paragraph ~= '' then rest = paragraph end
    end
    return items, rest
end

---Shows the wallet and returns once it has been put away.
function Wallet.look()
    if open or State.threat or IsPedDeadOrDying(cache.ped, true) then return end
    open = true
    local items, rest = contents()
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'wallet', wallet = {
        title = locale('wallet_header'), items = items, rest = rest, close = locale('wallet_close'),
        openHint = locale('wallet_open_hint'), itemHint = locale('wallet_item_hint'),
    } })
    while open do
        if State.threat or IsPedDeadOrDying(cache.ped, true) then close() end
        Wait(100)
    end
end

return Wallet
