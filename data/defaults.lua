-- Starting loot and cemeteries. Only used until an admin saves changes in game.
return {
    loot = {
        { item = 'bone_fragment', min = 1, max = 3, weight = 30, tier = 'common' },
        { item = 'antique_coin', min = 1, max = 4, weight = 24, tier = 'common' },
        { item = 'money', min = 20, max = 120, weight = 14, tier = 'common' },
        { item = 'gold_tooth', min = 1, max = 2, weight = 12, tier = 'uncommon' },
        { item = 'silver_crucifix', min = 1, max = 1, weight = 9, tier = 'uncommon' },
        { item = 'old_locket', min = 1, max = 1, weight = 8, tier = 'uncommon' },
        { item = 'pocket_watch', min = 1, max = 1, weight = 5, tier = 'rare' },
        { item = 'mourning_ring', min = 1, max = 1, weight = 4, tier = 'rare' },
        { item = 'human_skull', min = 1, max = 1, weight = 3, tier = 'rare' },
        { item = 'cursed_idol', min = 1, max = 1, weight = 0.5, tier = 'legendary' },
    },
    cemeteries = {
        -- Covers the headstones either side of the Hill Valley church, Pacific Bluffs.
        { id = 'hill_valley', label = 'Hill Valley Cemetery', x = -1712.0, y = -212.0, z = 52.0, radius = 140.0, enabled = true, locked = false },
    },
    graves = {},
}
