--[[
    Server-only settings that should NOT be editable from the in-game panel.
    Everything about gameplay (loot, police, scares, cemeteries...) is edited
    in game with /graveadmin and stored in the database.
]]
return {
    -- Command that opens the admin panel, and the ACE that may use it.
    -- Every admin request is re-checked on the server against `command.<adminCommand>`.
    adminCommand = 'graveadmin',
    adminGroup = 'group.admin',

    -- Suspicious requests (bad token, too fast, too far away...) add a strike.
    -- Strikes fade by one every `strikeDecay` seconds.
    -- 0 = only log. Set to e.g. 10 to disconnect a player who reaches 10 strikes.
    strikesToKick = 0,
    strikeDecay = 60,

    -- Hard limits. The panel can never push a value past these.
    maxCemeteries = 40,
    maxSavedGraves = 600,
    maxLootEntries = 60,

    -- How far (metres) the server lets a player stand from the grave they are working on.
    interactDistance = 6.0,

    -- The memorial bench on the hill above Hill Valley Cemetery, where the Vinewood Zombie sends people who pay him.
    wallet = { coords = vec3(-1807.4, -122.1, 77.79), heading = 6.8 },

    -- Where the wallet is returned until an admin stands at the chapel door, facing it, and uses /gravechapel.
    -- This one is only open ground close to the chapel.
    chapel = { x = -1695.53, y = -295.75, z = 50.81, heading = 0.0 },

    -- Custom police integration. Return true if you handled the alert yourself.
    ---@param data { coords: vector3, message: string, title: string, code: string, reason: string }
    customDispatch = function(data)
        return false
    end,

    -- Called after loot has been handed out. Hook XP, reputation, achievements etc. here.
    ---@param source number
    ---@param items { name: string, count: number, tier: string }[]
    onLooted = function(source, items) end,
}
