-- Tells players only about what is close to them. Graves, bodies and the two actors all go through here, so
-- somebody on the other side of the map is never sent anything and has nothing running for them.

---@class NearbyThing
---@field x number
---@field y number
---@field z number
---@field see number players this close are told about it
---@field forget number players further away than this are told to forget it
---@field keep? number player who is always told, however far they run
---@field skip? number player who is never told
---@field follow? number player it moves along with
---@field arrive? fun(id: number) somebody came close
---@field depart? fun(id: number) somebody went away
---@field seen? table<number, boolean> filled in here

local Nearby = {}

local EVERY = 1000
local things = {} ---@type table<NearbyThing, boolean>
local running = false

---Where everybody is. Instances are left out: nothing here happens in one.
local function everyone()
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        local ped = GetPlayerPed(id)
        if ped and ped ~= 0 then
            list[#list + 1] = { id = id, at = GetEntityCoords(ped), outside = GetPlayerRoutingBucket(id) == 0 }
        end
    end
    return list
end

---@param quiet? number leaves this player out of arrive(), because the caller is telling them already
local function refresh(thing, players, quiet)
    if thing.follow then
        local ped = GetPlayerPed(thing.follow)
        if ped and ped ~= 0 then
            local at = GetEntityCoords(ped)
            thing.x, thing.y, thing.z = at.x, at.y, at.z
        end
    end
    local seen, before = {}, thing.seen or {}
    local spot = vec3(thing.x, thing.y, thing.z)
    for i = 1, #players do
        local player = players[i]
        local id = player.id
        if id ~= thing.skip then
            local range = before[id] and thing.forget or thing.see
            if id == thing.keep or (player.outside and #(player.at - spot) <= range) then seen[id] = true end
        end
    end
    thing.seen = seen
    for id in pairs(seen) do
        if not before[id] and id ~= quiet and thing.arrive then thing.arrive(id) end
    end
    for id in pairs(before) do
        if not seen[id] and thing.depart and GetPlayerName(id) then thing.depart(id) end
    end
end

---Starts telling people about something. Whoever is close already is told right away.
---@param thing NearbyThing
function Nearby.add(thing)
    refresh(thing, everyone())
    things[thing] = true
    if running then return end
    running = true
    CreateThread(function()
        while true do
            Wait(EVERY)
            if not next(things) then break end
            local players = everyone()
            for each in pairs(things) do refresh(each, players) end
        end
        running = false
    end)
end

---@param thing NearbyThing
function Nearby.remove(thing) things[thing] = nil end

---Sends an event to everybody who knows about it.
---@param thing NearbyThing
function Nearby.send(thing, event, ...)
    for id in pairs(thing.seen or {}) do TriggerClientEvent(event, id, ...) end
end

---Tells everybody around a player about something that happens once. They hear it themselves as well.
function Nearby.around(src, range, event, ...)
    local spot = GetEntityCoords(GetPlayerPed(src))
    for _, player in ipairs(everyone()) do
        if player.id == src or (player.outside and #(player.at - spot) <= range) then TriggerClientEvent(event, player.id, ...) end
    end
end

---Somebody's game just started from nothing: works out again what is close to them, without telling them.
---@return fun(thing: NearbyThing): boolean
function Nearby.greet(src)
    local players = everyone()
    return function(thing)
        refresh(thing, players, src)
        return thing.seen[src] == true
    end
end

return Nearby
