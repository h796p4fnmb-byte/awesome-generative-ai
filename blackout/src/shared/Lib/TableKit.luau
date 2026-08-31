--!strict
--- Small table helpers used across client and server.
local TableKit = {}

--- Deep copy. Cycles are not supported (no config in BLACKOUT contains one).
function TableKit.deepCopy<T>(source: T): T
	if typeof(source) ~= "table" then
		return source
	end
	local copy = {}
	for key, value in pairs(source :: any) do
		copy[key] = TableKit.deepCopy(value)
	end
	return (copy :: any) :: T
end

--- Fills in any key present in `template` but missing from `target`.
--- Used to migrate saved profiles forward when new fields are added.
function TableKit.reconcile(target: { [any]: any }, template: { [any]: any }): { [any]: any }
	for key, value in pairs(template) do
		if target[key] == nil then
			target[key] = TableKit.deepCopy(value)
		elseif typeof(value) == "table" and typeof(target[key]) == "table" then
			TableKit.reconcile(target[key], value)
		end
	end
	return target
end

function TableKit.count(source: { [any]: any }): number
	local total = 0
	for _ in pairs(source) do
		total += 1
	end
	return total
end

function TableKit.keys<K>(source: { [K]: any }): { K }
	local keys = {}
	for key in pairs(source) do
		table.insert(keys, key)
	end
	return keys
end

function TableKit.values<V>(source: { [any]: V }): { V }
	local values = {}
	for _, value in pairs(source) do
		table.insert(values, value)
	end
	return values
end

--- Returns a new array containing only entries where `predicate` is true.
function TableKit.filter<V>(source: { V }, predicate: (V, number) -> boolean): { V }
	local out = {}
	for index, value in ipairs(source) do
		if predicate(value, index) then
			table.insert(out, value)
		end
	end
	return out
end

function TableKit.map<V, R>(source: { V }, transform: (V, number) -> R): { R }
	local out = table.create(#source)
	for index, value in ipairs(source) do
		out[index] = transform(value, index)
	end
	return out
end

function TableKit.find<V>(source: { V }, predicate: (V) -> boolean): (V?, number?)
	for index, value in ipairs(source) do
		if predicate(value) then
			return value, index
		end
	end
	return nil, nil
end

function TableKit.sum(source: { number }): number
	local total = 0
	for _, value in ipairs(source) do
		total += value
	end
	return total
end

--- Removes the first matching value from an array in O(n), preserving order.
function TableKit.removeValue<V>(source: { V }, value: V): boolean
	local index = table.find(source, value)
	if index then
		table.remove(source, index)
		return true
	end
	return false
end

--- Freezes a table and every nested table, recursively. Configs are frozen at
--- require time so a bug in gameplay code can never mutate balance data.
function TableKit.deepFreeze<T>(source: T): T
	if typeof(source) ~= "table" then
		return source
	end
	for _, value in pairs(source :: any) do
		TableKit.deepFreeze(value)
	end
	if not table.isfrozen(source :: any) then
		table.freeze(source :: any)
	end
	return source
end

return TableKit
