--!strict
--[[
	State — the client's replica of everything the server has told it.

	Controllers never talk to each other. They read from here and subscribe to
	its signals, which means a screen can be added or removed without touching
	anything else, and there is exactly one answer to "what is the player's
	current phase / bag / crew".

	Nothing in here is authoritative. It is a display cache: if it disagrees
	with the server, the server is right and the next sync will say so.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Signal = require(Blackout.Lib.Signal)
local Types = require(Blackout.Types)

local State = {}

-- ---------------------------------------------------------------------------
-- data
-- ---------------------------------------------------------------------------

State.profile = nil :: any
State.bag = {
	slots = {} :: { Types.Stack },
	cash = 0,
	equipped = {} :: { [string]: Types.Stack? },
	carry = 30,
	stamina = 100,
	presence = 0,
	battery = 0,
	district = nil :: string?,
	safe = true,
}

State.phase = {
	phase = "day" :: string,
	day = 1,
	duration = 0,
	remaining = 0,
	clockTime = 12,
	nextBlackoutInDays = 3,
	receivedAt = 0,
}

State.power = {} :: { [string]: boolean }
State.lore = nil :: any
State.crew = nil :: any
State.missions = { active = {}, offers = {} }
State.hideout = { inside = false, tier = 1 }
State.vehicle = nil :: any
State.world = nil :: any -- seed, extraction points, safe zone
State.extraction = nil :: any
State.blackBox = nil :: any

--- Set while a container window is open, so the inventory screen knows to
--- render the loot side.
State.openContainer = nil :: any

-- ---------------------------------------------------------------------------
-- signals
-- ---------------------------------------------------------------------------

State.ProfileChanged = Signal.new()
State.BagChanged = Signal.new()
State.PhaseChanged = Signal.new()
State.PowerChanged = Signal.new()
State.LoreChanged = Signal.new()
State.CrewChanged = Signal.new()
State.MissionsChanged = Signal.new()
State.HideoutChanged = Signal.new()
State.VehicleChanged = Signal.new()
State.ContainerChanged = Signal.new()
State.ExtractionChanged = Signal.new()
State.BlackBoxChanged = Signal.new()

-- ---------------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------------

--- Seconds left in the current phase, interpolated from the last sync so the
--- HUD timer counts down smoothly instead of ticking once per server message.
function State.phaseRemaining(): number
	if State.phase.receivedAt == 0 then
		return State.phase.remaining
	end
	return math.max(0, State.phase.remaining - (os.clock() - State.phase.receivedAt))
end

function State.isDark(): boolean
	return State.phase.phase == "night" or State.phase.phase == "blackout"
end

function State.isBlackout(): boolean
	return State.phase.phase == "blackout"
end

function State.bagWeight(): number
	local Config = require(Blackout.Config)
	local total = 0
	for _, stack in ipairs(State.bag.slots) do
		total += Config.Items.stackWeight(stack.id, stack.count)
	end
	return total
end

function State.bagValue(): number
	local Config = require(Blackout.Config)
	local total = State.bag.cash
	for _, stack in ipairs(State.bag.slots) do
		total += Config.Items.stackValue(stack.id, stack.count)
	end
	return total
end

function State.level(): number
	local Config = require(Blackout.Config)
	if not State.profile then
		return 1
	end
	local level = Config.Progression.resolve(State.profile.xp or 0)
	return level
end

--- Merges a shallow patch into the cached profile.
function State.patchProfile(patch: { [string]: any })
	if not State.profile then
		return
	end
	for key, value in pairs(patch) do
		State.profile[key] = value
	end
	State.ProfileChanged:Fire(State.profile)
end

return State
