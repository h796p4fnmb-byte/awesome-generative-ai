--!strict
--[[
	Inventory — pure slot logic, shared by server and client.

	No Roblox instances, no network, no side effects: every function here takes
	a slot array and returns what changed. The server owns the real inventory;
	the client runs the same functions on its replica to grey out a drag-drop
	that would not fit, so the two never disagree about what is possible.
]]

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

local Items = Config.Items
local GameConfig = Config.Game

local Inventory = {}

local uidCounter = 0

--- Unique per server, stable enough to identify a specific physical item as it
--- moves between a bag, the ground and someone else's bag.
function Inventory.newUid(): string
	uidCounter += 1
	return string.format("%x%04x", os.time() % 0xFFFFFF, uidCounter % 0xFFFF)
end

--- Builds a stack, attaching a uid and full durability to anything that is
--- not a simple stackable resource.
function Inventory.makeStack(id: string, count: number?): Types.Stack?
	local item = Items.get(id)
	if not item then
		return nil
	end

	local stack: Types.Stack = { id = id, count = math.max(1, count or 1) }

	if item.stack <= 1 then
		stack.uid = Inventory.newUid()
	end
	if item.category == "weapon" or item.category == "armor" then
		stack.durability = 1
		stack.uid = stack.uid or Inventory.newUid()
	end

	local weapon = Config.Weapons.get(id)
	if weapon and weapon.magazine > 0 then
		stack.ammo = weapon.magazine
	end

	return stack
end

function Inventory.stackable(stack: Types.Stack): boolean
	local item = Items.get(stack.id)
	if not item then
		return false
	end
	-- Anything carrying per-instance state cannot merge with another stack.
	return item.stack > 1 and stack.durability == nil and stack.ammo == nil
end

function Inventory.maxStack(id: string): number
	local item = Items.get(id)
	return item and item.stack or GameConfig.Inventory.MaxStackDefault
end

-- ---------------------------------------------------------------------------
-- Measurement
-- ---------------------------------------------------------------------------

function Inventory.weight(slots: { Types.Stack }): number
	local total = 0
	for _, stack in ipairs(slots) do
		total += Items.stackWeight(stack.id, stack.count)
	end
	return total
end

function Inventory.value(slots: { Types.Stack }): number
	local total = 0
	for _, stack in ipairs(slots) do
		total += Items.stackValue(stack.id, stack.count)
	end
	return total
end

function Inventory.count(slots: { Types.Stack }, itemId: string): number
	local total = 0
	for _, stack in ipairs(slots) do
		if stack.id == itemId then
			total += stack.count
		end
	end
	return total
end

--- The single most valuable stack, used for the "you lost X" death summary
--- and for the hideout trophy rack.
function Inventory.mostValuable(slots: { Types.Stack }): Types.Stack?
	local best, bestValue = nil, -1
	for _, stack in ipairs(slots) do
		local value = Items.stackValue(stack.id, stack.count)
		if value > bestValue then
			best, bestValue = stack, value
		end
	end
	return best
end

--- Carry capacity for a player, from base + level + perks + a Hauler Pack.
function Inventory.capacityFor(level: number, perkCarryBonus: number, hasHaulerPack: boolean): number
	local capacity = GameConfig.Inventory.BaseCarryWeight
	capacity += level * GameConfig.Inventory.CarryWeightPerLevel
	capacity += perkCarryBonus
	if hasHaulerPack then
		capacity += 10
	end
	return capacity
end

-- ---------------------------------------------------------------------------
-- Mutation
-- ---------------------------------------------------------------------------

export type AddResult = { added: number, leftover: number, reason: string? }

--- Adds up to `count` of `itemId`, respecting slot count and weight limits.
--- Partial adds are normal and intentional: filling your bag to the brim and
--- leaving three gold bars behind is the game working as designed.
function Inventory.add(
	slots: { Types.Stack },
	itemId: string,
	count: number,
	maxSlots: number,
	maxWeight: number
): AddResult
	local item = Items.get(itemId)
	if not item then
		return { added = 0, leftover = count, reason = "unknown item" }
	end

	local remaining = count
	local currentWeight = Inventory.weight(slots)

	-- Top up existing partial stacks first.
	if item.stack > 1 then
		for _, stack in ipairs(slots) do
			if remaining <= 0 then
				break
			end
			if stack.id == itemId and Inventory.stackable(stack) and stack.count < item.stack then
				local space = item.stack - stack.count
				local affordable = math.floor((maxWeight - currentWeight) / math.max(item.weight, 0.0001))
				local moved = math.min(remaining, space, math.max(0, affordable))
				if moved > 0 then
					stack.count += moved
					remaining -= moved
					currentWeight += moved * item.weight
				end
			end
		end
	end

	-- Then open new slots.
	while remaining > 0 and #slots < maxSlots do
		if currentWeight + item.weight > maxWeight then
			return { added = count - remaining, leftover = remaining, reason = "too heavy" }
		end
		local perSlot = math.min(remaining, math.max(1, item.stack))
		local affordable = math.floor((maxWeight - currentWeight) / math.max(item.weight, 0.0001))
		perSlot = math.min(perSlot, math.max(1, affordable))

		local stack = Inventory.makeStack(itemId, perSlot)
		if not stack then
			break
		end
		table.insert(slots, stack)
		remaining -= perSlot
		currentWeight += perSlot * item.weight
	end

	local reason: string? = nil
	if remaining > 0 then
		reason = #slots >= maxSlots and "no space" or "too heavy"
	end
	return { added = count - remaining, leftover = remaining, reason = reason }
end

--- Inserts an existing stack (preserving uid, durability, ammo and skin).
function Inventory.addStack(
	slots: { Types.Stack },
	stack: Types.Stack,
	maxSlots: number,
	maxWeight: number
): boolean
	local item = Items.get(stack.id)
	if not item then
		return false
	end
	if #slots >= maxSlots then
		return false
	end
	if Inventory.weight(slots) + Items.stackWeight(stack.id, stack.count) > maxWeight then
		return false
	end
	table.insert(slots, stack)
	return true
end

--- Removes `count` of `itemId` across however many stacks it takes.
--- Returns how many were actually removed.
function Inventory.remove(slots: { Types.Stack }, itemId: string, count: number): number
	local remaining = count
	for index = #slots, 1, -1 do
		if remaining <= 0 then
			break
		end
		local stack = slots[index]
		if stack.id == itemId then
			local taken = math.min(stack.count, remaining)
			stack.count -= taken
			remaining -= taken
			if stack.count <= 0 then
				table.remove(slots, index)
			end
		end
	end
	return count - remaining
end

--- Removes from one specific slot, returning the removed stack.
function Inventory.takeSlot(slots: { Types.Stack }, index: number, count: number?): Types.Stack?
	local stack = slots[index]
	if not stack then
		return nil
	end
	local taken = math.min(stack.count, count or stack.count)
	if taken >= stack.count then
		table.remove(slots, index)
		return stack
	end
	stack.count -= taken
	local split: Types.Stack = {
		id = stack.id,
		count = taken,
		uid = Inventory.newUid(),
		durability = stack.durability,
		skin = stack.skin,
	}
	return split
end

function Inventory.has(slots: { Types.Stack }, itemId: string, count: number?): boolean
	return Inventory.count(slots, itemId) >= (count or 1)
end

--- Splits a bag for death: `ratio` of the stacks (weighted towards the
--- valuable ones, because that is what makes a kill worth making) drop, the
--- rest stay. Returns dropped, kept.
function Inventory.splitForDeath(
	slots: { Types.Stack },
	ratio: number,
	protectedUids: { [string]: boolean }?
): ({ Types.Stack }, { Types.Stack })
	local dropped: { Types.Stack } = {}
	local kept: { Types.Stack } = {}

	-- Sort a copy by value, descending, so the top of the list drops first.
	local ordered = table.clone(slots)
	table.sort(ordered, function(a, b)
		return Items.stackValue(a.id, a.count) > Items.stackValue(b.id, b.count)
	end)

	local target = math.floor(#ordered * ratio + 0.5)
	local droppedCount = 0

	for _, stack in ipairs(ordered) do
		local isProtected = protectedUids ~= nil and stack.uid ~= nil and protectedUids[stack.uid] == true
		if not isProtected and droppedCount < target then
			table.insert(dropped, stack)
			droppedCount += 1
		else
			table.insert(kept, stack)
		end
	end

	return dropped, kept
end

--- Merges duplicate partial stacks together. Called after any bulk transfer so
--- a stash never shows "Bandage x1" eleven times.
function Inventory.compact(slots: { Types.Stack })
	local byItem: { [string]: Types.Stack } = {}
	for index = #slots, 1, -1 do
		local stack = slots[index]
		if Inventory.stackable(stack) then
			local existing = byItem[stack.id]
			local maxCount = Inventory.maxStack(stack.id)
			if existing and existing.count < maxCount then
				local space = maxCount - existing.count
				local moved = math.min(space, stack.count)
				existing.count += moved
				stack.count -= moved
				if stack.count <= 0 then
					table.remove(slots, index)
				end
			else
				byItem[stack.id] = stack
			end
		end
	end
end

--- Sanitises anything that came from a DataStore or a client. Drops unknown
--- ids and clamps counts, so a corrupted save cannot inject a nonexistent item.
function Inventory.sanitise(slots: any, maxSlots: number): { Types.Stack }
	local out: { Types.Stack } = {}
	if typeof(slots) ~= "table" then
		return out
	end
	for _, raw in ipairs(slots) do
		if typeof(raw) == "table" and typeof(raw.id) == "string" then
			local item = Items.get(raw.id)
			if item and #out < maxSlots then
				table.insert(out, {
					id = raw.id,
					count = math.clamp(math.floor(tonumber(raw.count) or 1), 1, item.stack),
					uid = typeof(raw.uid) == "string" and raw.uid or nil,
					durability = typeof(raw.durability) == "number"
						and math.clamp(raw.durability, 0, 1) or nil,
					skin = typeof(raw.skin) == "string" and raw.skin or nil,
					ammo = typeof(raw.ammo) == "number" and math.max(0, math.floor(raw.ammo)) or nil,
				})
			end
		end
	end
	return out
end

return Inventory
