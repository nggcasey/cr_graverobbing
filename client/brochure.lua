-- The cemetery brochure: a leaflet to hand out to players. It hints at everything and gives nothing away.
local State = require 'client.state'

local Brochure = {}
local open = false

local function close()
    if not open then return end
    open = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'brochure' })
end

RegisterNUICallback('closeBrochure', function(_, reply)
    close()
    reply({})
end)

---Shows the brochure and returns once it has been put away.
function Brochure.read()
    if open or State.threat or State.busy or State.talking or IsPedDeadOrDying(cache.ped, true) then return end
    open = true
    local panels = {}
    for i = 1, 6 do panels[i] = locale('brochure_' .. i) end
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'brochure', brochure = {
        name = locale('brochure_name'), place = locale('brochure_place'), tagline = locale('brochure_tagline'), take = locale('brochure_take'),
        panels = panels, small = locale('brochure_small'), hint = locale('brochure_hint'),
    } })
    while open do
        if State.threat or IsPedDeadOrDying(cache.ped, true) then close() end
        Wait(200)
    end
end

RegisterNetEvent('cr_graverobbing:client:brochure', Brochure.read)

---Item use: `client = { export = 'cr_graverobbing.useBrochure' }` in ox_inventory.
exports('useBrochure', function()
    if open then return end
    exports.ox_inventory:closeInventory()
    CreateThread(function()
        Wait(250) -- the inventory gives the cursor back as it closes
        Brochure.read()
    end)
end)

return Brochure
