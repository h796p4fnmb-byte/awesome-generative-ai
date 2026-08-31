--!strict
--[[
	Factions — who is out there, and how they feel about you.

	Reputation is a per-faction number from -1000 to 1000. It decides whether a
	patrol shoots on sight, whether a vendor will trade, and which missions are
	offered. Helping one faction usually costs you standing with another, so
	the city forces you to pick a side eventually.
]]

export type Standing = "hunted" | "hostile" | "wary" | "neutral" | "friendly" | "trusted"

export type Faction = {
	id: string,
	name: string,
	desc: string,
	color: Color3,
	homeDistricts: { string },
	hasVendor: boolean,
	vendorName: string?,
	--- Reputation gained here costs you this fraction with each listed faction.
	rivals: { [string]: number },
	--- Reputation needed for each standing band.
	thresholds: { hunted: number, hostile: number, wary: number, neutral: number, friendly: number, trusted: number },
	--- Standing at or below this shoots on sight.
	attackAtOrBelow: Standing,
}

local factions: { Faction } = {
	{
		id = "scavengers",
		name = "The Scrapline",
		desc = "People who lived here before the lights went out and never left. They "
			.. "trade in what the city drops and remember everyone who cheats them.",
		color = Color3.fromRGB(198, 148, 72),
		homeDistricts = { "suburbs", "underground" },
		hasVendor = true,
		vendorName = "Marisol at the Grocery",
		rivals = { corporate = 0.5, military = 0.3 },
		thresholds = { hunted = -600, hostile = -250, wary = -60, neutral = 0, friendly = 250, trusted = 600 },
		attackAtOrBelow = "hostile",
	},
	{
		id = "militia",
		name = "Kestrel Militia",
		desc = "Warehouse crews who armed themselves in week one and now charge for "
			.. "passage through the Industrial District.",
		color = Color3.fromRGB(160, 84, 60),
		homeDistricts = { "industrial", "downtown" },
		hasVendor = true,
		vendorName = "Dock 7 Quartermaster",
		rivals = { military = 0.6, corporate = 0.4 },
		thresholds = { hunted = -600, hostile = -200, wary = -50, neutral = 0, friendly = 250, trusted = 600 },
		attackAtOrBelow = "wary",
	},
	{
		id = "corporate",
		name = "Vance Security",
		desc = "Private contractors still guarding assets for a company that stopped "
			.. "answering its phones. Nobody has told them to stand down.",
		color = Color3.fromRGB(84, 132, 200),
		homeDistricts = { "downtown" },
		hasVendor = true,
		vendorName = "Automated Requisition Terminal",
		rivals = { scavengers = 0.6, militia = 0.5 },
		thresholds = { hunted = -500, hostile = -150, wary = -40, neutral = 0, friendly = 300, trusted = 700 },
		attackAtOrBelow = "wary",
	},
	{
		id = "military",
		name = "Checkpoint Delta",
		desc = "The cordon that was supposed to be temporary. They hold the eastern "
			.. "district and shoot anything that approaches without a keycard.",
		color = Color3.fromRGB(110, 130, 90),
		homeDistricts = { "military" },
		hasVendor = true,
		vendorName = "Supply Sergeant Okoye",
		rivals = { militia = 0.7, scavengers = 0.3 },
		thresholds = { hunted = -400, hostile = -100, wary = -20, neutral = 0, friendly = 350, trusted = 750 },
		attackAtOrBelow = "neutral", -- you are hostile to Delta until proven otherwise
	},
	{
		id = "anomaly",
		name = "Unclassified",
		desc = "Whatever came out of Sublevel 3. It does not trade, it does not "
			.. "negotiate, and reputation means nothing to it.",
		color = Color3.fromRGB(150, 40, 60),
		homeDistricts = { "underground" },
		hasVendor = false,
		vendorName = nil,
		rivals = {},
		thresholds = { hunted = 0, hostile = 0, wary = 0, neutral = 0, friendly = 0, trusted = 0 },
		attackAtOrBelow = "trusted", -- always hostile
	},
}

local Factions = {}
Factions.List = factions

Factions.ById = {} :: { [string]: Faction }
for _, faction in ipairs(factions) do
	Factions.ById[faction.id] = faction
end

local STANDING_ORDER: { Standing } = { "hunted", "hostile", "wary", "neutral", "friendly", "trusted" }
Factions.StandingOrder = STANDING_ORDER

--- Converts a raw reputation number into a standing band.
function Factions.standingFor(factionId: string, reputation: number): Standing
	local faction = Factions.ById[factionId]
	if not faction then
		return "neutral"
	end
	local result: Standing = "hunted"
	for _, standing in ipairs(STANDING_ORDER) do
		if reputation >= faction.thresholds[standing] then
			result = standing
		end
	end
	return result
end

--- True if this faction's patrols open fire on sight at that reputation.
function Factions.isHostile(factionId: string, reputation: number): boolean
	local faction = Factions.ById[factionId]
	if not faction then
		return false
	end
	local standing = Factions.standingFor(factionId, reputation)
	local standingIndex = table.find(STANDING_ORDER, standing) or 1
	local threshold = table.find(STANDING_ORDER, faction.attackAtOrBelow) or 1
	return standingIndex <= threshold
end

--- Applying `delta` to `factionId` also moves its rivals the other way.
--- Returns the full set of changes so callers can display all of them.
function Factions.rippleFor(factionId: string, delta: number): { [string]: number }
	local changes = { [factionId] = delta }
	local faction = Factions.ById[factionId]
	if faction and delta > 0 then
		for rivalId, ratio in pairs(faction.rivals) do
			changes[rivalId] = -delta * ratio
		end
	end
	return changes
end

return Factions
