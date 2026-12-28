--[[
    Asset lists. The script picks the first entry your game build has, so newer
    DLC assets are used when available and base-game assets otherwise.
]]
return {
    -- Only for dispatch scripts that must be called from a client: customDispatch in config/server.lua explains when this
    -- runs and what `data` holds. Officers cannot be asked for the grave, so use data.coords and not the player's position.
    --
    --   exports['my_dispatch']:CreateCall({ code = data.code, title = data.title, message = data.message, coords = data.coords })
    customDispatch = function(data) end,

    -- Headstone props that count as a grave when looked at.
    -- Most of these are rows of stones: each stone in the row is its own grave.
    gravestones = {
        'prop_gravestones_01a', 'prop_gravestones_02a', 'prop_gravestones_03a', 'prop_gravestones_04a',
        'prop_gravestones_05a', 'prop_gravestones_06a', 'prop_gravestones_07a', 'prop_gravestones_08a',
        'prop_gravestones_09a', 'prop_gravestones_10a', 'prop_gravetomb_01a', 'prop_gravetomb_02a',
        'prop_prlg_gravestone_01a', 'prop_prlg_gravestone_02a', 'prop_prlg_gravestone_03a',
        'prop_prlg_gravestone_04a', 'prop_prlg_gravestone_05a', 'prop_prlg_gravestone_06a',
        'test_prop_gravestones_01a', 'test_prop_gravestones_02a', 'test_prop_gravestones_04a',
        'test_prop_gravestones_05a', 'test_prop_gravestones_07a', 'test_prop_gravestones_08a',
        'test_prop_gravestones_09a', 'test_prop_gravetomb_01a', 'test_prop_gravetomb_02a',
        'm23_1_prop_m31_gravestones_01a', 'm23_1_prop_m31_gravestones_02a',
        'm23_1_prop_m31_gravestones_07a', 'm23_1_prop_m31_gravetomb_01a',
    },

    props = {
        phone = { 'prop_phone_ing', 'prop_npc_phone_02', 'prop_npc_phone' }, -- the first one is made for the poses below
        pills = { 'prop_cs_pills' },
        wallet = { 'prop_ld_wallet_01', 'prop_ld_wallet_02', 'prop_ld_wallet_pickup' },
        shovel = { 'prop_tool_shovel', 'prop_ld_shovel' },
        shovelDirt = { 'prop_ld_shovel_dirt' },
        crowbar = { 'w_me_crowbar', 'prop_ing_crowbar' },
        coffinClosed = { 'prop_coffin_02b', 'prop_coffin_01' },
        coffinBroken = { 'prop_coffin_02' },
        dirtPile = { 'prop_pile_dirt_01', 'prop_pile_dirt_04' },
        light = { 'm24_2_prop_m42_lantern_01a', 'm25_2_prop_m52_lantern_01a', 'prop_mem_candle_01' },
        ghosts = {
            'm23_1_prop_m31_ghostskidrow_01a', 'm23_1_prop_m31_ghostsalton_01a',
            'm23_1_prop_m31_ghostrurmeth_01a', 'm23_1_prop_m31_ghostzombie_01a',
            'm23_1_prop_m31_ghostjohnny_01a',
        },
    },

    -- Poses for a photo with the body, in menu order. `name` is a text in the locale files. `stance` can be 'kneel' or 'lie'.
    -- The clip only moves the arms and head.
    selfies = {
        { name = 'pose_smile', icon = 'face-smile', dict = 'cellphone@self', clip = 'selfie', face = 'mood_happy_1' },
        { name = 'pose_peace', icon = 'hand-peace', dict = 'cellphone@self@franklin@', clip = 'peace' },
        { name = 'pose_sign', icon = 'hand-spock', dict = 'cellphone@self@franklin@', clip = 'west_coast' },
        { name = 'pose_finger', icon = 'hand-middle-finger', dict = 'cellphone@self@trevor@', clip = 'proud_finger' },
        { name = 'pose_kneel', icon = 'person-praying', dict = 'cellphone@self@franklin@', clip = 'peace', stance = 'kneel' }, -- a clip that also moves the left arm, or it stays behind the head
        { name = 'pose_lie', icon = 'bed', dict = 'cellphone@self', clip = 'selfie', stance = 'lie', face = 'mood_happy_1' },
    },

    -- What hangs around a body: { asset, effect, bone, height above it, size, strength }. `smell = false` turns it all off,
    -- also the buzzing and the coughing. The sound of the flies is in /graveadmin, under Immersion.
    smell = {
        { 'core', 'ent_amb_fly_swarm', 24818, 0.35, 1.0, 1.0 },     -- flies over the chest
        { 'core', 'ent_amb_fly_swarm', 31086, 0.2, 0.7, 1.0 },      -- and around the head
        { 'core', 'ent_amb_vent_haze_sm', 11816, 0.1, 0.6, 0.6 },   -- the air shimmers above it
    },

    peds = {
        zombies = { 'g_m_m_zombie_01', 'g_m_m_zombie_02', 'g_m_m_zombie_03', 'g_m_m_zombie_04', 'g_m_m_zombie_05', 'u_m_y_zombie_01' },
        actor = { 'u_m_y_zombie_01' },
        reverend = { 'ig_priest', 'cs_priest' },
        -- Used when the DLC ghosts above are not in your game build.
        ghostFallback = { 'u_f_y_corpse_01', 'u_f_m_corpse_01' },
        crow = { 'a_c_crow' },
        -- What gets lifted out of coffins: names of peds, or looks for a freemode character (see client/corpse.lua).
        -- head: a mask, { drawable, texture }. clothes: component = { drawable, texture }. Component 3 is a pair of gloves.
        -- For the fresh bodies from the morgue: { 'u_f_m_corpse_01', 'u_f_y_corpse_01', 'u_f_y_corpse_02', 'u_m_y_corpse_01' }
        bodies = {
            { -- gray and shriveled, black suit and tie, white gloves
                body = 'male', head = { 61, 1 },
                clothes = { [3] = { 75, 0 }, [4] = { 25, 0 }, [6] = { 10, 0 }, [7] = { 28, 2 }, [8] = { 31, 0 }, [11] = { 28, 0 } },
            },
            { -- gray skin and lank wet hair, blazer and trousers, white gloves
                body = 'female', head = { 67, 0 },
                clothes = { [3] = { 91, 0 }, [4] = { 6, 0 }, [6] = { 29, 0 }, [7] = { 0, 0 }, [8] = { 38, 0 }, [11] = { 25, 10 } },
            },
            { -- dried out like a mummy, brown pinstripes
                body = 'male', head = { 40, 1 },
                clothes = { [3] = { 75, 0 }, [4] = { 20, 3 }, [6] = { 10, 0 }, [7] = { 0, 0 }, [8] = { 31, 0 }, [11] = { 20, 3 } },
            },
            { -- green with rot, dark red blazer, black gloves
                body = 'female', head = { 67, 1 },
                clothes = { [3] = { 39, 0 }, [4] = { 6, 1 }, [6] = { 29, 0 }, [7] = { 0, 0 }, [8] = { 38, 0 }, [11] = { 25, 7 } },
            },
            { -- brown leather skin, no lips left, brown suit
                body = 'male', head = { 39, 1 },
                clothes = { [3] = { 31, 0 }, [4] = { 25, 6 }, [6] = { 10, 0 }, [7] = { 0, 0 }, [8] = { 31, 0 }, [11] = { 24, 5 } },
            },
            { -- what is left of his hair hangs down, gray suit and tie
                body = 'male', head = { 67, 0 },
                clothes = { [3] = { 31, 0 }, [4] = { 25, 1 }, [6] = { 10, 0 }, [7] = { 28, 2 }, [8] = { 31, 0 }, [11] = { 28, 1 } },
            },
            'u_m_o_filmnoir', -- a dead man from the base game, in a pinstripe suit
        },
    },

    -- Headstones the admin placement tool cycles through.
    placeable = {
        'prop_prlg_gravestone_01a', 'prop_prlg_gravestone_02a', 'prop_prlg_gravestone_03a',
        'prop_prlg_gravestone_04a', 'prop_prlg_gravestone_05a', 'prop_prlg_gravestone_06a',
        'prop_gravetomb_01a', 'prop_gravetomb_02a',
    },

    -- Rockstar ped voices your character borrows for reactions. Each character always gets the same one.
    voices = {
        male = {
            'A_M_M_BEVHILLS_01_WHITE_FULL_01', 'A_M_M_SKATER_01_WHITE_FULL_01', 'A_M_Y_HIPSTER_01_WHITE_FULL_01',
            'A_M_Y_BUSINESS_02_BLACK_FULL_01', 'A_M_M_EASTSA_02_LATINO_FULL_01', 'A_M_Y_SKATER_02_BLACK_FULL_01',
            'S_M_M_TRUCKER_01_WHITE_FULL_01', 'A_M_Y_KTOWN_01_KOREAN_FULL_01',
        },
        female = {
            'A_F_M_BEVHILLS_01_WHITE_FULL_01', 'A_F_Y_HIPSTER_02_WHITE_FULL_01', 'A_F_Y_FITNESS_02_BLACK_FULL_01',
            'A_F_Y_EASTSA_01_LATINO_FULL_01', 'A_F_M_SALTON_01_WHITE_FULL_01', 'A_F_Y_BUSINESS_03_CHINESE_FULL_01',
        },
    },
}
