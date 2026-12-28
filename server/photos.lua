-- Saves the selfie to the gallery of the player's phone.
-- Only phones with a documented way in, or with public source code, are listed. Anything else goes through customGallery.
local config = require 'config.server'
local Store = require 'server.store'

local Photos = {}

-- In the order in which they are looked for.
local SUPPORTED = { 'lb-phone', '17mov_Phone', 'npwd' }
local MAX_IMAGE = 12 * 1024 * 1024

local function started(resource) return GetResourceState(resource) == 'started' end

-- `set`, never `setr`, in server.cfg: players must not get the key.
local function key() return GetConvar('graverobbing_photo_key', '') end

---What is set, and whether it can work.
---@return { choice: string, via?: string, problem?: 'none'|'stopped'|'camera'|'token'|'key' }
function Photos.status()
    local choice = Store.settings.immersion.gallery
    if choice == 'off' then return { choice = choice } end

    local via = choice
    if choice == 'auto' then
        via = nil
        for _, name in ipairs(SUPPORTED) do
            if started(name) then via = name break end
        end
        if not via then return { choice = choice, problem = 'none' } end
    end

    local problem
    if via ~= 'custom' and not started(via) then
        problem = 'stopped'
    elseif not started('screenshot-basic') and not started('screencapture') then
        problem = 'camera'
    elseif via == 'npwd' then
        local token = GetConvar('SCREENSHOT_BASIC_TOKEN', '')
        if token == '' or token == 'none' then problem = 'token' end
    elseif via ~= 'custom' and key() == '' then
        problem = 'key'
    end
    return { choice = choice, via = via, problem = problem }
end

function Photos.ready()
    local status = Photos.status()
    return status.via ~= nil and not status.problem
end

local HINTS = {
    stopped = '%s is not running',
    camera = '%s needs screenshot-basic or screencapture, and neither is running',
    token = '%s has no upload key: fill in SCREENSHOT_BASIC_TOKEN in server.cfg, which its own camera needs too',
    key = '%s needs an upload key: set graverobbing_photo_key in server.cfg, see README.md',
}

---Reminds the owner in the server console. Not having a phone script at all is fine.
function Photos.advise()
    local status = Photos.status()
    local hint = HINTS[status.problem]
    if hint then lib.print.warn(('selfies are not saved to phones: %s.'):format(hint:format(status.via))) end
end

---What the player sees at this moment, without any interface, as a data URI. Nil when it did not work.
local function capture(src)
    local result = promise.new()
    local settled = false
    local function settle(image)
        if settled then return end
        settled = true
        result:resolve(image or false)
    end
    local ok, err = pcall(function()
        exports['screenshot-basic']:requestClientScreenshot(src, { encoding = 'jpg', quality = 0.85 }, function(problem, image)
            settle(not problem and type(image) == 'string' and #image <= MAX_IMAGE and image:find('^data:image/') and image)
        end)
    end)
    if not ok then
        lib.print.error(('could not take a picture: %s'):format(err))
        return
    end
    SetTimeout(6000, settle)
    return Citizen.Await(result) or nil
end

---@return string? url
local function upload(image)
    local result = promise.new()
    PerformHttpRequest(GetConvar('graverobbing_photo_url', 'https://api.arkser.com/api/v3/file/base64'), function(status, body)
        local ok, reply = pcall(json.decode, body or '')
        local url = ok and type(reply) == 'table' and (type(reply.data) == 'table' and reply.data.url or reply.url)
        if type(url) == 'string' and url:find('^https://') then return result:resolve(url) end
        lib.print.warn(('the upload of a selfie failed with status %s'):format(status))
        result:resolve(false)
    end, 'POST', json.encode({ base64 = image, filename = 'selfie.jpg' }), { ['Content-Type'] = 'application/json', Authorization = key() })
    return Citizen.Await(result) or nil
end

local handlers = {
    -- https://lbscripts.com/docs/phone/exports/client-exports/
    ['lb-phone'] = function(src, url)
        TriggerClientEvent('cr_graverobbing:client:gallery', src, 'lb-phone', url)
    end,
    -- https://docs.17movement.net/phone/exports/gallery/server-exports.md
    ['17mov_Phone'] = function(src, url)
        local reply = exports['17mov_Phone']:Gallery_SaveMediaBySrc(src, 'photo', url)
        assert(type(reply) == 'table' and reply.success, 'the phone did not accept it')
        TriggerClientEvent('cr_graverobbing:client:gallery', src)
    end,
    custom = function(src, url, image)
        if config.customGallery(src, url, image) then TriggerClientEvent('cr_graverobbing:client:gallery', src) end
    end,
}

---Whether somebody has a phone to save it to, as far as the phone script says.
local function hasPhone(src, via)
    if via ~= 'lb-phone' then return true end
    local ok, number = pcall(function() return exports['lb-phone']:GetEquippedPhoneNumber(src) end)
    return not ok or number ~= nil
end

---Call this only for a selfie the server knows about. Returns as soon as the picture is taken.
---@return { taken?: boolean, via?: string, error?: string }
function Photos.take(src)
    local status = Photos.status()
    local via = status.via
    if not via or status.problem or not hasPhone(src, via) then return { error = 'no_phone' } end
    if via == 'npwd' then return { via = via } end -- does all of it itself, see client/photos.lua

    local image = capture(src)
    if not image then return { error = 'no_picture' } end

    CreateThread(function()
        local url
        if key() ~= '' then url = upload(image) end
        if (not url and via ~= 'custom') or not GetPlayerName(src) then return end
        local ok, err = pcall(handlers[via], src, url, image)
        if not ok then lib.print.error(('"%s" could not save a selfie: %s'):format(via, err)) end
    end)
    return { taken = true }
end

return Photos
