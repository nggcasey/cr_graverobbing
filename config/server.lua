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

    -- Your own police integration, used when "My own" is chosen as the dispatch system on the Police page of /graveadmin.
    -- Runs on the server, after the delay set there. What it gets:
    --
    --   data.coords   vector3  somewhere near the grave, blurred by the setting on the Police page
    --   data.radius   number   metres around coords that are sure to include the grave
    --   data.seconds  number   how long the blip should stay
    --   data.title    string   for example "Disturbance at a cemetery", in the language of the server
    --   data.message  string   one sentence about what was seen or heard, in the language of the server
    --   data.code     string   '10-31'
    --   data.place    string   name of the cemetery
    --   data.reason   string   start, noise, open, greed, thud or flash
    --
    -- What to return:
    --   true      you told the police yourself
    --   'client'  run customDispatch in config/client.lua, on the game of one officer who is on duty. For dispatch
    --             scripts that can only be called from a client
    --   false     use the built-in alert
    --
    -- Example for a script with a server event or export. Use the names from its own documentation:
    --
    --   TriggerEvent('my_dispatch:server:newCall', {
    --       code = data.code, title = data.title, description = data.message, coords = data.coords, jobs = { 'police' },
    --       blip = { sprite = 310, colour = 1, radius = data.radius, time = data.seconds },
    --   })
    --   return true
    customDispatch = function(data)
        return false
    end,

    -- Your own phone, used when "My own" is chosen as the photo gallery on the Immersion page of /graveadmin.
    -- Runs on the server after a selfie with a body.
    --
    --   src    number   the player
    --   url    string?  link to the photo, when an upload key is set (see README.md), otherwise nil
    --   image  string   the photo itself, as data:image/jpeg;base64,...
    --
    -- Return true when it was saved. The player is told then. Example, with the names from the documentation of your phone:
    --
    --   exports['my_phone']:AddPhoto(src, url)
    --   return true
    customGallery = function(src, url, image)
        return false
    end,

    -- Called after loot has been handed out. Hook XP, reputation, achievements etc. here.
    ---@param source number
    ---@param items { name: string, count: number, tier: string }[]
    onLooted = function(source, items) end,
}
