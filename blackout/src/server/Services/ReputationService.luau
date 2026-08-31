--!strict
--[[
	ReputationService — how each faction feels about you, and what that costs.

	Reputation is deliberately zero-sum: helping the Scrapline annoys Vance
	Security, and arming the Kestrel Militia makes Checkpoint Delta shoot on
	sight. A player cannot be everyone's friend, which is what makes choosing
	a side mean something and gives the city its politics.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Signal = require(Blackout.Lib.Signal)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("ReputationService")

local Factions = Config.Factions
local ReputationConfig = Config.Game.Reputation

local ReputationService = {
	Name = "ReputationService",
	Priority = 85,
}

ReputationService.StandingChanged = Signal.new()

-- ---------------------------------------------------------------------------

function ReputationService:Get(player: Player, factionId: string): number
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return 0
	end
	return profile.reputation[factionId] or 0
end

function ReputationService:Standing(player: Player, factionId: string): string
	return Factions.standingFor(factionId, ReputationService:Get(player, factionId))
end

function ReputationService:IsHostile(player: Player, factionId: string): boolean
	return Factions.isHostile(factionId, ReputationService:Get(player, factionId))
end

--- Applies a reputation change, including the ripple onto rival factions.
--- Perks that boost reputation gain are applied here, once.
function ReputationService:Adjust(player: Player, factionId: string, delta: number)
	local data = Registry.get("DataService")
	local playerService = Registry.get("PlayerService")
	local profile = data:Get(player)
	if not profile then
		return
	end

	if delta > 0 then
		local state = playerService:GetState(player)
		if state then
			delta *= 1 + (state.perkStats.repGain or 0)
		end
	end

	local before: { [string]: string } = {}
	for _, faction in ipairs(Factions.List) do
		before[faction.id] = Factions.standingFor(faction.id, profile.reputation[faction.id] or 0)
	end

	local changes = Factions.rippleFor(factionId, delta)

	data:Update(player, function(saved)
		for id, amount in pairs(changes) do
			local current = saved.reputation[id] or 0
			saved.reputation[id] = math.clamp(
				current + amount,
				ReputationConfig.Min,
				ReputationConfig.Max
			)
		end
	end)

	-- Tell the player only about bands they actually crossed; a stream of
	-- "+3 reputation" toasts is noise.
	for id in pairs(changes) do
		local faction = Factions.ById[id]
		if not faction then
			continue
		end
		local after = Factions.standingFor(id, profile.reputation[id] or 0)
		if after ~= before[id] then
			local improved = table.find(Factions.StandingOrder, after) or 0
			local was = table.find(Factions.StandingOrder, before[id]) or 0
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = improved > was and "good" or "warn",
				title = faction.name,
				body = `You are now {after} to them.`,
			})
			ReputationService.StandingChanged:Fire(player, id, after)
			log:debug(`{player.Name} is now {after} with {id}`)
		end
	end

	data:MarkDirty(player)
end

--- Everything the vendor and mission screens need to render standings.
function ReputationService:Snapshot(player: Player): { any }
	local out = {}
	for _, faction in ipairs(Factions.List) do
		if faction.id == "anomaly" then
			continue
		end
		local value = ReputationService:Get(player, faction.id)
		table.insert(out, {
			id = faction.id,
			name = faction.name,
			desc = faction.desc,
			value = value,
			standing = Factions.standingFor(faction.id, value),
			hostile = Factions.isHostile(faction.id, value),
			color = { faction.color.R * 255, faction.color.G * 255, faction.color.B * 255 },
			vendor = faction.vendorName,
		})
	end
	return out
end

function ReputationService:Init() end

function ReputationService:Start()
	local cycle = Registry.get("CycleService")
	local data = Registry.get("DataService")

	-- Neglect decays standing back towards neutral each day, so reputation is
	-- something you keep up rather than something you bank once.
	cycle.DayStarted:Connect(function()
		for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
			data:Update(player, function(profile)
				for id, value in pairs(profile.reputation) do
					if value > 0 then
						profile.reputation[id] = math.max(0, value + ReputationConfig.DecayPerDay)
					elseif value < 0 then
						profile.reputation[id] = math.min(0, value - ReputationConfig.DecayPerDay)
					end
				end
			end)
		end
	end)

	log:info("faction standings online")
end

return ReputationService
