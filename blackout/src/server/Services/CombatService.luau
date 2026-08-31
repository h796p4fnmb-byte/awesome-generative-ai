--!strict
--[[
	CombatService — shooting, dying, and what it costs.

	Design intent: fights are short and expensive. A firefight is never free —
	it is loud (presence), it burns ammunition you had to find, and losing it
	costs the run. Winning it, on the other hand, hands you somebody else's
	entire night.

	Authority model:
	  * the client sends only a *direction*, never a hit
	  * the server raycasts from the shooter's own head position
	  * fire rate, ammo and range are all checked server-side
	  * damage is applied server-side and mirrored to the client for feedback

	A client that lies about direction can, at worst, aim perfectly. It cannot
	shoot faster, further, through walls, or without bullets.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Inventory = require(Blackout.Data.Inventory)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Signal = require(Blackout.Lib.Signal)
local Types = require(Blackout.Types)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("CombatService")

local Items = Config.Items
local Weapons = Config.Weapons
local GameConfig = Config.Game
local Progression = Config.Progression

local CombatService = {
	Name = "CombatService",
	Priority = 45,
}

CombatService.PlayerDamaged = Signal.new()
CombatService.PlayerKilled = Signal.new()
CombatService.NpcDamaged = Signal.new()

type Attribution = { attacker: Player?, weaponId: string?, at: number }

local lastAttacker: { [Player]: Attribution } = {}
local downed: { [Player]: { until_: number, by: Player? } } = {}

-- ---------------------------------------------------------------------------

local function characterOf(instance: Instance): (Model?, Humanoid?)
	local model = instance:FindFirstAncestorOfClass("Model")
	while model do
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if humanoid then
			return model, humanoid
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil, nil
end

--- Armour reduces incoming damage and takes durability for doing so.
local function applyArmour(target: Player, damage: number, pierce: number): number
	local inventory = Registry.get("InventoryService")
	local armour = inventory:GetEquipped(target, "armor")
	if not armour then
		return damage
	end

	local item = Items.get(armour.id)
	if not item then
		return damage
	end

	local rating = if armour.id == "ar_vest_heavy" then 0.42 elseif armour.id == "ar_vest_light" then 0.24 else 0
	rating *= (armour.durability or 1)
	rating *= 1 - math.clamp(pierce, 0, 1)

	armour.durability = math.max(0, (armour.durability or 1) - damage / 900)
	if armour.durability <= 0 then
		Net.fire(target, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Your armour is finished",
			body = item.name,
		})
	end

	return damage * (1 - rating)
end

-- ---------------------------------------------------------------------------
-- damage
-- ---------------------------------------------------------------------------

--- The one place player damage is applied. Everything (bullets, melee, NPCs,
--- the Stalker) routes through here so safe-zone and spawn-protection rules
--- can never be bypassed by a new damage source.
function CombatService:DamagePlayer(target: Player, info: Types.DamageInfo): boolean
	local playerService = Registry.get("PlayerService")
	local character = target.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end

	if GameConfig.Debug.GodMode then
		return false
	end

	if playerService:IsProtected(target) then
		if info.attackerUserId then
			local attacker = Players:GetPlayerByUserId(info.attackerUserId)
			if attacker then
				Net.fire(attacker, Remotes.ToClient.NOTIFY, {
					kind = "warn",
					title = "They are protected",
					body = "Safe zone or just spawned.",
				})
			end
		end
		return false
	end

	local amount = info.amount
	if info.headshot then
		amount *= GameConfig.Combat.HeadshotMultiplier
	end
	amount = applyArmour(target, amount, 0)

	-- Going down instead of dying. This only applies when the player has a
	-- crewmate on the server: bleeding out alone for 45 seconds with nobody
	-- who could reach you is dead time, not tension, so a solo player dies
	-- outright. A downed player can still be finished off.
	local state = playerService:GetState(target)
	local alreadyDowned = state ~= nil and state.downedUntil ~= nil

	if not alreadyDowned and humanoid.Health - amount <= 0 and state then
		local crews = Registry.find("CrewService")
		local hasCrewmateHere = false
		if crews then
			for _, other in ipairs(Players:GetPlayers()) do
				if other ~= target and crews:AreCrewmates(target, other) then
					hasCrewmateHere = true
					break
				end
			end
		end

		if hasCrewmateHere then
			humanoid.Health = 1
			state.downedUntil = os.clock() + GameConfig.Combat.BleedoutDuration
			downed[target] = { until_ = state.downedUntil, by = nil }

			Net.fire(target, Remotes.ToClient.NOTIFY, {
				kind = "bad",
				title = "YOU ARE DOWN",
				body = `{math.floor(GameConfig.Combat.BleedoutDuration)} seconds. Somebody has to reach you.`,
				duration = 10,
			})

			for _, other in ipairs(Players:GetPlayers()) do
				if other ~= target and crews and crews:AreCrewmates(target, other) then
					Net.fire(other, Remotes.ToClient.NOTIFY, {
						kind = "warn",
						title = `{target.DisplayName} is down`,
						body = "Trauma kit, or they bleed out.",
						duration = 10,
					})
				end
			end

			CombatService.PlayerDamaged:Fire(target, info)
			return true
		end
	end

	humanoid:TakeDamage(amount)

	if info.attackerUserId then
		local attacker = Players:GetPlayerByUserId(info.attackerUserId)
		lastAttacker[target] = { attacker = attacker, weaponId = info.weaponId, at = os.clock() }
		if attacker then
			Net.fire(attacker, Remotes.ToClient.HIT_CONFIRM, {
				headshot = info.headshot,
				amount = math.floor(amount),
				fatal = humanoid.Health <= 0,
			})
		end
	end

	Net.fire(target, Remotes.ToClient.DAMAGE_TAKEN, {
		amount = math.floor(amount),
		health = math.floor(humanoid.Health),
		attacker = info.attackerName,
		headshot = info.headshot,
	})

	CombatService.PlayerDamaged:Fire(target, info)
	return true
end

-- ---------------------------------------------------------------------------
-- firing
-- ---------------------------------------------------------------------------

local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude
raycastParams.IgnoreWater = true

--- Resolves one shot. `direction` comes from the client; the origin does not.
local function fireOne(player: Player, stack: Types.Stack, weapon: any, direction: Vector3)
	local playerService = Registry.get("PlayerService")
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	if not head then
		return
	end

	local origin = head.Position
	local aim = direction.Unit

	-- Spread. A moving shooter is a worse shooter, which is what makes
	-- holding an angle worth doing.
	local root = playerService:GetRootPart(player)
	local moving = root ~= nil and root.AssemblyLinearVelocity.Magnitude > 6
	local spread = math.rad(moving and weapon.spreadMoving or weapon.spread)
	if spread > 0 then
		local yaw = (math.random() - 0.5) * 2 * spread
		local pitch = (math.random() - 0.5) * 2 * spread
		aim = (CFrame.Angles(pitch, yaw, 0) * CFrame.new(aim)).Position.Unit
	end

	raycastParams.FilterDescendantsInstances = { character }
	local result = workspace:Raycast(origin, aim * GameConfig.Combat.MaxWeaponRange, raycastParams)
	if not result then
		return
	end

	local hitModel, hitHumanoid = characterOf(result.Instance)
	if not hitModel or not hitHumanoid or hitHumanoid.Health <= 0 then
		return
	end

	local distance = (result.Position - origin).Magnitude
	local damage = Weapons.damageAtRange(weapon, distance)
	local headshot = result.Instance.Name == "Head"
	if result.Instance.Name:match("Arm") or result.Instance.Name:match("Leg") then
		damage *= GameConfig.Combat.LimbMultiplier
	end

	local victim = Players:GetPlayerFromCharacter(hitModel)
	if victim then
		if victim == player then
			return
		end
		CombatService:DamagePlayer(victim, {
			amount = damage,
			attackerUserId = player.UserId,
			attackerName = player.DisplayName,
			weaponId = stack.id,
			headshot = headshot,
			distance = distance,
		})
	else
		-- NPC or the Stalker.
		local npcService = Registry.find("NPCService")
		local stalker = Registry.find("StalkerService")
		if stalker and stalker:IsStalker(hitModel) then
			stalker:Damage(player, damage * (headshot and GameConfig.Combat.HeadshotMultiplier or 1))
		elseif npcService then
			npcService:Damage(hitModel, player, damage * (headshot and GameConfig.Combat.HeadshotMultiplier or 1))
		end
		Net.fire(player, Remotes.ToClient.HIT_CONFIRM, {
			headshot = headshot,
			amount = math.floor(damage),
			fatal = hitHumanoid.Health - damage <= 0,
		})
	end
end

--- Handles a fire request: rate limit, ammo, then one ray per pellet.
function CombatService:Fire(player: Player, direction: any)
	if typeof(direction) ~= "Vector3" then
		return
	end
	if direction.Magnitude < 0.01 or direction.Magnitude > 100 then
		return
	end

	local playerService = Registry.get("PlayerService")
	local inventory = Registry.get("InventoryService")
	local state = playerService:GetState(player)
	if not state then
		return
	end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local stack, weapon = inventory:GetActiveWeapon(player)
	if not stack or not weapon or weapon.slot == "melee" then
		return
	end

	local now = os.clock()
	if now < state.reloadingUntil then
		return
	end
	-- A small tolerance keeps legitimate clients on a bad connection from
	-- being silently ignored, while still capping the real rate of fire.
	if now - state.lastFireAt < Weapons.fireInterval(weapon) * 0.9 then
		return
	end
	state.lastFireAt = now

	if (stack.ammo or 0) <= 0 then
		Net.fire(player, Remotes.ToClient.SOUND_CUE, { cue = "dryfire", volume = 0.6 })
		return
	end
	stack.ammo = (stack.ammo or 1) - 1

	-- Firing is the single loudest thing a player can do.
	playerService:AddPresence(
		player,
		weapon.suppressed and GameConfig.Presence.SuppressedGunshot or GameConfig.Presence.Gunshot
	)

	if stack.durability then
		local loss = 0.0016 * (1 + (state.perkStats.durabilityLoss or 0))
		stack.durability = math.max(0, stack.durability - loss)
	end

	for _ = 1, math.max(1, weapon.pellets) do
		fireOne(player, stack, weapon, direction)
	end

	-- Everyone nearby hears it, whether or not they can see the shooter.
	local root = playerService:GetRootPart(player)
	if root and not weapon.suppressed then
		for _, other in ipairs(Players:GetPlayers()) do
			local otherRoot = playerService:GetRootPart(other)
			if other ~= player and otherRoot and (otherRoot.Position - root.Position).Magnitude < 420 then
				Net.fireUnreliable(other, Remotes.ToClient.SOUND_CUE, {
					cue = "gunshot_distant",
					position = { root.Position.X, root.Position.Y, root.Position.Z },
				})
			end
		end
	end
end

function CombatService:Reload(player: Player)
	local playerService = Registry.get("PlayerService")
	local inventory = Registry.get("InventoryService")
	local state = playerService:GetState(player)
	if not state then
		return
	end

	local stack, weapon = inventory:GetActiveWeapon(player)
	if not stack or not weapon or not weapon.ammo then
		return
	end
	if (stack.ammo or 0) >= weapon.magazine then
		return
	end
	if os.clock() < state.reloadingUntil then
		return
	end

	local needed = weapon.magazine - (stack.ammo or 0)
	local available = inventory:RemoveFromBag(player, weapon.ammo, needed)
	if available <= 0 then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Out of ammunition",
			body = (Items.get(weapon.ammo) or {}).name or weapon.ammo,
		})
		return
	end

	state.reloadingUntil = os.clock() + weapon.reload
	task.delay(weapon.reload, function()
		if state.equipped[state.activeSlot] == stack then
			stack.ammo = (stack.ammo or 0) + available
		end
	end)
	Net.fire(player, Remotes.ToClient.SOUND_CUE, { cue = "reload", volume = 0.7 })
end

function CombatService:Melee(player: Player)
	local playerService = Registry.get("PlayerService")
	local inventory = Registry.get("InventoryService")
	local state = playerService:GetState(player)
	local root = playerService:GetRootPart(player)
	if not state or not root then
		return
	end

	local stack, weapon = inventory:GetActiveWeapon(player)
	if not stack or not weapon then
		-- Bare hands still count for something.
		weapon = { damage = 12, swing = 1, reach = 6, armorPierce = 0, slot = "melee" }
	end
	if weapon.slot ~= "melee" then
		return
	end

	local now = os.clock()
	if now - state.lastFireAt < (weapon.swing or 1) then
		return
	end
	state.lastFireAt = now
	playerService:AddPresence(player, GameConfig.Presence.Melee)

	raycastParams.FilterDescendantsInstances = { player.Character }
	local result = workspace:Raycast(
		root.Position,
		root.CFrame.LookVector * (weapon.reach or 7),
		raycastParams
	)
	if not result then
		return
	end

	local hitModel, hitHumanoid = characterOf(result.Instance)
	if not hitModel or not hitHumanoid then
		return
	end

	local victim = Players:GetPlayerFromCharacter(hitModel)
	if victim and victim ~= player then
		CombatService:DamagePlayer(victim, {
			amount = weapon.damage,
			attackerUserId = player.UserId,
			attackerName = player.DisplayName,
			weaponId = stack and stack.id or nil,
			headshot = false,
			distance = (result.Position - root.Position).Magnitude,
		})
	elseif not victim then
		local npcService = Registry.find("NPCService")
		local stalker = Registry.find("StalkerService")
		if stalker and stalker:IsStalker(hitModel) then
			stalker:Damage(player, weapon.damage)
		elseif npcService then
			npcService:Damage(hitModel, player, weapon.damage)
		end
	end
end

-- ---------------------------------------------------------------------------
-- death
-- ---------------------------------------------------------------------------

--- Everything a death costs, in one place.
local function handleDeath(player: Player, character: Model)
	local playerService = Registry.get("PlayerService")
	local inventory = Registry.get("InventoryService")
	local loot = Registry.get("LootService")
	local data = Registry.get("DataService")

	local state = playerService:GetState(player)
	if not state then
		return
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local position = root and root.Position or Vector3.new(0, 10, 0)

	-- Your equipped weapon is progression, not loot: it comes back with you.
	local protected: { [string]: boolean } = {}
	if GameConfig.Death.KeepEquippedWeapon then
		for _, slot in ipairs({ "primary", "secondary", "melee" }) do
			local equipped = state.equipped[slot]
			if equipped and equipped.uid then
				protected[equipped.uid] = true
			end
		end
	end

	local dropped, kept = Inventory.splitForDeath(state.bag.slots, GameConfig.Death.BagDropRatio, protected)
	local droppedCash = math.floor(state.bag.cash * GameConfig.Death.CashDropRatio)

	state.bag.slots = kept
	state.bag.cash -= droppedCash

	if droppedCash > 0 then
		local cashStack = Inventory.makeStack("vl_cash_small", math.max(1, droppedCash // 850))
		if cashStack then
			table.insert(dropped, cashStack)
		end
	end

	local droppedValue = Inventory.value(dropped)
	if #dropped > 0 then
		loot:CreateDropBag(
			position,
			dropped,
			GameConfig.Death.DuffelLifetime,
			`{player.DisplayName}'s bag`
		)
	end

	local attribution = lastAttacker[player]
	local killer = attribution and os.clock() - attribution.at < 12 and attribution.attacker or nil

	data:Update(player, function(profile)
		profile.stats.deaths += 1
	end)

	if killer and killer ~= player then
		local killerName = killer.DisplayName
		data:Update(killer, function(profile)
			profile.stats.playerKills += 1
			profile.xp += Progression.XpRewards.killPlayer
		end)
		Net.fire(killer, Remotes.ToClient.NOTIFY, {
			kind = "good",
			title = `Killed {player.DisplayName}`,
			body = droppedValue > 0 and `They dropped {Format.money(droppedValue)}. Go and get it.` or "",
		})
		Net.fireAll(Remotes.ToClient.KILL_FEED, {
			killer = killerName,
			victim = player.DisplayName,
			weapon = attribution and attribution.weaponId or nil,
			value = droppedValue,
		})
	else
		Net.fireAll(Remotes.ToClient.KILL_FEED, {
			killer = nil,
			victim = player.DisplayName,
			weapon = nil,
			value = droppedValue,
		})
	end

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "bad",
		title = "YOU DIED",
		body = droppedValue > 0
			and `You dropped {Format.money(droppedValue)}. Your stash, bank and hideout are untouched.`
			or "Your stash, bank and hideout are untouched.",
	})

	CombatService.PlayerKilled:Fire(player, killer, droppedValue)
	lastAttacker[player] = nil

	local cycle = Registry.find("CycleService")
	if cycle and not cycle:RespawnAllowed() then
		Net.fire(player, Remotes.ToClient.SPECTATE, { until_ = cycle:TimeRemaining() })
	else
		task.delay(GameConfig.Combat.RespawnDelay, function()
			if player.Parent then
				playerService:Spawn(player)
			end
		end)
	end
end

--- Runs the bleedout timers. A downed player nobody reaches dies.
function CombatService:Step()
	local playerService = Registry.find("PlayerService")
	if not playerService then
		return
	end
	local now = os.clock()

	for target, entry in pairs(downed) do
		local character = target.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			downed[target] = nil
			continue
		end
		if now >= entry.until_ then
			downed[target] = nil
			local state = playerService:GetState(target)
			if state then
				state.downedUntil = nil
			end
			humanoid.Health = 0
		end
	end
end

--- Revives a downed crewmate standing next to you. Returns false if there is
--- nobody in reach, so the trauma kit is not consumed.
function CombatService:ReviveNearby(player: Player): boolean
	local playerService = Registry.get("PlayerService")
	local root = playerService:GetRootPart(player)
	if not root then
		return false
	end

	for target, entry in pairs(downed) do
		local targetRoot = playerService:GetRootPart(target)
		if targetRoot and (targetRoot.Position - root.Position).Magnitude < 12 then
			downed[target] = nil
			local targetState = playerService:GetState(target)
			if targetState then
				targetState.downedUntil = nil
			end
			local character = target.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid.Health = humanoid.MaxHealth * 0.45
			end
			local data = Registry.get("DataService")
			data:Update(player, function(profile)
				profile.xp += Progression.XpRewards.revive
			end)
			Net.fire(target, Remotes.ToClient.NOTIFY, {
				kind = "good",
				title = "Back on your feet",
				body = `{player.DisplayName} pulled you up.`,
			})
			log:debug(`{player.Name} revived {target.Name}`)
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------------------

function CombatService:Init()
	Net.on(Remotes.ToServer.FIRE_WEAPON, function(player: Player, direction: any)
		CombatService:Fire(player, direction)
	end)
	Net.on(Remotes.ToServer.RELOAD, function(player: Player)
		CombatService:Reload(player)
	end)
	Net.on(Remotes.ToServer.MELEE, function(player: Player)
		CombatService:Melee(player)
	end)

	-- The fastest weapon in the game is 780 rpm = 13/s; the budget allows a
	-- little headroom for burst latency and no more.
	Net.setLimit(Remotes.ToServer.FIRE_WEAPON, 16, 24)
	Net.setLimit(Remotes.ToServer.RELOAD, 3, 6)
	Net.setLimit(Remotes.ToServer.MELEE, 4, 8)
end

function CombatService:Start()
	local playerService = Registry.get("PlayerService")
	playerService.PlayerDied:Connect(handleDeath)

	Players.PlayerRemoving:Connect(function(player)
		lastAttacker[player] = nil
		downed[player] = nil
	end)
end

return CombatService
