--!strict
--[[
	Rng — seeded randomness helpers.

	The city layout is generated from a per-server seed so that the server and
	every client can derive identical results (the minimap draws the same block
	the server built). Loot rolls use an unseeded stream so they cannot be
	predicted by a client that knows the world seed.
]]

local Rng = {}

export type Stream = {
	random: Random,
	int: (self: Stream, min: number, max: number) -> number,
	number: (self: Stream, min: number?, max: number?) -> number,
	chance: (self: Stream, probability: number) -> boolean,
	pick: <T>(self: Stream, list: { T }) -> T,
	shuffle: <T>(self: Stream, list: { T }) -> { T },
	weighted: <T>(self: Stream, entries: { { weight: number, value: T } }) -> T,
	unitCircle: (self: Stream, radius: number) -> Vector3,
}

local StreamImpl = {}
StreamImpl.__index = StreamImpl

function StreamImpl:int(min: number, max: number): number
	return self.random:NextInteger(min, max)
end

function StreamImpl:number(min: number?, max: number?): number
	return self.random:NextNumber(min or 0, max or 1)
end

function StreamImpl:chance(probability: number): boolean
	return self.random:NextNumber() < probability
end

function StreamImpl:pick<T>(list: { T }): T
	return list[self.random:NextInteger(1, #list)]
end

--- Fisher-Yates, in place.
function StreamImpl:shuffle<T>(list: { T }): { T }
	for index = #list, 2, -1 do
		local swap = self.random:NextInteger(1, index)
		list[index], list[swap] = list[swap], list[index]
	end
	return list
end

--- Picks from `{ { weight = n, value = v }, ... }`. Heavier entries win more
--- often; this is how every loot table and NPC spawn table rolls.
function StreamImpl:weighted<T>(entries: { { weight: number, value: T } }): T
	local total = 0
	for _, entry in ipairs(entries) do
		total += entry.weight
	end
	local roll = self.random:NextNumber() * total
	for _, entry in ipairs(entries) do
		roll -= entry.weight
		if roll <= 0 then
			return entry.value
		end
	end
	return entries[#entries].value
end

--- A random point inside a horizontal disc, for scatter placement.
function StreamImpl:unitCircle(radius: number): Vector3
	local angle = self.random:NextNumber() * math.pi * 2
	local distance = math.sqrt(self.random:NextNumber()) * radius
	return Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
end

--- A deterministic stream. Same seed, same sequence, on every machine.
function Rng.stream(seed: number): Stream
	return (setmetatable({ random = Random.new(seed) }, StreamImpl) :: any) :: Stream
end

--- A non-deterministic stream, seeded from the clock.
function Rng.new(): Stream
	return (setmetatable({ random = Random.new() }, StreamImpl) :: any) :: Stream
end

--- Hashes a string into a stable 32-bit integer, so names can seed streams.
function Rng.hash(text: string): number
	local hash = 5381
	for index = 1, #text do
		hash = (hash * 33 + string.byte(text, index)) % 2147483647
	end
	return hash
end

return Rng
