--!strict
--[[
	MonetizationService — Robux purchases and the cosmetic wardrobe.

	The rule, restated in code because it is the easiest promise in the world
	to break by accident: nothing sold for Robux may change combat power, loot
	quality, carry capacity or extraction speed. Products.luau asserts this at
	load time, and every grant below is a cosmetic id or a convenience flag.

	BLACKOUT+ grants an XP multiplier. That is a pacing change, not a power
	change: a subscriber reaches a mission tier sooner, but never wins a
	firefight they would otherwise have lost.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Rng = require(Blackout.Lib.Rng)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("MonetizationService")

local Products = Config.Products

local MonetizationService = {
	Name = "MonetizationService",
	Priority = 100,
}

local rng = Rng.new()

-- ---------------------------------------------------------------------------

local function grant(player: Player, grants: { string })
	local data = Registry.get("DataService")
	data:Update(player, function(profile)
		for _, entitlement in ipairs(grants) do
			if entitlement == "randomCosmetic" then
				-- Roll a cosmetic the player does not already own.
				local pool = {}
				for _, cosmetic in ipairs(Products.Cosmetics) do
					if not profile.cosmeticsOwned[cosmetic.id] and cosmetic.earnedBy == nil then
						table.insert(pool, cosmetic.id)
					end
				end
				if #pool > 0 then
					local picked = pool[rng:int(1, #pool)]
					profile.cosmeticsOwned[picked] = true
					Net.fire(player, Remotes.ToClient.NOTIFY, {
						kind = "rare",
						title = "Crate opened",
						body = (Products.cosmetic(picked) or {}).name or picked,
					})
				end
			else
				profile.entitlements[entitlement] = true
			end
		end
	end)
	data:Flush(player)
	data:Sync(player)
end

--- Refreshes gamepass and subscription ownership. Called on join and after a
--- purchase prompt closes.
local function refreshEntitlements(player: Player)
	local data = Registry.get("DataService")
	for _, product in ipairs(Products.List) do
		if product.assetId == 0 then
			continue
		end
		if product.kind == "gamepass" then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, product.assetId)
			end)
			if ok and owns then
				data:Update(player, function(profile)
					for _, entitlement in ipairs(product.grants) do
						profile.entitlements[entitlement] = true
					end
				end)
			end
		end
	end
	data:MarkDirty(player)
end

-- ---------------------------------------------------------------------------

function MonetizationService:HasEntitlement(player: Player, entitlement: string): boolean
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	return profile ~= nil and profile.entitlements[entitlement] == true
end

--- The XP multiplier from BLACKOUT+. Read by anything awarding XP.
function MonetizationService:XpMultiplier(player: Player): number
	return MonetizationService:HasEntitlement(player, "xpBoost25") and 1.25 or 1
end

--- Buys a cosmetic with in-game money. Cosmetics priced in Robux are bought
--- through the Roblox prompt instead; cosmetics with `earnedBy` cannot be
--- bought at all.
function MonetizationService:PurchaseCosmetic(player: Player, cosmeticId: string): boolean
	local cosmetic = Products.cosmetic(cosmeticId)
	if not cosmetic then
		return false
	end

	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return false
	end
	if profile.cosmeticsOwned[cosmeticId] then
		return false
	end

	if cosmetic.earnedBy then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn", title = "Not for sale", body = cosmetic.earnedBy,
		})
		return false
	end

	if cosmetic.cash then
		if profile.bank < cosmetic.cash then
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "warn",
				title = "Not enough money",
				body = `{Format.money(cosmetic.cash - profile.bank)} short.`,
			})
			return false
		end
		data:Update(player, function(saved)
			saved.bank -= cosmetic.cash :: number
			saved.cosmeticsOwned[cosmeticId] = true
		end)
		data:Flush(player)
		data:Sync(player)
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "good", title = `Unlocked: {cosmetic.name}`, body = "",
		})
		return true
	end

	if cosmetic.robux then
		local product = Products.get("dp_cosmetic_crate")
		if product and product.assetId ~= 0 then
			pcall(function()
				MarketplaceService:PromptProductPurchase(player, product.assetId)
			end)
		else
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "warn",
				title = "Store not configured",
				body = "This item is not purchasable on this build.",
			})
		end
	end
	return false
end

function MonetizationService:EquipCosmetic(player: Player, cosmeticId: string): boolean
	local cosmetic = Products.cosmetic(cosmeticId)
	if not cosmetic then
		return false
	end
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile or not profile.cosmeticsOwned[cosmeticId] then
		return false
	end

	data:Update(player, function(saved)
		saved.cosmeticsEquipped[cosmetic.slot] = cosmeticId
	end)
	data:Sync(player)
	return true
end

-- ---------------------------------------------------------------------------

function MonetizationService:Init()
	Net.on(Remotes.ToServer.COSMETIC_PURCHASE, function(player: Player, cosmeticId: any)
		if typeof(cosmeticId) == "string" then
			MonetizationService:PurchaseCosmetic(player, cosmeticId)
		end
	end)

	Net.on(Remotes.ToServer.COSMETIC_EQUIP, function(player: Player, cosmeticId: any)
		if typeof(cosmeticId) == "string" then
			MonetizationService:EquipCosmetic(player, cosmeticId)
		end
	end)

	Net.setLimit(Remotes.ToServer.COSMETIC_PURCHASE, 3, 6)
	Net.setLimit(Remotes.ToServer.COSMETIC_EQUIP, 6, 12)

	-- Developer products: grant, then tell Roblox the receipt was handled.
	-- Anything that errors returns NotProcessedYet so the player is not
	-- charged for a grant that did not land.
	MarketplaceService.ProcessReceipt = function(receipt)
		local player = Players:GetPlayerByUserId(receipt.PlayerId)
		if not player then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local product = Products.ByAssetId[receipt.ProductId]
		if not product then
			log:warn(`unknown product id {receipt.ProductId}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local ok, err = pcall(function()
			grant(player, product.grants)
		end)
		if not ok then
			log:error(`failed to grant {product.id} to {player.Name}: {err}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		log:info(`{player.Name} purchased {product.id}`)
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
end

function MonetizationService:Start()
	local unconfigured = Products.unconfigured()
	if #unconfigured > 0 then
		log:warn(
			`{#unconfigured} product(s) have no assetId yet and cannot be purchased: `
				.. table.concat(unconfigured, ", ")
		)
	end

	local data = Registry.get("DataService")
	data.ProfileLoaded:Connect(function(player: Player)
		task.spawn(refreshEntitlements, player)
	end)

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, _id, purchased)
		if purchased then
			task.spawn(refreshEntitlements, player)
		end
	end)

	log:info("store online (cosmetics only)")
end

return MonetizationService
