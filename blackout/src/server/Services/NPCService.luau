--!strict
--[[
	NPCService — the factions that occupy the city.

	NPCs are budgeted per district per phase (see Districts.npcBudget), so the
	Suburbs at midday feel abandoned and Downtown during a Total Blackout feels
	like a warzone, using the same code and the same agents.

	Detection reuses the player Presence value rather than inventing a second
	system: an NPC sees you within `sight` studs with line of sight, and hears
	you anywhere within `hearing` if your presence is high. Crouch-walking with
	your light off in the dark genuinely works.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Rng = require(Blackout.Lib.Rng)
local Trove = require(Blackout.Lib.Trove)

local NpcKit = require(script.Parent.Parent.World.NpcKit)
local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("NPCService")

local Enemies = Config.Enemies
local Factions = Config.Factions
local Districts = Config.Districts
local Progression = Config.Progression

local NPCService = {
	Name = "NPCService",
	Priority = 65,
}

local MAX_AGENTS = 70
local THINK_INTERVAL = 0.35
local MIN_SPAWN_DISTANCE_FROM_PLAYER = 140

type Agent = {
	id: number,
	definition: any,
	rig: NpcKit.Rig,
	districtId: string,
	homePosition: Vector3,
	state: "patrol" | "investigate" | "chase" | "dead",
	target: Player?,
	targetLastSeen: number,
	investigatePoint: Vector3?,
	nextThink: number,
	nextShot: number,
	trove: any,
	killCredit: { [Player]: number },
}

local agents: { [number]: Agent } = {}
local agentCount = 0
local nextAgentId = 0
local rng = Rng.new()

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

-- ---------------------------------------------------------------------------

local function npcFolder(): Folder
	local existing = workspace:FindFirstChild("NPCs")
	if existing then
		return existing :: Folder
	end
	local folder = Instance.new("Folder")
	folder.Name = "NPCs"
	folder.Parent = workspace
	return folder
end

--- Line of sight from an NPC's head to a player's torso.
local function canSee(agent: Agent, target: BasePart): boolean
	rayParams.FilterDescendantsInstances = { agent.rig.model }
	local origin = agent.rig.head.Position
	local delta = target.Position - origin
	local result = workspace:Raycast(origin, delta, rayParams)
	if not result then
		return true
	end
	local model = result.Instance:FindFirstAncestorOfClass("Model")
	return model ~= nil and model == target.Parent
end

--- Chooses whom an agent should be paying attention to.
local function acquireTarget(agent: Agent): Player?
	local playerService = Registry.get("PlayerService")
	local cycle = Registry.find("CycleService")
	local definition = agent.definition
	local dark = cycle ~= nil and cycle:IsDark()
	local sightRange = dark and definition.sightNight or definition.sight

	local best: Player? = nil
	local bestScore = -1

	for _, player in ipairs(Players:GetPlayers()) do
		local root = playerService:GetRootPart(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not root or not humanoid or humanoid.Health <= 0 then
			continue
		end
		if playerService:IsProtected(player) then
			continue
		end

		local distance = (root.Position - agent.rig.root.Position).Magnitude
		local presence = playerService:GetPresence(player)

		local seen = distance <= sightRange and canSee(agent, root)
		local heard = distance <= definition.range * 1.6 and presence >= definition.hearing

		if seen or heard then
			-- Prefer the closest, but a very loud player at distance still
			-- wins over a silent one nearby.
			local score = (sightRange - math.min(distance, sightRange)) + presence * 0.8
			if score > bestScore then
				best, bestScore = player, score
			end
		end
	end

	-- Faction standing decides whether this is a target or just a passer-by.
	if best then
		local data = Registry.get("DataService")
		local profile = data:Get(best)
		local reputation = profile and profile.reputation[definition.faction] or 0
		if not Factions.isHostile(definition.faction, reputation) then
			return nil
		end
	end

	return best
end

local function shootAt(agent: Agent, target: Player)
	local playerService = Registry.get("PlayerService")
	local combat = Registry.get("CombatService")
	local root = playerService:GetRootPart(target)
	if not root then
		return
	end

	local definition = agent.definition
	local distance = (root.Position - agent.rig.root.Position).Magnitude
	if distance > definition.range then
		return
	end

	local now = os.clock()
	if now < agent.nextShot then
		return
	end
	agent.nextShot = now + 1 / math.max(definition.fireRate, 0.1)

	-- Accuracy falls off with range, so backing off is a real option.
	local falloff = 1 - math.clamp(distance / math.max(definition.range, 1), 0, 1) * 0.5
	if not rng:chance(definition.accuracy * falloff) then
		Net.fireUnreliable(target, Remotes.ToClient.SOUND_CUE, {
			cue = "near_miss",
			position = { root.Position.X, root.Position.Y, root.Position.Z },
		})
		return
	end

	combat:DamagePlayer(target, {
		amount = definition.damage,
		attackerUserId = nil,
		attackerName = definition.name,
		weaponId = nil,
		headshot = false,
		distance = distance,
	})
end

-- ---------------------------------------------------------------------------

local function despawn(agent: Agent)
	agents[agent.id] = nil
	agentCount -= 1
	agent.trove:Destroy()
end

local function onAgentDied(agent: Agent)
	if agent.state == "dead" then
		return
	end
	agent.state = "dead"

	local loot = Registry.get("LootService")
	local data = Registry.get("DataService")
	local definition = agent.definition
	local position = agent.rig.root.Position

	-- Credit the player who did the most damage.
	local topPlayer: Player? = nil
	local topDamage = 0
	for player, damage in pairs(agent.killCredit) do
		if damage > topDamage then
			topPlayer, topDamage = player, damage
		end
	end

	if topPlayer and topPlayer.Parent then
		local cash = rng:int(definition.cash.Min, definition.cash.Max)
		local inventory = Registry.get("InventoryService")
		inventory:AddCash(topPlayer, cash)

		data:Update(topPlayer, function(profile)
			profile.xp += definition.xp
			profile.stats.npcKills += 1
		end)

		-- Killing a faction's people costs you standing with them.
		local reputation = Registry.find("ReputationService")
		if reputation then
			reputation:Adjust(topPlayer, definition.faction, Config.Game.Reputation.KillPenalty)
		end

		Net.fire(topPlayer, Remotes.ToClient.NOTIFY, {
			kind = "good",
			title = `{definition.name} down`,
			body = `+${cash} \u{00B7} +{definition.xp} XP`,
		})
	end

	loot:CreateNpcDrop(position, definition.lootTable, agent.districtId, definition.name)

	task.delay(8, function()
		despawn(agent)
	end)
end

--- Applies player damage to an NPC and remembers who dealt it.
function NPCService:Damage(model: Model, attacker: Player, amount: number)
	for _, agent in pairs(agents) do
		if agent.rig.model == model and agent.state ~= "dead" then
			agent.killCredit[attacker] = (agent.killCredit[attacker] or 0) + amount
			local mitigated = amount * (1 - agent.definition.armor)
			agent.rig.humanoid:TakeDamage(mitigated)
			if agent.state == "patrol" then
				agent.state = "chase"
				agent.target = attacker
				agent.targetLastSeen = os.clock()
			end
			return
		end
	end
end

-- ---------------------------------------------------------------------------

local function spawnAgent(enemyId: string, districtId: string, position: Vector3): Agent?
	if agentCount >= MAX_AGENTS then
		return nil
	end
	local definition = Enemies.get(enemyId)
	if not definition then
		return nil
	end

	nextAgentId += 1
	local id = nextAgentId

	local rig = NpcKit.build({
		name = definition.name,
		color = definition.color,
		health = definition.health,
		walkSpeed = definition.walkSpeed,
		glowEyes = definition.faction == "anomaly",
	})
	local faction = Factions.ById[definition.faction]
	NpcKit.addNameTag(rig, definition.name, faction and faction.color or Color3.new(1, 1, 1))

	rig.model:PivotTo(CFrame.new(position + Vector3.new(0, 4, 0)))
	rig.model.Parent = npcFolder()

	local trove = Trove.new()
	trove:Add(rig.model)

	local agent: Agent = {
		id = id,
		definition = definition,
		rig = rig,
		districtId = districtId,
		homePosition = position,
		state = "patrol",
		target = nil,
		targetLastSeen = 0,
		investigatePoint = nil,
		nextThink = os.clock() + rng:number(0, THINK_INTERVAL),
		nextShot = 0,
		trove = trove,
		killCredit = {},
	}

	trove:Connect(rig.humanoid.Died, function()
		onAgentDied(agent)
	end)

	agents[id] = agent
	agentCount += 1
	return agent
end

--- Picks a spawn point far enough from every player that nobody watches an
--- NPC appear out of thin air.
local function findSpawnPoint(districtId: string): Vector3?
	local world = Registry.get("WorldService")
	local playerService = Registry.get("PlayerService")
	local points = world:GetNpcSpawns(districtId)
	if #points == 0 then
		return nil
	end

	for _ = 1, 12 do
		local candidate = points[rng:int(1, #points)]
		local tooClose = false
		for _, player in ipairs(Players:GetPlayers()) do
			local root = playerService:GetRootPart(player)
			if root and (root.Position - candidate).Magnitude < MIN_SPAWN_DISTANCE_FROM_PLAYER then
				tooClose = true
				break
			end
		end
		if not tooClose then
			return candidate
		end
	end
	return nil
end

--- Brings each district's population up or down to its budget for the phase.
local function rebalance()
	local cycle = Registry.get("CycleService")
	local phase = cycle:GetPhase()
	local phaseKey = if phase == "blackout" then "blackout" elseif cycle:IsDark() then "night" else "day"

	local counts: { [string]: number } = {}
	for _, agent in pairs(agents) do
		if agent.state ~= "dead" then
			counts[agent.districtId] = (counts[agent.districtId] or 0) + 1
		end
	end

	for _, district in ipairs(Districts.List) do
		local budget = district.npcBudget[phaseKey] or 0
		local current = counts[district.id] or 0

		if current < budget then
			local spawnTable = Enemies.spawnTable(district.id, phaseKey)
			if #spawnTable > 0 then
				for _ = 1, math.min(budget - current, 4) do -- drip-feed, never a wave
					local point = findSpawnPoint(district.id)
					if point then
						spawnAgent(rng:weighted(spawnTable), district.id, point)
					end
				end
			end
		elseif current > budget + 4 then
			-- Over budget (usually after a blackout ends): retire the ones
			-- nobody is looking at.
			local playerService = Registry.get("PlayerService")
			local removed = 0
			for _, agent in pairs(agents) do
				if removed >= current - budget then
					break
				end
				if agent.districtId == district.id and agent.state == "patrol" then
					local far = true
					for _, player in ipairs(Players:GetPlayers()) do
						local root = playerService:GetRootPart(player)
						if root and (root.Position - agent.rig.root.Position).Magnitude < 200 then
							far = false
							break
						end
					end
					if far then
						despawn(agent)
						removed += 1
					end
				end
			end
		end
	end
end

-- ---------------------------------------------------------------------------

local function think(agent: Agent)
	local definition = agent.definition
	local humanoid = agent.rig.humanoid
	if humanoid.Health <= 0 then
		return
	end

	local playerService = Registry.get("PlayerService")
	local now = os.clock()

	if agent.state ~= "dead" then
		local target = acquireTarget(agent)
		if target then
			agent.target = target
			agent.targetLastSeen = now
			agent.state = "chase"
			humanoid.WalkSpeed = definition.chaseSpeed
		elseif agent.target and now - agent.targetLastSeen > definition.loseInterest then
			agent.target = nil
			agent.state = "patrol"
			humanoid.WalkSpeed = definition.walkSpeed
		end
	end

	if agent.state == "chase" and agent.target then
		local root = playerService:GetRootPart(agent.target)
		if root then
			local distance = (root.Position - agent.rig.root.Position).Magnitude
			-- Ranged NPCs hold their ground; melee ones close.
			local preferred = definition.range > 20 and definition.range * 0.6 or 4
			if distance > preferred then
				humanoid:MoveTo(root.Position)
			else
				humanoid:MoveTo(agent.rig.root.Position)
			end
			shootAt(agent, agent.target)
		else
			agent.state = "patrol"
		end
	elseif agent.state == "patrol" then
		if rng:chance(0.25) then
			local wander = agent.homePosition + rng:unitCircle(45)
			humanoid:MoveTo(wander)
		end
	end
end

function NPCService:Step()
	local now = os.clock()
	for _, agent in pairs(agents) do
		if now >= agent.nextThink then
			agent.nextThink = now + THINK_INTERVAL
			local ok, err = pcall(think, agent)
			if not ok then
				log:error(`agent {agent.id} think failed: {err}`)
			end
		end
	end
end

function NPCService:Count(): number
	return agentCount
end

function NPCService:Init() end

function NPCService:Start()
	local cycle = Registry.get("CycleService")

	task.spawn(function()
		task.wait(4) -- let the world settle before populating it
		while true do
			local ok, err = pcall(rebalance)
			if not ok then
				log:error(`rebalance failed: {err}`)
			end
			task.wait(6)
		end
	end)

	cycle.PhaseChanged:Connect(function(phase: string)
		-- Security drones run on building power: a blackout kills them.
		if phase ~= "blackout" then
			return
		end
		for _, agent in pairs(agents) do
			if agent.definition.id == "npc_corp_drone" and agent.state ~= "dead" then
				agent.rig.humanoid.Health = 0
			end
		end
	end)

	log:info("faction patrols online")
end

return NPCService
