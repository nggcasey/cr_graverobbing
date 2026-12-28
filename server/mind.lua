--[[
    What grave robbing does to a character over time.

    Dread belongs to one grave and is gone when the player walks away. Part of it stays behind as torment,
    which is saved per character. High torment risks hallucinations, and those last until they are treated.
]]
local Store = require 'server.store'
local Language = require 'server.language'

local Mind = {}

local minds = {} ---@type table<string, { torment: number, afflicted: boolean, at: number }> by citizenid

---Reads a character's state, applying whatever has faded since it was last looked at. May wait on the database.
---When that fails, the character counts as healthy for now and `unread` keeps it from replacing what is saved.
local function load(cid)
    if not minds[cid] then
        local ok, row = pcall(function()
            return MySQL.single.await('SELECT `torment`, `afflicted`, `updated_at` FROM `graverobbing_minds` WHERE `citizenid` = ?', { cid })
        end)
        if not minds[cid] then -- another request may have loaded it while this one waited
            if not ok then
                lib.print.error(('could not read the torment of a character, trying again later: %s'):format(row))
                return { torment = 0.0, afflicted = false, at = os.time(), unread = true }
            end
            row = row or {}
            minds[cid] = {
                torment = tonumber(row.torment) or 0.0, at = tonumber(row.updated_at) or os.time(),
                afflicted = row.afflicted == true or row.afflicted == 1,
            }
        end
    end

    local mind, now = minds[cid], os.time()
    if not mind.afflicted then
        mind.torment = math.max(0.0, mind.torment - math.max(0, now - mind.at) / 3600 * Store.settings.mind.fade)
    end
    mind.at = now
    return mind
end

local function save(cid, mind)
    if mind.unread then return end
    MySQL.prepare('INSERT INTO `graverobbing_minds` (`citizenid`, `torment`, `afflicted`, `updated_at`) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE `torment` = VALUES(`torment`), `afflicted` = VALUES(`afflicted`), `updated_at` = VALUES(`updated_at`)', {
        cid, mind.torment, mind.afflicted and 1 or 0, mind.at,
    })
end

local function citizen(src)
    local player = exports.qbx_core:GetPlayer(src)
    return player and player.PlayerData.citizenid
end

---Tells the player's own client. Nobody else is told, so other players have to notice the behaviour.
local function push(cid, mind, how)
    local player = exports.qbx_core:GetPlayerByCitizenId(cid)
    if player then TriggerClientEvent('cr_graverobbing:client:mind', player.PlayerData.source, mind.afflicted, how) end
end

---Called when a player is done with a grave.
---@param dread number 0-100
function Mind.disturb(cid, dread)
    local s = Store.settings.mind
    if not s.enabled or dread <= 0 then return end

    local mind = load(cid)
    mind.torment = math.min(100.0, mind.torment + dread * s.gain / 100)

    local onset = false
    if not mind.afflicted and mind.torment >= s.threshold then
        -- the set risk at the threshold, climbing to certain at 100
        local risk = s.risk + (100 - s.risk) * (mind.torment - s.threshold) / (100 - s.threshold)
        onset = s.risk > 0 and math.random() * 100 < risk
        mind.afflicted = onset
    end

    save(cid, mind)
    if onset then push(cid, mind, 'onset') end
end

---@return boolean afflicted
function Mind.of(src)
    local cid = citizen(src)
    return cid ~= nil and load(cid).afflicted
end

---@return { torment: number, afflicted: boolean }?
function Mind.read(src)
    local cid = citizen(src)
    if not cid then return end
    local mind = load(cid)
    return { torment = math.floor(mind.torment + 0.5), afflicted = mind.afflicted }
end

---Stops the hallucinations and lowers torment.
---@param full? boolean clear all torment as well
---@param silent? boolean without telling the player, because something else already does
---@return boolean treated
function Mind.treat(src, full, silent)
    local cid = citizen(src)
    if not cid then return false end
    local s, mind = Store.settings.mind, load(cid)
    -- always ends below the threshold, so one more grave does not undo the treatment by itself
    mind.torment = full and 0.0 or math.max(0.0, math.min(mind.torment - s.pillPower, s.threshold - 1.0))
    mind.afflicted = false
    if full and mind.unread then mind.unread, minds[cid] = nil, mind end -- cured of everything, whatever was saved
    save(cid, mind)
    push(cid, mind, not silent and 'treated' or nil)
    return true
end

function Mind.afflict(src)
    local cid = citizen(src)
    if not cid then return false end
    local mind = load(cid)
    mind.torment, mind.afflicted = math.max(mind.torment, Store.settings.mind.threshold + 0.0), true
    save(cid, mind)
    push(cid, mind, 'onset')
    return true
end

---Item use: `server = { export = 'cr_graverobbing.usePills' }` in ox_inventory, which removes the pill itself.
exports('usePills', function(event, _, inventory)
    local src = inventory and tonumber(inventory.id)
    if not src then return end

    if event == 'usingItem' then
        local mind = Store.ready and Mind.read(src)
        if not mind or (not mind.afflicted and mind.torment < 1) then
            exports.qbx_core:Notify(src, Language.text(src, 'pills_unneeded'), 'inform')
            return false -- keeps the pill
        end
    elseif event == 'usedItem' then
        Mind.treat(src)
    end
end)

-- For your own EMS scripts: exports.cr_graverobbing:getMind(source) and exports.cr_graverobbing:treatMind(source, full)
exports('getMind', Mind.read)
exports('treatMind', function(src, full) return Mind.treat(src, full) end)

return Mind
