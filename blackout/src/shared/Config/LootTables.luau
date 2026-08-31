--!strict
--[[
	LootTables — what spawns where.

	A container has a type (desk, safe, locker...) and sits in a district. The
	container type decides the shape of the roll; the district decides how far
	up the rarity ladder that roll can climb. That keeps Downtown feeling rich
	without ever guaranteeing a jackpot, and keeps the Suburbs viable for a
	player with nothing.

	Entries are `{ weight, id, min, max }`. Weight is relative within its table.
]]

export type Entry = { weight: number, id: string, min: number, max: number }
export type Table = {
	id: string,
	name: string,
	rolls: NumberRange, -- how many draws per container
	emptyChance: number, -- chance a draw yields nothing at all
	entries: { Entry },
}

local function entry(weight: number, id: string, min: number?, max: number?): Entry
	return { weight = weight, id = id, min = min or 1, max = max or min or 1 }
end

local tables: { Table } = {
	-- --------------------------------------------------------------- houses
	{
		id = "residential",
		name = "Kitchen drawers, wardrobes, bedside tables",
		rolls = NumberRange.new(1, 3),
		emptyChance = 0.22,
		entries = {
			entry(30, "fd_water", 1, 3),
			entry(26, "fd_rations", 1, 2),
			entry(22, "md_bandage", 1, 3),
			entry(20, "pw_battery", 1, 2),
			entry(16, "mt_scrap", 2, 6),
			entry(14, "mt_wire", 1, 4),
			entry(12, "vl_cash_small", 1, 2),
			entry(10, "tl_lockpick", 1, 1),
			entry(8, "lt_flashlight", 1, 1),
			entry(6, "am_pistol", 8, 20),
			entry(5, "vl_jewellery", 1, 1),
			entry(3, "wp_pipe", 1, 1),
			entry(2, "keycard_office", 1, 1),
			entry(1, "wp_pistol9", 1, 1),
		},
	},

	-- --------------------------------------------------------------- shops
	{
		id = "retail",
		name = "Store shelves and stockrooms",
		rolls = NumberRange.new(2, 4),
		emptyChance = 0.16,
		entries = {
			entry(28, "fd_rations", 2, 4),
			entry(24, "pw_battery", 2, 4),
			entry(22, "md_bandage", 2, 4),
			entry(18, "fd_coffee", 1, 2),
			entry(16, "lt_flashlight", 1, 1),
			entry(14, "tl_jerrycan", 1, 1),
			entry(12, "md_medkit", 1, 1),
			entry(10, "vl_cash_small", 1, 3),
			entry(8, "lt_flare", 2, 4),
			entry(6, "tl_multitool", 1, 1),
			entry(4, "ar_backpack", 1, 1),
			entry(3, "vl_watch", 1, 1),
			entry(2, "lt_tactical", 1, 1),
		},
	},

	-- --------------------------------------------------------------- cars
	{
		id = "vehicle",
		name = "Gloveboxes and boots of abandoned cars",
		rolls = NumberRange.new(1, 2),
		emptyChance = 0.3,
		entries = {
			entry(30, "mt_scrap", 2, 5),
			entry(24, "tl_jerrycan", 1, 1),
			entry(20, "pw_battery", 1, 3),
			entry(16, "md_bandage", 1, 2),
			entry(14, "tl_multitool", 1, 1),
			entry(12, "vl_cash_small", 1, 1),
			entry(10, "tl_repairkit", 1, 1),
			entry(6, "am_pistol", 6, 18),
			entry(4, "wp_pistol9", 1, 1),
			entry(3, "tl_hotwire", 1, 1),
			entry(2, "keycard_industrial", 1, 1),
		},
	},

	-- --------------------------------------------------------------- industry
	{
		id = "industrial",
		name = "Tool cages, pallets, workshop benches",
		rolls = NumberRange.new(2, 4),
		emptyChance = 0.14,
		entries = {
			entry(30, "mt_scrap", 4, 10),
			entry(26, "mt_wire", 3, 8),
			entry(22, "mt_circuit", 1, 3),
			entry(18, "tl_repairkit", 1, 2),
			entry(16, "mt_chem", 1, 3),
			entry(14, "pw_battery", 2, 5),
			entry(12, "tl_jerrycan", 1, 2),
			entry(10, "pw_cell_heavy", 1, 1),
			entry(8, "mt_optics", 1, 2),
			entry(7, "tl_hotwire", 1, 1),
			entry(6, "ar_vest_light", 1, 1),
			entry(5, "keycard_industrial", 1, 1),
			entry(4, "pw_generator", 1, 1),
			entry(3, "wp_shotgun", 1, 1),
			entry(2, "tl_thermite", 1, 1),
		},
	},

	-- --------------------------------------------------------------- offices
	{
		id = "corporate",
		name = "Executive desks, server racks, display cases",
		rolls = NumberRange.new(2, 4),
		emptyChance = 0.12,
		entries = {
			entry(26, "vl_cash_small", 2, 5),
			entry(22, "mt_circuit", 2, 4),
			entry(18, "in_document", 1, 2),
			entry(16, "vl_jewellery", 1, 2),
			entry(14, "keycard_office", 1, 2),
			entry(12, "vl_watch", 1, 1),
			entry(10, "mt_optics", 1, 2),
			entry(8, "in_tape", 1, 1),
			entry(7, "keycard_corporate", 1, 1),
			entry(6, "vl_artwork", 1, 1),
			entry(5, "vl_server_core", 1, 1),
			entry(4, "in_drive", 1, 1),
			entry(3, "vl_bullion", 1, 1),
			entry(1, "vl_prototype_chip", 1, 1),
		},
	},

	-- --------------------------------------------------------------- military
	{
		id = "military",
		name = "Armoury racks, ammo crates, supply pallets",
		rolls = NumberRange.new(2, 5),
		emptyChance = 0.1,
		entries = {
			entry(26, "am_rifle", 30, 90),
			entry(22, "am_762", 20, 60),
			entry(20, "md_medkit", 1, 3),
			entry(18, "am_shell", 12, 30),
			entry(16, "ar_vest_light", 1, 1),
			entry(14, "md_trauma", 1, 2),
			entry(12, "wp_ar", 1, 1),
			entry(10, "ar_helmet", 1, 1),
			entry(9, "ar_vest_heavy", 1, 1),
			entry(8, "tl_thermite", 1, 1),
			entry(7, "wp_smg", 1, 1),
			entry(6, "lt_nvg", 1, 1),
			entry(5, "wp_dmr", 1, 1),
			entry(4, "keycard_military", 1, 1),
			entry(3, "wp_lmg", 1, 1),
			entry(2, "md_stim_night", 1, 1),
			entry(1, "keycard_facility", 1, 1),
		},
	},

	-- --------------------------------------------------------------- undercity
	{
		id = "undercity",
		name = "Maintenance lockers, flooded stashes, sealed crates",
		rolls = NumberRange.new(2, 3),
		emptyChance = 0.18,
		entries = {
			entry(24, "mt_scrap", 3, 8),
			entry(20, "pw_battery", 2, 5),
			entry(18, "lt_flare", 2, 5),
			entry(16, "mt_chem", 1, 3),
			entry(14, "in_document", 1, 2),
			entry(12, "md_medkit", 1, 2),
			entry(10, "pw_cell_heavy", 1, 2),
			entry(9, "in_tape", 1, 1),
			entry(7, "mt_alloy", 1, 2),
			entry(6, "keycard_corporate", 1, 1),
			entry(5, "in_drive", 1, 1),
			entry(4, "lt_nvg", 1, 1),
			entry(3, "keycard_facility", 1, 1),
			entry(2, "vl_prototype_chip", 1, 1),
			entry(1, "in_sample", 1, 1),
		},
	},

	-- --------------------------------------------------------------- facility
	{
		id = "facility",
		name = "Sublevel 3. Nothing here was meant to leave.",
		rolls = NumberRange.new(3, 5),
		emptyChance = 0.05,
		entries = {
			entry(22, "mt_alloy", 2, 5),
			entry(18, "in_document", 2, 4),
			entry(16, "am_arc", 6, 18),
			entry(14, "in_tape", 1, 2),
			entry(12, "in_drive", 1, 2),
			entry(10, "md_stim_night", 1, 2),
			entry(8, "mt_optics", 2, 4),
			entry(6, "vl_prototype_chip", 1, 1),
			entry(5, "keycard_facility", 1, 1),
			entry(4, "wp_prototype", 1, 1),
			entry(3, "in_sample", 1, 1),
		},
	},

	-- --------------------------------------------------------------- event
	{
		id = "blackout_cache",
		name = "Only reachable while the city is dark",
		rolls = NumberRange.new(3, 4),
		emptyChance = 0.0,
		entries = {
			entry(20, "md_medkit", 2, 4),
			entry(18, "pw_cell_heavy", 2, 3),
			entry(16, "am_762", 40, 90),
			entry(14, "ar_vest_heavy", 1, 1),
			entry(12, "lt_nvg", 1, 1),
			entry(10, "vl_bullion", 1, 2),
			entry(9, "mt_alloy", 2, 4),
			entry(8, "wp_dmr", 1, 1),
			entry(6, "md_stim_night", 1, 2),
			entry(5, "vl_server_core", 1, 1),
			entry(4, "keycard_facility", 1, 1),
			entry(3, "vl_prototype_chip", 1, 1),
			entry(2, "wp_prototype", 1, 1),
			entry(1, "in_sample", 1, 1),
		},
	},

	-- --------------------------------------------------------------- corpses
	{
		id = "npc_scavenger",
		name = "Scavenger drop",
		rolls = NumberRange.new(1, 2),
		emptyChance = 0.25,
		entries = {
			entry(30, "mt_scrap", 1, 4),
			entry(24, "am_pistol", 5, 15),
			entry(20, "md_bandage", 1, 2),
			entry(16, "pw_battery", 1, 2),
			entry(10, "vl_cash_small", 1, 1),
			entry(6, "wp_pipe", 1, 1),
			entry(3, "wp_pistol9", 1, 1),
		},
	},
	{
		id = "npc_militia",
		name = "Militia drop",
		rolls = NumberRange.new(1, 3),
		emptyChance = 0.15,
		entries = {
			entry(28, "am_rifle", 15, 40),
			entry(22, "md_bandage", 1, 3),
			entry(18, "am_shell", 6, 14),
			entry(14, "vl_cash_small", 1, 2),
			entry(12, "ar_vest_light", 1, 1),
			entry(8, "wp_shotgun", 1, 1),
			entry(6, "wp_ar", 1, 1),
			entry(3, "keycard_industrial", 1, 1),
		},
	},
	{
		id = "npc_military",
		name = "Delta soldier drop",
		rolls = NumberRange.new(2, 3),
		emptyChance = 0.08,
		entries = {
			entry(26, "am_762", 20, 50),
			entry(22, "md_medkit", 1, 2),
			entry(18, "am_rifle", 20, 60),
			entry(14, "ar_helmet", 1, 1),
			entry(12, "ar_vest_heavy", 1, 1),
			entry(10, "wp_ar", 1, 1),
			entry(6, "lt_nvg", 1, 1),
			entry(4, "keycard_military", 1, 1),
			entry(2, "wp_dmr", 1, 1),
		},
	},
}

-- ---------------------------------------------------------------------------

local LootTables = {}
LootTables.List = tables

LootTables.ById = {} :: { [string]: Table }
for _, definition in ipairs(tables) do
	LootTables.ById[definition.id] = definition
end

--- Which loot tables a district's containers can use, and how often.
--- LootService picks a table from this list, then rolls inside it.
LootTables.DistrictMix = {
	suburbs = {
		{ weight = 55, value = "residential" },
		{ weight = 30, value = "retail" },
		{ weight = 15, value = "vehicle" },
	},
	industrial = {
		{ weight = 60, value = "industrial" },
		{ weight = 20, value = "vehicle" },
		{ weight = 12, value = "retail" },
		{ weight = 8, value = "corporate" },
	},
	downtown = {
		{ weight = 58, value = "corporate" },
		{ weight = 20, value = "retail" },
		{ weight = 12, value = "residential" },
		{ weight = 10, value = "vehicle" },
	},
	military = {
		{ weight = 75, value = "military" },
		{ weight = 15, value = "industrial" },
		{ weight = 10, value = "vehicle" },
	},
	underground = {
		{ weight = 70, value = "undercity" },
		{ weight = 20, value = "industrial" },
		{ weight = 10, value = "facility" },
	},
}

--- Rarity ceiling per district: a roll above this is re-rolled down. This is
--- what stops a Suburbs bedside table from producing a Prototype Chip.
LootTables.RarityCeiling = {
	suburbs = "rare",
	industrial = "epic",
	downtown = "legendary",
	military = "legendary",
	underground = "legendary",
}

return LootTables
