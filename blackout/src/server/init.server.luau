--!strict
--[[
	BLACKOUT — server entry point.

	Boot order matters and is expressed as a Priority number on each service:

	    10  DataService        persistence must exist before anything reads it
	    15  WorldService       the city must exist before things are placed in it
	    20  CycleService       the clock drives most other systems
	    25+ gameplay services
	    105 AntiCheatService   watches everything, so it starts last

	Each service gets Init() (wire up internal state, register remotes) for all
	services, then Start() (talk to other services, begin loops) for all
	services. Nothing may call into another service during Init.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)

local Registry = require(script.Registry)

local log = Log.new("Boot")

local startClock = os.clock()
log:info(`BLACKOUT v{Config.Game.Version} starting \u{2014} "The city went dark. You didn't."`)

-- ---------------------------------------------------------------------------
-- collect
-- ---------------------------------------------------------------------------

type Service = {
	Name: string,
	Priority: number,
	Init: ((any) -> ())?,
	Start: ((any) -> ())?,
}

local services: { Service } = {}

for _, module in ipairs(script.Services:GetChildren()) do
	if module:IsA("ModuleScript") then
		local ok, service = pcall(require, module)
		if not ok then
			log:error(`failed to require {module.Name}: {service}`)
			continue
		end
		if typeof(service) ~= "table" then
			log:error(`{module.Name} did not return a table`)
			continue
		end
		service.Name = service.Name or module.Name
		service.Priority = service.Priority or 50
		table.insert(services, service)
		Registry.register(service.Name, service)
	end
end

table.sort(services, function(a, b)
	if a.Priority == b.Priority then
		return a.Name < b.Name
	end
	return a.Priority < b.Priority
end)

-- ---------------------------------------------------------------------------
-- init
-- ---------------------------------------------------------------------------

for _, service in ipairs(services) do
	if service.Init then
		local ok, err = pcall(service.Init, service)
		if not ok then
			log:error(`{service.Name}:Init() failed: {err}`)
		end
	end
end

log:debug(`initialised {#services} services`)

-- ---------------------------------------------------------------------------
-- start
-- ---------------------------------------------------------------------------

for _, service in ipairs(services) do
	if service.Start then
		local ok, err = pcall(service.Start, service)
		if not ok then
			log:error(`{service.Name}:Start() failed: {err}`)
		end
	end
end

log:info(
	`ready in {string.format("%.2f", os.clock() - startClock)}s `
		.. `({#services} services, {#Players:GetPlayers()} players connected)`
)

-- A single heartbeat driver. Services that need per-frame work expose
-- `Step(dt)`; one connection is cheaper and easier to profile than twenty.
local stepping: { Service & { Step: (any, number) -> () } } = {}
for _, service in ipairs(services) do
	if (service :: any).Step then
		table.insert(stepping, service :: any)
	end
end

RunService.Heartbeat:Connect(function(deltaTime)
	for _, service in ipairs(stepping) do
		local ok, err = pcall(service.Step, service, deltaTime)
		if not ok then
			log:error(`{service.Name}:Step() errored: {err}`)
		end
	end
end)
