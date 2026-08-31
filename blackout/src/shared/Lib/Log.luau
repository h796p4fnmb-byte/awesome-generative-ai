--!strict
--- Namespaced logging. Every service creates one so console output says which
--- system produced it, and verbose output can be silenced in production.
local RunService = game:GetService("RunService")

local Log = {}
Log.__index = Log

--- Debug output is on in Studio and off on live servers unless forced.
Log.verbose = RunService:IsStudio()

local side = RunService:IsServer() and "S" or "C"

function Log.new(scopeName: string)
	return setmetatable({ scope = scopeName }, Log)
end

function Log:debug(...: any)
	if Log.verbose then
		print(`[{side}][{self.scope}]`, ...)
	end
end

function Log:info(...: any)
	print(`[{side}][{self.scope}]`, ...)
end

function Log:warn(...: any)
	warn(`[{side}][{self.scope}]`, ...)
end

--- Logs an error without stopping the calling thread. Anything that can fail
--- mid-round (a DataStore call, an NPC step) reports through here.
function Log:error(...: any)
	warn(`[{side}][{self.scope}][ERROR]`, ...)
end

--- Runs `fn` guarded, logging any error. Returns ok, result.
function Log:try<T>(label: string, fn: () -> T): (boolean, T?)
	local ok, result = pcall(fn)
	if not ok then
		self:error(`{label}: {result}`)
		return false, nil
	end
	return true, result
end

return Log
