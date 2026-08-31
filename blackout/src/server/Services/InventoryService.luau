--!strict
--[[
	InventoryService — the bag, the stash, and everything that moves between
	them.

	The distinction this service exists to enforce:

	    bag    at risk. Lives in PlayerService runtime state, dies with you.
	    stash  safe.    Lives in the profile, survives everything.

	The only legal way from bag to stash is ExtractionService. Nothing here
	moves an item across that line on its own, which is what stops "loot" from
	quietly becoming "progression" and deflating the whole extraction loop.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Inventory = require(Blackout.Data.Inventory)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Signal = require(Blackout.Lib.Signal)
local Types = require(Blackout.Types)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("InventoryService")

local Items = Config.Items
local Weapons = Config.Weapons
local Hideout = Config.Hideout
local GameConfig = Config.Game

local InventoryService = {
	Name = "InventoryService",
	Priority = 30,
}

InventoryService.ItemAdded = Signal.new()
InventoryService.ItemUsed = Signal.new()

-- ---------------------------------------------------------------------------
-- bag
-- ---------------------------------------------------------------------------

--- Adds an item to a player's bag, respecting slots and weight. Returns how
--- many were actually taken; the rest stays wherever it came from.
function InventoryService:AddToBag(player: Player, itemId: string, count: number): number
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not state then
		return 0
	end

	local result = Inventory.add(
		state.bag.slots,
		itemId,
		count,
		GameConfig.Inventory.BagSlots,
		state.carryCapacity
	)

	if result.added > 0 then
		InventoryService.ItemAdded:Fire(player, itemId, result.added)
	end
	if result.leftover > 0 and result.reason then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = result.reason == "too heavy" and "Too heavy" or "Bag full",
			body = `Left {result.leftover}x {(Items.get(itemId) or {}).name or itemId} behind.`,
		})
	end

	return result.added
end

--- Adds a pre-built stack, preserving durability, ammo and skin.
function InventoryService:AddStackToBag(player: Player, stack: Types.Stack): boolean
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not state then
		return false
	end
	local ok = Inventory.addStack(state.bag.slots, stack, GameConfig.Inventory.BagSlots, state.carryCapacity)
	if ok then
		InventoryService.ItemAdded:Fire(player, stack.id, stack.count)
	end
	return ok
end

function InventoryService:RemoveFromBag(player: Player, itemId: string, count: number): number
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not state then
		return 0
	end
	return Inventory.remove(state.bag.slots, itemId, count)
end

function InventoryService:BagHas(player: Player, itemId: string, count: number?): boolean
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not state then
		return false
	end
	return Inventory.has(state.bag.slots, itemId, count)
end

function InventoryService:AddCash(player: Player, amount: number)
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if state then
		state.bag.cash = math.max(0, state.bag.cash + amount)
	end
end

-- ---------------------------------------------------------------------------
-- equipment
-- ---------------------------------------------------------------------------

local SLOT_FOR_CATEGORY: { [string]: string } = {
	weapon = "weapon", -- resolved further by the weapon's own slot
	armor = "armor",
	light = "light",
	tool = "tool",
}

local function slotFor(stack: Types.Stack): string?
	local item = Items.get(stack.id)
	if not item then
		return nil
	end
	local weapon = Weapons.get(stack.id)
	if weapon then
		return weapon.slot
	end
	if item.id == "ar_backpack" then
		return "backpack"
	end
	if item.id == "ar_helmet" then
		return "helmet"
	end
	return SLOT_FOR_CATEGORY[item.category]
end

--- Equips the stack in bag slot `index`. Equipped gear is still in the bag —
--- it is not a separate pocket — so equipping something heavy still costs
--- carry weight, and dying can still lose it unless it is a weapon.
function InventoryService:Equip(player: Player, index: number): boolean
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not state then
		return false
	end

	local stack = state.bag.slots[index]
	if not stack then
		return false
	end

	local slot = slotFor(stack)
	if not slot then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Cannot equip that",
			body = (Items.get(stack.id) or {}).name or stack.id,
		})
		return false
	end

	state.equipped[slot] = stack
	if Weapons.get(stack.id) then
		state.activeSlot = slot
	end

	playerService:RefreshDerived(player)
	log:debug(`{player.Name} equipped {stack.id} to {slot}`)
	return true
end

function InventoryService:GetEquipped(player: Player, slot: string): Types.Stack?
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	return state and state.equipped[slot] or nil
end

--- The weapon a shot should be resolved against.
function InventoryService:GetActiveWeapon(player: Player): (Types.Stack?, any)
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not state then
		return nil, nil
	end
	local stack = state.equipped[state.activeSlot]
	if not stack then
		return nil, nil
	end
	return stack, Weapons.get(stack.id)
end

-- ---------------------------------------------------------------------------
-- consumables
-- ---------------------------------------------------------------------------

--- Uses the item in bag slot `index`. Every effect is applied server-side;
--- the client only ever asks.
function InventoryService:Use(player: Player, index: number): boolean
	local playerService = Registry.get("PlayerService")
	local state = playerService:GetState(player)
	if not state then
		return false
	end

	local stack = state.bag.slots[index]
	if not stack then
		return false
	end
	local item = Items.get(stack.id)
	if not item or not item.use then
		return false
	end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end

	local use = item.use
	local consumed = true

	if use.kind == "heal" then
		if humanoid.Health >= humanoid.MaxHealth then
			Net.fire(player, Remotes.ToClient.NOTIFY, { kind = "warn", title = "Already at full health", body = "" })
			return false
		end
		local speed = 1 + (state.perkStats.healSpeed or 0)
		local amount = (use.amount or 25)
		humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + amount)
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "good",
			title = item.name,
			body = `+{math.floor(amount)} health`,
		})
		log:debug(`{player.Name} healed {amount} (speed x{speed})`)
	elseif use.kind == "stamina" then
		state.stamina = math.min(GameConfig.Movement.StaminaMax, state.stamina + (use.amount or 50))
	elseif use.kind == "battery" then
		playerService:AddBattery(player, use.amount or 60)
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "good",
			title = "Battery installed",
			body = `+{use.amount or 60}s of light`,
		})
	elseif use.kind == "nightvision" then
		Net.fire(player, Remotes.ToClient.SOUND_CUE, { cue = "stim", volume = 0.8 })
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "good",
			title = "Nightshade",
			body = "Your eyes adjust. Something notices.",
		})
		-- The visual effect is client-side; the presence cost is not.
		playerService:AddPresence(player, 30)
	elseif use.kind == "fuel" then
		local vehicles = Registry.find("VehicleService")
		if not vehicles or not vehicles:RefuelNearby(player, use.amount or 20) then
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "warn",
				title = "No vehicle in reach",
				body = "Stand next to a car to refuel it.",
			})
			return false
		end
	elseif use.kind == "revive" then
		local combat = Registry.find("CombatService")
		if not combat or not combat:ReviveNearby(player) then
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "warn",
				title = "Nobody to revive",
				body = "",
			})
			return false
		end
	elseif use.kind == "flare" then
		local root = playerService:GetRootPart(player)
		if root then
			InventoryService:DropFlare(root.Position, use.amount or 45)
			playerService:AddPresence(player, 60)
		end
	else
		consumed = false
	end

	if consumed then
		Inventory.remove(state.bag.slots, stack.id, 1)
		InventoryService.ItemUsed:Fire(player, stack.id)
	end
	return consumed
end

--- A burning flare on the ground: light for everyone, including whoever you
--- were hiding from.
function InventoryService:DropFlare(position: Vector3, lifetime: number)
	local flare = Instance.new("Part")
	flare.Name = "Flare"
	flare.Size = Vector3.new(0.6, 0.6, 2)
	flare.CFrame = CFrame.new(position + Vector3.new(0, 1, 0))
	flare.Color = Color3.fromRGB(240, 80, 60)
	flare.Material = Enum.Material.Neon
	flare.Anchored = true
	flare.CanCollide = false
	flare.Parent = workspace

	local light = Instance.new("PointLight")
	light.Brightness = 6
	light.Range = 55
	light.Color = Color3.fromRGB(255, 120, 80)
	light.Parent = flare

	task.delay(lifetime, function()
		flare:Destroy()
	end)
end

-- ---------------------------------------------------------------------------
-- dropping
-- ---------------------------------------------------------------------------

--- Drops a stack on the ground as a lootable bag. Used both for a deliberate
--- drop and, by CombatService, for a death.
function InventoryService:Drop(player: Player, index: number, count: number?): boolean
	local playerService = Registry.get("PlayerService")
	local loot = Registry.get("LootService")
	local state = playerService:GetState(player)
	local root = playerService:GetRootPart(player)
	if not state or not root then
		return false
	end

	local taken = Inventory.takeSlot(state.bag.slots, index, count)
	if not taken then
		return false
	end

	loot:CreateDropBag(root.Position + root.CFrame.LookVector * 4, { taken }, 0, `{player.DisplayName}'s drop`)
	return true
end

-- ---------------------------------------------------------------------------
-- stash
-- ---------------------------------------------------------------------------

function InventoryService:StashCapacity(player: Player): number
	local data = Registry.get("DataService")
	local playerService = Registry.get("PlayerService")
	local profile = data:Get(player)
	local state = playerService:GetState(player)
	if not profile then
		return 0
	end
	local tier = Hideout.get(profile.hideout.tier)
	local perkBonus = state and (state.perkStats.stashSlots or 0) or 0
	return tier.stashSlots + perkBonus
end

--- Bag -> stash. Only legal inside the player's own hideout; ExtractionService
--- is the other, riskier route.
function InventoryService:StashDeposit(player: Player, index: number, count: number?): boolean
	local data = Registry.get("DataService")
	local playerService = Registry.get("PlayerService")
	local hideout = Registry.find("HideoutService")

	local state = playerService:GetState(player)
	local profile = data:Get(player)
	if not state or not profile then
		return false
	end

	if hideout and not hideout:IsInsideOwnHideout(player) then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Not in your hideout",
			body = "Extract at a pad, or carry it home yourself.",
		})
		return false
	end

	if #profile.hideout.stash >= InventoryService:StashCapacity(player) then
		Net.fire(player, Remotes.ToClient.NOTIFY, { kind = "warn", title = "Stash full", body = "Upgrade your hideout." })
		return false
	end

	local taken = Inventory.takeSlot(state.bag.slots, index, count)
	if not taken then
		return false
	end

	data:Update(player, function(saved)
		table.insert(saved.hideout.stash, taken)
		Inventory.compact(saved.hideout.stash)
	end)
	data:Sync(player)
	return true
end

--- Stash -> bag.
function InventoryService:StashWithdraw(player: Player, index: number, count: number?): boolean
	local data = Registry.get("DataService")
	local playerService = Registry.get("PlayerService")
	local hideout = Registry.find("HideoutService")

	local state = playerService:GetState(player)
	local profile = data:Get(player)
	if not state or not profile then
		return false
	end

	if hideout and not hideout:IsInsideOwnHideout(player) then
		return false
	end

	local stack = profile.hideout.stash[index]
	if not stack then
		return false
	end

	local moving = Inventory.takeSlot(profile.hideout.stash, index, count)
	if not moving then
		return false
	end

	if not Inventory.addStack(state.bag.slots, moving, GameConfig.Inventory.BagSlots, state.carryCapacity) then
		-- Put it back rather than destroying it.
		table.insert(profile.hideout.stash, moving)
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "No room in your bag",
			body = "Drop something first.",
		})
		return false
	end

	Registry.get("DataService"):MarkDirty(player)
	data:Sync(player)
	return true
end

-- ---------------------------------------------------------------------------

function InventoryService:Init()
	Net.on(Remotes.ToServer.BAG_EQUIP, function(player: Player, index: any)
		if typeof(index) == "number" then
			InventoryService:Equip(player, math.floor(index))
		end
	end)

	Net.on(Remotes.ToServer.BAG_USE, function(player: Player, index: any)
		if typeof(index) == "number" then
			InventoryService:Use(player, math.floor(index))
		end
	end)

	Net.on(Remotes.ToServer.BAG_DROP, function(player: Player, index: any, count: any)
		if typeof(index) == "number" then
			InventoryService:Drop(player, math.floor(index), typeof(count) == "number" and math.floor(count) or nil)
		end
	end)

	Net.on(Remotes.ToServer.STASH_DEPOSIT, function(player: Player, index: any, count: any)
		if typeof(index) == "number" then
			InventoryService:StashDeposit(player, math.floor(index), typeof(count) == "number" and math.floor(count) or nil)
		end
	end)

	Net.on(Remotes.ToServer.STASH_WITHDRAW, function(player: Player, index: any, count: any)
		if typeof(index) == "number" then
			InventoryService:StashWithdraw(player, math.floor(index), typeof(count) == "number" and math.floor(count) or nil)
		end
	end)

	Net.setLimit(Remotes.ToServer.BAG_USE, 5, 10)
	Net.setLimit(Remotes.ToServer.BAG_DROP, 6, 12)
	Net.setLimit(Remotes.ToServer.STASH_DEPOSIT, 12, 24)
	Net.setLimit(Remotes.ToServer.STASH_WITHDRAW, 12, 24)
end

function InventoryService:Start()
	-- Everyone starts a run with the bare minimum: a pipe and a light.
	local playerService = Registry.get("PlayerService")
	playerService.CharacterSpawned:Connect(function(player: Player)
		local state = playerService:GetState(player)
		if not state or #state.bag.slots > 0 then
			return
		end
		InventoryService:AddToBag(player, "wp_pipe", 1)
		InventoryService:AddToBag(player, "md_bandage", 2)
		InventoryService:AddToBag(player, "pw_battery", 1)
		for index, stack in ipairs(state.bag.slots) do
			if stack.id == "wp_pipe" then
				InventoryService:Equip(player, index)
			end
		end
	end)
end

return InventoryService
