-- Input validation. Everything that arrives from a client goes through here.
local schema = require 'data.schema'

local Validate = {}

local TIERS = { common = true, uncommon = true, rare = true, legendary = true }

---Finite number check: rejects strings, NaN and infinity.
function Validate.number(value)
    return type(value) == 'number' and value == value and value > -1e9 and value < 1e9
end

---@return number, number, number | nil
function Validate.coords(value)
    local kind = type(value)
    if kind ~= 'vector3' and kind ~= 'table' then return end

    local x, y, z = value.x, value.y, value.z
    if not (Validate.number(x) and Validate.number(y) and Validate.number(z)) then return end
    if math.abs(x) > 10000 or math.abs(y) > 10000 or math.abs(z) > 3000 then return end

    return x, y, z
end

local function clamp(value, min, max)
    return math.min(math.max(value, min), max)
end

local function round(value, places)
    local mult = 10 ^ (places or 0)
    return math.floor(value * mult + 0.5) / mult
end

Validate.clamp, Validate.round = clamp, round

---Trims, strips control and markup characters, limits length.
function Validate.text(value, maxLength, fallback)
    if type(value) ~= 'string' then return fallback end
    value = value:gsub('[%c<>~]', ''):gsub('^%s+', ''):gsub('%s+$', ''):sub(1, maxLength)
    -- never leave half of a UTF-8 character behind
    while #value > 0 and not utf8.len(value) do value = value:sub(1, -2) end
    if value == '' then return fallback end
    return value
end

local function field(def, value, itemExists)
    if def.type == 'bool' then
        if type(value) == 'boolean' then return value end
    elseif def.type == 'int' or def.type == 'number' then
        if Validate.number(value) then
            value = def.type == 'int' and round(value) or round(value, 2)
            return def.type == 'int' and math.tointeger(clamp(value, def.min, def.max)) or clamp(value, def.min, def.max) + 0.0
        end
    elseif def.type == 'select' then
        for i = 1, #def.options do
            if def.options[i].value == value then return value end
        end
    elseif def.type == 'item' then
        if value == '' then return '' end
        if type(value) == 'string' and #value <= 60 and itemExists(value) then return value end
    end

    return nil
end

---Builds a complete, safe settings table. Missing or invalid values fall back to
---`current`, then to the schema default. Unknown keys are dropped.
---@param input table?
---@param current table?
---@param itemExists fun(name: string): boolean
---@param onlySection? string
function Validate.settings(input, current, itemExists, onlySection)
    local out, rejected = {}, {}

    for i = 1, #schema do
        local section = schema[i]
        local incoming = type(input) == 'table' and type(input[section.id]) == 'table' and input[section.id] or {}
        local existing = type(current) == 'table' and type(current[section.id]) == 'table' and current[section.id] or {}
        local result = {}

        for j = 1, #section.fields do
            local def = section.fields[j]
            local value

            if not onlySection or onlySection == section.id then
                value = field(def, incoming[def.key], itemExists)
                if value == nil and incoming[def.key] ~= nil then rejected[#rejected + 1] = def.label end
            end

            if value == nil then value = existing[def.key] end
            if value == nil then value = def.default end
            result[def.key] = value
        end

        out[section.id] = result
    end

    -- pairs that must be the right way round
    local s, l = out.scares, out.lootRules
    local m, g = out.mind, out.general
    if g.selfieMin > g.selfieMax then g.selfieMin, g.selfieMax = g.selfieMax, g.selfieMin end
    if g.walletMin > g.walletMax then g.walletMin, g.walletMax = g.walletMax, g.walletMin end
    if m.everyMin > m.everyMax then m.everyMin, m.everyMax = m.everyMax, m.everyMin end
    if s.zombieMin > s.zombieMax then s.zombieMin, s.zombieMax = s.zombieMax, s.zombieMin end
    if l.rollsMin > l.rollsMax then l.rollsMin, l.rollsMax = l.rollsMax, l.rollsMin end

    return out, rejected
end

---@return table[]? loot, string? error
function Validate.loot(input, itemExists, maxEntries)
    if type(input) ~= 'table' then return nil, 'bad_request' end
    if #input > maxEntries then return nil, 'too_many' end

    local out = {}

    for i = 1, #input do
        local row = input[i]
        if type(row) ~= 'table' then return nil, 'bad_request' end
        if type(row.item) ~= 'string' or #row.item > 60 or not itemExists(row.item) then
            return nil, 'unknown_item', type(row.item) == 'string' and row.item:sub(1, 60) or '?'
        end
        if not (Validate.number(row.min) and Validate.number(row.max) and Validate.number(row.weight)) then
            return nil, 'bad_request'
        end

        local min = math.tointeger(clamp(round(row.min), 1, 100000))
        local max = math.tointeger(clamp(round(row.max), 1, 100000))
        if min > max then min, max = max, min end

        out[i] = {
            item = row.item, min = min, max = max,
            weight = clamp(round(row.weight, 2), 0, 1000),
            tier = TIERS[row.tier] and row.tier or 'common',
        }
    end

    return out
end

return Validate
