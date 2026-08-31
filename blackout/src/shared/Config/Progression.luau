--!strict
--[[
	Progression — six parallel tracks, none of which is a straight line.

	The design brief: never "Level 1 -> 2 -> 3". A player should always have
	more than one thing they are working towards, and the tracks should pull in
	different directions. Wealth wants you to extract early; Reputation wants
	you to take contracts; Crew wants you to hold territory you cannot hold
	alone.

	Character level only gates *access* (mission tiers, perk points). It never
	grants raw combat power, because a level-40 player one-shotting a level-3
	player would kill the extraction fantasy the whole game is built on.
]]

export type Track = "character" | "equipment" | "hideout" | "reputation" | "crew" | "wealth"

export type Perk = {
	id: string,
	name: string,
	desc: string,
	track: Track,
	maxRank: number,
	costPerRank: number, -- perk points
	requiresLevel: number,
	--- Effect magnitude per rank. Read by the service that owns the mechanic.
	effect: { stat: string, perRank: number },
}

local Progression = {}

Progression.MaxLevel = 60
Progression.PerkPointsPerLevel = 1
Progression.PerkPointsPerFiveLevels = 2 -- a bonus point every 5th level

--- XP needed to go from `level` to `level + 1`. Quadratic, so early levels
--- come fast (a new player sees progress in their first session) and late
--- levels are a genuine long-term goal.
function Progression.xpForLevel(level: number): number
	if level < 1 then
		return 0
	end
	return math.floor(180 * level + 26 * level * level)
end

--- Total XP from level 1 to `level`.
function Progression.totalXpForLevel(level: number): number
	local total = 0
	for index = 1, level - 1 do
		total += Progression.xpForLevel(index)
	end
	return total
end

--- Resolves raw XP into level and progress into the next level.
function Progression.resolve(xp: number): (number, number, number)
	local level = 1
	local remaining = xp
	while level < Progression.MaxLevel do
		local needed = Progression.xpForLevel(level)
		if remaining < needed then
			return level, remaining, needed
		end
		remaining -= needed
		level += 1
	end
	return Progression.MaxLevel, 0, 0
end

function Progression.perkPointsAt(level: number): number
	local points = (level - 1) * Progression.PerkPointsPerLevel
	points += (level // 5) * Progression.PerkPointsPerFiveLevels
	return points
end

-- ---------------------------------------------------------------------------

local perks: { Perk } = {
	-- ------------------------------------------------------------ character
	{ id = "pk_lungs", name = "Second Wind", track = "character", maxRank = 5, costPerRank = 1,
		requiresLevel = 1, desc = "+8% stamina and faster recovery. The difference between "
			.. "reaching the fence and not.",
		effect = { stat = "staminaMax", perRank = 0.08 } },
	{ id = "pk_mule", name = "Pack Mule", track = "character", maxRank = 5, costPerRank = 1,
		requiresLevel = 3, desc = "+3 kg carry weight per rank. Greed, made viable.",
		effect = { stat = "carryWeight", perRank = 3 } },
	{ id = "pk_quiet", name = "Light Feet", track = "character", maxRank = 4, costPerRank = 2,
		requiresLevel = 8, desc = "-12% presence generated per rank. Harder for the city to find you.",
		effect = { stat = "presenceMultiplier", perRank = -0.12 } },
	{ id = "pk_tough", name = "Thick Skin", track = "character", maxRank = 4, costPerRank = 2,
		requiresLevel = 12, desc = "+5 max health per rank. Not a licence to start fights.",
		effect = { stat = "maxHealth", perRank = 5 } },
	{ id = "pk_medic", name = "Field Medic", track = "character", maxRank = 3, costPerRank = 2,
		requiresLevel = 16, desc = "Heal and revive 25% faster per rank.",
		effect = { stat = "healSpeed", perRank = 0.25 } },

	-- ------------------------------------------------------------ equipment
	{ id = "pk_scrounger", name = "Scrounger", track = "equipment", maxRank = 5, costPerRank = 1,
		requiresLevel = 2, desc = "+6% chance per rank that a container rolls an extra item.",
		effect = { stat = "lootBonusRoll", perRank = 0.06 } },
	{ id = "pk_locksmith", name = "Locksmith", track = "equipment", maxRank = 3, costPerRank = 2,
		requiresLevel = 6, desc = "Open locked containers 30% faster per rank, and quietly.",
		effect = { stat = "lockSpeed", perRank = 0.3 } },
	{ id = "pk_gunsmith", name = "Gunsmith", track = "equipment", maxRank = 4, costPerRank = 2,
		requiresLevel = 10, desc = "Weapons lose 20% less durability per rank.",
		effect = { stat = "durabilityLoss", perRank = -0.2 } },
	{ id = "pk_battery", name = "Power Discipline", track = "equipment", maxRank = 4, costPerRank = 1,
		requiresLevel = 5, desc = "Lights and NVGs drain 15% slower per rank.",
		effect = { stat = "batteryDrain", perRank = -0.15 } },

	-- ------------------------------------------------------------ hideout
	{ id = "pk_organiser", name = "Organised", track = "hideout", maxRank = 5, costPerRank = 1,
		requiresLevel = 4, desc = "+8 stash slots per rank.",
		effect = { stat = "stashSlots", perRank = 8 } },
	{ id = "pk_fabricator", name = "Fabricator", track = "hideout", maxRank = 3, costPerRank = 2,
		requiresLevel = 14, desc = "Crafting costs 15% fewer materials per rank.",
		effect = { stat = "craftCost", perRank = -0.15 } },
	{ id = "pk_fortified", name = "Fortified", track = "hideout", maxRank = 4, costPerRank = 2,
		requiresLevel = 18, desc = "+10 security rating per rank against crew raids.",
		effect = { stat = "security", perRank = 10 } },

	-- ------------------------------------------------------------ reputation
	{ id = "pk_negotiator", name = "Negotiator", track = "reputation", maxRank = 4, costPerRank = 1,
		requiresLevel = 7, desc = "Vendors pay 5% more per rank.",
		effect = { stat = "sellRatio", perRank = 0.05 } },
	{ id = "pk_diplomat", name = "Diplomat", track = "reputation", maxRank = 3, costPerRank = 2,
		requiresLevel = 15, desc = "+20% reputation from missions per rank.",
		effect = { stat = "repGain", perRank = 0.2 } },
	{ id = "pk_forger", name = "Forged Papers", track = "reputation", maxRank = 2, costPerRank = 3,
		requiresLevel = 22, desc = "Hostile factions take 50% longer to identify you per rank.",
		effect = { stat = "factionDetectDelay", perRank = 0.5 } },

	-- ------------------------------------------------------------ crew
	{ id = "pk_leader", name = "Field Leader", track = "crew", maxRank = 3, costPerRank = 2,
		requiresLevel = 12, desc = "Crewmates within 60 studs gain +5% XP per rank.",
		effect = { stat = "crewXp", perRank = 0.05 } },
	{ id = "pk_logistics", name = "Logistics", track = "crew", maxRank = 3, costPerRank = 2,
		requiresLevel = 20, desc = "Crew extractions take 10% less time per rank.",
		effect = { stat = "crewExtractSpeed", perRank = -0.1 } },
	{ id = "pk_holdfast", name = "Hold Fast", track = "crew", maxRank = 3, costPerRank = 3,
		requiresLevel = 26, desc = "Territory your crew holds pays 15% more per rank.",
		effect = { stat = "territoryIncome", perRank = 0.15 } },

	-- ------------------------------------------------------------ wealth
	{ id = "pk_fence", name = "Good Fence", track = "wealth", maxRank = 4, costPerRank = 1,
		requiresLevel = 9, desc = "Extraction takes 8% less time per rank.",
		effect = { stat = "extractSpeed", perRank = -0.08 } },
	{ id = "pk_insurance", name = "Insured", track = "wealth", maxRank = 3, costPerRank = 2,
		requiresLevel = 17, desc = "Recover an extra 10% of a lost bag's value per rank.",
		effect = { stat = "insurance", perRank = 0.1 } },
	{ id = "pk_mechanic", name = "Mechanic", track = "wealth", maxRank = 4, costPerRank = 1,
		requiresLevel = 11, desc = "Vehicles burn 10% less fuel per rank.",
		effect = { stat = "fuelBurn", perRank = -0.1 } },
	{ id = "pk_quiet_exit", name = "Quiet Exit", track = "wealth", maxRank = 2, costPerRank = 3,
		requiresLevel = 24, desc = "Extractions below $150k no longer alert the server.",
		effect = { stat = "extractAlertThreshold", perRank = 75000 } },
}

Progression.Perks = perks

Progression.PerkById = {} :: { [string]: Perk }
for _, perk in ipairs(perks) do
	Progression.PerkById[perk.id] = perk
end

function Progression.perksForTrack(track: Track): { Perk }
	local out = {}
	for _, perk in ipairs(perks) do
		if perk.track == track then
			table.insert(out, perk)
		end
	end
	return out
end

--- Sums every rank a player owns into a flat stat table. Services read this
--- rather than walking the perk list themselves.
function Progression.computeStats(ranks: { [string]: number }): { [string]: number }
	local stats = {}
	for perkId, rank in pairs(ranks) do
		local perk = Progression.PerkById[perkId]
		if perk and rank > 0 then
			local capped = math.min(rank, perk.maxRank)
			local effect = perk.effect
			stats[effect.stat] = (stats[effect.stat] or 0) + effect.perRank * capped
		end
	end
	return stats
end

--- XP awarded for the things a player actually does.
Progression.XpRewards = {
	lootContainer = 8,
	lootRareItem = 40,
	killNpc = 0, -- comes from the enemy definition
	killPlayer = 150,
	assist = 60,
	revive = 120,
	extractPerTenThousand = 45,
	missionComplete = 0, -- comes from the mission definition
	clueFound = 0, -- comes from the clue definition
	survivedNight = 250,
	survivedBlackout = 900,
	firstExtractionOfDay = 200,
}

return Progression
