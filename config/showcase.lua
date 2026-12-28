-- The showcase videos: the robber's looks, the pictures and the starting values of the options. An admin changes the
-- options on the Showcase page of /graveadmin, and those are kept on their own computer.
return {
    -- Shown at the end of the players' video. Leave serverName empty to leave it out.
    serverName = '',
    playersOutro = 'Coming soon',

    -- Shown at the end of the server owners' video.
    link = 'github.com/nggcasey/cr_graverobbing',

    hour = 0, minute = 30,
    weather = 'FOGGY',   -- or CLEARING, OVERCAST, THUNDER, HALLOWEEN, CLEAR
    countdown = 6,       -- seconds on the "start recording" screen
    extraLight = 1.0,    -- 0 is only the lantern, 2 is very bright. Raise it if the recording comes out too dark
    volume = 75,
    softCuts = true,     -- the owners' video holds the last picture between scenes. false fades to black, if the picture sticks

    -- The robber: a freemode ped made just for the video. See them with the button on the Showcase page.
    lead = {
        model = 'mp_m_freemode_01',
        voice = 'A_M_M_SKATER_01_WHITE_FULL_01',
        face = { mother = 21, father = 44, looksLikeFather = 0.75, skin = 0.6 },
        eyes = 3,
        hair = { style = 2, colour = 3, highlight = 3 },
        -- number, strength, colour
        overlays = {
            [1] = { 10, 0.85, 3 },  -- stubble
            [2] = { 2, 1.0, 3 },    -- eyebrows
            [3] = { 5, 0.6 },       -- lines in the face
        },
        -- component = { drawable, texture }
        clothes = {
            [1] = { 0, 0 },    -- mask: none
            [3] = { 4, 0 },    -- arms that go with the hoodie
            [4] = { 9, 5 },    -- brown cargo pants
            [5] = { 0, 0 },    -- bag: none
            [6] = { 12, 0 },   -- work boots
            [7] = { 0, 0 },    -- neck: none
            [8] = { 15, 0 },   -- nothing underneath
            [9] = { 0, 0 },    -- vest: none
            [10] = { 0, 0 },   -- decals: none
            [11] = { 57, 0 },  -- gray baggy hoodie
        },
        hat = { 2, 0 },        -- black winter hat; false for none
    },

    -- Where players could get the pills, in the owners' video: item for the picture, place, colour, example.
    pillSources = {
        { 'antipsychotics', 'Pharmacies', 'uncommon', 'Sold over the counter' },
        { 'antipsychotics', 'Shops', 'uncommon', 'On any shelf you choose' },
        { 'antipsychotics', 'Loot', 'uncommon', 'Found, not bought' },
        { 'antipsychotics', 'EMS', 'uncommon', 'Handed out by medics' },
    },

    -- The row of finds in the owners' video: item name, label, tier.
    loot = {
        { 'bone_fragment', 'Bone fragment', 'common' },
        { 'antique_coin', 'Antique coin', 'common' },
        { 'gold_tooth', 'Gold tooth', 'uncommon' },
        { 'silver_crucifix', 'Silver crucifix', 'uncommon' },
        { 'pocket_watch', 'Pocket watch', 'rare' },
        { 'mourning_ring', 'Mourning ring', 'rare' },
        { 'cursed_idol', 'Cursed idol', 'legendary' },
    },

    -- The finds shown to players. Keep anything that gives a secret away out of this one.
    playerLoot = {
        { 'antique_coin', 'Antique coin', 'common' },
        { 'gold_tooth', 'Gold tooth', 'uncommon' },
        { 'pocket_watch', 'Pocket watch', 'rare' },
        { 'mourning_ring', 'Mourning ring', 'rare' },
    },
}
