--!strict
--[[
	CycleService — the round clock, and the single source of truth for what
	time it is in the city.

	    DAY (15m)  ->  DUSK (60s siren)  ->  NIGHT (8m)  ->  DAWN (45s)  ->  DAY
	                                     every 3rd day, NIGHT is replaced by
	                                     BLACKOUT (20m): no safe zone, no
	                                     respawn, no shops, and the doors of
	                                     the facility unlock.

	Other services subscribe to PhaseChanged rather than running their own
	timers, so everything in the game turns over on exactly the same frame:
	the lights go out, the NPC budget changes, the Stalker wakes up and the
	Black Box rolls, all at once.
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

local log = Log.new("CycleService")

local CycleService = {
	Name = "CycleService",
	Priority = 20,
}

--- Fires (phase, state) the instant the phase changes.
CycleService.PhaseChanged = Signal.new()
--- Fires (dayNumber) at the start of each new day.
CycleService.DayStarted = Signal.new()

local state: Types.PhaseState = {
	phase = "day",
	day = 1,
	startedAt = 0,
	duration = 0,
	nextBlackoutInDays = Config.Game.Cycle.BlackoutEveryDays,
}

local phaseThread: thread? = nil

-- ---------------------------------------------------------------------------

local function timeScale(): number
	return Config.Game.Debug.FastCycle and 0.05 or 1
end

local function durationFor(phase: Types.Phase): number
	local cycle = Config.Game.Cycle
	local base = if phase == "day"
		then cycle.DayDuration
		elseif phase == "dusk" then cycle.DuskDuration
		elseif phase == "night" then cycle.NightDuration
		elseif phase == "dawn" then cycle.DawnDuration
		else cycle.BlackoutDuration
	return base * timeScale()
end

local function broadcast()
	Net.fireAll(Remotes.ToClient.PHASE_CHANGED, {
		phase = state.phase,
		day = state.day,
		duration = state.duration,
		remaining = CycleService:TimeRemaining(),
		clockTime = Config.Game.Cycle.ClockTime[
			(state.phase:sub(1, 1):upper() .. state.phase:sub(2)) :: any
		] or 12,
		nextBlackoutInDays = state.nextBlackoutInDays,
	})
end

--- Applies everything that should change the moment a phase begins.
local function applyPhase(phase: Types.Phase)
	local world = Registry.get("WorldService")

	state.phase = phase
	state.startedAt = os.clock()
	state.duration = durationFor(phase)

	if phase == "day" then
		world:SetPower(nil, true)
		Net.fireAll(Remotes.ToClient.ALERT, {
			kind = "day",
			title = `DAY {state.day}`,
			body = "The grid is up. You have fifteen minutes.",
			duration = 5,
		})
	elseif phase == "dusk" then
		Net.fireAll(Remotes.ToClient.ALERT, {
			kind = "warning",
			title = "POWER FAILURE IN 60 SECONDS",
			body = "Reach the safe zone, or decide that you would rather not.",
			duration = 8,
		})
		Net.fireAll(Remotes.ToClient.SOUND_CUE, { cue = "siren", volume = 1 })
	elseif phase == "night" then
		-- Downtown and Industrial always lose the grid at night. The Suburbs
		-- keep a handful of lights, which is exactly why they are safer.
		world:SetPower("downtown", false)
		world:SetPower("industrial", false)
		world:SetPower("military", false)
		Net.fireAll(Remotes.ToClient.ALERT, {
			kind = "night",
			title = "THE CITY IS DARK",
			body = "Lights give you away. So does running.",
			duration = 6,
		})
	elseif phase == "blackout" then
		world:SetPower(nil, false)
		Net.fireAll(Remotes.ToClient.ALERT, {
			kind = "blackout",
			title = "TOTAL BLACKOUT",
			body = "No safe zone. No respawns. Twenty minutes. Stay alive.",
			duration = 12,
		})
		Net.fireAll(Remotes.ToClient.SOUND_CUE, { cue = "blackout", volume = 1 })
	elseif phase == "dawn" then
		world:SetPower(nil, true)
		Net.fireAll(Remotes.ToClient.ALERT, {
			kind = "dawn",
			title = "POWER RESTORED",
			body = "Whatever was out there has gone back down.",
			duration = 5,
		})
	end

	broadcast()
	CycleService.PhaseChanged:Fire(phase, state)
	log:info(`day {state.day}: {phase} ({math.floor(state.duration)}s)`)
end

--- The phase machine. One thread, one place where the order is expressed.
local function runCycle()
	while true do
		applyPhase("day")
		task.wait(state.duration)

		applyPhase("dusk")
		task.wait(state.duration)

		local isBlackoutNight = state.nextBlackoutInDays <= 1
		if isBlackoutNight then
			applyPhase("blackout")
			task.wait(state.duration)
			state.nextBlackoutInDays = Config.Game.Cycle.BlackoutEveryDays
		else
			applyPhase("night")
			task.wait(state.duration)
			state.nextBlackoutInDays -= 1
		end

		applyPhase("dawn")
		task.wait(state.duration)

		state.day += 1
		CycleService.DayStarted:Fire(state.day)
	end
end

-- ---------------------------------------------------------------------------
-- queries
-- ---------------------------------------------------------------------------

function CycleService:GetPhase(): Types.Phase
	return state.phase
end

function CycleService:GetState(): Types.PhaseState
	return state
end

function CycleService:GetDay(): number
	return state.day
end

function CycleService:TimeRemaining(): number
	return math.max(0, state.duration - (os.clock() - state.startedAt))
end

--- True when the city is dark enough for night rules: NPC budgets rise, the
--- Stalker hunts, and lights are a liability.
function CycleService:IsDark(): boolean
	return state.phase == "night" or state.phase == "blackout"
end

function CycleService:IsBlackout(): boolean
	return state.phase == "blackout"
end

--- During a Total Blackout the safe zone does not exist.
function CycleService:SafeZoneActive(): boolean
	return state.phase ~= "blackout"
end

function CycleService:RespawnAllowed(): boolean
	return state.phase ~= "blackout"
end

--- Loot value multiplier for the current phase and district.
function CycleService:LootMultiplier(districtId: string): number
	local district = Config.Districts.ById[districtId]
	if not district then
		return 1
	end
	if state.phase == "blackout" then
		return district.nightMultiplier * 1.5
	elseif state.phase == "night" then
		return district.nightMultiplier
	end
	return 1
end

--- Admin/testing hook: jump straight to a phase.
function CycleService:ForcePhase(phase: Types.Phase)
	if phaseThread then
		task.cancel(phaseThread)
	end
	applyPhase(phase)
	phaseThread = task.spawn(function()
		task.wait(state.duration)
		runCycle()
	end)
end

-- ---------------------------------------------------------------------------

--- Sends the current clock to one player. PlayerService calls this when a
--- client reports READY: the READY route has a single owner, and services that
--- need to react to it are called from there rather than registering a second
--- handler for the same route (Net.on replaces, it does not stack).
function CycleService:SendTo(player: Player)
	Net.fire(player, Remotes.ToClient.PHASE_CHANGED, {
		phase = state.phase,
		day = state.day,
		duration = state.duration,
		remaining = CycleService:TimeRemaining(),
		clockTime = Config.Game.Cycle.ClockTime[
			(state.phase:sub(1, 1):upper() .. state.phase:sub(2)) :: any
		] or 12,
		nextBlackoutInDays = state.nextBlackoutInDays,
	})
end

function CycleService:Init() end

function CycleService:Start()
	phaseThread = task.spawn(runCycle)

	-- Keep the engine's own clock roughly in step so shadows and skyboxes
	-- match the phase. The client tweens finer detail locally.
	task.spawn(function()
		while true do
			local Lighting = game:GetService("Lighting")
			local target = Config.Game.Cycle.ClockTime[
				(state.phase:sub(1, 1):upper() .. state.phase:sub(2)) :: any
			] or 12
			Lighting.ClockTime = target
			task.wait(2)
		end
	end)

	Players.PlayerAdded:Connect(function()
		task.delay(1, broadcast)
	end)
end

return CycleService
