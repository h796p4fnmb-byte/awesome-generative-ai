--!strict
--[[
	Hideout — ten tiers of somewhere to keep what you survived with.

	The hideout is the only place loot is truly safe, which is why extraction
	means something. Each tier costs money the player had to carry home, so
	the upgrade path is a record of every run that went right.
]]

export type Feature =
	"storage"
	| "bed"
	| "workbench"
	| "cameras"
	| "armoury"
	| "generator"
	| "garage"
	| "vault"
	| "tunnel"
	| "radio"
	| "medbay"
	| "compound"

export type Tier = {
	tier: number,
	name: string,
	desc: string,
	cost: number, -- dollars to reach this tier from the one below
	stashSlots: number,
	features: { Feature },
	craftTier: number, -- what the workbench can make
	garageSlots: number,
	securityRating: number, -- resistance to raids by other crews
	roomSize: Vector3, -- generated interior footprint
	unlocks: string, -- one-line summary shown in the upgrade UI
}

local tiers: { Tier } = {
	{
		tier = 1, name = "Squat", desc = "A mattress and a box you found.",
		cost = 0, stashSlots = 40, features = { "storage", "bed" }, craftTier = 0,
		garageSlots = 0, securityRating = 0, roomSize = Vector3.new(28, 14, 28),
		unlocks = "Somewhere to sleep and 40 slots of storage.",
	},
	{
		tier = 2, name = "Workshop", desc = "Power tools and a proper bench.",
		cost = 25000, stashSlots = 60, features = { "storage", "bed", "workbench" }, craftTier = 1,
		garageSlots = 0, securityRating = 5, roomSize = Vector3.new(34, 14, 34),
		unlocks = "Crafting tier 1, +20 stash slots.",
	},
	{
		tier = 3, name = "Watched", desc = "Cameras on every approach.",
		cost = 70000, stashSlots = 80, features = { "storage", "bed", "workbench", "cameras" }, craftTier = 1,
		garageSlots = 1, securityRating = 15, roomSize = Vector3.new(40, 16, 40),
		unlocks = "Security cameras, one garage bay.",
	},
	{
		tier = 4, name = "Armoury", desc = "Racks, plates and enough ammunition to matter.",
		cost = 150000, stashSlots = 100, features = { "storage", "bed", "workbench", "cameras", "armoury" },
		craftTier = 2, garageSlots = 1, securityRating = 25, roomSize = Vector3.new(46, 16, 46),
		unlocks = "Weapon racks, crafting tier 2.",
	},
	{
		tier = 5, name = "Sublevel", desc = "A room under the floor that is not on any plan.",
		cost = 300000, stashSlots = 130, features = { "storage", "bed", "workbench", "cameras", "armoury", "vault" },
		craftTier = 2, garageSlots = 2, securityRating = 40, roomSize = Vector3.new(52, 18, 52),
		unlocks = "Hidden vault: contents survive a successful raid.",
	},
	{
		tier = 6, name = "Powered", desc = "Your own generator. Light, when the city has none.",
		cost = 520000, stashSlots = 160,
		features = { "storage", "bed", "workbench", "cameras", "armoury", "vault", "generator" },
		craftTier = 3, garageSlots = 2, securityRating = 50, roomSize = Vector3.new(58, 18, 58),
		unlocks = "Lights and workbench stay online during a blackout.",
	},
	{
		tier = 7, name = "Motor Pool", desc = "Room for the whole crew's vehicles.",
		cost = 800000, stashSlots = 190,
		features = { "storage", "bed", "workbench", "cameras", "armoury", "vault", "generator", "garage" },
		craftTier = 3, garageSlots = 4, securityRating = 58, roomSize = Vector3.new(66, 20, 66),
		unlocks = "Four garage bays, vehicle repair at half cost.",
	},
	{
		tier = 8, name = "Listening Post", desc = "You hear the city before it arrives.",
		cost = 1200000, stashSlots = 220,
		features = { "storage", "bed", "workbench", "cameras", "armoury", "vault", "generator", "garage", "radio" },
		craftTier = 4, garageSlots = 4, securityRating = 68, roomSize = Vector3.new(72, 20, 72),
		unlocks = "Radio: see extraction alerts and Black Box spawns first.",
	},
	{
		tier = 9, name = "Field Hospital", desc = "Nobody in your crew bleeds out here.",
		cost = 1800000, stashSlots = 260,
		features = { "storage", "bed", "workbench", "cameras", "armoury", "vault", "generator", "garage", "radio", "medbay" },
		craftTier = 4, garageSlots = 5, securityRating = 78, roomSize = Vector3.new(80, 22, 80),
		unlocks = "Full heal on arrival, crew respawn point.",
	},
	{
		tier = 10, name = "The Compound", desc = "A tunnel out, and a door that has never been opened from outside.",
		cost = 3000000, stashSlots = 320,
		features = {
			"storage", "bed", "workbench", "cameras", "armoury", "vault",
			"generator", "garage", "radio", "medbay", "tunnel", "compound",
		},
		craftTier = 5, garageSlots = 8, securityRating = 92, roomSize = Vector3.new(96, 26, 96),
		unlocks = "Private tunnel: extract straight into the hideout from the Undercity.",
	},
}

local Hideout = {}
Hideout.Tiers = tiers
Hideout.MaxTier = #tiers

function Hideout.get(tier: number): Tier
	return tiers[math.clamp(tier, 1, #tiers)]
end

function Hideout.hasFeature(tier: number, feature: Feature): boolean
	return table.find(Hideout.get(tier).features, feature) ~= nil
end

--- Cost to go from `current` to `current + 1`, or nil at max tier.
function Hideout.upgradeCost(current: number): number?
	local next = tiers[current + 1]
	return next and next.cost or nil
end

--- Total dollars sunk to reach `tier`. Shown on the hideout screen as the
--- player's running score for "how many runs came home".
function Hideout.totalInvested(tier: number): number
	local total = 0
	for index = 1, math.min(tier, #tiers) do
		total += tiers[index].cost
	end
	return total
end

return Hideout
