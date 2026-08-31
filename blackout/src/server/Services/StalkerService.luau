--!strict
--[[
	StalkerService — the thing in the dark.

	It is one entity per server and it is not a boss fight. The design goal is
	the sentence players say afterwards: "I heard footsteps behind me, I turned
	around, there was nothing there, and then my flashlight started flickering."

	So the behaviour is built in stages, and most players only ever experience
	the first two:

	    WATCHING    it exists somewhere near the loudest player, unseen
	    STALKING    cues only: footsteps, breathing, a flickering light
	    COMMITTED   it closes, fast, and it is now a real threat
	    RETREATING  hurt enough, it leaves, and comes back tomorrow night

	It navigates by presence, exactly like the NPC factions do, so the counter-
	play is legible without a tutorial: turn the light off, stop sprinting, and
	it goes and finds somebody louder.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Rng = require(Blackout.Lib.Rng)
local Signal = require(Blackout.Lib.Signal)
local Trove = require(Blackout.Lib.Trove)

local NpcKit = require(script.Parent.Parent.World.NpcKit)
local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("StalkerService")

local StalkerConfig = Config.Game.Stalker
local StalkerStats = Config.Enemies.Stalker
local Progression = Config.Progression

local StalkerService = {
	Name = "StalkerService",
	Priority = 70,
}

StalkerService.Spawned = Signal.new()
StalkerService.Retreated = Signal.new()

type Mode = "watching" | "stalking" | "committed" | "retreating"

local rig: NpcKit.Rig? = nil
local trove: any = nil
local mode: Mode = "watching"
local target: Player? = nil
local health = StalkerStats.health
local nextCueAt = 0
local nextAttackAt = 0
local lastTargetSwitch = 0
local retreatUntil = 0
local damageCredit: { [Player]: number } = {}
local rng = Rng.new()

-- ---------------------------------------------------------------------------

local function isActive(): boolean
	return rig ~= nil and rig.model.Parent ~= nil
end

--- Cues are sent only to the target. Everyone else's night stays quiet, which
--- is what makes being the target feel personal.
local function sendCue(kind: string)
	if not target or not target.Parent then
		return
	end
	local playerService = Registry.get("PlayerService")
	local root = playerService:GetRootPart(target)
	local position = rig and rig.root.Position or (root and root.Position)
	if not position then
		return
	end

	Net.fireUnreliable(target, Remotes.ToClient.STALKER_CUE, {
		kind = kind,
		position = { position.X, position.Y, position.Z },
		distance = root and (root.Position - position).Magnitude or 0,
	})
end

--- Picks the loudest, brightest player in the city. Quiet players are simply
--- not considered.
local function pickTarget(): Player?
	local playerService = Registry.get("PlayerService")
	local ranked = playerService:RankByPresence(StalkerConfig.MinPresenceToHunt)
	if #ranked == 0 then
		return nil
	end
	-- Slight randomness among the top few, so it is not perfectly predictable.
	local pool = math.min(#ranked, 3)
	return ranked[rng:int(1, pool)].player
end

local function spawnNear(position: Vector3)
	if isActive() then
		return
	end

	local built = NpcKit.build({
		name = StalkerStats.name,
		color = Color3.fromRGB(18, 16, 20),
		headColor = Color3.fromRGB(26, 20, 24),
		health = StalkerStats.health,
		walkSpeed = StalkerConfig.StalkSpeed,
		scale = 1.25,
		glowEyes = true,
	})
	rig = built
	health = StalkerStats.health
	damageCredit = {}
	mode = "watching"

	trove = Trove.new()
	trove:Add(built.model)

	-- It arrives behind you, out of sight, at stalking distance.
	local angle = rng:number(0, math.pi * 2)
	local offset = Vector3.new(math.cos(angle), 0, math.sin(angle)) * StalkerConfig.StalkDistance
	built.model:PivotTo(CFrame.new(position + offset + Vector3.new(0, 4, 0)))
	built.model.Parent = workspace

	built.humanoid.DisplayName = ""
	built.humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

	StalkerService.Spawned:Fire(position)
	log:info("stalker active")
end

local function retreat()
	if not isActive() then
		return
	end
	mode = "retreating"
	retreatUntil = os.clock() + StalkerStats.retreatDuration

	if target then
		Net.fire(target, Remotes.ToClient.ALERT, {
			kind = "stalker",
			title = "IT LEFT",
			body = "You hurt it enough that it went back down. It will be back.",
			duration = 6,
		})
	end

	-- Whoever hurt it most gets the credit, but nobody ever kills it.
	local best: Player? = nil
	local bestDamage = 0
	for player, damage in pairs(damageCredit) do
		if damage > bestDamage then
			best, bestDamage = player, damage
		end
	end
	if best and best.Parent then
		local data = Registry.get("DataService")
		data:Update(best, function(profile)
			profile.xp += StalkerStats.xp
		end)
		Net.fire(best, Remotes.ToClient.NOTIFY, {
			kind = "rare",
			title = "You drove it off",
			body = `+{StalkerStats.xp} XP. Nobody has ever killed it.`,
		})
	end

	StalkerService.Retreated:Fire()

	if trove then
		trove:Destroy()
		trove = nil
	end
	rig = nil
	target = nil
	log:info("stalker retreated")
end

function StalkerService:Despawn()
	if trove then
		trove:Destroy()
		trove = nil
	end
	rig = nil
	target = nil
	mode = "watching"
end

-- ---------------------------------------------------------------------------

function StalkerService:IsStalker(model: Model): boolean
	return rig ~= nil and rig.model == model
end

function StalkerService:IsActive(): boolean
	return isActive()
end

function StalkerService:Damage(attacker: Player, amount: number)
	if not isActive() then
		return
	end
	local mitigated = amount * (1 - StalkerStats.armor)
	health -= mitigated
	damageCredit[attacker] = (damageCredit[attacker] or 0) + mitigated

	if rig then
		rig.humanoid.Health = math.max(1, health)
	end

	-- Being shot makes it commit to whoever shot it.
	target = attacker
	mode = "committed"
	if rig then
		rig.humanoid.WalkSpeed = StalkerConfig.Speed
	end

	if health <= StalkerStats.health * StalkerStats.retreatAtHealthFraction then
		retreat()
	end
end

-- ---------------------------------------------------------------------------

function StalkerService:Step()
	local cycle = Registry.find("CycleService")
	local playerService = Registry.get("PlayerService")
	if not cycle then
		return
	end

	local now = os.clock()

	-- Should it be here at all?
	local shouldBeActive = (cycle:GetPhase() == "night" and StalkerConfig.ActiveDuringNight)
		or (cycle:IsBlackout() and StalkerConfig.ActiveDuringBlackout)

	if not shouldBeActive then
		if isActive() and StalkerConfig.DespawnAtDawn then
			StalkerService:Despawn()
		end
		return
	end

	if now < retreatUntil then
		return
	end

	if not isActive() then
		-- Give players a minute of darkness before anything joins them in it.
		local elapsed = cycle:GetState().duration - cycle:TimeRemaining()
		if elapsed < StalkerConfig.SpawnDelayIntoNight then
			return
		end
		local candidate = pickTarget()
		if not candidate then
			return
		end
		local root = playerService:GetRootPart(candidate)
		if not root then
			return
		end
		target = candidate
		spawnNear(root.Position)
		return
	end

	local built = rig :: NpcKit.Rig

	-- Re-target occasionally: it always goes to the loudest player.
	if now - lastTargetSwitch > 8 then
		lastTargetSwitch = now
		local candidate = pickTarget()
		if candidate and candidate ~= target then
			target = candidate
			mode = "stalking"
		elseif not candidate then
			-- Everyone went quiet. It loses interest and leaves.
			StalkerService:Despawn()
			return
		end
	end

	if not target or not target.Parent then
		target = pickTarget()
		return
	end

	local targetRoot = playerService:GetRootPart(target)
	local character = target.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not targetRoot or not humanoid or humanoid.Health <= 0 then
		target = nil
		return
	end

	local distance = (targetRoot.Position - built.root.Position).Magnitude
	local presence = playerService:GetPresence(target)

	-- ------------------------------------------------------------- mode
	if mode ~= "committed" then
		if presence >= StalkerConfig.MinPresenceToHunt * 2 and distance < StalkerConfig.CommitDistance then
			mode = "committed"
			built.humanoid.WalkSpeed = StalkerConfig.Speed
			sendCue("commit")
			Net.fire(target, Remotes.ToClient.SOUND_CUE, { cue = "stalker_scream", volume = 1 })
		else
			mode = "stalking"
			built.humanoid.WalkSpeed = StalkerConfig.StalkSpeed
		end
	elseif presence < StalkerConfig.MinPresenceToHunt and distance > StalkerConfig.StalkDistance then
		-- Went quiet and got away with it.
		mode = "stalking"
		built.humanoid.WalkSpeed = StalkerConfig.StalkSpeed
	end

	-- ------------------------------------------------------------ movement
	if mode == "committed" then
		built.humanoid:MoveTo(targetRoot.Position)

		if distance < 7 and now >= nextAttackAt then
			nextAttackAt = now + StalkerConfig.AttackCooldown
			local combat = Registry.get("CombatService")
			combat:DamagePlayer(target, {
				amount = StalkerConfig.AttackDamage,
				attackerUserId = nil,
				attackerName = StalkerStats.name,
				weaponId = nil,
				headshot = false,
				distance = distance,
			})
			sendCue("attack")
		end
	else
		-- Stalking: hold at range, circling, staying at the edge of vision.
		local desired = StalkerConfig.StalkDistance
		local toTarget = (targetRoot.Position - built.root.Position)
		if toTarget.Magnitude > desired * 1.4 then
			built.humanoid:MoveTo(targetRoot.Position)
		elseif toTarget.Magnitude < desired * 0.7 then
			built.humanoid:MoveTo(built.root.Position - toTarget.Unit * 30)
		else
			local side = Vector3.new(-toTarget.Z, 0, toTarget.X).Unit
			built.humanoid:MoveTo(built.root.Position + side * 20)
		end
	end

	-- ---------------------------------------------------------------- cues
	if now >= nextCueAt then
		nextCueAt = now + rng:number(StalkerConfig.CueInterval[1], StalkerConfig.CueInterval[2])
		local cue = rng:pick({ "footsteps", "breath", "footsteps", "scrape" })
		sendCue(cue)

		-- The flashlight flicker. Nothing mechanical happens; it is entirely
		-- there to make the player doubt what they just heard.
		local state = playerService:GetState(target)
		if state and state.flashlightOn and rng:chance(StalkerConfig.LightFlickerChance) then
			sendCue("flicker")
		end
	end
end

function StalkerService:Init() end

function StalkerService:Start()
	local cycle = Registry.get("CycleService")

	cycle.PhaseChanged:Connect(function(phase: string)
		if phase == "dawn" or phase == "day" then
			StalkerService:Despawn()
			retreatUntil = 0
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		if target == player then
			target = nil
		end
		damageCredit[player] = nil
	end)

	log:info("stalker service armed")
end

return StalkerService
