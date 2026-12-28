local Store = require 'server.store'
local Security = require 'server.security'
local Sessions = require 'server.sessions'
local Mind = require 'server.mind'
local Wallet = require 'server.wallet'
local wearCrucifix = require 'server.crucifix'
local Show = require 'server.show'
local Language = require 'server.language'
require 'server.admin'
local Police = require 'server.police'
local Photos = require 'server.photos'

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
register('photo', 10000, 2, Sessions.photo)

register('sync', 10000, 4, function(src, language)
    Language.set(src, language)
    while not Store.ready do Wait(100) end
    return { config = Store.public(), scenes = Sessions.scenes(src), afflicted = Mind.of(src), tip = Wallet.tip(src) }
end)

RegisterNetEvent('cr_graverobbing:server:tool', function(token, inHand)
    local src = source
    if not Security.allow(src, 'tool', 5000, 12) then return end
    Sessions.tool(src, token, inHand)
end)

register('therapy', 10000, 2, Wallet.pay)
register('wallet', 5000, 3, Wallet.take)
register('returnWallet', 5000, 3, Wallet.give)
register('blessing', 5000, 3, Wallet.bless)

RegisterNetEvent('cr_graverobbing:server:banished', function()
    local src = source
    if Security.allow(src, 'banished', 5000, 8) then wearCrucifix(src) end
end)

RegisterNetEvent('cr_graverobbing:server:language', function(key)
    local src = source
    if Security.allow(src, 'language', 10000, 5) then Language.set(src, key) end
end)

AddEventHandler('playerDropped', function()
    local src = source
    Language.clear(src)
    Show.stop(src)
    Sessions.close(src)
    Security.clear(src)
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(src)
    Show.stop(src)
    Sessions.close(src)
end)

CreateThread(function()
    Store.load()
    Store.broadcast()
    Police.advise()
    Photos.advise()

    while true do
        Wait(5000)
        Sessions.sweep()
    end
end)
