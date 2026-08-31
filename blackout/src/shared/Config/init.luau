--!strict
--[[
	Config — one require for all balance data.

	    local Config = require(ReplicatedStorage.Blackout.Config)
	    Config.Game.Cycle.NightDuration
	    Config.Items.get("vl_prototype_chip")

	Everything here is deep-frozen after load, so a gameplay bug can crash but
	can never silently corrupt balance data for the rest of the server's life.
]]

local TableKit = require(script.Parent.Lib.TableKit)

local Config = {
	Game = require(script.Game),
	Districts = require(script.Districts),
	Items = require(script.Items),
	Weapons = require(script.Weapons),
	LootTables = require(script.LootTables),
	Vehicles = require(script.Vehicles),
	Hideout = require(script.Hideout),
	Enemies = require(script.Enemies),
	Factions = require(script.Factions),
	Missions = require(script.Missions),
	Clues = require(script.Clues),
	Progression = require(script.Progression),
	Products = require(script.Products),
}

--- Sanity checks that turn a typo in a config file into a clear error at
--- startup instead of a nil index during a firefight.
local function validate()
	local Items = Config.Items
	local problems = {}

	for _, weapon in ipairs(Config.Weapons.List) do
		if not Items.ById[weapon.id] then
			table.insert(problems, `Weapons: "{weapon.id}" has no matching item`)
		end
		if weapon.ammo and not Items.ById[weapon.ammo] then
			table.insert(problems, `Weapons: "{weapon.id}" uses unknown ammo "{weapon.ammo}"`)
		end
	end

	for _, lootTable in ipairs(Config.LootTables.List) do
		for _, entry in ipairs(lootTable.entries) do
			if not Items.ById[entry.id] then
				table.insert(problems, `LootTables: "{lootTable.id}" references unknown item "{entry.id}"`)
			end
		end
	end

	for districtId, mix in pairs(Config.LootTables.DistrictMix) do
		if not Config.Districts.ById[districtId] then
			table.insert(problems, `LootTables.DistrictMix: unknown district "{districtId}"`)
		end
		for _, option in ipairs(mix) do
			if not Config.LootTables.ById[option.value] then
				table.insert(problems, `LootTables.DistrictMix: unknown table "{option.value}"`)
			end
		end
	end

	for _, enemy in ipairs(Config.Enemies.List) do
		if not Config.Factions.ById[enemy.faction] then
			table.insert(problems, `Enemies: "{enemy.id}" has unknown faction "{enemy.faction}"`)
		end
		if not Config.LootTables.ById[enemy.lootTable] then
			table.insert(problems, `Enemies: "{enemy.id}" has unknown loot table "{enemy.lootTable}"`)
		end
		for _, districtId in ipairs(enemy.districts) do
			if not Config.Districts.ById[districtId] then
				table.insert(problems, `Enemies: "{enemy.id}" spawns in unknown district "{districtId}"`)
			end
		end
	end

	for _, mission in ipairs(Config.Missions.List) do
		if not Config.Factions.ById[mission.faction] then
			table.insert(problems, `Missions: "{mission.id}" has unknown faction "{mission.faction}"`)
		end
		for _, reward in ipairs(mission.rewardItems) do
			if not Items.ById[reward.id] then
				table.insert(problems, `Missions: "{mission.id}" rewards unknown item "{reward.id}"`)
			end
		end
	end

	for _, district in ipairs(Config.Districts.List) do
		if district.requiresKeycard and not Items.ById[district.requiresKeycard] then
			table.insert(problems, `Districts: "{district.id}" requires unknown keycard`)
		end
	end

	if #problems > 0 then
		error("[Config] validation failed:\n  " .. table.concat(problems, "\n  "))
	end
end

validate()

TableKit.deepFreeze(Config)

return Config
