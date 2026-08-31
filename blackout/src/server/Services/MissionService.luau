--!strict
--[[
	MissionService — the jobs board.

	Missions exist for one reason: to give a player a concrete reason to go
	somewhere they would otherwise avoid. "Extract six medkits" sends you into
	buildings you would have walked past; "survive a night in Industrial" makes
	you stay out past the siren on purpose.

	Progress is driven entirely by listening to other services' signals, so no
	gameplay system has to know missions exist.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Rng = require(Blackout.Lib.Rng)
local Types = require(Blackout.Types)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("MissionService")

local Missions = Config.Missions
local Progression = Config.Progression

local MissionService = {
	Name = "MissionService",
	Priority = 75,
}

local rng = Rng.new()

-- ---------------------------------------------------------------------------

local function syncMissions(player: Player)
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return
	end

	local active = {}
	for _, progress in ipairs(profile.missions.active) do
		local definition = Missions.get(progress.id)
		if not definition then
			continue
		end
		local objectives = {}
		for index, objective in ipairs(definition.objectives) do
			table.insert(objectives, {
				text = Missions.describeObjective(objective),
				current = progress.counters[index] or 0,
				target = (objective :: any).count or (objective :: any).containers or (objective :: any).value or 1,
			})
		end
		table.insert(active, {
			id = definition.id,
			name = definition.name,
			brief = definition.brief,
			faction = definition.faction,
			district = definition.district,
			rewardCash = definition.rewardCash,
			rewardXp = definition.rewardXp,
			objectives = objectives,
			complete = progress.complete,
		})
	end

	local offers = {}
	for _, missionId in ipairs(profile.missions.dailyRoll) do
		local definition = Missions.get(missionId)
		if definition and not profile.missions.completed[missionId] then
			table.insert(offers, {
				id = definition.id,
				name = definition.name,
				brief = definition.brief,
				faction = definition.faction,
				district = definition.district,
				tier = definition.tier,
				rewardCash = definition.rewardCash,
				rewardXp = definition.rewardXp,
				rewardRep = definition.rewardRep,
			})
		end
	end

	Net.fire(player, Remotes.ToClient.MISSION_SYNC, { active = active, offers = offers })
end

--- Rolls today's offers. Story missions the player has not done yet are always
--- included, so the main thread is never buried under dailies.
local function rollDailies(player: Player)
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return
	end

	local now = os.time()
	if now - profile.missions.dailyRolledAt < Missions.DailyResetSeconds and #profile.missions.dailyRoll > 0 then
		return
	end

	local level = Progression.resolve(profile.xp)
	local available = Missions.availableFor(level, nil)

	local story = {}
	local dailies = {}
	for _, mission in ipairs(available) do
		if profile.missions.completed[mission.id] and not mission.repeatable then
			continue
		end
		if mission.kind == "story" then
			table.insert(story, mission.id)
		else
			table.insert(dailies, mission.id)
		end
	end

	rng:shuffle(dailies)
	local roll = {}
	for _, id in ipairs(story) do
		table.insert(roll, id)
	end
	for index = 1, math.min(Missions.DailyCount, #dailies) do
		table.insert(roll, dailies[index])
	end

	data:Update(player, function(saved)
		saved.missions.dailyRoll = roll
		saved.missions.dailyRolledAt = now
	end)
end

-- ---------------------------------------------------------------------------

function MissionService:Accept(player: Player, missionId: string): boolean
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	local definition = Missions.get(missionId)
	if not profile or not definition then
		return false
	end

	if #profile.missions.active >= Missions.MaxActive then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn", title = "Too many jobs", body = `You can carry {Missions.MaxActive} at a time.`,
		})
		return false
	end
	for _, progress in ipairs(profile.missions.active) do
		if progress.id == missionId then
			return false
		end
	end
	if profile.missions.completed[missionId] and not definition.repeatable then
		return false
	end

	local counters = {}
	for _ = 1, #definition.objectives do
		table.insert(counters, 0)
	end

	data:Update(player, function(saved)
		table.insert(saved.missions.active, {
			id = missionId,
			acceptedAt = os.time(),
			counters = counters,
			complete = false,
		})
	end)

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "info", title = `Accepted: {definition.name}`, body = definition.brief,
	})
	syncMissions(player)
	return true
end

function MissionService:Abandon(player: Player, missionId: string): boolean
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return false
	end
	local removed = false
	data:Update(player, function(saved)
		for index = #saved.missions.active, 1, -1 do
			if saved.missions.active[index].id == missionId then
				table.remove(saved.missions.active, index)
				removed = true
			end
		end
	end)
	if removed then
		syncMissions(player)
	end
	return removed
end

local function turnIn(player: Player, missionId: string)
	local data = Registry.get("DataService")
	local inventory = Registry.get("InventoryService")
	local reputation = Registry.get("ReputationService")
	local definition = Missions.get(missionId)
	local profile = data:Get(player)
	if not definition or not profile then
		return
	end

	data:Update(player, function(saved)
		for index = #saved.missions.active, 1, -1 do
			if saved.missions.active[index].id == missionId then
				table.remove(saved.missions.active, index)
			end
		end
		saved.missions.completed[missionId] = os.time()
		saved.bank += definition.rewardCash
		saved.lifetimeEarned += definition.rewardCash
		saved.xp += definition.rewardXp
	end)

	for _, reward in ipairs(definition.rewardItems) do
		inventory:AddToBag(player, reward.id, reward.count)
	end
	if definition.rewardRep ~= 0 then
		reputation:Adjust(player, definition.faction, definition.rewardRep)
	end

	data:Flush(player)
	data:Sync(player)

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "good",
		title = `Complete: {definition.name}`,
		body = `{Format.money(definition.rewardCash)} \u{00B7} +{definition.rewardXp} XP`,
	})
	log:info(`{player.Name} completed {missionId}`)
	syncMissions(player)
end

--- Advances every active mission whose objective `index` matches, and turns
--- the mission in automatically once every counter is satisfied.
local function advance(player: Player, matcher: (any) -> number)
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile or #profile.missions.active == 0 then
		return
	end

	local completed: { string } = {}

	data:Update(player, function(saved)
		for _, progress in ipairs(saved.missions.active) do
			local definition = Missions.get(progress.id)
			if not definition or progress.complete then
				continue
			end
			local allDone = true
			for index, objective in ipairs(definition.objectives) do
				local amount = matcher(objective)
				if amount > 0 then
					progress.counters[index] = (progress.counters[index] or 0) + amount
				end
				local target = (objective :: any).count
					or (objective :: any).containers
					or (objective :: any).value
					or 1
				if (progress.counters[index] or 0) < target then
					allDone = false
				end
			end
			if allDone then
				progress.complete = true
				table.insert(completed, progress.id)
			end
		end
	end)

	for _, missionId in ipairs(completed) do
		turnIn(player, missionId)
	end
	if #completed == 0 then
		syncMissions(player)
	end
end

-- ---------------------------------------------------------------------------

function MissionService:Init()
	Net.on(Remotes.ToServer.MISSION_ACTION, function(player: Player, action: any, missionId: any)
		if typeof(action) ~= "string" or typeof(missionId) ~= "string" then
			return
		end
		if action == "accept" then
			MissionService:Accept(player, missionId)
		elseif action == "abandon" then
			MissionService:Abandon(player, missionId)
		end
	end)
	Net.setLimit(Remotes.ToServer.MISSION_ACTION, 4, 8)
end

function MissionService:Start()
	local data = Registry.get("DataService")
	local loot = Registry.get("LootService")
	local extraction = Registry.get("ExtractionService")
	local combat = Registry.get("CombatService")
	local cycle = Registry.get("CycleService")
	local playerService = Registry.get("PlayerService")

	data.ProfileLoaded:Connect(function(player: Player)
		task.delay(2, function()
			if player.Parent then
				rollDailies(player)
				syncMissions(player)
			end
		end)
	end)

	loot.ContainerSearched:Connect(function(player: Player)
		advance(player, function(objective)
			return objective.kind == "loot" and 1 or 0
		end)
	end)

	extraction.Extracted:Connect(function(player: Player, summary: any)
		advance(player, function(objective)
			if objective.kind == "extract" then
				return summary.value
			end
			return 0
		end)
	end)

	-- Extracting specific items is checked against what actually left the bag.
	extraction.ExtractionStarted:Connect(function(player: Player)
		local state = playerService:GetState(player)
		if not state then
			return
		end
		local snapshot: { [string]: number } = {}
		for _, stack in ipairs(state.bag.slots) do
			snapshot[stack.id] = (snapshot[stack.id] or 0) + stack.count
		end
		-- Both listeners are torn down on whichever outcome happens first, so a
		-- player who cancels twenty extractions does not accumulate twenty
		-- live connections.
		local doneConnection, cancelConnection
		local function cleanup()
			if doneConnection then
				doneConnection:Disconnect()
				doneConnection = nil
			end
			if cancelConnection then
				cancelConnection:Disconnect()
				cancelConnection = nil
			end
		end

		doneConnection = extraction.Extracted:Connect(function(who: Player)
			if who ~= player then
				return
			end
			cleanup()
			advance(player, function(objective)
				if objective.kind == "extractItem" then
					return snapshot[objective.itemId] or 0
				end
				return 0
			end)
		end)

		cancelConnection = extraction.ExtractionCancelled:Connect(function(who: Player)
			if who == player then
				cleanup()
			end
		end)
	end)

	combat.PlayerKilled:Connect(function(_victim: Player, killer: Player?)
		if killer then
			advance(killer, function(objective)
				return objective.kind == "kill" and objective.faction == nil and 1 or 0
			end)
		end
	end)

	cycle.PhaseChanged:Connect(function(phase: string)
		if phase ~= "dawn" then
			return
		end
		for _, player in ipairs(Players:GetPlayers()) do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				advance(player, function(objective)
					return objective.kind == "survive" and 1 or 0
				end)
			end
			rollDailies(player)
		end
	end)

	-- Reaching a district is polled rather than evented: it is cheap and it
	-- keeps district-entry logic out of PlayerService.
	task.spawn(function()
		while true do
			task.wait(5)
			for player, state in pairs(playerService:AllStates()) do
				if state.districtId then
					advance(player, function(objective)
						return (objective.kind == "reach" and objective.districtId == state.districtId) and 1 or 0
					end)
				end
			end
		end
	end)

	log:info("jobs board open")
end

return MissionService
