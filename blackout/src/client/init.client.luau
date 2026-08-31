--!strict
--[[
	BLACKOUT — client entry point.

	Mirrors the server's bootstrap: every module in Controllers gets Init()
	then Start(), in priority order, and anything exposing Step(dt) is driven
	from a single RenderStepped connection.

	The client's job is narrow on purpose: draw what the server says, collect
	input, and make the city feel like a place. It owns no game state.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.State)

local log = Log.new("Client")
local player = Players.LocalPlayer

log:info(`BLACKOUT v{Config.Game.Version} client starting`)

type Controller = {
	Name: string,
	Priority: number,
	Init: ((any) -> ())?,
	Start: ((any) -> ())?,
	Step: ((any, number) -> ())?,
}

local controllers: { Controller } = {}
local byName: { [string]: Controller } = {}

for _, module in ipairs(script.Controllers:GetChildren()) do
	if module:IsA("ModuleScript") then
		local ok, controller = pcall(require, module)
		if not ok then
			log:error(`failed to require {module.Name}: {controller}`)
			continue
		end
		controller.Name = controller.Name or module.Name
		controller.Priority = controller.Priority or 50
		table.insert(controllers, controller)
		byName[controller.Name] = controller
	end
end

table.sort(controllers, function(a, b)
	if a.Priority == b.Priority then
		return a.Name < b.Name
	end
	return a.Priority < b.Priority
end)

--- Controllers look each other up by name for the rare cross-talk (the HUD
--- opening the menu, for example).
_G.BlackoutControllers = byName

for _, controller in ipairs(controllers) do
	if controller.Init then
		local ok, err = pcall(controller.Init, controller)
		if not ok then
			log:error(`{controller.Name}:Init() failed: {err}`)
		end
	end
end

for _, controller in ipairs(controllers) do
	if controller.Start then
		local ok, err = pcall(controller.Start, controller)
		if not ok then
			log:error(`{controller.Name}:Start() failed: {err}`)
		end
	end
end

-- ---------------------------------------------------------------------------
-- shared replication handlers
-- ---------------------------------------------------------------------------

Net.on(Remotes.ToClient.PROFILE_SYNC, function(profile)
	State.profile = profile
	State.ProfileChanged:Fire(profile)
end)

Net.on(Remotes.ToClient.PROFILE_PATCH, function(patch)
	State.patchProfile(patch)
end)

Net.on(Remotes.ToClient.BAG_SYNC, function(payload)
	for key, value in pairs(payload) do
		(State.bag :: any)[key] = value
	end
	State.BagChanged:Fire(State.bag)
end)

Net.on(Remotes.ToClient.PHASE_CHANGED, function(payload)
	State.phase.phase = payload.phase
	State.phase.day = payload.day
	State.phase.duration = payload.duration
	State.phase.remaining = payload.remaining
	State.phase.clockTime = payload.clockTime
	State.phase.nextBlackoutInDays = payload.nextBlackoutInDays
	State.phase.receivedAt = os.clock()
	State.PhaseChanged:Fire(State.phase)
end)

Net.on(Remotes.ToClient.POWER_CHANGED, function(districtId, powered)
	if districtId then
		State.power[districtId] = powered
	else
		for _, district in ipairs(Config.Districts.List) do
			State.power[district.id] = powered
		end
	end
	State.PowerChanged:Fire(districtId, powered)
end)

Net.on(Remotes.ToClient.LORE_SYNC, function(payload)
	State.lore = payload
	State.LoreChanged:Fire(payload)
end)

Net.on(Remotes.ToClient.CREW_SYNC, function(payload)
	State.crew = payload
	State.CrewChanged:Fire(payload)
end)

Net.on(Remotes.ToClient.MISSION_SYNC, function(payload)
	State.missions = payload
	State.MissionsChanged:Fire(payload)
end)

Net.on(Remotes.ToClient.HIDEOUT_SYNC, function(payload)
	State.hideout = payload
	State.HideoutChanged:Fire(payload)
end)

Net.on(Remotes.ToClient.VEHICLE_SYNC, function(payload)
	State.vehicle = payload
	State.VehicleChanged:Fire(payload)
end)

Net.on(Remotes.ToClient.BLACK_BOX, function(payload)
	State.blackBox = payload
	State.BlackBoxChanged:Fire(payload)
end)

-- ---------------------------------------------------------------------------

local stepping: { Controller } = {}
for _, controller in ipairs(controllers) do
	if controller.Step then
		table.insert(stepping, controller)
	end
end

RunService.RenderStepped:Connect(function(deltaTime)
	for _, controller in ipairs(stepping) do
		local ok, err = pcall((controller.Step :: any), controller, deltaTime)
		if not ok then
			log:error(`{controller.Name}:Step() errored: {err}`)
		end
	end
end)

-- Fetch the static world description once, then tell the server we are ready
-- to be spawned. The server will not place a character before this.
task.spawn(function()
	State.world = Net.invoke(Remotes.Request.GET_WORLD_SEED)
	State.profile = Net.invoke(Remotes.Request.GET_PROFILE) or State.profile
	if State.profile then
		State.ProfileChanged:Fire(State.profile)
	end
	Net.send(Remotes.ToServer.READY)
	log:info(`ready ({#controllers} controllers, seed {State.world and State.world.seed or "?"})`)
end)

player.CharacterAdded:Connect(function()
	-- Camera and control settings are reapplied per character, because the
	-- engine resets some of them on respawn.
	task.defer(function()
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.AutoRotate = true
		end
	end)
end)
