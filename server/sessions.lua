--[[
    The robbery itself. The server owns every step:

        start -> scoop x N -> open -> search x N -> leave

    The client only ever says "I finished this step". The server checks that the
    step is the one it expects, that enough real time has passed, that the player
    is alive, on foot and standing at the grave, and that the token matches.
    Loot, police and scares are all decided here.
]]
local config = require 'config.server'
local Store = require 'server.store'
local Validate = require 'server.validate'
local Security = require 'server.security'
local Loot = require 'server.loot'
local Police = require 'server.police'
local Mind = require 'server.mind'
local Afterlife = require 'server.afterlife'
local Wallet = require 'server.wallet'
local Nearby = require 'server.nearby'
local Photos = require 'server.photos'

local Sessions = {}

local active = {}    ---@type table<number, table> by player
local resting = {}   ---@type table[] graves on cooldown: { x, y, z, hole, untilTime }
local scenes = {}    ---@type table<string, table> dug-up graves, shown to whoever is close
local readyAt = {}   ---@type table<string, number> citizenid -> os.time
local history = {}   ---@type table<string, number[]> citizenid -> opened coffins in the last hour
local flawless = {}  ---@type table<string, number> citizenid -> clean scoops in a row
local serial = 0

local MAX_AWAY = 4.0          -- the furthest a coffin can come up from its headstone
local SAME_GRAVE = 1.2        -- two claims closer than this are the same grave
local STOREY = 12.0           -- height does not make another grave, unless it is this much
local HOLE_LONG, HOLE_WIDE = 0.75, 0.25 -- the core of a coffin, from its middle. Neighbours that lean together may touch
local PATCH, PATCH_MOST = 4.0, 5 -- this many robbed graves this close together, and the rest of the patch has to wait too
local SCENE_LINGER = 600      -- seconds an opened grave stays visible
local SEE, FORGET = 100.0, 130.0 -- metres; clients build the props at 60
local IDLE_LIMIT = 480        -- seconds before a forgotten session is closed
local LEASH = 110.0           -- running from a zombie is fine, driving home is not
local OPEN_MS = 3000          -- fastest a coffin can be broken open
local SCOOP_SHARE = 0.9       -- a scoop always takes the full time, however well it goes
local FLAWLESS = 60           -- this many clean scoops in a row are worth a line in the log

local MINOR = { { 'whisper', 30 }, { 'knock', 22 }, { 'apparition', 18 }, { 'crows', 12 }, { 'light', 12 }, { 'steps', 14 } }
local MAJOR = { 'jumpscare', 'zombies', 'ghost', 'blackout', 'actor' }

local function chance(percent) return percent > 0 and math.random() * 100 < percent end

local function weighted(list)
    local total = 0
    for i = 1, #list do total = total + list[i][2] end
    if total <= 0 then return end
    local pick = math.random() * total
    for i = 1, #list do
        pick = pick - list[i][2]
        if pick <= 0 then return list[i][1] end
    end
    return list[#list][1]
end

local function isNight()
    local general = Store.settings.general
    if not general.nightOnly then return true end
    local time = GlobalState.currentTime
    if type(time) ~= 'table' or type(time.hour) ~= 'number' then return true end -- no synced clock: the client check applies
    local start, stop = general.nightStart, general.nightEnd
    if start == stop then return true end
    if start < stop then return time.hour >= start and time.hour < stop end
    return time.hour >= start or time.hour < stop
end

---@return table? player, string? reason
local function ableToAct(src)
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return nil, 'not_loaded' end
    local meta = player.PlayerData.metadata
    if meta.isdead or meta.inlaststand or meta.ishandcuffed then return nil, 'cannot_now' end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or GetEntityHealth(ped) <= 0 then return nil, 'cannot_now' end
    if GetVehiclePedIsIn(ped, false) ~= 0 then return nil, 'cannot_now' end
    if GetPlayerRoutingBucket(src) ~= 0 then return nil, 'cannot_now' end
    return player
end

local function distanceTo(src, point)
    return #(GetEntityCoords(GetPlayerPed(src)) - vec3(point.x, point.y, point.z))
end

local function hasItem(src, item)
    return item == '' or (exports.ox_inventory:GetItemCount(src, item) or 0) > 0
end

---What a client needs to build the grave and put the tool in the digger's hands.
local function described(scene)
    return {
        id = scene.id, x = scene.x, y = scene.y, z = scene.z, heading = scene.heading,
        progress = scene.progress, peak = scene.peak, loose = scene.loose, opened = scene.opened, body = scene.body, tool = scene.tool, owner = scene.tool and scene.owner or nil,
    }
end

local function sendScene(scene)
    Nearby.send(scene.nearby, 'cr_graverobbing:client:scene', scene.id, described(scene))
end

local function addScene(scene)
    scenes[scene.id] = scene
    scene.nearby = {
        x = scene.x, y = scene.y, z = scene.z, see = SEE, forget = FORGET, keep = scene.owner,
        arrive = function(id) TriggerClientEvent('cr_graverobbing:client:scene', id, scene.id, described(scene)) end,
        depart = function(id) TriggerClientEvent('cr_graverobbing:client:scene', id, scene.id, nil) end,
    }
    Nearby.add(scene.nearby)
end

local function dropScene(id)
    local scene = scenes[id]
    if not scene then return end
    scenes[id] = nil
    Nearby.remove(scene.nearby)
    Nearby.send(scene.nearby, 'cr_graverobbing:client:scene', id, nil)
end

---The graves close to a player whose game just loaded.
function Sessions.scenes(src)
    local list, close = {}, Nearby.greet(src)
    for _, scene in pairs(scenes) do
        if close(scene.nearby) then list[#list + 1] = described(scene) end
    end
    return list
end

local function near(a, x, y, z)
    local dx, dy, dz = a.x - x, a.y - y, a.z - z
    return dx * dx + dy * dy < SAME_GRAVE * SAME_GRAVE and math.abs(dz) < STOREY
end

---Whether two coffins would lie in the same ground.
---@param a { x: number, y: number, z: number, dx: number, dy: number } middle, and which way the long side runs
local function overlap(a, b)
    if math.abs(a.z - b.z) >= STOREY then return false end
    local x, y = b.x - a.x, b.y - a.y
    local cos, sin = math.abs(a.dx * b.dx + a.dy * b.dy), math.abs(a.dx * b.dy - a.dy * b.dx)
    local long, wide = HOLE_LONG + HOLE_LONG * cos + HOLE_WIDE * sin, HOLE_WIDE + HOLE_LONG * sin + HOLE_WIDE * cos
    return math.abs(x * a.dx + y * a.dy) < long and math.abs(y * a.dx - x * a.dy) < wide
        and math.abs(x * b.dx + y * b.dy) < long and math.abs(y * b.dx - x * b.dy) < wide
end

---The server cannot see headstones that are part of the map, so a claim could be invented right next to a robbed grave.
---Its coffin may not lie where another one already did, and one patch of ground only holds so many graves.
---@param hole table where the coffin would go, as for `overlap`
local function groundUsed(grave, hole)
    for _, session in pairs(active) do
        if overlap(session.hole, hole) then return 'grave_busy' end
    end
    local close = 0
    for i = 1, #resting do
        if overlap(resting[i].hole, hole) then return 'grave_empty' end
        local dx, dy = resting[i].x - grave.x, resting[i].y - grave.y
        if dx * dx + dy * dy < PATCH * PATCH and math.abs(resting[i].z - grave.z) < STOREY then close = close + 1 end
    end
    if close >= PATCH_MOST then return 'ground_tired' end
end

local function graveBusy(x, y, z)
    for _, session in pairs(active) do
        if near(session.grave, x, y, z) then return 'grave_busy' end
    end
    local now = os.time()
    for i = #resting, 1, -1 do
        if resting[i].untilTime <= now then
            table.remove(resting, i)
        elseif near(resting[i], x, y, z) then
            return 'grave_empty'
        end
    end
end

---Turns a client's request into a grave the server accepts. `saved` ones were marked by an admin, so they are known to exist.
---@return table? grave, string? reason
local function resolveGrave(src, request)
    if type(request) ~= 'table' then return nil, 'bad_request' end

    if request.id ~= nil then
        local grave = type(request.id) == 'string' and Store.graves[request.id]
        if not grave then return nil, 'bad_request' end
        local cemetery = Store.cemeteries[grave.cemetery]
        if not cemetery or not cemetery.enabled then return nil, 'no_grave' end
        return { x = grave.x, y = grave.y, z = grave.z, saved = true }
    end

    local x, y, z = Validate.coords(request.coords)
    if not x then return nil, 'bad_request' end

    local cemetery = Store.cemeteryAt(x, y, z)
    if not cemetery then return nil, 'no_grave' end

    for _, grave in pairs(Store.graves) do
        if near(grave, x, y, z) then return { x = grave.x, y = grave.y, z = grave.z, saved = true } end
    end

    if cemetery.locked then return nil, 'no_grave' end
    return { x = x, y = y, z = z }
end

local function touch(session)
    session.lastAt = GetGameTimer()
    session.seenAt = os.time()
end

local function maybeAlert(session, percent, reason)
    if session.alerts >= Store.settings.police.maxAlerts or not chance(percent) then return end
    session.alerts = session.alerts + 1
    Police.alert(session.grave, reason)
end

local function dreadOf(session)
    return math.min(100, session.noise * 9 + session.searches * 22 + (session.scene.opened and 12 or 0) + (session.extra or 0))
end

local function rollScare(session, percent, kind)
    local s = Store.settings.scares
    if not s.enabled then return end
    if not chance(percent * (1 + (dreadOf(session) / 100) * (s.dreadBonus / 100))) then return end

    if kind == 'minor' then return weighted(MINOR) end
    if session.majors >= s.maxMajor then return end

    local list = {}
    for i = 1, #MAJOR do
        -- the same big scare never plays twice at one grave
        if not session.played[MAJOR[i]] then list[#list + 1] = { MAJOR[i], s['w_' .. MAJOR[i]] } end
    end

    local pick = weighted(list)
    if not pick then return end
    session.majors = session.majors + 1
    session.played[pick] = true
    if pick == 'actor' then Wallet.offer(session.cid, session.grave) end

    if pick == 'zombies' then
        return pick, math.random(s.zombieMin, s.zombieMax)
    end
    return pick
end

---Closes a session. An unopened grave is released again; an opened one rests.
local function close(src, reason)
    local session = active[src]
    if not session then return end
    active[src] = nil

    local scene = session.scene
    scene.tool, scene.nearby.keep = nil, nil

    if scene.opened then
        sendScene(scene)
        SetTimeout(SCENE_LINGER * 1000, function() dropScene(scene.id) end)
    else
        dropScene(scene.id)
    end

    if reason then TriggerClientEvent('cr_graverobbing:client:ended', src, reason) end

    -- in its own thread: this reads the database and must not hold up the caller
    local cid, dread = session.cid, dreadOf(session)
    CreateThread(function() Mind.disturb(cid, dread) end)
end

Sessions.close = close

---Shared gate for every step after the first.
---@return table? session, string? reason
local function step(src, token, stage, minMs)
    local session = active[src]
    if not session then return nil, 'no_session' end

    if type(token) ~= 'string' or token ~= session.token then
        Security.strike(src, 'wrong session token')
        return nil, 'bad_request'
    end
    if session.stage ~= stage then
        Security.strike(src, ('step out of order: %s during %s'):format(stage, session.stage))
        return nil, 'bad_request'
    end

    local player, reason = ableToAct(src)
    if not player then
        close(src, reason)
        return nil, reason
    end

    local distance = distanceTo(src, session.grave)
    if distance > config.interactDistance then
        if distance > LEASH * 2 then Security.strike(src, ('%s from %.0f m away'):format(stage, distance)) end
        return nil, 'too_far'
    end

    if GetGameTimer() - session.lastAt < minMs then
        Security.strike(src, ('%s finished too quickly'):format(stage))
        touch(session)
        return nil, 'too_fast'
    end

    return session
end

function Sessions.start(src, request)
    if not Store.ready then return { error = 'not_loaded' } end
    if active[src] then return { error = 'already_digging' } end

    local general, police = Store.settings.general, Store.settings.police
    if not general.enabled then return { error = 'disabled' } end

    local player, reason = ableToAct(src)
    if not player then return { error = reason } end
    if not isNight() then return { error = 'daytime' } end
    if not hasItem(src, general.shovelItem) then return { error = 'need_shovel' } end

    local cid, now = player.PlayerData.citizenid, os.time()

    if (readyAt[cid] or 0) > now then return { error = 'cooldown' } end

    if general.hourlyLimit > 0 and history[cid] then
        local recent = {}
        for i = 1, #history[cid] do
            if now - history[cid][i] < 3600 then recent[#recent + 1] = history[cid][i] end
        end
        history[cid] = recent
        if #recent >= general.hourlyLimit then return { error = 'cooldown' } end
    end

    if police.minCops > 0 and Police.onDuty() < police.minCops then return { error = 'no_police' } end

    local grave, graveReason = resolveGrave(src, request)
    if not grave then return { error = graveReason } end
    if distanceTo(src, grave) > config.interactDistance then
        Security.strike(src, 'started a grave from too far away')
        return { error = 'too_far' }
    end

    local busy = graveBusy(grave.x, grave.y, grave.z)
    if busy then return { error = busy } end

    -- The coffin goes between the player and the headstone. The server cannot see the headstones, so the client
    -- suggests where it fits, and only a place right by the grave is accepted.
    local pos = GetEntityCoords(GetPlayerPed(src))
    local dx, dy = pos.x - grave.x, pos.y - grave.y
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.3 then
        local heading = math.rad(GetEntityHeading(GetPlayerPed(src)))
        dx, dy, length = math.sin(heading), -math.cos(heading), 1.0
    end
    dx, dy = dx / length, dy / length
    local away = 1.35
    if type(request.spot) == 'table' and Validate.number(request.spot.x) and Validate.number(request.spot.y) then
        local sx, sy = request.spot.x - grave.x, request.spot.y - grave.y
        local far = math.sqrt(sx * sx + sy * sy)
        if far >= 1.0 and far <= MAX_AWAY then dx, dy, away = sx / far, sy / far, far end
    end

    local hole = { x = grave.x + dx * away, y = grave.y + dy * away, z = grave.z, dx = dx, dy = dy }
    local used = not grave.saved and groundUsed(grave, hole)
    if used then return { error = used } end

    serial = serial + 1
    local scene = {
        id = ('g%d'):format(serial), x = hole.x, y = hole.y, z = pos.z,
        heading = math.deg(math.atan(dx, -dy)) % 360, progress = 0.0, opened = false, tool = 'shovel', owner = src,
    }

    local session = {
        token = ('%x%x%x'):format(math.random(0x1000000, 0xfffffff), math.random(0x1000000, 0xfffffff), serial),
        cid = cid, grave = vec3(grave.x, grave.y, grave.z), hole = hole, scene = scene, stage = 'scoop',
        pace = general.scoopSeconds, -- an admin may change it while they dig
        done = 0, noise = 0, searches = 0, alerts = 0, majors = 0, played = {}, looted = false,
    }
    touch(session)
    active[src] = session
    addScene(scene)

    readyAt[cid] = now + 10 -- stops start/cancel spam; the real cooldown begins when the coffin opens
    maybeAlert(session, police.startChance, 'start')

    return { token = session.token, scene = scene.id, x = scene.x, y = scene.y, z = scene.z, heading = scene.heading,
        grave = { x = grave.x, y = grave.y, z = grave.z }, total = general.scoops }
end

function Sessions.scoop(src, token, clean)
    local general = Store.settings.general
    local session, reason = step(src, token, 'scoop', math.min(general.scoopSeconds, active[src] and active[src].pace or 0) * 1000 * SCOOP_SHARE)
    if not session then return { error = reason } end
    if not hasItem(src, general.shovelItem) then
        close(src, 'need_shovel')
        return { error = 'need_shovel' }
    end
    touch(session)

    local lost = 0
    -- The skill test runs on the player's own computer, so a perfect digger cannot be told from a cheater. Only tell the admins.
    flawless[session.cid] = clean == true and (flawless[session.cid] or 0) + 1 or 0
    if clean == true and flawless[session.cid] % FLAWLESS == 0 then
        Security.log(src, 'cr_graverobbing:suspicious', ('%d scoops in a row without a miss'):format(flawless[session.cid]))
    end

    if clean ~= true then
        session.noise = session.noise + 1
        lost = math.min(session.done, Store.settings.difficulty.penalty)
        if lost > 0 then
            session.done = session.done - lost
            session.scene.progress = session.done / general.scoops
            session.scene.loose = (session.scene.loose or 0) + 1 -- cave-ins since the last clean scoop
            sendScene(session.scene)
        end
        maybeAlert(session, Store.settings.police.noiseChance, 'noise')
    else
        session.done = session.done + 1
        session.scene.progress = math.min(1.0, session.done / general.scoops)
        session.scene.peak = math.max(session.scene.peak or 0.0, session.scene.progress) -- the hole never gets narrower again
        session.scene.loose = nil
        sendScene(session.scene)
    end

    local finished = session.done >= general.scoops
    if finished then
        session.stage = 'open'
        session.scene.tool = general.crowbarItem ~= '' and 'crowbar' or 'shovel'
        sendScene(session.scene)
    end

    return {
        done = session.done, total = general.scoops, finished = finished, noise = session.noise, dread = dreadOf(session), lost = lost,
        scare = not finished and rollScare(session, Store.settings.scares.digChance, 'minor') or nil,
    }
end

---Gives rolled items and records them.
---@return number found, string? best, boolean dropped
local function handOut(src, session, items, what)
    if #items == 0 then return 0, nil, false end

    session.looted = true
    local dropped = Loot.give(src, items)

    local text, best = {}, nil
    for i = 1, #items do
        text[i] = ('%dx %s'):format(items[i].count, items[i].name)
        if items[i].tier == 'legendary' then best = exports.ox_inventory:Items(items[i].name).label end
    end
    Security.log(src, 'cr_graverobbing:loot', ('%s: %s'):format(what, table.concat(text, ', ')))

    local ok, err = pcall(config.onLooted, src, items)
    if not ok then lib.print.error(('onLooted failed: %s'):format(err)) end

    return #items, best, dropped
end

---Takes durability off the shovel; breaks it at zero.
local function wearShovel(src, item, amount)
    if item == '' or amount <= 0 then return end
    local slot = exports.ox_inventory:GetSlotWithItem(src, item)
    if not slot then return end
    local durability = type(slot.metadata) == 'table' and tonumber(slot.metadata.durability) or 100
    if durability > 100 then return end -- a degrade timestamp, not a percentage
    durability = durability - amount

    if durability > 0 then
        exports.ox_inventory:SetDurability(src, slot.slot, durability)
    elseif exports.ox_inventory:RemoveItem(src, item, 1, nil, slot.slot) then
        return true
    end
end

function Sessions.open(src, token)
    local general, police = Store.settings.general, Store.settings.police
    local session, reason = step(src, token, 'open', OPEN_MS)
    if not session then return { error = reason } end
    if not hasItem(src, general.crowbarItem) then return { error = 'need_crowbar' } end
    touch(session)

    local now = os.time()
    session.stage = 'search'
    session.scene.opened, session.scene.tool = true, nil

    resting[#resting + 1] = { x = session.grave.x, y = session.grave.y, z = session.grave.z, hole = session.hole, untilTime = now + general.graveCooldown * 60 }
    readyAt[session.cid] = now + general.playerCooldown
    history[session.cid] = history[session.cid] or {}
    table.insert(history[session.cid], now)

    sendScene(session.scene)
    local broke = wearShovel(src, general.shovelItem, general.shovelWear)
    maybeAlert(session, police.openChance, 'open')

    local scare, amount = rollScare(session, Store.settings.scares.openChance, 'major')
    return { scare = scare, amount = amount, dread = dreadOf(session), left = general.maxSearches, broke = broke }
end

function Sessions.search(src, token)
    local general = Store.settings.general
    local session, reason = step(src, token, 'search', general.searchSeconds * 1000 * 0.85)
    if not session then return { error = reason } end
    if session.searches >= general.maxSearches then return { error = 'coffin_empty' } end

    -- counted before anything is handed out, so a repeated request cannot pay twice
    session.searches = session.searches + 1
    touch(session)

    local found, best, dropped = handOut(src, session, Loot.roll(session.searches), ('search %d'):format(session.searches))

    if session.searches > 1 then maybeAlert(session, Store.settings.police.greedChance, 'greed') end

    local scare, amount = rollScare(session, Store.settings.scares.searchChance, 'major')
    return {
        found = found, best = best, dropped = dropped, left = general.maxSearches - session.searches,
        scare = scare, amount = amount, dread = dreadOf(session),
    }
end

---Shared gate for the things done to the body. Each can happen once per coffin.
---@return table? session, string? reason
local function bodyStep(src, token, flag, needsBody)
    if not Store.settings.general.bodyEnabled then return nil, 'disabled' end
    local session, reason = step(src, token, 'search', 2000)
    if not session then return nil, reason end
    if session[flag] or (needsBody and not session.lifted) then return nil, 'bad_request' end
    session[flag] = true -- set before anything is handed out
    touch(session)
    return session
end

---A roll that is never empty, unless there is no loot set up at all.
local function sureLoot(depth)
    local items = {}
    for _ = 1, 8 do
        items = Loot.roll(depth)
        if #items > 0 then break end
    end
    return items
end

---Disturbing the dead always ends one of two ways: something worth having, or a punishment and nothing else.
---@param risk number chance of the punishment
---@param troubles table weighted punishments; the first one also stands in when hauntings are off
local function gamble(src, session, risk, troubles, depth, what)
    local s = Store.settings.scares
    local result = {}

    if chance(risk) then
        result.outcome = s.enabled and weighted(troubles) or troubles[1][1]
        session.extra = (session.extra or 0) + 15
        if result.outcome == 'zombies' then
            result.amount = math.random(s.zombieMin, s.zombieMax)
        elseif result.outcome == 'haunt' then
            result.minutes = s.hauntMinutes
        elseif result.outcome == 'needle' then
            session.extra = session.extra + 25
        elseif result.outcome == 'police' then
            maybeAlert(session, 100, 'thud')
        end
    else
        result.found, result.best, result.dropped = handOut(src, session, sureLoot(depth), what)
    end

    result.dread = dreadOf(session)
    return result
end

local LIFT_TROUBLE = { { 'gas', 45 }, { 'police', 25 }, { 'zombies', 15 }, { 'haunt', 15 } }
local UNDER_TROUBLE = { { 'gas', 25 }, { 'grab', 35 }, { 'zombies', 20 }, { 'haunt', 20 } }
local FRISK_TROUBLE = { { 'needle', 25 }, { 'grab', 35 }, { 'zombies', 20 }, { 'haunt', 20 } }

function Sessions.lift(src, token)
    local session, reason = bodyStep(src, token, 'lifted', false)
    if not session then return { error = reason } end
    session.extra = (session.extra or 0) + 5
    session.scene.body = math.random(1000)
    sendScene(session.scene)
    return gamble(src, session, Store.settings.general.liftRisk, LIFT_TROUBLE, 1, 'lifting the body')
end

function Sessions.under(src, token)
    local session, reason = bodyStep(src, token, 'under', true)
    if not session then return { error = reason } end
    return gamble(src, session, Store.settings.general.underRisk, UNDER_TROUBLE, 2, 'under the body')
end

---Pockets pay better than anywhere else.
function Sessions.frisk(src, token)
    local session, reason = bodyStep(src, token, 'frisked', true)
    if not session then return { error = reason } end
    return gamble(src, session, Store.settings.general.friskRisk, FRISK_TROUBLE, 3, 'body pockets')
end

---The picture of a selfie that has just been taken, for the phone. Once per body.
function Sessions.photo(src, token)
    local session, reason = step(src, token, 'search', 0)
    if not session then return { error = reason } end
    if not session.selfied or session.photographed then return { error = 'bad_request' } end
    session.photographed = true
    return Photos.take(src)
end

local TROUBLE = { { 'zombies', 40 }, { 'police', 25 }, { 'haunt', 35 } }

---A photo with the dead. Always rude; sometimes pays. Something may also jump out, or a smaller thing happens, or nothing.
function Sessions.selfie(src, token)
    local session, reason = bodyStep(src, token, 'selfied', true)
    if not session then return { error = reason } end
    session.extra = (session.extra or 0) + 20

    local s = Store.settings.scares
    local result = { photo = Photos.ready() }
    if s.enabled then
        result.scare = chance(Store.settings.general.selfieScare)
        result.quirk = not result.scare and chance(60)
    end

    if chance(Store.settings.general.selfieReward) then
        local general = Store.settings.general
        result.outcome = 'reward'
        session.looted = true
        Afterlife.pay(session.cid, math.random(general.selfieMin, general.selfieMax))
    else
        result.outcome = s.enabled and weighted(TROUBLE) or 'police'
        if result.outcome == 'zombies' then
            result.amount = math.random(s.zombieMin, s.zombieMax)
        elseif result.outcome == 'haunt' then
            result.minutes = s.hauntMinutes
        else
            maybeAlert(session, 100, 'flash')
        end
    end

    result.dread = dreadOf(session)
    return result
end

function Sessions.leave(src, token)
    local session = active[src]
    if not session or token ~= session.token then return {} end

    local s = Store.settings.scares
    local haunt = session.looted and s.enabled and chance(s.hauntChance) and s.hauntMinutes or nil
    close(src)
    return { haunt = haunt }
end

---Puts the tool away while the player fights or runs, and hands it back afterwards. By the body, that is the phone.
function Sessions.tool(src, token, inHand)
    local session = active[src]
    if not session or token ~= session.token then return end
    local tool
    if inHand == true and session.stage == 'scoop' then tool = 'shovel' end
    if inHand == true and session.stage == 'open' then tool = Store.settings.general.crowbarItem ~= '' and 'crowbar' or 'shovel' end
    if inHand == true and session.stage == 'search' and session.lifted and not session.selfied then tool = 'phone' end
    if session.scene.tool == tool then return end
    session.scene.tool = tool
    sendScene(session.scene)
end

function Sessions.resetCooldowns()
    resting, readyAt, history = {}, {}, {}
    for id, scene in pairs(scenes) do
        local inUse = false
        for _, session in pairs(active) do inUse = inUse or session.scene == scene end
        if not inUse then dropScene(id) end
    end
end

function Sessions.overview()
    local list = {}
    for src, session in pairs(active) do
        local cemetery = Store.cemeteryAt(session.grave.x, session.grave.y, session.grave.z)
        list[#list + 1] = {
            source = src, name = GetPlayerName(src) or '?', place = cemetery and cemetery.label or '?', stage = session.stage,
            done = session.done, searches = session.searches, noise = session.noise,
        }
    end
    graveBusy(0.0, 0.0, -1000.0) -- prunes expired cooldowns
    return { active = list, resting = #resting }
end

function Sessions.sweep()
    local now = os.time()
    for src, session in pairs(active) do
        if not GetPlayerName(src) then
            close(src)
        elseif now - session.seenAt > IDLE_LIMIT then
            close(src, 'gave_up')
        elseif distanceTo(src, session.grave) > LEASH then
            close(src, 'gave_up')
        else
            local player = exports.qbx_core:GetPlayer(src)
            local meta = player and player.PlayerData.metadata
            if not meta or meta.isdead or meta.inlaststand then close(src, 'cannot_now') end
        end
    end
end

return Sessions
