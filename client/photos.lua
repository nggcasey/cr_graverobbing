-- Takes the photo for the player's phone. The server decides whether, and by which phone script. See server/photos.lua.
local Photos = {}

local waiting = 0

local function saved() exports.qbx_core:Notify(locale('photo_saved'), 'success') end

---NPWD takes, uploads and stores photos itself, the same way as its own camera, so its settings and its token count.
local function npwd()
    local ok, has = pcall(function() return exports.qbx_npwd:HasPhone() end)
    if ok and not has then return false end

    waiting = waiting + 1
    local answer, name, handler = nil, ('cr_graverobbing:npwd:%d:%d'):format(GetGameTimer(), waiting), nil
    handler = RegisterNetEvent(name, function(reply)
        RemoveEventHandler(handler)
        answer = type(reply) == 'table' and reply.status == 'ok' and 'ok' or 'failed'
        if answer == 'ok' then return saved() end
        lib.print.warn(('NPWD could not save the photo: %s'):format(type(reply) == 'table' and reply.errorMsg or 'no reason given'))
    end)
    TriggerServerEvent('npwd:UploadPhoto', name)

    -- NPWD only answers after the upload. The picture itself is taken in the first moments, so do not hold the pose for all of it.
    local from = GetGameTimer()
    repeat Wait(50) until answer or GetGameTimer() - from > 3000
    return answer ~= 'failed'
end

---Returns once the picture has been taken. Uploading and saving go on in the background.
---@param ask fun(): table? the request to the server
---@return boolean taken
function Photos.take(ask)
    local reply = ask()
    if not reply or reply.error then return false end
    if reply.via == 'npwd' then return npwd() end
    return reply.taken == true
end

---The server has a link to the photo. With `phone`, that phone can only be reached from here.
RegisterNetEvent('cr_graverobbing:client:gallery', function(phone, url)
    if phone == 'lb-phone' then
        local ok, err = pcall(function() exports['lb-phone']:SaveToGallery(url) end)
        if not ok then return lib.print.warn(('lb-phone could not save the photo: %s'):format(err)) end
    end
    saved()
end)

return Photos
