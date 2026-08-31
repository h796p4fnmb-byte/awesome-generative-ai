--!strict
--[[
	Enemies — NPC archetypes.

	NPCs exist to make the city feel occupied and to make districts feel
	different: the Suburbs have desperate scavengers, Delta has soldiers who
	shoot first. Their detection stats read the same Presence value that the
	Stalker uses, so staying dark and quiet works on everything in the city.
]]

export type Enemy = {
	id: string,
	name: string,
	faction: string,
	desc: string,

	health: number,
	armor: number, -- fraction of damage ignored
	damage: number,
	fireRate: number, -- shots per second
	accuracy: number, -- 0..1, chance a shot lands at ideal range
	range: number,
	walkSpeed: number,
	chaseSpeed: number,

	--- Detection. `sight` is line-of-sight range in daylight; `hearing` is the
	--- Presence score at which they investigate regardless of line of sight.
	sight: number,
	sightNight: number,
	hearing: number,
	investigateTime: number,
	loseInterest: number,

	lootTable: string,
	xp: number,
	cash: NumberRange,
	phases: { string }, -- which cycle phases they spawn in
	districts: { string },
	spawnWeight: number,
	color: Color3,
}

local enemies: { Enemy } = {
	{
		id = "npc_scav_scout",
		name = "Scavenger",
		faction = "scavengers",
		desc = "Half-starved and armed with whatever was in the garage.",
		health = 70, armor = 0, damage = 9, fireRate = 1.2, accuracy = 0.35, range = 60,
		walkSpeed = 10, chaseSpeed = 17,
		sight = 90, sightNight = 35, hearing = 45, investigateTime = 6, loseInterest = 12,
		lootTable = "npc_scavenger", xp = 25, cash = NumberRange.new(80, 320),
		phases = { "day", "dusk", "night", "blackout" },
		districts = { "suburbs", "industrial", "underground" },
		spawnWeight = 40, color = Color3.fromRGB(120, 100, 70),
	},
	{
		id = "npc_scav_brute",
		name = "Scrapline Enforcer",
		faction = "scavengers",
		desc = "Carries a pipe and no interest in a conversation.",
		health = 140, armor = 0.05, damage = 26, fireRate = 0.8, accuracy = 0.6, range = 8,
		walkSpeed = 12, chaseSpeed = 21,
		sight = 80, sightNight = 40, hearing = 55, investigateTime = 5, loseInterest = 18,
		lootTable = "npc_scavenger", xp = 55, cash = NumberRange.new(200, 700),
		phases = { "night", "blackout" },
		districts = { "suburbs", "underground", "industrial" },
		spawnWeight = 16, color = Color3.fromRGB(96, 80, 56),
	},
	{
		id = "npc_militia_rifle",
		name = "Militia Rifleman",
		faction = "militia",
		desc = "Kestrel crew. Organised, dug in, and charging tolls.",
		health = 110, armor = 0.1, damage = 16, fireRate = 2.6, accuracy = 0.55, range = 160,
		walkSpeed = 11, chaseSpeed = 19,
		sight = 130, sightNight = 55, hearing = 60, investigateTime = 5, loseInterest = 20,
		lootTable = "npc_militia", xp = 70, cash = NumberRange.new(350, 1100),
		phases = { "day", "dusk", "night", "blackout" },
		districts = { "industrial", "downtown" },
		spawnWeight = 34, color = Color3.fromRGB(140, 76, 54),
	},
	{
		id = "npc_militia_shotgun",
		name = "Militia Breacher",
		faction = "militia",
		desc = "Clears warehouses one doorway at a time.",
		health = 150, armor = 0.15, damage = 42, fireRate = 0.9, accuracy = 0.5, range = 40,
		walkSpeed = 11, chaseSpeed = 20,
		sight = 100, sightNight = 45, hearing = 65, investigateTime = 4, loseInterest = 22,
		lootTable = "npc_militia", xp = 95, cash = NumberRange.new(500, 1500),
		phases = { "night", "blackout" },
		districts = { "industrial" },
		spawnWeight = 14, color = Color3.fromRGB(120, 60, 48),
	},
	{
		id = "npc_corp_security",
		name = "Vance Security",
		faction = "corporate",
		desc = "Still guarding a lobby for a company that no longer exists.",
		health = 130, armor = 0.2, damage = 18, fireRate = 2.8, accuracy = 0.62, range = 180,
		walkSpeed = 11, chaseSpeed = 19,
		sight = 150, sightNight = 90, hearing = 55, investigateTime = 4, loseInterest = 25,
		lootTable = "npc_militia", xp = 110, cash = NumberRange.new(600, 2000),
		phases = { "day", "dusk", "night", "blackout" },
		districts = { "downtown" },
		spawnWeight = 30, color = Color3.fromRGB(70, 110, 170),
	},
	{
		id = "npc_corp_drone",
		name = "Security Drone",
		faction = "corporate",
		desc = "Runs on building power. During a blackout it is scrap; before that "
			.. "it is a floodlight with a gun.",
		health = 80, armor = 0.1, damage = 12, fireRate = 4.0, accuracy = 0.7, range = 130,
		walkSpeed = 16, chaseSpeed = 24,
		sight = 190, sightNight = 190, hearing = 70, investigateTime = 2, loseInterest = 30,
		lootTable = "npc_militia", xp = 85, cash = NumberRange.new(0, 0),
		phases = { "day", "dusk", "night" }, -- dies with the grid in a blackout
		districts = { "downtown", "military" },
		spawnWeight = 12, color = Color3.fromRGB(90, 150, 190),
	},
	{
		id = "npc_delta_soldier",
		name = "Delta Soldier",
		faction = "military",
		desc = "Holding the cordon. Their orders never got updated.",
		health = 180, armor = 0.3, damage = 22, fireRate = 3.0, accuracy = 0.7, range = 240,
		walkSpeed = 12, chaseSpeed = 20,
		sight = 200, sightNight = 160, hearing = 70, investigateTime = 3, loseInterest = 35,
		lootTable = "npc_military", xp = 160, cash = NumberRange.new(900, 2800),
		phases = { "day", "dusk", "night", "blackout" },
		districts = { "military" },
		spawnWeight = 40, color = Color3.fromRGB(96, 110, 78),
	},
	{
		id = "npc_delta_heavy",
		name = "Delta Heavy",
		faction = "military",
		desc = "Plate carrier, belt-fed, and no reason to move.",
		health = 320, armor = 0.45, damage = 26, fireRate = 6.0, accuracy = 0.55, range = 200,
		walkSpeed = 8, chaseSpeed = 13,
		sight = 180, sightNight = 150, hearing = 60, investigateTime = 3, loseInterest = 40,
		lootTable = "npc_military", xp = 300, cash = NumberRange.new(2000, 6000),
		phases = { "blackout" },
		districts = { "military", "downtown" },
		spawnWeight = 10, color = Color3.fromRGB(78, 90, 62),
	},
	{
		id = "npc_facility_husk",
		name = "Husk",
		faction = "anomaly",
		desc = "It was staff, once. The badge is still clipped to what is left.",
		health = 160, armor = 0.05, damage = 34, fireRate = 1.0, accuracy = 0.8, range = 9,
		walkSpeed = 9, chaseSpeed = 25,
		sight = 60, sightNight = 120, hearing = 90, investigateTime = 2, loseInterest = 45,
		lootTable = "npc_scavenger", xp = 220, cash = NumberRange.new(0, 400),
		phases = { "night", "blackout" },
		districts = { "underground" },
		spawnWeight = 26, color = Color3.fromRGB(110, 60, 74),
	},
}

local Enemies = {}
Enemies.List = enemies

Enemies.ById = {} :: { [string]: Enemy }
for _, enemy in ipairs(enemies) do
	Enemies.ById[enemy.id] = enemy
end

function Enemies.get(id: string): Enemy?
	return Enemies.ById[id]
end

--- Weighted spawn table for a district in a given cycle phase.
function Enemies.spawnTable(districtId: string, phase: string): { { weight: number, value: string } }
	local out = {}
	for _, enemy in ipairs(enemies) do
		if table.find(enemy.districts, districtId) and table.find(enemy.phases, phase) then
			table.insert(out, { weight = enemy.spawnWeight, value = enemy.id })
		end
	end
	return out
end

--- The Stalker is not in the table above: it is a single, scripted entity with
--- its own service, and it never spawns as part of a district budget.
Enemies.Stalker = {
	id = "stalker",
	name = "\u{2014}\u{2014}\u{2014}", -- the game never names it
	faction = "anomaly",
	health = 2400,
	armor = 0.6,
	damage = 55,
	xp = 1200,
	--- It cannot be killed for good; it leaves and comes back tomorrow.
	retreatAtHealthFraction = 0.15,
	retreatDuration = 240,
}

return Enemies
