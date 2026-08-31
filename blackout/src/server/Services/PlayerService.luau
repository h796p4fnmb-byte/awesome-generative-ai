--!strict
--[[
	PlayerService — per-player runtime state, character lifecycle, and
	*presence*: the number that decides whether the city notices you.

	Presence is the mechanic the whole night loop hangs off. Sprinting, firing,
	driving and above all switching a light on push it up; standing still in
	the dark lets it decay. NPCService and StalkerService both read it, so one
	consistent rule ("light and noise get you found") governs every threat in
	the game rather than each system inventing its own detection.

	The runtime state owned here is deliberately *not* persisted: it is the
	run. Everything in it can be lost. DataService owns what cannot.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Signal = require(Blackout.Lib.Signal)
local Types = require(Blackout.Types)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("PlayerService")

local GameConfig = Config.Game
local Progression = Config.Progression

local PlayerService = {
	Name = "PlayerService",
	Priority = 25,
}

PlayerService.CharacterSpawned = Signal.new()
PlayerService.PlayerDied = Signal.new()
PlayerService.StateReady = Signal.new()

export type RuntimeState = {
	player: Player,
	bag: Types.Bag,

	presence: number,
	stamina: number,
	sprinting: boolean,
	crouching: boolean,
	flashlightOn: boolean,
	batteryCharge: number, -- seconds of light left

	equipped: { [string]: Types.Stack? }, -- primary / secondary / melee / armor
	activeSlot: string,
	lastFireAt: number,
	reloadingUntil: number,

	districtId: string?,
	inSafeZone: boolean,
	spawnProtectedUntil: number,

	extracting: { pointId: string, startedAt: number, duration: number }?,
	vehiclePlate: string?,
	downedUntil: number?,

	perkStats: { [string]: number },
	maxHealth: number,
	carryCapacity: number,

	lastPosition: Vector3?,
	lastPositionAt: number,
	joinedAt: number,
}

local states: { [Player]: RuntimeState } = {}

-- ---------------------------------------------------------------------------

local function newBag(): Types.Bag
	return { slots = {}, cash = 0 }
end

--- Recomputes everything that perks affect. Called on spawn and whenever a
--- perk is bought, so perk effects never require a rejoin.
local function refreshDerived(state: RuntimeState)
	local data = Registry.get("DataService")
	local profile = data:Get(state.player)
	if not profile then
		return
	end

	local level = Progression.resolve(profile.xp)
	state.perkStats = Progression.computeStats(profile.perkRanks)

	state.maxHealth = GameConfig.Combat.BaseHealth + (state.perkStats.maxHealth or 0)

	local Inventory = require(Blackout.Data.Inventory)
	local hasPack = state.equipped.backpack ~= nil
	state.carryCapacity = Inventory.capacityFor(level, state.perkStats.carryWeight or 0, hasPack)

	local character = state.player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.MaxHealth = state.maxHealth
		humanoid.Health = math.min(humanoid.Health, state.maxHealth)
	end
end

--- Walk speed is a function of what the player is doing and how heavy they
--- are. Being greedy is slow, and slow is dangerous.
local function computeWalkSpeed(state: RuntimeState): number
	local movement = GameConfig.Movement

	-- Downed players stay where they fell. CombatService owns the timer.
	if state.downedUntil then
		return 0
	end

	local speed = movement.WalkSpeed

	if state.crouching then
		speed = movement.CrouchSpeed
	elseif state.sprinting and state.stamina > 1 then
		speed = movement.SprintSpeed
	end

	local Inventory = require(Blackout.Data.Inventory)
	local weight = Inventory.weight(state.bag.slots)
	local load = math.clamp(weight / math.max(state.carryCapacity, 1), 0, 1.4)
	if load > 0.6 then
		local over = (load - 0.6) / 0.8
		speed *= 1 - math.min(over, 1) * GameConfig.Inventory.OverweightSpeedPenalty
	end

	return math.max(4, speed)
end

-- ---------------------------------------------------------------------------
-- character lifecycle
-- ---------------------------------------------------------------------------

local function setupCharacter(player: Player, character: Model)
	local state = states[player]
	if not state then
		return
	end

	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not humanoid or not root then
		return
	end

	refreshDerived(state)

	humanoid.MaxHealth = state.maxHealth
	humanoid.Health = state.maxHealth
	humanoid.WalkSpeed = GameConfig.Movement.WalkSpeed
	humanoid.JumpPower = GameConfig.Movement.JumpPower
	humanoid.UseJumpPower = true
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false

	-- The flashlight lives on the character so other players can see the beam.
	local head = character:FindFirstChild("Head") :: BasePart?
	if head and not head:FindFirstChild("Flashlight") then
		local beam = Instance.new("SpotLight")
		beam.Name = "Flashlight"
		beam.Angle = 42
		beam.Brightness = 4
		beam.Range = 85
		beam.Face = Enum.NormalId.Front
		beam.Color = Color3.fromRGB(255, 248, 226)
		beam.Shadows = true
		beam.Enabled = false
		beam.Parent = head
	end

	state.spawnProtectedUntil = os.clock() + 6
	state.stamina = GameConfig.Movement.StaminaMax
	state.presence = 0
	state.downedUntil = nil
	state.sprinting = false
	state.crouching = false

	humanoid.Died:Connect(function()
		PlayerService.PlayerDied:Fire(player, character)
	end)

	PlayerService.CharacterSpawned:Fire(player, character)
end

--- Spawns the player, at their hideout if they own one and it is reachable,
--- otherwise in the safe zone market.
function PlayerService:Spawn(player: Player, atCFrame: CFrame?)
	local world = Registry.get("WorldService")
	local cycle = Registry.get("CycleService")

	if not cycle:RespawnAllowed() and player.Character then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "error",
			title = "No respawns during a Total Blackout",
			body = "You are spectating until the grid comes back.",
		})
		return
	end

	local spawnCFrame = atCFrame or world:GetSpawnCFrame()
	player:LoadCharacter()

	local character = player.Character or player.CharacterAdded:Wait()
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if root then
		character:PivotTo(spawnCFrame + Vector3.new(0, 3, 0))
	end
end

-- ---------------------------------------------------------------------------
-- presence
-- ---------------------------------------------------------------------------

--- Adds to a player's presence. Perks that make you quieter are applied here,
--- once, so no caller has to remember them.
function PlayerService:AddPresence(player: Player, amount: number)
	local state = states[player]
	if not state then
		return
	end
	local multiplier = 1 + (state.perkStats.presenceMultiplier or 0)
	local cycle = Registry.find("CycleService")
	if cycle and cycle:IsDark() then
		multiplier *= GameConfig.Presence.NightMultiplier
	end
	state.presence = math.clamp(
		state.presence + amount * math.max(multiplier, 0.2),
		0,
		GameConfig.Presence.Max
	)
end

function PlayerService:GetPresence(player: Player): number
	local state = states[player]
	return state and state.presence or 0
end

--- The loudest, brightest players first. Used by the Stalker to choose whom
--- to visit, and by NPC patrols to decide what to investigate.
function PlayerService:RankByPresence(minimum: number): { { player: Player, presence: number, position: Vector3 } }
	local ranked = {}
	for player, state in pairs(states) do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 and state.presence >= minimum then
			table.insert(ranked, { player = player, presence = state.presence, position = root.Position })
		end
	end
	table.sort(ranked, function(a, b)
		return a.presence > b.presence
	end)
	return ranked
end

-- ---------------------------------------------------------------------------
-- accessors
-- ---------------------------------------------------------------------------

function PlayerService:GetState(player: Player): RuntimeState?
	return states[player]
end

function PlayerService:GetBag(player: Player): Types.Bag?
	local state = states[player]
	return state and state.bag or nil
end

function PlayerService:AllStates(): { [Player]: RuntimeState }
	return states
end

function PlayerService:RefreshDerived(player: Player)
	local state = states[player]
	if state then
		refreshDerived(state)
	end
end

function PlayerService:IsProtected(player: Player): boolean
	local state = states[player]
	if not state then
		return true
	end
	if os.clock() < state.spawnProtectedUntil then
		return true
	end
	local cycle = Registry.find("CycleService")
	if state.inSafeZone and cycle and cycle:SafeZoneActive() then
		return true
	end
	return false
end

function PlayerService:GetRootPart(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

--- Spends a perk point. Every gate (level, rank cap, points available) is
--- checked here; the client's perk screen is a view, not a source of truth.
--- Derived stats are recomputed immediately, so a perk applies without a
--- respawn.
function PlayerService:BuyPerk(player: Player, perkId: string): boolean
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	local state = states[player]
	if not profile or not state then
		return false
	end

	local perk = Progression.PerkById[perkId]
	if not perk then
		return false
	end

	local level = Progression.resolve(profile.xp)
	if level < perk.requiresLevel then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Locked",
			body = `{perk.name} needs level {perk.requiresLevel}.`,
		})
		return false
	end

	local rank = profile.perkRanks[perkId] or 0
	if rank >= perk.maxRank then
		return false
	end

	local available = Progression.perkPointsAt(level) - profile.spentPerkPoints
	if available < perk.costPerRank then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Not enough perk points",
			body = `{perk.name} costs {perk.costPerRank}; you have {available}.`,
		})
		return false
	end

	data:Update(player, function(saved)
		saved.perkRanks[perkId] = rank + 1
		saved.spentPerkPoints += perk.costPerRank
	end)
	data:Flush(player)
	data:Sync(player)

	refreshDerived(state)

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "good",
		title = `{perk.name} \u{2192} rank {rank + 1}`,
		body = perk.desc,
	})
	log:debug(`{player.Name} bought {perkId} rank {rank + 1}`)
	return true
end

function PlayerService:SetFlashlight(player: Player, on: boolean)
	local state = states[player]
	if not state then
		return
	end
	if on and state.batteryCharge <= 0 then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Dead battery",
			body = "Find a battery, or learn the streets in the dark.",
		})
		on = false
	end

	state.flashlightOn = on
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	local beam = head and head:FindFirstChild("Flashlight") :: SpotLight?
	if beam then
		beam.Enabled = on
	end
end

--- Adds seconds of light. Batteries are consumables that feed this.
function PlayerService:AddBattery(player: Player, seconds: number)
	local state = states[player]
	if state then
		state.batteryCharge = math.min(state.batteryCharge + seconds, 1200)
	end
end

-- ---------------------------------------------------------------------------
-- per-frame
-- ---------------------------------------------------------------------------

local hudAccumulator = 0

function PlayerService:Step(deltaTime: number)
	local presence = GameConfig.Presence
	local movement = GameConfig.Movement
	local cycle = Registry.find("CycleService")
	local world = Registry.find("WorldService")

	for player, state in pairs(states) do
		local root = PlayerService:GetRootPart(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not root or not humanoid or humanoid.Health <= 0 then
			continue
		end

		-- ---------------------------------------------------------- presence
		state.presence = math.max(0, state.presence - presence.DecayPerSecond * deltaTime)

		local speed = root.AssemblyLinearVelocity.Magnitude
		if state.flashlightOn then
			PlayerService:AddPresence(player, presence.Flashlight * deltaTime)
		end
		if speed > 2 then
			local rate = if state.crouching
				then presence.Crouch
				elseif state.sprinting then presence.Sprint
				else presence.Walk
			PlayerService:AddPresence(player, rate * deltaTime)
		end

		-- ----------------------------------------------------------- battery
		if state.flashlightOn then
			local drain = deltaTime * (1 + (state.perkStats.batteryDrain or 0))
			state.batteryCharge -= math.max(drain, 0.1 * deltaTime)
			if state.batteryCharge <= 0 then
				state.batteryCharge = 0
				PlayerService:SetFlashlight(player, false)
				Net.fire(player, Remotes.ToClient.NOTIFY, {
					kind = "warn",
					title = "Your light dies",
					body = "",
				})
			end
		end

		-- ----------------------------------------------------------- stamina
		if state.sprinting and speed > 4 then
			state.stamina = math.max(0, state.stamina - movement.StaminaDrainSprint * deltaTime)
			if state.stamina <= 0 then
				state.sprinting = false
			end
		else
			local maxStamina = movement.StaminaMax * (1 + (state.perkStats.staminaMax or 0))
			state.stamina = math.min(maxStamina, state.stamina + movement.StaminaRegen * deltaTime)
		end

		humanoid.WalkSpeed = computeWalkSpeed(state)

		-- -------------------------------------------------------- location
		local district = world and world:DistrictAt(root.Position)
		state.districtId = district and district.id or nil
		state.inSafeZone = world ~= nil
			and world:IsInSafeZone(root.Position)
			and (cycle == nil or cycle:SafeZoneActive())

		-- Track movement for the anti-cheat speed sanity check.
		state.lastPosition = root.Position
		state.lastPositionAt = os.clock()
	end

	-- HUD state is pushed a few times a second, not every frame.
	hudAccumulator += deltaTime
	if hudAccumulator >= 0.25 then
		hudAccumulator = 0
		for player, state in pairs(states) do
			-- Reliable channel: a full bag exceeds the unreliable payload cap.
			Net.fire(player, Remotes.ToClient.BAG_SYNC, {
				stamina = math.floor(state.stamina),
				presence = math.floor(state.presence),
				battery = math.floor(state.batteryCharge),
				district = state.districtId,
				safe = state.inSafeZone,
				carry = state.carryCapacity,
				cash = state.bag.cash,
				slots = state.bag.slots,
				equipped = state.equipped,
			})
		end
	end
end

-- ---------------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	local state: RuntimeState = {
		player = player,
		bag = newBag(),
		presence = 0,
		stamina = GameConfig.Movement.StaminaMax,
		sprinting = false,
		crouching = false,
		flashlightOn = false,
		batteryCharge = 90, -- everyone starts with a little light
		equipped = {},
		activeSlot = "melee",
		lastFireAt = 0,
		reloadingUntil = 0,
		districtId = nil,
		inSafeZone = true,
		spawnProtectedUntil = 0,
		extracting = nil,
		vehiclePlate = nil,
		downedUntil = nil,
		perkStats = {},
		maxHealth = GameConfig.Combat.BaseHealth,
		carryCapacity = GameConfig.Inventory.BaseCarryWeight,
		lastPosition = nil,
		lastPositionAt = os.clock(),
		joinedAt = os.clock(),
	}
	states[player] = state

	player.CharacterAdded:Connect(function(character)
		task.defer(setupCharacter, player, character)
	end)

	PlayerService.StateReady:Fire(player, state)
end

local function onPlayerRemoving(player: Player)
	states[player] = nil
end

function PlayerService:Init()
	Players.CharacterAutoLoads = false

	Net.on(Remotes.ToServer.READY, function(player: Player)
		local data = Registry.get("DataService")
		task.spawn(function()
			local profile = data:GetAsync(player, 30)
			if not profile or not player.Parent then
				return
			end
			local state = states[player]
			if not state then
				return
			end
			refreshDerived(state)

			-- The client needs the clock before it needs a body.
			local cycle = Registry.find("CycleService")
			if cycle then
				cycle:SendTo(player)
			end

			PlayerService:Spawn(player)
		end)
	end)

	Net.on(Remotes.ToServer.REQUEST_SPAWN, function(player: Player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			return -- already alive; ignore
		end
		PlayerService:Spawn(player)
	end)

	Net.on(Remotes.ToServer.SET_SPRINT, function(player: Player, on: any)
		local state = states[player]
		if state then
			state.sprinting = on == true and state.stamina > 5
		end
	end)

	Net.on(Remotes.ToServer.SET_CROUCH, function(player: Player, on: any)
		local state = states[player]
		if state then
			state.crouching = on == true
		end
	end)

	Net.on(Remotes.ToServer.SET_FLASHLIGHT, function(player: Player, on: any)
		PlayerService:SetFlashlight(player, on == true)
	end)

	Net.on(Remotes.ToServer.PERK_BUY, function(player: Player, perkId: any)
		if typeof(perkId) == "string" then
			PlayerService:BuyPerk(player, perkId)
		end
	end)

	Net.setLimit(Remotes.ToServer.PERK_BUY, 3, 6)
	Net.setLimit(Remotes.ToServer.SET_SPRINT, 8, 16)
	Net.setLimit(Remotes.ToServer.SET_FLASHLIGHT, 4, 8)
	Net.setLimit(Remotes.ToServer.SET_CROUCH, 8, 16)

	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
end

function PlayerService:Start()
	local cycle = Registry.get("CycleService")

	-- Everyone alive at dawn gets credit for surviving the night.
	cycle.PhaseChanged:Connect(function(phase: string)
		if phase ~= "dawn" then
			return
		end
		local data = Registry.get("DataService")
		for player, _ in pairs(states) do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				data:Update(player, function(profile)
					profile.stats.nightsSurvived += 1
					profile.xp += Progression.XpRewards.survivedNight
				end)
				Net.fire(player, Remotes.ToClient.NOTIFY, {
					kind = "good",
					title = "You made it to morning",
					body = `+{Progression.XpRewards.survivedNight} XP`,
				})
			end
		end
	end)

	log:info("player runtime online")
end

return PlayerService
