--!strict
--[[
	ShopService — the four vendors in the safe zone.

	Vendors are the pressure valve on the loot economy: they turn junk into
	money and money into the specific thing you need for tonight. Three rules
	give them teeth:

	  * they only trade during the day, so "sell up before dusk" is a real
	    decision with a deadline
	  * they pay a margin, so hoarding for a hideout upgrade beats flipping
	  * their stock is gated by reputation, so the good gear is behind a
	    relationship you had to build
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local CollectionService = game:GetService("CollectionService")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Inventory = require(Blackout.Data.Inventory)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("ShopService")

local Items = Config.Items
local Factions = Config.Factions
local Economy = Config.Game.Economy

local ShopService = {
	Name = "ShopService",
	Priority = 80,
}

--- What each vendor stocks, and the standing needed to be shown it.
local STOCK: { [string]: { { id: string, standing: string, markup: number? } } } = {
	scavengers = {
		{ id = "pw_battery", standing = "neutral" },
		{ id = "md_bandage", standing = "neutral" },
		{ id = "fd_rations", standing = "neutral" },
		{ id = "lt_flashlight", standing = "neutral" },
		{ id = "tl_lockpick", standing = "neutral" },
		{ id = "tl_jerrycan", standing = "wary" },
		{ id = "md_medkit", standing = "friendly" },
		{ id = "lt_tactical", standing = "friendly" },
		{ id = "ar_backpack", standing = "trusted" },
	},
	militia = {
		{ id = "am_pistol", standing = "neutral" },
		{ id = "am_shell", standing = "neutral" },
		{ id = "tl_repairkit", standing = "neutral" },
		{ id = "wp_pistol9", standing = "wary" },
		{ id = "wp_shotgun", standing = "friendly" },
		{ id = "ar_vest_light", standing = "friendly" },
		{ id = "tl_hotwire", standing = "trusted", markup = 1.4 },
	},
	corporate = {
		{ id = "mt_circuit", standing = "neutral" },
		{ id = "keycard_office", standing = "neutral" },
		{ id = "tl_multitool", standing = "neutral" },
		{ id = "tl_compass", standing = "wary" },
		{ id = "keycard_corporate", standing = "friendly", markup = 1.6 },
		{ id = "md_stim_night", standing = "trusted", markup = 1.5 },
	},
	military = {
		{ id = "am_rifle", standing = "wary" },
		{ id = "am_762", standing = "wary" },
		{ id = "md_medkit", standing = "neutral" },
		{ id = "ar_helmet", standing = "friendly" },
		{ id = "ar_vest_heavy", standing = "friendly", markup = 1.3 },
		{ id = "wp_ar", standing = "trusted", markup = 1.35 },
		{ id = "lt_nvg", standing = "trusted", markup = 1.5 },
	},
}

local function standingRank(standing: string): number
	return table.find(Factions.StandingOrder, standing :: any) or 1
end

-- ---------------------------------------------------------------------------

local function canTrade(player: Player, factionId: string): (boolean, string?)
	local cycle = Registry.get("CycleService")
	local playerService = Registry.get("PlayerService")
	local reputation = Registry.get("ReputationService")

	if cycle:IsDark() then
		return false, "The market is shuttered until dawn."
	end
	local state = playerService:GetState(player)
	if not state or not state.inSafeZone then
		return false, "Vendors only trade inside the safe zone."
	end
	if reputation:IsHostile(player, factionId) then
		return false, "They will not deal with you."
	end
	return true, nil
end

function ShopService:BuildCatalog(player: Player, factionId: string)
	local reputation = Registry.get("ReputationService")
	local standing = reputation:Standing(player, factionId)
	local rank = standingRank(standing)

	local entries = {}
	for _, stock in ipairs(STOCK[factionId] or {}) do
		local item = Items.get(stock.id)
		if not item then
			continue
		end
		local required = standingRank(stock.standing)
		table.insert(entries, {
			id = stock.id,
			name = item.name,
			desc = item.desc,
			rarity = item.rarity,
			weight = item.weight,
			price = math.floor(item.value * (stock.markup or 1.15)),
			locked = rank < required,
			requires = stock.standing,
		})
	end

	local faction = Factions.ById[factionId]
	return {
		factionId = factionId,
		vendorName = faction and faction.vendorName or "Vendor",
		standing = standing,
		sellRatio = Economy.SellRatio,
		entries = entries,
	}
end

function ShopService:Buy(player: Player, factionId: string, itemId: string, count: number): boolean
	local ok, reason = canTrade(player, factionId)
	if not ok then
		Net.fire(player, Remotes.ToClient.NOTIFY, { kind = "warn", title = "Cannot trade", body = reason or "" })
		return false
	end

	local reputation = Registry.get("ReputationService")
	local data = Registry.get("DataService")
	local inventory = Registry.get("InventoryService")

	local stockEntry
	for _, entry in ipairs(STOCK[factionId] or {}) do
		if entry.id == itemId then
			stockEntry = entry
			break
		end
	end
	if not stockEntry then
		return false
	end

	if standingRank(reputation:Standing(player, factionId)) < standingRank(stockEntry.standing) then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn", title = "They don't trust you with that", body = `Reach {stockEntry.standing}.`,
		})
		return false
	end

	local item = Items.get(itemId)
	local profile = data:Get(player)
	if not item or not profile then
		return false
	end

	count = math.clamp(math.floor(count), 1, item.stack)
	local price = math.floor(item.value * (stockEntry.markup or 1.15)) * count
	if profile.bank < price then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn", title = "Not enough money", body = `{Format.money(price - profile.bank)} short.`,
		})
		return false
	end

	local added = inventory:AddToBag(player, itemId, count)
	if added <= 0 then
		return false
	end

	local charged = math.floor(price * (added / count))
	data:Update(player, function(saved)
		saved.bank -= charged
	end)
	data:Sync(player)
	reputation:Adjust(player, factionId, Economy.CrewTax > 0 and Config.Game.Reputation.TradeReward or 0)

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "good", title = `Bought {added}x {item.name}`, body = Format.money(charged),
	})
	return true
end

--- Sells from the bag. Vendors pay Economy.SellRatio, improved by Negotiator.
function ShopService:Sell(player: Player, factionId: string, slotIndex: number, count: number?): boolean
	local ok, reason = canTrade(player, factionId)
	if not ok then
		Net.fire(player, Remotes.ToClient.NOTIFY, { kind = "warn", title = "Cannot trade", body = reason or "" })
		return false
	end

	local playerService = Registry.get("PlayerService")
	local data = Registry.get("DataService")
	local state = playerService:GetState(player)
	if not state then
		return false
	end

	local stack = state.bag.slots[slotIndex]
	if not stack then
		return false
	end

	local taken = Inventory.takeSlot(state.bag.slots, slotIndex, count)
	if not taken then
		return false
	end

	local ratio = Economy.SellRatio + (state.perkStats.sellRatio or 0)
	local payout = math.floor(Items.stackValue(taken.id, taken.count) * math.clamp(ratio, 0.2, 0.95))

	data:Update(player, function(profile)
		profile.bank += payout
		profile.lifetimeEarned += payout
	end)
	data:Sync(player)

	local reputation = Registry.get("ReputationService")
	reputation:Adjust(player, factionId, Config.Game.Reputation.TradeReward)

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "good",
		title = `Sold {taken.count}x {(Items.get(taken.id) or {}).name or taken.id}`,
		body = Format.money(payout),
	})
	return true
end

function ShopService:Init()
	Net.on(Remotes.ToServer.SHOP_BUY, function(player: Player, factionId: any, itemId: any, count: any)
		if typeof(factionId) == "string" and typeof(itemId) == "string" then
			ShopService:Buy(player, factionId, itemId, typeof(count) == "number" and count or 1)
		end
	end)

	Net.on(Remotes.ToServer.SHOP_SELL, function(player: Player, factionId: any, index: any, count: any)
		if typeof(factionId) == "string" and typeof(index) == "number" then
			ShopService:Sell(player, factionId, math.floor(index), typeof(count) == "number" and count or nil)
		end
	end)

	Net.handle(Remotes.Request.GET_SHOP, function(player: Player, factionId: any)
		if typeof(factionId) ~= "string" then
			return nil
		end
		return ShopService:BuildCatalog(player, factionId)
	end)

	Net.setLimit(Remotes.ToServer.SHOP_BUY, 6, 12)
	Net.setLimit(Remotes.ToServer.SHOP_SELL, 10, 20)
end

function ShopService:Start()
	local function bind(prompt: Instance)
		(prompt :: ProximityPrompt).Triggered:Connect(function(player)
			local model = prompt:FindFirstAncestorOfClass("Model")
			local factionId = model and model:GetAttribute("FactionId")
			if typeof(factionId) ~= "string" then
				return
			end
			local ok, reason = canTrade(player, factionId)
			if not ok then
				Net.fire(player, Remotes.ToClient.NOTIFY, { kind = "warn", title = "Closed", body = reason or "" })
				return
			end
			Net.fire(player, Remotes.ToClient.SHOP_CATALOG, ShopService:BuildCatalog(player, factionId))
		end)
	end

	for _, prompt in ipairs(CollectionService:GetTagged("VendorPrompt")) do
		bind(prompt)
	end
	CollectionService:GetInstanceAddedSignal("VendorPrompt"):Connect(bind)

	log:info("vendors open")
end

return ShopService
