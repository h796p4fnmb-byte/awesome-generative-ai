--!strict
--[[
	Trove — tracks anything that needs cleaning up and releases it in one call.

	Every long-lived object in BLACKOUT (an NPC agent, a vehicle, a HUD screen)
	owns a Trove so that teardown is a single `trove:Destroy()` and no
	connection, thread or instance is left behind on a server that runs for
	hours.
]]

local Trove = {}
Trove.__index = Trove

local function cleanupOne(object: any)
	local objectType = typeof(object)
	if objectType == "function" then
		object()
	elseif objectType == "thread" then
		task.cancel(object)
	elseif objectType == "RBXScriptConnection" then
		object:Disconnect()
	elseif objectType == "Instance" then
		object:Destroy()
	elseif objectType == "table" then
		if typeof(object.Destroy) == "function" then
			object:Destroy()
		elseif typeof(object.Disconnect) == "function" then
			object:Disconnect()
		end
	end
end

function Trove.new()
	return setmetatable({ _objects = {} }, Trove)
end

--- Tracks `object`. Returns it so calls can be inlined.
function Trove:Add<T>(object: T): T
	table.insert(self._objects, object)
	return object
end

--- Tracks a function to run on cleanup.
function Trove:AddFn(fn: () -> ())
	table.insert(self._objects, fn)
	return fn
end

--- Connects to a Roblox signal and tracks the connection.
function Trove:Connect(signal: RBXScriptSignal, fn: (...any) -> ()): RBXScriptConnection
	return self:Add(signal:Connect(fn))
end

--- Spawns a tracked thread; cleanup cancels it if it is still running.
function Trove:Spawn(fn: (...any) -> (), ...: any): thread
	return self:Add(task.spawn(fn, ...))
end

--- Stops tracking `object` and cleans it up immediately.
function Trove:Remove(object: any): boolean
	local index = table.find(self._objects, object)
	if not index then
		return false
	end
	table.remove(self._objects, index)
	cleanupOne(object)
	return true
end

--- Cleans up everything tracked so far. The Trove stays usable afterwards.
function Trove:Clean()
	local objects = self._objects
	self._objects = {}
	-- Reverse order: children are released before the things that own them.
	for index = #objects, 1, -1 do
		local ok, err = pcall(cleanupOne, objects[index])
		if not ok then
			warn(`[Trove] cleanup error: {err}`)
		end
	end
end

Trove.Destroy = Trove.Clean

export type Trove = typeof(Trove.new())

return Trove
