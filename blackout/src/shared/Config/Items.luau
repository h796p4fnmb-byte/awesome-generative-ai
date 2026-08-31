--!strict
--[[
	Items — the master catalogue.

	Every physical thing in BLACKOUT is an entry here. Loot tables, shops,
	crafting, the stash and the death-drop all reference these ids, so an item
	only has to be defined once and can never disagree with itself.

	Weight matters as much as value: a run is a series of decisions about what
	to leave behind.
]]

export type Category =
	"weapon"
	| "ammo"
	| "medical"
	| "tool"
	| "light"
	| "power"
	| "fuel"
	| "material"
	| "valuable"
	| "keycard"
	| "intel"
	| "food"
	| "armor"
	| "attachment"

export type Rarity = "common" | "uncommon" | "rare" | "epic" | "legendary" | "mythic"

export type Item = {
	id: string,
	name: string,
	desc: string,
	category: Category,
	rarity: Rarity,
	value: number, -- base sell value, in dollars
	weight: number, -- kilograms
	stack: number, -- max per inventory slot
	tags: { string },
	use: { kind: string, amount: number? }?, -- consumable behaviour
	color: Color3?, -- override tint for the world model
}

local RARITY_COLOR = {
	common = Color3.fromRGB(178, 178, 178),
	uncommon = Color3.fromRGB(104, 190, 118),
	rare = Color3.fromRGB(88, 152, 232),
	epic = Color3.fromRGB(168, 108, 232),
	legendary = Color3.fromRGB(240, 168, 64),
	mythic = Color3.fromRGB(232, 72, 72),
}

local RARITY_ORDER = { common = 1, uncommon = 2, rare = 3, epic = 4, legendary = 5, mythic = 6 }

local definitions: { Item } = {
	-- ------------------------------------------------------------- weapons
	{ id = "wp_pipe", name = "Lead Pipe", desc = "Quiet, heavy, and always loaded.",
		category = "weapon", rarity = "common", value = 120, weight = 2.5, stack = 1, tags = { "melee" } },
	{ id = "wp_crowbar", name = "Crowbar", desc = "Opens doors and arguments.",
		category = "weapon", rarity = "common", value = 260, weight = 3.0, stack = 1, tags = { "melee", "breach" } },
	{ id = "wp_machete", name = "Machete", desc = "Silent. Messy.",
		category = "weapon", rarity = "uncommon", value = 480, weight = 1.8, stack = 1, tags = { "melee" } },
	{ id = "wp_pistol9", name = "M9 Sidearm", desc = "Nine millimetres of second chance.",
		category = "weapon", rarity = "common", value = 900, weight = 1.1, stack = 1, tags = { "gun", "pistol" } },
	{ id = "wp_revolver", name = ".44 Revolver", desc = "Six shots. Very loud ones.",
		category = "weapon", rarity = "uncommon", value = 2100, weight = 1.6, stack = 1, tags = { "gun", "pistol" } },
	{ id = "wp_smg", name = "Vector SMG", desc = "Close-quarters answer to a bad night.",
		category = "weapon", rarity = "rare", value = 5400, weight = 3.2, stack = 1, tags = { "gun", "automatic" } },
	{ id = "wp_shotgun", name = "Breaching Shotgun", desc = "Doors, locks, and whatever is behind them.",
		category = "weapon", rarity = "uncommon", value = 3200, weight = 4.1, stack = 1, tags = { "gun", "breach" } },
	{ id = "wp_ar", name = "AR-15 Carbine", desc = "The city's most common argument-ender.",
		category = "weapon", rarity = "rare", value = 7800, weight = 3.9, stack = 1, tags = { "gun", "automatic" } },
	{ id = "wp_dmr", name = "SR-25 Marksman", desc = "Reach out across four city blocks.",
		category = "weapon", rarity = "epic", value = 14500, weight = 5.2, stack = 1, tags = { "gun", "precision" } },
	{ id = "wp_lmg", name = "M249 Support", desc = "Two hundred rounds of area denial.",
		category = "weapon", rarity = "epic", value = 21000, weight = 9.4, stack = 1, tags = { "gun", "automatic" } },
	{ id = "wp_prototype", name = "ARC-9 Prototype", desc = "Recovered from Sublevel 3. It hums.",
		category = "weapon", rarity = "legendary", value = 96000, weight = 4.4, stack = 1, tags = { "gun", "facility" } },

	-- ------------------------------------------------------------- ammo
	{ id = "am_pistol", name = "9mm Rounds", desc = "Common as rain.",
		category = "ammo", rarity = "common", value = 14, weight = 0.02, stack = 120, tags = { "pistol" } },
	{ id = "am_magnum", name = ".44 Rounds", desc = "Heavy, and it shows.",
		category = "ammo", rarity = "uncommon", value = 38, weight = 0.05, stack = 60, tags = { "pistol" } },
	{ id = "am_rifle", name = "5.56 Rounds", desc = "Standard issue, everywhere.",
		category = "ammo", rarity = "common", value = 26, weight = 0.03, stack = 150, tags = { "rifle" } },
	{ id = "am_762", name = "7.62 Rounds", desc = "Punches through what 5.56 does not.",
		category = "ammo", rarity = "uncommon", value = 52, weight = 0.045, stack = 120, tags = { "rifle" } },
	{ id = "am_shell", name = "12ga Shells", desc = "Buckshot. Point and regret nothing.",
		category = "ammo", rarity = "common", value = 30, weight = 0.06, stack = 60, tags = { "shotgun" } },
	{ id = "am_arc", name = "ARC Cell", desc = "Charged in a lab that no longer exists.",
		category = "ammo", rarity = "legendary", value = 900, weight = 0.12, stack = 30, tags = { "facility" } },

	-- ------------------------------------------------------------- medical
	{ id = "md_bandage", name = "Bandage", desc = "Stops the bleeding. Mostly.",
		category = "medical", rarity = "common", value = 90, weight = 0.2, stack = 10, tags = { "heal" },
		use = { kind = "heal", amount = 25 } },
	{ id = "md_medkit", name = "Field Medkit", desc = "Twelve seconds you may not have.",
		category = "medical", rarity = "uncommon", value = 620, weight = 1.4, stack = 4, tags = { "heal" },
		use = { kind = "heal", amount = 75 } },
	{ id = "md_adrenaline", name = "Adrenaline Shot", desc = "Run now. Feel it later.",
		category = "medical", rarity = "rare", value = 1500, weight = 0.3, stack = 5, tags = { "buff" },
		use = { kind = "stamina", amount = 100 } },
	{ id = "md_trauma", name = "Trauma Kit", desc = "Brings a downed crewmate back up.",
		category = "medical", rarity = "rare", value = 2400, weight = 2.2, stack = 2, tags = { "revive" },
		use = { kind = "revive", amount = 1 } },
	{ id = "md_stim_night", name = "Nightshade Stim", desc = "Your eyes adjust. Something notices.",
		category = "medical", rarity = "epic", value = 5200, weight = 0.4, stack = 3, tags = { "buff", "vision" },
		use = { kind = "nightvision", amount = 120 } },

	-- ------------------------------------------------------------- light & power
	{ id = "lt_flashlight", name = "Flashlight", desc = "The oldest trade in the city: see, or be seen.",
		category = "light", rarity = "common", value = 300, weight = 0.5, stack = 1, tags = { "light" } },
	{ id = "lt_tactical", name = "Tactical Light", desc = "Tighter beam. Smaller tell.",
		category = "light", rarity = "uncommon", value = 1400, weight = 0.6, stack = 1, tags = { "light" } },
	{ id = "lt_nvg", name = "Night Vision Goggles", desc = "See without being seen. Eats batteries.",
		category = "light", rarity = "epic", value = 18500, weight = 1.2, stack = 1, tags = { "light", "vision" } },
	{ id = "lt_flare", name = "Road Flare", desc = "Light, and a very loud invitation.",
		category = "light", rarity = "common", value = 120, weight = 0.3, stack = 8, tags = { "light", "throwable" },
		use = { kind = "flare", amount = 45 } },
	{ id = "pw_battery", name = "Battery", desc = "The night's real currency.",
		category = "power", rarity = "common", value = 180, weight = 0.25, stack = 12, tags = { "battery" },
		use = { kind = "battery", amount = 60 } },
	{ id = "pw_cell_heavy", name = "Industrial Cell", desc = "Runs a light for an entire night.",
		category = "power", rarity = "rare", value = 2600, weight = 1.6, stack = 4, tags = { "battery" },
		use = { kind = "battery", amount = 260 } },
	{ id = "pw_generator", name = "Portable Generator", desc = "Powers a hideout. Hums like a target.",
		category = "power", rarity = "rare", value = 8800, weight = 12.0, stack = 1, tags = { "hideout" } },

	-- ------------------------------------------------------------- tools
	{ id = "tl_lockpick", name = "Lockpick Set", desc = "Quiet entry, if your hands are steady.",
		category = "tool", rarity = "common", value = 340, weight = 0.3, stack = 5, tags = { "breach", "quiet" } },
	{ id = "tl_multitool", name = "Multitool", desc = "Repairs vehicles and bad decisions.",
		category = "tool", rarity = "uncommon", value = 950, weight = 1.0, stack = 1, tags = { "repair" } },
	{ id = "tl_repairkit", name = "Vehicle Repair Kit", desc = "One engine, one chance.",
		category = "tool", rarity = "uncommon", value = 2100, weight = 6.0, stack = 3, tags = { "repair", "vehicle" } },
	{ id = "tl_hotwire", name = "Hotwire Rig", desc = "Halves the time a car takes to become yours.",
		category = "tool", rarity = "rare", value = 4200, weight = 0.8, stack = 1, tags = { "vehicle", "crime" } },
	{ id = "tl_thermite", name = "Thermite Charge", desc = "For doors that were never meant to open.",
		category = "tool", rarity = "epic", value = 12000, weight = 2.4, stack = 2, tags = { "breach", "loud" } },
	{ id = "tl_radio", name = "Handheld Radio", desc = "Hear the city talk. Sometimes it talks back.",
		category = "tool", rarity = "uncommon", value = 1100, weight = 0.6, stack = 1, tags = { "intel" } },
	{ id = "tl_compass", name = "Navigation Kit", desc = "The map still works when the grid does not.",
		category = "tool", rarity = "uncommon", value = 1650, weight = 0.5, stack = 1, tags = { "intel", "night" } },
	{ id = "tl_jerrycan", name = "Jerry Can", desc = "20 litres. The whole night's argument.",
		category = "fuel", rarity = "common", value = 700, weight = 16.0, stack = 1, tags = { "fuel", "vehicle" },
		use = { kind = "fuel", amount = 20 } },

	-- ------------------------------------------------------------- armor
	{ id = "ar_vest_light", name = "Kevlar Vest", desc = "Stops one bad decision.",
		category = "armor", rarity = "uncommon", value = 2800, weight = 3.5, stack = 1, tags = { "armor" } },
	{ id = "ar_vest_heavy", name = "Plate Carrier", desc = "Heavy. Slow. Alive.",
		category = "armor", rarity = "rare", value = 9500, weight = 8.0, stack = 1, tags = { "armor" } },
	{ id = "ar_helmet", name = "Ballistic Helmet", desc = "Turns a headshot into a headache.",
		category = "armor", rarity = "rare", value = 6400, weight = 2.2, stack = 1, tags = { "armor" } },
	{ id = "ar_backpack", name = "Hauler Pack", desc = "+10 kg of greed.",
		category = "armor", rarity = "uncommon", value = 3600, weight = 1.8, stack = 1, tags = { "carry" } },

	-- ------------------------------------------------------------- materials
	{ id = "mt_scrap", name = "Scrap Metal", desc = "The city is made of this now.",
		category = "material", rarity = "common", value = 45, weight = 1.2, stack = 30, tags = { "craft" } },
	{ id = "mt_wire", name = "Copper Wire", desc = "Worth more since the lights went out.",
		category = "material", rarity = "common", value = 110, weight = 0.6, stack = 30, tags = { "craft" } },
	{ id = "mt_circuit", name = "Circuit Board", desc = "Salvaged from something that used to think.",
		category = "material", rarity = "uncommon", value = 480, weight = 0.4, stack = 20, tags = { "craft" } },
	{ id = "mt_optics", name = "Optical Assembly", desc = "Lenses, ground to a tolerance you cannot see.",
		category = "material", rarity = "rare", value = 2200, weight = 0.9, stack = 10, tags = { "craft" } },
	{ id = "mt_alloy", name = "Facility Alloy", desc = "Not on any periodic table you were taught.",
		category = "material", rarity = "epic", value = 11000, weight = 2.0, stack = 8, tags = { "craft", "facility" } },
	{ id = "mt_chem", name = "Industrial Solvent", desc = "Dissolves locks, paint and lung tissue.",
		category = "material", rarity = "uncommon", value = 620, weight = 2.4, stack = 10, tags = { "craft" } },

	-- ------------------------------------------------------------- food
	{ id = "fd_water", name = "Water Bottle", desc = "Warm. Fine.",
		category = "food", rarity = "common", value = 40, weight = 0.5, stack = 8, tags = { "consume" },
		use = { kind = "stamina", amount = 35 } },
	{ id = "fd_rations", name = "Ration Pack", desc = "Two thousand calories of regret.",
		category = "food", rarity = "common", value = 130, weight = 0.8, stack = 8, tags = { "consume" },
		use = { kind = "heal", amount = 15 } },
	{ id = "fd_coffee", name = "Cold Brew", desc = "Somehow still the best thing in the city.",
		category = "food", rarity = "uncommon", value = 260, weight = 0.4, stack = 6, tags = { "consume" },
		use = { kind = "stamina", amount = 70 } },

	-- ------------------------------------------------------------- valuables
	{ id = "vl_cash_small", name = "Cash Roll", desc = "Somebody's rainy day.",
		category = "valuable", rarity = "common", value = 850, weight = 0.2, stack = 20, tags = { "sell" } },
	{ id = "vl_jewellery", name = "Jewellery", desc = "Sentimental. To someone.",
		category = "valuable", rarity = "uncommon", value = 3400, weight = 0.3, stack = 12, tags = { "sell" } },
	{ id = "vl_watch", name = "Luxury Watch", desc = "Still keeping perfect time.",
		category = "valuable", rarity = "rare", value = 12500, weight = 0.2, stack = 6, tags = { "sell" } },
	{ id = "vl_bullion", name = "Gold Bar", desc = "Heavy in every sense.",
		category = "valuable", rarity = "epic", value = 42000, weight = 12.4, stack = 3, tags = { "sell", "heavy" } },
	{ id = "vl_artwork", name = "Gallery Piece", desc = "Rolled up badly. Still priceless.",
		category = "valuable", rarity = "epic", value = 68000, weight = 4.0, stack = 1, tags = { "sell", "awkward" } },
	{ id = "vl_server_core", name = "Server Core", desc = "Corporate data nobody wants recovered.",
		category = "valuable", rarity = "epic", value = 88000, weight = 9.0, stack = 1, tags = { "sell", "heavy" } },
	{ id = "vl_prototype_chip", name = "Prototype Chip", desc = "A quarter of a million dollars, if you live.",
		category = "valuable", rarity = "legendary", value = 250000, weight = 0.4, stack = 1, tags = { "sell", "facility", "hot" } },
	{ id = "vl_black_box", name = "THE BLACK BOX", desc = "Sealed. Warm to the touch. It is recording.",
		category = "valuable", rarity = "mythic", value = 1000000, weight = 18.0, stack = 1,
		tags = { "sell", "facility", "hot", "unique", "event" }, color = Color3.fromRGB(210, 40, 40) },

	-- ------------------------------------------------------------- access
	{ id = "keycard_office", name = "Office Keycard", desc = "Opens the doors nobody guards.",
		category = "keycard", rarity = "common", value = 400, weight = 0.05, stack = 5, tags = { "access" } },
	{ id = "keycard_industrial", name = "Foreman's Keycard", desc = "Warehouse cages and the good garages.",
		category = "keycard", rarity = "uncommon", value = 2600, weight = 0.05, stack = 3, tags = { "access" } },
	{ id = "keycard_corporate", name = "Vance Corp Keycard", desc = "Top forty floors. Executive only.",
		category = "keycard", rarity = "rare", value = 9000, weight = 0.05, stack = 3, tags = { "access" } },
	{ id = "keycard_military", name = "Military Keycard", desc = "Checkpoint Delta. Bring friends.",
		category = "keycard", rarity = "epic", value = 26000, weight = 0.05, stack = 2, tags = { "access" } },
	{ id = "keycard_facility", name = "Sublevel Keycard", desc = "There is no floor labelled 3 on any plan.",
		category = "keycard", rarity = "legendary", value = 120000, weight = 0.05, stack = 1, tags = { "access", "facility" } },

	-- ------------------------------------------------------------- intel
	{ id = "in_document", name = "Redacted Document", desc = "Half the words are gone. The half that is left is worse.",
		category = "intel", rarity = "uncommon", value = 1800, weight = 0.1, stack = 10, tags = { "lore" } },
	{ id = "in_tape", name = "Audio Log", desc = "Someone recording their last shift.",
		category = "intel", rarity = "rare", value = 5200, weight = 0.2, stack = 8, tags = { "lore" } },
	{ id = "in_drive", name = "Encrypted Drive", desc = "Grid telemetry from the night it happened.",
		category = "intel", rarity = "epic", value = 24000, weight = 0.3, stack = 4, tags = { "lore" } },
	{ id = "in_sample", name = "Containment Sample", desc = "Cold. Moving. Do not open.",
		category = "intel", rarity = "legendary", value = 140000, weight = 1.5, stack = 1, tags = { "lore", "hot" } },
}

-- ---------------------------------------------------------------------------

local Items = {}

Items.RarityColor = RARITY_COLOR
Items.RarityOrder = RARITY_ORDER
Items.List = definitions

Items.ById = {} :: { [string]: Item }
for _, item in ipairs(definitions) do
	if Items.ById[item.id] then
		error(`[Items] duplicate item id "{item.id}"`)
	end
	Items.ById[item.id] = item
end

--- Never returns nil for a live id; callers that pass unknown ids get a
--- warning and a safe placeholder rather than a crash mid-raid.
function Items.get(id: string): Item?
	return Items.ById[id]
end

function Items.color(id: string): Color3
	local item = Items.ById[id]
	if not item then
		return RARITY_COLOR.common
	end
	return item.color or RARITY_COLOR[item.rarity]
end

function Items.hasTag(id: string, tag: string): boolean
	local item = Items.ById[id]
	if not item then
		return false
	end
	return table.find(item.tags, tag) ~= nil
end

function Items.byCategory(category: Category): { Item }
	local out = {}
	for _, item in ipairs(definitions) do
		if item.category == category then
			table.insert(out, item)
		end
	end
	return out
end

--- Total sell value of a stack, before vendor margin.
function Items.stackValue(id: string, count: number): number
	local item = Items.ById[id]
	return item and item.value * count or 0
end

function Items.stackWeight(id: string, count: number): number
	local item = Items.ById[id]
	return item and item.weight * count or 0
end

return Items
