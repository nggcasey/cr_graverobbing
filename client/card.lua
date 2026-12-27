-- The Chris Edwards card: a keepsake with a picture on the front and who he was on the back.
local State = require 'client.state'

local open = false

local function close()
    if not open then return end
    open = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'card' })
end

RegisterNUICallback('closeCard', function(_, reply)
    close()
    reply({})
end)

---Item use: `client = { export = 'cr_graverobbing.useCard' }` in ox_inventory.
exports('useCard', function()
    if open or State.threat or State.busy or State.talking or IsPedDeadOrDying(cache.ped, true) then return end
    exports.ox_inventory:closeInventory()
    Wait(250) -- the inventory gives the cursor back as it closes
    open = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'card', card = {
        name = 'Chris Edwards', role = locale('card_role'), text = locale('card_text'), hint = locale('card_hint'), memory = locale('card_memory'),
    } })
    CreateThread(function()
        while open do
            if State.threat or IsPedDeadOrDying(cache.ped, true) then close() end
            Wait(200)
        end
    end)
end)
