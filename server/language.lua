-- Text the server sends to one player, in the language that player picked. `locale()` on the server only knows the server's own.
local Language = {}

local chosen = {} ---@type table<number, string> player -> language
local texts = {}  ---@type table<string, table|false> language -> its locale file, or false when there is none

local function load(key)
    if texts[key] == nil then
        local file = LoadResourceFile(cache.resource, ('locales/%s.json'):format(key))
        local ok, data = pcall(json.decode, file or '')
        texts[key] = file and ok and type(data) == 'table' and data or false
    end
    return texts[key]
end

---@param key any what the player's game reported, such as `de` or `pt-br`
function Language.set(src, key)
    if type(key) ~= 'string' or not (key:match('^%l%l$') or key:match('^%l%l%-%l%l$')) then return end
    chosen[src] = key
end

function Language.clear(src) chosen[src] = nil end

function Language.text(src, key, ...)
    local own = chosen[src] and load(chosen[src])
    local text = own and own[key]
    if type(text) ~= 'string' then return locale(key, ...) end
    return ... and text:format(...) or text
end

return Language
