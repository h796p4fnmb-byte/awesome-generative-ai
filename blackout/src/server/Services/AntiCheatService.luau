--!strict
--[[
	AntiCheatService — server-side sanity checks.

	The real defence in BLACKOUT is architectural: the client never owns state.
	It cannot grant itself an item, decide it hit someone, or tell the server
	how much money it has. This service catches the remaining category —
	movement and traffic that the server cannot make impossible, only implausible.

	Design stance: flags accumulate and decay. One anomaly is a bad connection.
	A steady stream of them is not, and only then does anything happen, because
	kicking a legitimate player with 400ms ping is worse than tolerating a
	slightly fast one for ten seconds.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("AntiCheatService")

local AntiCheatService = {
	Name = "AntiCheatService",
	Priority = 105,
}

local FLAG_KICK_THRESHOLD = 14
local FLAG_DECAY_PER_SECOND = 0.35
local CHECK_INTERVAL = 1

--- Tolerance above the fastest legal speed, to absorb latency, physics
--- launches, vehicles and lifts.
local SPEED_TOLERANCE = 2.6
local TELEPORT_DISTANCE = 260

local flags: { [Player]: number } = {}
local lastSample: { [Player]: { position: Vector3, at: number } } = {}

-- ---------------------------------------------------------------------------

local function addFlag(player: Player, amount: number, reason: string)
	flags[player] = (flags[player] or 0) + amount
	log:warn(`{player.Name} +{amount} flag ({reason}) -> {string.format("%.1f", flags[player])}`)

	if flags[player] >= FLAG_KICK_THRESHOLD then
		log:error(`kicking {player.Name}: {reason}`)
		player:Kick("Disconnected: the server could not verify your client's movement.")
	end
end

local function check(player: Player)
	local playerService = Registry.find("PlayerService")
	if not playerService then
		return
	end

	local state = playerService:GetState(player)
	local root = playerService:GetRootPart(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not state or not root or not humanoid or humanoid.Health <= 0 then
		lastSample[player] = nil
		return
	end

	-- A player in a vehicle, or one who just spawned, is exempt.
	if humanoid.SeatPart or os.clock() < state.spawnProtectedUntil then
		lastSample[player] = { position = root.Position, at = os.clock() }
		return
	end

	local sample = lastSample[player]
	local now = os.clock()
	if sample then
		local elapsed = now - sample.at
		local distance = (root.Position - sample.position).Magnitude

		if elapsed > 0.05 then
			local speed = distance / elapsed
			local allowed = math.max(humanoid.WalkSpeed, Config.Game.Movement.SprintSpeed) * SPEED_TOLERANCE

			if distance > TELEPORT_DISTANCE then
				-- A genuine teleport (hideout entry) resets the sample instead
				-- of flagging, so legitimate ones never look like cheating.
				local hideout = Registry.find("HideoutService")
				if not (hideout and hideout:IsInsideOwnHideout(player)) then
					addFlag(player, 4, `teleport {math.floor(distance)} studs`)
				end
			elseif speed > allowed then
				addFlag(player, 1.5, `speed {math.floor(speed)} > {math.floor(allowed)}`)
			end
		end
	end

	lastSample[player] = { position = root.Position, at = now }

	-- Flags decay: a player who stops doing it is left alone.
	if flags[player] then
		flags[player] = math.max(0, flags[player] - FLAG_DECAY_PER_SECOND * CHECK_INTERVAL)
	end
end

-- ---------------------------------------------------------------------------

function AntiCheatService:Init()
	-- Remote spam is the cheapest attack and the easiest to see. Net drops the
	-- traffic on its own; this only records who is generating it.
	Net.setThrottleReporter(function(player: Player, route: string)
		addFlag(player, 0.5, `remote flood on "{route}"`)
	end)
end

function AntiCheatService:Start()
	task.spawn(function()
		while true do
			task.wait(CHECK_INTERVAL)
			for _, player in ipairs(Players:GetPlayers()) do
				local ok, err = pcall(check, player)
				if not ok then
					log:error(`check failed for {player.Name}: {err}`)
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		flags[player] = nil
		lastSample[player] = nil
	end)

	log:info("anti-cheat watching")
end

return AntiCheatService
