--!strict
--[[
	Schema — the shape of a saved profile, plus forward migrations.

	Rules for changing this file:
	  1. Add fields, never rename them in place. Reconcile fills in the new
	     field for every existing player automatically.
	  2. If a field's *meaning* changes, bump CURRENT_VERSION and write a
	     migration step. Migrations run in order, once, on load.
	  3. Never delete a migration. A player who has not logged in for a year
	     still needs every step between their version and this one.
]]

local Types = require(script.Parent.Parent.Types)
local TableKit = require(script.Parent.Parent.Lib.TableKit)
local Config = require(script.Parent.Parent.Config)

local Schema = {}

Schema.CURRENT_VERSION = 3

--- The profile a brand-new player starts with: a squat, a mattress, and
--- enough cash for a flashlight and a packet of batteries.
function Schema.default(userId: number): Types.Profile
	return {
		version = Schema.CURRENT_VERSION,
		userId = userId,

		bank = Config.Game.Economy.StartingCash,
		lifetimeEarned = 0,

		xp = 0,
		perkRanks = {},
		spentPerkPoints = 0,

		hideout = {
			tier = 1,
			decorations = {},
			stash = {},
			placedAt = nil,
			raidedAt = nil,
		},
		loadout = {},

		crewId = nil,
		reputation = {
			scavengers = 0,
			militia = 0,
			corporate = 0,
			military = -150, -- Delta starts hostile to everyone
			anomaly = 0,
		},

		clues = {},
		cosmeticsOwned = {},
		cosmeticsEquipped = {},
		missions = {
			active = {},
			completed = {},
			dailyRoll = {},
			dailyRolledAt = 0,
		},
		vehiclesOwned = {},
		entitlements = {},

		stats = {
			extractions = 0,
			extractedValue = 0,
			bestExtraction = 0,
			deaths = 0,
			playerKills = 0,
			npcKills = 0,
			nightsSurvived = 0,
			blackoutsSurvived = 0,
			blackBoxes = 0,
			cluesFound = 0,
			distanceDriven = 0,
			playTime = 0,
		},

		firstJoin = os.time(),
		lastSeen = os.time(),
	}
end

--- Ordered migration steps. Index N upgrades a version-N profile to N+1.
local migrations: { (any) -> () } = {
	-- 1 -> 2: reputation moved from a flat number to a per-faction table.
	function(profile)
		if typeof(profile.reputation) == "number" then
			local flat = profile.reputation
			profile.reputation = {
				scavengers = flat,
				militia = 0,
				corporate = 0,
				military = -150,
				anomaly = 0,
			}
		end
	end,

	-- 2 -> 3: lifetime stats split out of the top level into `stats`.
	function(profile)
		profile.stats = profile.stats or {}
		local legacy = {
			extractions = "totalExtractions",
			deaths = "totalDeaths",
			playerKills = "totalKills",
		}
		for newKey, oldKey in pairs(legacy) do
			if profile[oldKey] ~= nil then
				profile.stats[newKey] = profile[oldKey]
				profile[oldKey] = nil
			end
		end
	end,
}

--- Brings `profile` up to CURRENT_VERSION and fills in any missing field.
--- Returns the profile and whether anything changed (worth an immediate save).
function Schema.migrate(profile: any, userId: number): (Types.Profile, boolean)
	local template = Schema.default(userId)

	if typeof(profile) ~= "table" then
		return template, true
	end

	local startingVersion = tonumber(profile.version) or 1
	local changed = false

	for version = startingVersion, Schema.CURRENT_VERSION - 1 do
		local step = migrations[version]
		if step then
			local ok, err = pcall(step, profile)
			if not ok then
				warn(`[Schema] migration {version} failed for {userId}: {err}`)
			end
			changed = true
		end
	end

	profile.version = Schema.CURRENT_VERSION
	profile.userId = userId

	local before = TableKit.count(profile)
	TableKit.reconcile(profile, template :: any)
	if TableKit.count(profile) ~= before then
		changed = true
	end

	return profile :: Types.Profile, changed or startingVersion ~= Schema.CURRENT_VERSION
end

--- Strips anything the client has no business knowing (nothing today, but the
--- hook exists so an anti-cheat-sensitive field can be added without hunting
--- down every send site later).
function Schema.forClient(profile: Types.Profile): any
	local copy = TableKit.deepCopy(profile) :: any
	copy.userId = nil
	return copy
end

--- A compact summary for leaderboards and crew rosters.
function Schema.summary(profile: Types.Profile, displayName: string): any
	local Progression = Config.Progression
	local level = Progression.resolve(profile.xp)
	return {
		userId = profile.userId,
		name = displayName,
		level = level,
		bank = profile.bank,
		hideoutTier = profile.hideout.tier,
		extractions = profile.stats.extractions,
		bestExtraction = profile.stats.bestExtraction,
		blackBoxes = profile.stats.blackBoxes,
		crewId = profile.crewId,
	}
end

return Schema
