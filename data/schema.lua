--[[
    Single source of truth for every setting the admin panel can edit.
    The panel draws itself from this file and the server validates against it,
    so a setting cannot exist in one place and not the other.

    type: bool | int | number | select | item (an ox_inventory item name, may be empty)
]]
return {
    {
        id = 'general', label = 'General', fields = {
            { key = 'enabled', type = 'bool', default = true, label = 'Grave robbing enabled' },
            { key = 'nightOnly', type = 'bool', default = true, label = 'Only at night', help = 'Uses the synced server clock when a weather script provides one (Renewed-Weathersync does), otherwise the player\'s clock.' },
            { key = 'nightStart', type = 'int', min = 0, max = 23, default = 21, unit = ':00', label = 'Night starts' },
            { key = 'nightEnd', type = 'int', min = 0, max = 23, default = 5, unit = ':00', label = 'Night ends' },
            { key = 'shovelItem', type = 'item', default = 'shovel', label = 'Digging tool', help = 'Item needed to dig. Leave empty to need nothing.' },
            { key = 'crowbarItem', type = 'item', default = '', label = 'Coffin opener', help = 'Extra item needed to open the coffin, such as WEAPON_CROWBAR. Leave empty to use the shovel.' },
            { key = 'shovelWear', type = 'int', min = 0, max = 100, default = 4, unit = '%', label = 'Shovel wear per grave', help = 'Durability lost each time a coffin is reached. The shovel breaks at 0%.' },
            { key = 'scoops', type = 'int', min = 2, max = 20, default = 7, label = 'Scoops to reach the coffin' },
            { key = 'scoopSeconds', type = 'number', min = 2.5, max = 8, step = 0.1, default = 3.6, unit = 's', label = 'Time per scoop' },
            { key = 'maxSearches', type = 'int', min = 1, max = 5, default = 3, label = 'Searches per coffin', help = 'Every extra search is better loot at a higher risk.' },
            { key = 'searchSeconds', type = 'number', min = 3, max = 20, step = 0.5, default = 6, unit = 's', label = 'Time per search' },
            { key = 'playerCooldown', type = 'int', min = 0, max = 7200, default = 180, unit = 's', label = 'Player cooldown', help = 'Wait between opened coffins.' },
            { key = 'graveCooldown', type = 'int', min = 1, max = 1440, default = 60, unit = 'min', label = 'Grave cooldown', help = 'How long until the same grave can be robbed again.' },
            { key = 'hourlyLimit', type = 'int', min = 0, max = 100, default = 10, label = 'Coffins per player per hour', help = '0 means no limit.' },
            { key = 'bodyEnabled', type = 'bool', default = true, label = 'Bodies can be lifted out', help = 'Lets the robber check underneath, frisk the body and take a photo with it.', group = 'The body' },
            { key = 'liftRisk', type = 'int', min = 0, max = 100, default = 35, unit = '%', label = 'Lifting goes wrong', help = 'Otherwise something falls out of their clothes. When it goes wrong: grave gas, a noise that brings the police, the dead rising or something following.', group = 'The body' },
            { key = 'underRisk', type = 'int', min = 0, max = 100, default = 35, unit = '%', label = 'Checking underneath goes wrong', help = 'Otherwise there is always something there. When it goes wrong: a grab, grave gas, the dead rising or something following.', group = 'The body' },
            { key = 'friskRisk', type = 'int', min = 0, max = 100, default = 40, unit = '%', label = 'Frisking goes wrong', help = 'Otherwise the pockets pay well. When it goes wrong they give nothing: a grab, a dirty needle, the dead rising or something following.', group = 'The body' },
            { key = 'selfieReward', type = 'int', min = 0, max = 100, default = 55, unit = '%', label = 'Selfie pays off', help = 'The dead text the robber and send money to their bank. Otherwise it causes trouble: the dead rise, police are told, or something follows.', group = 'The body' },
            { key = 'selfieMin', type = 'int', min = 1, max = 100000, default = 150, unit = '$', label = 'Least sent for a selfie', group = 'The body' },
            { key = 'selfieMax', type = 'int', min = 1, max = 100000, default = 600, unit = '$', label = 'Most sent for a selfie', group = 'The body' },
        },
    },
    {
        id = 'difficulty', label = 'Difficulty', fields = {
            { key = 'sweetSpot', type = 'int', min = 4, max = 40, default = 9, unit = '%', label = 'Timing window', help = 'Width of the green zone. Smaller is harder.' },
            { key = 'sweeps', type = 'number', min = 1, max = 4, step = 0.5, default = 2, label = 'Marker passes per swing', help = 'How many times the marker crosses the bar. More is faster.' },
            { key = 'hits', type = 'int', min = 1, max = 3, default = 2, label = 'Good hits per scoop', help = 'The green zone moves after each one. One miss ruins the scoop.' },
            { key = 'penalty', type = 'int', min = 0, max = 3, default = 1, label = 'Scoops lost on a miss', help = 'Soil falls back into the hole.' },
        },
    },
    {
        id = 'police', label = 'Police', fields = {
            { key = 'minCops', type = 'int', min = 0, max = 30, default = 0, label = 'Police on duty needed' },
            { key = 'startChance', type = 'int', min = 0, max = 100, default = 10, unit = '%', label = 'Seen when digging starts' },
            { key = 'noiseChance', type = 'int', min = 0, max = 100, default = 8, unit = '%', label = 'Heard on a bad scoop', help = 'Rolled each time the shovel hits rock.' },
            { key = 'openChance', type = 'int', min = 0, max = 100, default = 15, unit = '%', label = 'Heard breaking the coffin' },
            { key = 'greedChance', type = 'int', min = 0, max = 100, default = 10, unit = '%', label = 'Seen on each extra search' },
            { key = 'maxAlerts', type = 'int', min = 0, max = 10, default = 1, label = 'Most alerts per grave' },
            { key = 'delay', type = 'int', min = 0, max = 300, default = 12, unit = 's', label = 'Delay before police are told' },
            { key = 'offset', type = 'int', min = 0, max = 200, default = 45, unit = 'm', label = 'Location blur', help = 'Officers get a search area instead of the exact grave.' },
            { key = 'blipSeconds', type = 'int', min = 10, max = 600, default = 90, unit = 's', label = 'Blip duration' },
            { key = 'dispatch', type = 'select', default = 'auto', label = 'Dispatch system', options = {
                { value = 'auto', label = 'Detect automatically' }, { value = 'builtin', label = 'Built in' },
                { value = 'ps-dispatch', label = 'ps-dispatch' }, { value = 'cd_dispatch', label = 'cd_dispatch' },
                { value = 'qs-dispatch', label = 'qs-dispatch' }, { value = 'custom', label = 'customDispatch in config/server.lua' },
            } },
        },
    },
    {
        id = 'scares', label = 'Scares', fields = {
            { key = 'enabled', type = 'bool', default = true, label = 'Hauntings enabled', help = 'Everything here is only seen and heard by the robber.' },
            { key = 'digChance', type = 'int', min = 0, max = 100, default = 14, unit = '%', label = 'Small scare per scoop', help = 'Whispers, knocking, a figure among the stones.' },
            { key = 'openChance', type = 'int', min = 0, max = 100, default = 38, unit = '%', label = 'Big scare on opening', help = 'Zombies, ghosts, jump scares.' },
            { key = 'searchChance', type = 'int', min = 0, max = 100, default = 16, unit = '%', label = 'Big scare per search' },
            { key = 'dreadBonus', type = 'int', min = 0, max = 200, default = 60, unit = '%', label = 'Dread multiplier', help = 'How much a full dread meter raises every chance above. Noise and greed fill the meter.' },
            { key = 'maxMajor', type = 'int', min = 0, max = 5, default = 2, label = 'Most big scares per grave' },
            { key = 'w_jumpscare', type = 'int', min = 0, max = 100, default = 28, label = 'Weight: jump scare', group = 'Which big scare' },
            { key = 'w_zombies', type = 'int', min = 0, max = 100, default = 32, label = 'Weight: the dead rise', group = 'Which big scare' },
            { key = 'w_ghost', type = 'int', min = 0, max = 100, default = 26, label = 'Weight: ghost hunt', group = 'Which big scare' },
            { key = 'w_blackout', type = 'int', min = 0, max = 100, default = 10, label = 'Weight: pulled under', group = 'Which big scare' },
            { key = 'w_actor', type = 'int', min = 0, max = 100, default = 4, label = 'Weight: the Vinewood Zombie', group = 'Which big scare' },
            { key = 'zombieMin', type = 'int', min = 1, max = 8, default = 2, label = 'Fewest zombies', group = 'Zombies' },
            { key = 'zombieMax', type = 'int', min = 1, max = 8, default = 4, label = 'Most zombies', group = 'Zombies' },
            { key = 'zombieHealth', type = 'int', min = 20, max = 1000, default = 160, label = 'Zombie health', group = 'Zombies' },
            { key = 'zombieDamage', type = 'int', min = 0, max = 60, default = 9, label = 'Zombie damage per hit', group = 'Zombies' },
            { key = 'zombieRunners', type = 'int', min = 0, max = 100, default = 30, unit = '%', label = 'Runners', help = 'Share of zombies that run instead of shamble.', group = 'Zombies' },
            { key = 'ghostSpeed', type = 'number', min = 1, max = 9, step = 0.1, default = 5.2, unit = 'm/s', label = 'Ghost speed', help = 'A sprinting player covers roughly 7 m/s.', group = 'Ghost' },
            { key = 'ghostDamage', type = 'int', min = 0, max = 60, default = 12, label = 'Ghost damage per touch', group = 'Ghost' },
            { key = 'ghostSeconds', type = 'int', min = 10, max = 180, default = 45, unit = 's', label = 'Ghost lasts at most', group = 'Ghost' },
            { key = 'lethal', type = 'bool', default = false, label = 'Hauntings can kill', help = 'When off, they stop just short of killing the player.', group = 'After effects' },
            { key = 'hauntChance', type = 'int', min = 0, max = 100, default = 15, unit = '%', label = 'Something follows you home', help = 'Rolled when a looted coffin is left. Scares continue away from the cemetery, including in the car.', group = 'After effects' },
            { key = 'hauntMinutes', type = 'int', min = 1, max = 60, default = 6, unit = 'min', label = 'Haunting lasts', group = 'After effects' },
            { key = 'intensity', type = 'int', min = 10, max = 100, default = 85, unit = '%', label = 'Jump scare volume and flash', group = 'After effects' },
        },
    },
    {
        id = 'mind', label = 'Hallucinations', fields = {
            { key = 'enabled', type = 'bool', default = true, label = 'Hallucinations enabled' },
            { key = 'gain', type = 'int', min = 0, max = 100, default = 25, unit = '%', label = 'Dread that stays with you', help = 'Share of a grave\'s dread added to the character\'s torment when they leave it.', group = 'Getting ill' },
            { key = 'fade', type = 'int', min = 0, max = 100, default = 10, label = 'Torment lost per hour', help = 'Also counts while offline. Stops once hallucinations begin.', group = 'Getting ill' },
            { key = 'threshold', type = 'int', min = 5, max = 95, default = 60, label = 'Torment where the risk starts', help = 'Torment runs from 0 to 100.', group = 'Getting ill' },
            { key = 'risk', type = 'int', min = 0, max = 100, default = 30, unit = '%', label = 'Risk per grave at that point', help = 'Climbs to certain at 100 torment. 0 means nobody falls ill.', group = 'Getting ill' },
            { key = 'everyMin', type = 'int', min = 1, max = 120, default = 3, unit = 'min', label = 'Shortest gap between episodes', group = 'Episodes' },
            { key = 'everyMax', type = 'int', min = 1, max = 120, default = 8, unit = 'min', label = 'Longest gap between episodes', group = 'Episodes' },
            { key = 'chaseChance', type = 'int', min = 0, max = 100, default = 15, unit = '%', label = 'Episode is a chase', help = 'Zombies or a ghost, away from the cemetery. Never indoors or in a vehicle.', group = 'Episodes' },
            { key = 'hurts', type = 'bool', default = false, label = 'Imagined attackers do damage', group = 'Episodes' },
            { key = 'pillPower', type = 'int', min = 0, max = 100, default = 40, label = 'Torment removed per pill', help = 'One pill always stops the hallucinations.', group = 'Treatment' },
        },
    },
    {
        id = 'immersion', label = 'Immersion', fields = {
            { key = 'volume', type = 'int', min = 0, max = 100, default = 65, unit = '%', label = 'Sound effect volume' },
            { key = 'voices', type = 'bool', default = true, label = 'Character voice lines', help = 'Your character swears and panics using Rockstar voice recordings.' },
            { key = 'music', type = 'bool', default = true, label = 'Rockstar chase music', help = 'Plays the Halloween score during zombie and ghost chases.' },
            { key = 'epitaphs', type = 'bool', default = true, label = 'Headstone inscriptions' },
            { key = 'cinematic', type = 'bool', default = true, label = 'Cinematic camera on opening' },
            { key = 'lightning', type = 'bool', default = true, label = 'Lightning during ghost scares' },
        },
    },
    {
        id = 'lootRules', label = 'Loot rules', fields = {
            { key = 'emptyChance', type = 'int', min = 0, max = 100, default = 12, unit = '%', label = 'Search finds nothing' },
            { key = 'rollsMin', type = 'int', min = 1, max = 10, default = 1, label = 'Fewest finds per search' },
            { key = 'rollsMax', type = 'int', min = 1, max = 10, default = 2, label = 'Most finds per search' },
            { key = 'greedBonus', type = 'int', min = 0, max = 500, default = 60, unit = '%', label = 'Greed bonus', help = 'Extra weight for rare and legendary items on every search after the first.' },
        },
    },
}
