local Store = require 'server.store'
local Security = require 'server.security'
local Sessions = require 'server.sessions'
local Mind = require 'server.mind'
local wearCrucifix = require 'server.crucifix'
require 'server.admin'


---Registers a gameplay callback behind a rate limit.
local function register(name, window, max, handler)
    lib.callback.register('cr_graverobbing:' .. name, function(src, ...)
        if not Security.allow(src, name, window, max) then return { error = 'too_fast' } end
        return handler(src, ...)
    end)
end

register('start', 5000, 5, Sessions.start)
register('scoop', 5000, 5, Sessions.scoop)
register('open', 5000, 4, Sessions.open)
register('search', 5000, 4, Sessions.search)
register('leave', 5000, 5, Sessions.leave)
register('lift', 5000, 3, Sessions.lift)
register('under', 5000, 3, Sessions.under)
register('frisk', 5000, 3, Sessions.frisk)
register('selfie', 5000, 3, Sessions.selfie)

register('sync', 10000, 4, function(src)
    while not Store.ready do Wait(100) end
    return { config = Store.public(), scenes = Sessions.scenes(), afflicted = Mind.of(src) }
end)

RegisterNetEvent('cr_graverobbing:server:tool', function(token, inHand)
    local src = source
    if not Security.allow(src, 'tool', 5000, 12) then return end
    Sessions.tool(src, token, inHand)
end)

---The Vinewood Zombie's fee. It only ever takes money, so there is nothing here to exploit.
register('therapy', 10000, 2, function(src)
    if exports.qbx_core:RemoveMoney(src, 'cash', 20, 'vinewood-zombie-therapy') then return {} end
    return { error = 'broke' }
end)

RegisterNetEvent('cr_graverobbing:server:banished', function()
    local src = source
    if Security.allow(src, 'banished', 5000, 8) then wearCrucifix(src) end
end)

AddEventHandler('playerDropped', function()
    local src = source
    Sessions.close(src)
    Security.clear(src)
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(src)
    Sessions.close(src)
end)

CreateThread(function()
    Store.load()
    Store.broadcast()

    while true do
        Wait(5000)
        Sessions.sweep()
    end
end)
