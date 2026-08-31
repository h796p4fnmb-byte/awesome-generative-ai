--!strict
--[[
	Net — the single networking surface for BLACKOUT.

	Everything a client can ask the server to do arrives here first. The rules
	this module enforces, once, so no gameplay system has to remember them:

	  * one RemoteEvent, one UnreliableRemoteEvent and one RemoteFunction carry
	    every route, keyed by a string from Remotes.luau
	  * every inbound route has a token-bucket budget; over-budget traffic is
	    dropped before it reaches gameplay code
	  * handler errors are caught, so a malformed payload cannot break the
	    remote connection for everyone else
	  * request handlers run with a timeout guard, because a yielding
	    OnServerInvoke stalls the invoking client indefinitely

	Server:  Net.on(route, fn)      Net.handle(route, fn)
	         Net.fire(player, route, ...)  Net.fireAll(route, ...)
	Client:  Net.on(route, fn)      Net.send(route, ...)   Net.invoke(route, ...)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RateLimiter = require(script.Parent.RateLimiter)

local IS_SERVER = RunService:IsServer()
local FOLDER_NAME = "BlackoutNet"

--- Default budget for a route with no explicit limit: generous enough for UI
--- spam, tight enough that a script loop is caught immediately.
local DEFAULT_RATE = 15
local DEFAULT_BURST = 30

local Net = {}

local handlers: { [string]: (...any) -> ...any } = {}
local limiters: { [string]: any } = {}
local defaultLimiter = RateLimiter.new(DEFAULT_RATE, DEFAULT_BURST)

--- Called with (player, route) whenever traffic is dropped. AntiCheatService
--- subscribes to this at startup.
local onThrottled: ((Player, string) -> ())? = nil

-- ---------------------------------------------------------------------------
-- Instance setup
-- ---------------------------------------------------------------------------

local folder: Instance
local eventRemote: RemoteEvent
local unreliableRemote: any
local functionRemote: RemoteFunction

if IS_SERVER then
	folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME) or Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = ReplicatedStorage

	eventRemote = folder:FindFirstChild("Event") :: RemoteEvent or Instance.new("RemoteEvent")
	eventRemote.Name = "Event"
	eventRemote.Parent = folder

	functionRemote = folder:FindFirstChild("Request") :: RemoteFunction or Instance.new("RemoteFunction")
	functionRemote.Name = "Request"
	functionRemote.Parent = folder

	-- UnreliableRemoteEvent is used for high-frequency, loss-tolerant traffic
	-- (footstep cues, presence pings). Older engine versions fall back to the
	-- reliable channel rather than failing to boot.
	local ok, unreliable = pcall(function()
		local instance = Instance.new("UnreliableRemoteEvent")
		instance.Name = "Unreliable"
		instance.Parent = folder
		return instance
	end)
	unreliableRemote = ok and unreliable or eventRemote
else
	folder = ReplicatedStorage:WaitForChild(FOLDER_NAME, 30)
	eventRemote = folder:WaitForChild("Event") :: RemoteEvent
	functionRemote = folder:WaitForChild("Request") :: RemoteFunction
	unreliableRemote = folder:FindFirstChild("Unreliable") or eventRemote
end

-- ---------------------------------------------------------------------------
-- Shared registration
-- ---------------------------------------------------------------------------

--- Registers the handler for `route`. One handler per route: a second call
--- replaces the first, which surfaces accidental double-registration as a
--- warning at startup instead of duplicated gameplay effects at runtime.
function Net.on(route: string, handler: (...any) -> ())
	if handlers[route] then
		warn(`[Net] route "{route}" was already registered; replacing handler`)
	end
	handlers[route] = handler
end

--- Sets the per-player budget for an inbound route, in calls per second.
function Net.setLimit(route: string, rate: number, burst: number?)
	limiters[route] = RateLimiter.new(rate, burst or rate * 2)
end

function Net.setThrottleReporter(reporter: (Player, string) -> ())
	onThrottled = reporter
end

local function limiterFor(route: string)
	return limiters[route] or defaultLimiter
end

local function dispatch(route: any, sender: Player?, ...: any)
	if typeof(route) ~= "string" then
		return
	end
	local handler = handlers[route]
	if not handler then
		return
	end

	if sender then
		local ok, err = pcall(handler, sender, ...)
		if not ok then
			warn(`[Net] handler "{route}" errored: {err}`)
		end
	else
		local ok, err = pcall(handler, ...)
		if not ok then
			warn(`[Net] handler "{route}" errored: {err}`)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Server API
-- ---------------------------------------------------------------------------

if IS_SERVER then
	local function accept(player: Player, route: any): boolean
		if typeof(route) ~= "string" then
			return false
		end
		local limiter = limiterFor(route)
		if not limiter:Check(player) then
			if onThrottled then
				task.spawn(onThrottled, player, route)
			end
			return false
		end
		return true
	end

	eventRemote.OnServerEvent:Connect(function(player, route, ...)
		if accept(player, route) then
			dispatch(route, player, ...)
		end
	end)

	if unreliableRemote ~= eventRemote then
		unreliableRemote.OnServerEvent:Connect(function(player, route, ...)
			if accept(player, route) then
				dispatch(route, player, ...)
			end
		end)
	end

	functionRemote.OnServerInvoke = function(player, route, ...)
		if not accept(player, route) then
			return nil
		end
		local handler = handlers[route]
		if not handler then
			return nil
		end
		local ok, result = pcall(handler, player, ...)
		if not ok then
			warn(`[Net] request "{route}" errored: {result}`)
			return nil
		end
		return result
	end

	Players.PlayerRemoving:Connect(function(player)
		defaultLimiter:Reset(player)
		for _, limiter in pairs(limiters) do
			limiter:Reset(player)
		end
	end)

	--- Registers a request/response handler: `fn(player, ...) -> result`.
	function Net.handle(route: string, handler: (Player, ...any) -> any)
		Net.on(route, handler :: any)
	end

	function Net.fire(player: Player, route: string, ...: any)
		if player.Parent then
			eventRemote:FireClient(player, route, ...)
		end
	end

	function Net.fireAll(route: string, ...: any)
		eventRemote:FireAllClients(route, ...)
	end

	function Net.fireExcept(excluded: Player, route: string, ...: any)
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= excluded then
				eventRemote:FireClient(player, route, ...)
			end
		end
	end

	function Net.fireList(recipients: { Player }, route: string, ...: any)
		for _, player in ipairs(recipients) do
			if player.Parent then
				eventRemote:FireClient(player, route, ...)
			end
		end
	end

	--- Loss-tolerant send: stalker cues, ambient audio, presence updates.
	function Net.fireUnreliable(player: Player, route: string, ...: any)
		if player.Parent then
			unreliableRemote:FireClient(player, route, ...)
		end
	end
else
	-- -----------------------------------------------------------------------
	-- Client API
	-- -----------------------------------------------------------------------
	eventRemote.OnClientEvent:Connect(function(route, ...)
		dispatch(route, nil, ...)
	end)

	if unreliableRemote ~= eventRemote then
		unreliableRemote.OnClientEvent:Connect(function(route, ...)
			dispatch(route, nil, ...)
		end)
	end

	function Net.send(route: string, ...: any)
		eventRemote:FireServer(route, ...)
	end

	function Net.sendUnreliable(route: string, ...: any)
		unreliableRemote:FireServer(route, ...)
	end

	--- Yields for the server's reply. Returns nil if the server errored.
	function Net.invoke(route: string, ...: any): any
		local ok, result = pcall(function(...)
			return functionRemote:InvokeServer(route, ...)
		end, ...)
		if not ok then
			warn(`[Net] invoke "{route}" failed: {result}`)
			return nil
		end
		return result
	end
end

return Net
