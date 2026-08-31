--!strict
--[[
	Registry — service lookup.

	Services never require each other directly. They ask the registry by name
	during Start, which keeps the dependency graph acyclic and means a service
	can be replaced or stubbed without touching its consumers.
]]

local Registry = {}

local services: { [string]: any } = {}

function Registry.register(name: string, service: any)
	if services[name] then
		error(`[Registry] "{name}" registered twice`)
	end
	services[name] = service
end

--- Fetches a service, erroring if it is missing. Use in Start and later.
function Registry.get(name: string): any
	local service = services[name]
	if not service then
		error(`[Registry] "{name}" is not registered (asked for it too early?)`, 2)
	end
	return service
end

--- Fetches a service or nil. Use for genuinely optional dependencies.
function Registry.find(name: string): any?
	return services[name]
end

function Registry.all(): { [string]: any }
	return services
end

return Registry
