-- Paste these inside the table in ox_inventory/data/items.lua
-- and copy install/images/*.png to ox_inventory/web/images/

	['shovel'] = {
		label = 'Shovel',
		weight = 2500,
		stack = false,
		consume = 0,
		description = 'Good for gardens. Better for secrets.',
		client = { export = 'cr_graverobbing.useShovel' }
	},

	['antipsychotics'] = {
		label = 'Antipsychotics',
		weight = 20,
		description = 'Take one when the dead start talking back.',
		client = {
			anim = { dict = 'mp_suicide', clip = 'pill' },
			prop = { model = 'prop_cs_pills', bone = 28422, pos = vec3(0.0, 0.0, 0.0), rot = vec3(0.0, 0.0, 0.0) },
			usetime = 2500,
			cancel = true,
		},
		server = { export = 'cr_graverobbing.usePills' },
	},

	['bone_fragment'] = {
		label = 'Bone Fragment',
		weight = 120,
		description = 'Probably a femur. Possibly two people.',
	},

	['antique_coin'] = {
		label = 'Antique Coin',
		weight = 15,
		description = 'Meant for the ferryman.',
	},

	['gold_tooth'] = {
		label = 'Gold Tooth',
		weight = 5,
		description = 'Still attached to a story.',
	},

	['silver_crucifix'] = {
		label = 'Silver Crucifix',
		weight = 90,
		consume = 0,
		description = 'Cold, no matter how long you hold it. Some things can\'t bear the sight of it.',
		client = { export = 'cr_graverobbing.useCrucifix' },
	},

	['old_locket'] = {
		label = 'Old Locket',
		weight = 40,
		description = 'The photo inside looks a little like you.',
	},

	['pocket_watch'] = {
		label = 'Pocket Watch',
		weight = 110,
		description = 'Stopped at 3:07. Sometimes it ticks.',
	},

	['mourning_ring'] = {
		label = 'Mourning Ring',
		weight = 12,
		description = 'Black diamond on gold. Someone cried over this.',
	},

	['human_skull'] = {
		label = 'Human Skull',
		weight = 900,
		stack = false,
		description = 'Alas.',
	},

	['cursed_idol'] = {
		label = 'Cursed Idol',
		weight = 1400,
		stack = false,
		description = 'It was facing the other way when you put it down.',
	},

	['cemetery_brochure'] = {
		label = 'Cemetery Brochure',
		weight = 5,
		consume = 0,
		description = 'Hill Valley Cemetery: your last address with an ocean view.',
		client = { export = 'cr_graverobbing.useBrochure' },
	},

	['chris_edwards_card'] = {
		label = 'Chris Edwards Card',
		weight = 5,
		consume = 0,
		description = 'A keepsake from the chapel. There is something written on the back.',
		client = { export = 'cr_graverobbing.useCard' },
	},
