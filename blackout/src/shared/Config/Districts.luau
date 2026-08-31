--!strict
--[[
	Districts — the five regions of the city.

	Each entry is both design data (how dangerous, how rich, who patrols it)
	and generation data (where it sits, how tall its buildings are, how its
	roads are spaced). CityGenerator reads the bottom half; every gameplay
	service reads the top half.

	Layout, viewed from above, origin at the city centre:

	        -Z  (north)
	   +-------------------------------------+
	   |        INDUSTRIAL                   |
	   |   +--------------+                  |
	   |   |              |    +-----------+ |
	   |   +--------------+    | MILITARY  | |
	   |     +----------+      |  (walled) | |
	   |     | DOWNTOWN |      +-----------+ |
	   | +--------+     |                    |
	   | |SUBURBS |-----+                    |
	   | +--------+                          |
	   +-------------------------------------+
	        +Z  (south)          UNDERGROUND runs beneath all of it at y = -60
]]

export type DistrictId = "suburbs" | "industrial" | "downtown" | "military" | "underground"

export type District = {
	id: string,
	name: string,
	tagline: string,
	order: number,

	-- gameplay
	danger: number, -- 1 (calm) .. 5 (lethal)
	lootQuality: number, -- multiplier on loot table rarity rolls
	lootDensity: number, -- containers per building
	nightMultiplier: number, -- extra loot value after dark
	requiresKeycard: string?, -- item id needed to pass the perimeter
	safeZone: boolean,
	factions: { string },
	npcBudget: { day: number, night: number, blackout: number },

	-- generation
	center: Vector3,
	size: Vector2,
	groundColor: Color3,
	groundMaterial: Enum.Material,
	buildingCount: number,
	buildingFootprint: NumberRange,
	buildingHeight: NumberRange,
	roadSpacing: number,
	streetLights: boolean,
	fogColorNight: Color3,
	fogEndNight: number,
	extractionPoints: { { name: string, offset: Vector3 } },
	vehicleNodes: number,
}

local Districts: { District } = {
	{
		id = "suburbs",
		name = "Rosewood Suburbs",
		tagline = "Empty houses. Somebody left in a hurry.",
		order = 1,

		danger = 1,
		lootQuality = 0.7,
		lootDensity = 2.2,
		nightMultiplier = 1.15,
		requiresKeycard = nil,
		safeZone = true, -- the day-time safe zone and starter market sit here
		factions = { "scavengers" },
		npcBudget = { day = 6, night = 10, blackout = 14 },

		center = Vector3.new(-780, 0, 420),
		size = Vector2.new(900, 900),
		groundColor = Color3.fromRGB(74, 84, 62),
		groundMaterial = Enum.Material.Grass,
		buildingCount = 46,
		buildingFootprint = NumberRange.new(22, 34),
		buildingHeight = NumberRange.new(12, 22),
		roadSpacing = 130,
		streetLights = true,
		fogColorNight = Color3.fromRGB(14, 16, 22),
		fogEndNight = 190,
		extractionPoints = {
			{ name = "Rosewood Overpass", offset = Vector3.new(340, 0, -300) },
			{ name = "Grocery Loading Bay", offset = Vector3.new(-280, 0, 250) },
		},
		vehicleNodes = 14,
	},

	{
		id = "industrial",
		name = "Kestrel Industrial",
		tagline = "Everything you need to build. Everyone who wants to take it.",
		order = 2,

		danger = 3,
		lootQuality = 1.15,
		lootDensity = 3.0,
		nightMultiplier = 1.35,
		requiresKeycard = nil,
		safeZone = false,
		factions = { "scavengers", "militia" },
		npcBudget = { day = 10, night = 16, blackout = 22 },

		center = Vector3.new(120, 0, -800),
		size = Vector2.new(1050, 700),
		groundColor = Color3.fromRGB(62, 62, 66),
		groundMaterial = Enum.Material.Concrete,
		buildingCount = 30,
		buildingFootprint = NumberRange.new(45, 90),
		buildingHeight = NumberRange.new(16, 34),
		roadSpacing = 175,
		streetLights = true,
		fogColorNight = Color3.fromRGB(16, 15, 13),
		fogEndNight = 160,
		extractionPoints = {
			{ name = "Rail Yard Siding", offset = Vector3.new(-380, 0, 210) },
			{ name = "Kestrel Docks", offset = Vector3.new(400, 0, -190) },
		},
		vehicleNodes = 18,
	},

	{
		id = "downtown",
		name = "The Core",
		tagline = "The best loot in the city, stacked forty floors high.",
		order = 3,

		danger = 4,
		lootQuality = 1.7,
		lootDensity = 3.4,
		nightMultiplier = 1.6,
		requiresKeycard = nil,
		safeZone = false,
		factions = { "corporate", "militia" },
		npcBudget = { day = 12, night = 20, blackout = 28 },

		center = Vector3.new(300, 0, 180),
		size = Vector2.new(820, 820),
		groundColor = Color3.fromRGB(48, 48, 52),
		groundMaterial = Enum.Material.Asphalt,
		buildingCount = 34,
		buildingFootprint = NumberRange.new(40, 72),
		buildingHeight = NumberRange.new(60, 210),
		roadSpacing = 145,
		streetLights = true,
		fogColorNight = Color3.fromRGB(10, 11, 18),
		fogEndNight = 130,
		extractionPoints = {
			{ name = "Metro Plaza Stairs", offset = Vector3.new(-260, 0, 300) },
			{ name = "Helipad, Vance Tower", offset = Vector3.new(210, 0, -240) },
		},
		vehicleNodes = 16,
	},

	{
		id = "military",
		name = "Checkpoint Delta",
		tagline = "They were told to hold the line. They are still holding it.",
		order = 4,

		danger = 5,
		lootQuality = 2.3,
		lootDensity = 2.6,
		nightMultiplier = 1.45,
		requiresKeycard = "keycard_military",
		safeZone = false,
		factions = { "military" },
		npcBudget = { day = 14, night = 18, blackout = 30 },

		center = Vector3.new(1120, 0, -240),
		size = Vector2.new(700, 700),
		groundColor = Color3.fromRGB(84, 78, 58),
		groundMaterial = Enum.Material.Ground,
		buildingCount = 18,
		buildingFootprint = NumberRange.new(35, 70),
		buildingHeight = NumberRange.new(14, 30),
		roadSpacing = 165,
		streetLights = true,
		fogColorNight = Color3.fromRGB(12, 14, 12),
		fogEndNight = 150,
		extractionPoints = {
			{ name = "Delta Motor Pool", offset = Vector3.new(-250, 0, 240) },
		},
		vehicleNodes = 10,
	},

	{
		id = "underground",
		name = "The Undercity",
		tagline = "Sewers, dead subway lines, and a door nobody has opened.",
		order = 5,

		danger = 4,
		lootQuality = 1.5,
		lootDensity = 2.0,
		nightMultiplier = 1.0, -- always dark; night changes nothing down here
		requiresKeycard = nil,
		safeZone = false,
		factions = { "scavengers", "anomaly" },
		npcBudget = { day = 8, night = 14, blackout = 24 },

		center = Vector3.new(180, -60, -140),
		size = Vector2.new(1400, 1100),
		groundColor = Color3.fromRGB(38, 40, 42),
		groundMaterial = Enum.Material.Slate,
		buildingCount = 0, -- tunnels are generated, not buildings
		buildingFootprint = NumberRange.new(0, 0),
		buildingHeight = NumberRange.new(0, 0),
		roadSpacing = 200,
		streetLights = false,
		fogColorNight = Color3.fromRGB(6, 7, 8),
		fogEndNight = 75,
		extractionPoints = {
			{ name = "Line 4 Maintenance Hatch", offset = Vector3.new(0, 0, 380) },
		},
		vehicleNodes = 0,
	},
}

-- ---------------------------------------------------------------------------

local module = {}

module.List = Districts

module.ById = {} :: { [string]: District }
for _, district in ipairs(Districts) do
	module.ById[district.id] = district
end

--- The district containing `position`, or nil if it is outside the city.
--- Underground is tested first because it overlaps every surface district.
function module.atPosition(position: Vector3): District?
	if position.Y < -25 then
		local underground = module.ById.underground
		local half = underground.size / 2
		local offset = position - underground.center
		if math.abs(offset.X) <= half.X and math.abs(offset.Z) <= half.Y then
			return underground
		end
		return nil
	end

	for _, district in ipairs(Districts) do
		if district.id ~= "underground" then
			local half = district.size / 2
			local offset = position - district.center
			if math.abs(offset.X) <= half.X and math.abs(offset.Z) <= half.Y then
				return district
			end
		end
	end
	return nil
end

--- Absolute world positions of every extraction point in the city.
function module.allExtractionPoints(): { { districtId: string, name: string, position: Vector3 } }
	local points = {}
	for _, district in ipairs(Districts) do
		for _, point in ipairs(district.extractionPoints) do
			table.insert(points, {
				districtId = district.id,
				name = point.name,
				position = district.center + point.offset,
			})
		end
	end
	return points
end

return module
