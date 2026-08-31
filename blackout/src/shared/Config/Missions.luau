--!strict
--[[
	Missions — the jobs board.

	Missions exist to give a player a reason to go somewhere they would
	otherwise avoid. Every template names a district and an objective, and the
	reward is scaled by how dangerous that district is, so "go into Downtown at
	night" always pays more than "search three houses in the Suburbs".

	Daily missions rotate on a real-world 24h timer; contract missions are
	offered by factions and cost reputation to abandon.
]]

export type Objective =
	{ kind: "collect", itemId: string, count: number }
	| { kind: "kill", enemyId: string?, faction: string?, count: number }
	| { kind: "extract", value: number }
	| { kind: "extractItem", itemId: string, count: number }
	| { kind: "loot", containers: number }
	| { kind: "reach", districtId: string }
	| { kind: "survive", phase: string, count: number }

export type Mission = {
	id: string,
	name: string,
	brief: string,
	faction: string,
	district: string?, -- nil = anywhere
	kind: "daily" | "contract" | "story",
	tier: number, -- 1..5, gates by player level
	objectives: { Objective },
	rewardCash: number,
	rewardXp: number,
	rewardRep: number,
	rewardItems: { { id: string, count: number } },
	timeLimit: number?, -- seconds, nil for open-ended
	repeatable: boolean,
}

local missions: { Mission } = {
	-- --------------------------------------------------------------- tier 1
	{
		id = "ms_first_haul",
		name = "First Haul",
		brief = "Marisol will trade with anyone who proves they can come back alive. "
			.. "Search four containers and extract with anything at all.",
		faction = "scavengers", district = "suburbs", kind = "story", tier = 1,
		objectives = { { kind = "loot", containers = 4 }, { kind = "extract", value = 1 } },
		rewardCash = 1500, rewardXp = 120, rewardRep = 40,
		rewardItems = { { id = "lt_flashlight", count = 1 }, { id = "pw_battery", count = 4 } },
		timeLimit = nil, repeatable = false,
	},
	{
		id = "ms_keep_lights",
		name = "Keep The Lights On",
		brief = "Batteries are the only currency that matters after dark. Bring back "
			.. "eight of them and the Scrapline will remember it.",
		faction = "scavengers", district = nil, kind = "daily", tier = 1,
		objectives = { { kind = "extractItem", itemId = "pw_battery", count = 8 } },
		rewardCash = 2500, rewardXp = 180, rewardRep = 55,
		rewardItems = { { id = "md_medkit", count = 1 } },
		timeLimit = nil, repeatable = true,
	},
	{
		id = "ms_clear_block",
		name = "Clear The Block",
		brief = "A scavenger crew has been robbing people two streets from the market. "
			.. "Make it stop.",
		faction = "scavengers", district = "suburbs", kind = "daily", tier = 1,
		objectives = { { kind = "kill", enemyId = nil, faction = "scavengers", count = 6 } },
		rewardCash = 3200, rewardXp = 240, rewardRep = -30,
		rewardItems = { { id = "am_pistol", count = 40 } },
		timeLimit = nil, repeatable = true,
	},

	-- --------------------------------------------------------------- tier 2
	{
		id = "ms_scrap_run",
		name = "Scrap Run",
		brief = "Kestrel needs copper and circuit boards. The warehouses are full of "
			.. "both, and of people who also want them.",
		faction = "militia", district = "industrial", kind = "daily", tier = 2,
		objectives = {
			{ kind = "extractItem", itemId = "mt_wire", count = 15 },
			{ kind = "extractItem", itemId = "mt_circuit", count = 6 },
		},
		rewardCash = 7500, rewardXp = 420, rewardRep = 70,
		rewardItems = { { id = "tl_repairkit", count = 2 } },
		timeLimit = nil, repeatable = true,
	},
	{
		id = "ms_night_shift",
		name = "Night Shift",
		brief = "Anything looted after dark is worth more. Prove you can work a full "
			.. "night in Industrial and come home.",
		faction = "militia", district = "industrial", kind = "contract", tier = 2,
		objectives = { { kind = "survive", phase = "night", count = 1 }, { kind = "extract", value = 25000 } },
		rewardCash = 12000, rewardXp = 600, rewardRep = 90,
		rewardItems = { { id = "lt_tactical", count = 1 } },
		timeLimit = nil, repeatable = true,
	},

	-- --------------------------------------------------------------- tier 3
	{
		id = "ms_paper_trail",
		name = "Paper Trail",
		brief = "Vance Corp shredded everything on the way out. They missed some. "
			.. "Bring back three documents from the Core.",
		faction = "corporate", district = "downtown", kind = "contract", tier = 3,
		objectives = { { kind = "extractItem", itemId = "in_document", count = 3 } },
		rewardCash = 18000, rewardXp = 780, rewardRep = 110,
		rewardItems = { { id = "keycard_corporate", count = 1 } },
		timeLimit = nil, repeatable = true,
	},
	{
		id = "ms_high_rise",
		name = "High Rise",
		brief = "Somebody has to go up Vance Tower. Extract 100k of value out of "
			.. "Downtown in one run.",
		faction = "corporate", district = "downtown", kind = "daily", tier = 3,
		objectives = { { kind = "extract", value = 100000 } },
		rewardCash = 26000, rewardXp = 1000, rewardRep = 120,
		rewardItems = { { id = "ar_vest_light", count = 1 } },
		timeLimit = nil, repeatable = true,
	},

	-- --------------------------------------------------------------- tier 4
	{
		id = "ms_cordon",
		name = "The Cordon",
		brief = "Delta will not open the gate for anyone without a keycard. Find one, "
			.. "get inside, and get back out.",
		faction = "military", district = "military", kind = "story", tier = 4,
		objectives = {
			{ kind = "collect", itemId = "keycard_military", count = 1 },
			{ kind = "reach", districtId = "military" },
			{ kind = "extract", value = 50000 },
		},
		rewardCash = 45000, rewardXp = 1600, rewardRep = 150,
		rewardItems = { { id = "wp_ar", count = 1 }, { id = "am_rifle", count = 120 } },
		timeLimit = nil, repeatable = false,
	},
	{
		id = "ms_quartermaster",
		name = "Quartermaster's Problem",
		brief = "Delta is short on medical supplies and too proud to say so. Six "
			.. "medkits, no questions.",
		faction = "military", district = nil, kind = "daily", tier = 4,
		objectives = { { kind = "extractItem", itemId = "md_medkit", count = 6 } },
		rewardCash = 38000, rewardXp = 1200, rewardRep = 140,
		rewardItems = { { id = "ar_helmet", count = 1 } },
		timeLimit = nil, repeatable = true,
	},

	-- --------------------------------------------------------------- tier 5
	{
		id = "ms_sublevel",
		name = "Sublevel 3",
		brief = "There is a door under the city that is not on any plan. Somebody has "
			.. "to be first through it.",
		faction = "scavengers", district = "underground", kind = "story", tier = 5,
		objectives = {
			{ kind = "collect", itemId = "keycard_facility", count = 1 },
			{ kind = "reach", districtId = "underground" },
			{ kind = "extractItem", itemId = "in_drive", count = 1 },
		},
		rewardCash = 120000, rewardXp = 4000, rewardRep = 200,
		rewardItems = { { id = "lt_nvg", count = 1 } },
		timeLimit = nil, repeatable = false,
	},
	{
		id = "ms_blackbox",
		name = "Recovery",
		brief = "When the city goes fully dark, something starts transmitting. Whoever "
			.. "brings it home names their price.",
		faction = "corporate", district = nil, kind = "story", tier = 5,
		objectives = { { kind = "extractItem", itemId = "vl_black_box", count = 1 } },
		rewardCash = 500000, rewardXp = 12000, rewardRep = 300,
		rewardItems = { { id = "wp_prototype", count = 1 } },
		timeLimit = nil, repeatable = false,
	},
}

local Missions = {}
Missions.List = missions

Missions.ById = {} :: { [string]: Mission }
for _, mission in ipairs(missions) do
	Missions.ById[mission.id] = mission
end

Missions.MaxActive = 3
Missions.DailyCount = 3
Missions.DailyResetSeconds = 86400

function Missions.get(id: string): Mission?
	return Missions.ById[id]
end

--- Missions a player of `level` can be offered from `factionId`.
function Missions.availableFor(level: number, factionId: string?): { Mission }
	local maxTier = math.clamp(1 + level // 8, 1, 5)
	local out = {}
	for _, mission in ipairs(missions) do
		if mission.tier <= maxTier and (factionId == nil or mission.faction == factionId) then
			table.insert(out, mission)
		end
	end
	return out
end

--- Human-readable objective text for the mission log.
function Missions.describeObjective(objective: Objective): string
	if objective.kind == "collect" then
		return `Find {objective.count}x {objective.itemId}`
	elseif objective.kind == "kill" then
		return `Eliminate {objective.count} {objective.enemyId or objective.faction or "hostiles"}`
	elseif objective.kind == "extract" then
		return `Extract ${objective.value} of value`
	elseif objective.kind == "extractItem" then
		return `Extract {objective.count}x {objective.itemId}`
	elseif objective.kind == "loot" then
		return `Search {objective.containers} containers`
	elseif objective.kind == "reach" then
		return `Reach {objective.districtId}`
	elseif objective.kind == "survive" then
		return `Survive {objective.count}x {objective.phase}`
	end
	return "Unknown objective"
end

return Missions
