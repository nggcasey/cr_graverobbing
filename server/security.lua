-- Rate limits, strikes and logging.
local config = require 'config.server'

local Security = {}

local limits = {}  ---@type table<number, table<string, { at: number, count: number }>>
local strikes = {} ---@type table<number, { count: number, at: number }>

---Allows `max` calls per `window` milliseconds. Returns false when over the limit.
function Security.allow(src, key, window, max)
    local now = GetGameTimer()
    local player = limits[src]
    if not player then
        player = {}
        limits[src] = player
    end

    local bucket = player[key]
    if not bucket or now - bucket.at >= window then
        player[key] = { at = now, count = 1 }
        return true
    end

    bucket.count = bucket.count + 1
    return bucket.count <= max
end

function Security.log(src, event, message)
    if lib.logger then lib.logger(src, event, message) end
end

---Records suspicious behaviour. Honest lag can cause the odd one, so a single strike means nothing.
function Security.strike(src, reason)
    local now = os.time()
    local entry = strikes[src] or { count = 0, at = now }
    entry.count = math.max(0, entry.count - math.floor((now - entry.at) / config.strikeDecay)) + 1
    entry.at = now
    strikes[src] = entry

    local name = GetPlayerName(src) or 'unknown'
    lib.print.warn(('%s [%s] suspicious request: %s (strike %d)'):format(name, src, reason, entry.count))
    Security.log(src, 'cr_graverobbing:suspicious', ('%s (strike %d)'):format(reason, entry.count))

    if config.strikesToKick > 0 and entry.count >= config.strikesToKick then
        DropPlayer(src, 'cr_graverobbing: too many invalid requests')
    end
end

function Security.clear(src)
    limits[src], strikes[src] = nil, nil
end

return Security
