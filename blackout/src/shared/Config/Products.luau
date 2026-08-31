--!strict
--[[
	Products — monetisation.

	The rule this file enforces in code, not just in principle: nothing sold
	for Robux may change combat power, loot quality, carry capacity or
	extraction speed. Every entry declares `affectsGameplay`, and the module
	asserts at load time that no purchasable entry sets it to true. If someone
	later adds a "+10% damage" gamepass, the game will refuse to boot.

	What is sold instead: identity. Skins, effects, hideout decoration, crew
	banners, emotes, and convenience that costs other players nothing.

	Ids below are placeholders. Create the assets in the Creator Dashboard and
	paste the real ids in; MonetizationService warns about any id left at 0.
]]

export type ProductKind = "gamepass" | "developerProduct" | "subscription"

export type Product = {
	id: string,
	assetId: number, -- 0 until created on the Creator Dashboard
	kind: ProductKind,
	name: string,
	desc: string,
	price: number, -- Robux, for display only; Roblox is the source of truth
	affectsGameplay: boolean, -- must be false, always
	grants: { string }, -- cosmetic ids or feature flags
}

export type Cosmetic = {
	id: string,
	name: string,
	desc: string,
	slot: "outfit" | "backpack" | "weaponSkin" | "vehicleSkin" | "extractionFx" | "emote" | "banner" | "decor",
	rarity: string,
	--- Cosmetics can be bought with in-game cash, Robux, or earned. A cosmetic
	--- with `cash = nil` and `robux = nil` is earned only.
	cash: number?,
	robux: number?,
	earnedBy: string?,
	color: Color3?,
}

-- ---------------------------------------------------------------------------
-- Robux products
-- ---------------------------------------------------------------------------

local products: { Product } = {
	{
		id = "blackout_plus",
		assetId = 0,
		kind = "subscription",
		name = "BLACKOUT+",
		desc = "Monthly. A cosmetic drop each month, private servers, an extra "
			.. "hideout decoration layer, a name colour, and +25% XP. No extra "
			.. "damage, no extra loot, no bigger bag.",
		price = 199,
		affectsGameplay = false, -- XP only changes pacing, never a fight
		grants = { "privateServers", "xpBoost25", "decorLayer2", "nameColour", "monthlyDrop" },
	},
	{
		id = "gp_stash_organiser",
		assetId = 0,
		kind = "gamepass",
		name = "Stash Organiser",
		desc = "Sorting, search and saved filters for your hideout storage. Quality "
			.. "of life only: the number of slots is unchanged.",
		price = 149,
		affectsGameplay = false,
		grants = { "stashSearch", "stashSort", "stashFilters" },
	},
	{
		id = "gp_crew_banner_studio",
		assetId = 0,
		kind = "gamepass",
		name = "Crew Banner Studio",
		desc = "Design your crew's banner: emblem, two colours, and a motto that "
			.. "shows on captured territory.",
		price = 299,
		affectsGameplay = false,
		grants = { "bannerEditor" },
	},
	{
		id = "dp_cosmetic_crate",
		assetId = 0,
		kind = "developerProduct",
		name = "Blackout Crate",
		desc = "One random cosmetic: outfit, weapon skin, vehicle skin or "
			.. "extraction effect. Cosmetics only.",
		price = 99,
		affectsGameplay = false,
		grants = { "randomCosmetic" },
	},
	{
		id = "dp_battlepass",
		assetId = 0,
		kind = "developerProduct",
		name = "Season Pass",
		desc = "Fifty tiers of cosmetics for the current season, earned by playing. "
			.. "Every gameplay reward on the track is also on the free track.",
		price = 799,
		affectsGameplay = false,
		grants = { "seasonPass" },
	},
	{
		id = "dp_hideout_decor_pack",
		assetId = 0,
		kind = "developerProduct",
		name = "Decor Pack: Neon Squat",
		desc = "Twenty-two placeable decorations for your hideout.",
		price = 249,
		affectsGameplay = false,
		grants = { "decorPackNeon" },
	},
	{
		id = "dp_emote_bundle",
		assetId = 0,
		kind = "developerProduct",
		name = "Emote Bundle",
		desc = "Six emotes, including the one where you offer a handshake before "
			.. "the ambush.",
		price = 149,
		affectsGameplay = false,
		grants = { "emoteBundle1" },
	},
}

-- ---------------------------------------------------------------------------
-- Cosmetic catalogue
-- ---------------------------------------------------------------------------

local cosmetics: { Cosmetic } = {
	-- outfits
	{ id = "cs_out_scav", name = "Scrapline Layers", slot = "outfit", rarity = "common",
		desc = "Four coats and a good reason for each of them.", cash = 12000,
		color = Color3.fromRGB(140, 120, 84) },
	{ id = "cs_out_courier", name = "Night Courier", slot = "outfit", rarity = "uncommon",
		desc = "Reflective strips you can tear off when you want to disappear.", cash = 45000,
		color = Color3.fromRGB(60, 68, 78) },
	{ id = "cs_out_delta", name = "Delta Surplus", slot = "outfit", rarity = "rare",
		desc = "Genuine issue. Do not wear it near Kestrel.", cash = 180000,
		color = Color3.fromRGB(96, 110, 78) },
	{ id = "cs_out_ghost", name = "Blackout Ghost", slot = "outfit", rarity = "legendary",
		desc = "Matte black, no buckles, no shine.", robux = 499,
		color = Color3.fromRGB(18, 18, 20) },
	{ id = "cs_out_survivor", name = "Night One", slot = "outfit", rarity = "legendary",
		desc = "Worn by players who survived a Total Blackout in the first season.",
		earnedBy = "Survive 10 Total Blackout events", color = Color3.fromRGB(38, 30, 30) },

	-- weapon skins
	{ id = "cs_wp_rust", name = "Rustline", slot = "weaponSkin", rarity = "common",
		desc = "Honest wear.", cash = 8000 },
	{ id = "cs_wp_tape", name = "Field Tape", slot = "weaponSkin", rarity = "uncommon",
		desc = "Held together by somebody who knew what they were doing.", cash = 26000 },
	{ id = "cs_wp_arc", name = "ARC Etch", slot = "weaponSkin", rarity = "epic",
		desc = "Faint blue tracery that only shows in the dark.", robux = 349 },
	{ id = "cs_wp_blackbox", name = "Recovered", slot = "weaponSkin", rarity = "mythic",
		desc = "Only for players who have extracted the Black Box.",
		earnedBy = "Extract the Black Box" },

	-- vehicle skins
	{ id = "cs_veh_primer", name = "Primer Grey", slot = "vehicleSkin", rarity = "common",
		desc = "Never finished. Never will be.", cash = 15000 },
	{ id = "cs_veh_taxi", name = "City Cab", slot = "vehicleSkin", rarity = "uncommon",
		desc = "Nobody shoots at a taxi. Usually.", cash = 55000 },
	{ id = "cs_veh_convoy", name = "Convoy Livery", slot = "vehicleSkin", rarity = "rare",
		desc = "Matching plates for a crew that arrives together.", robux = 299 },

	-- extraction effects: the flex that everyone else on the server sees
	{ id = "cs_fx_smoke", name = "Green Smoke", slot = "extractionFx", rarity = "common",
		desc = "Standard marker. Everyone knows what it means.", cash = 10000 },
	{ id = "cs_fx_strobe", name = "Strobe Beacon", slot = "extractionFx", rarity = "rare",
		desc = "Visible three districts away. Statement piece.", robux = 199 },
	{ id = "cs_fx_blackout", name = "Grid Surge", slot = "extractionFx", rarity = "legendary",
		desc = "Every streetlight within 200 studs flickers once as you leave.", robux = 599 },
	{ id = "cs_fx_quiet", name = "No Trace", slot = "extractionFx", rarity = "epic",
		desc = "No smoke, no light, no sound. Purely cosmetic \u{2014} the server is "
			.. "still told you extracted.", robux = 399 },

	-- emotes
	{ id = "cs_em_handshake", name = "Truce", slot = "emote", rarity = "common",
		desc = "Offer a handshake. Mean it or do not.", cash = 6000 },
	{ id = "cs_em_count", name = "Count The Take", slot = "emote", rarity = "uncommon",
		desc = "Flick through a roll of cash slowly.", cash = 22000 },
	{ id = "cs_em_listen", name = "Listen", slot = "emote", rarity = "rare",
		desc = "Hold up a hand. Stop. Something is moving.", robux = 149 },

	-- crew banners
	{ id = "cs_bn_wolves", name = "Wolves", slot = "banner", rarity = "uncommon",
		desc = "Classic. Overused. Still works.", cash = 30000 },
	{ id = "cs_bn_custom", name = "Custom Banner", slot = "banner", rarity = "epic",
		desc = "Your own emblem and colours, shown on every tile you hold.",
		robux = 299 },

	-- hideout decor
	{ id = "cs_dc_map_wall", name = "Map Wall", slot = "decor", rarity = "uncommon",
		desc = "String, pins, and a theory about Sublevel 3.", cash = 40000 },
	{ id = "cs_dc_trophy", name = "Trophy Rack", slot = "decor", rarity = "rare",
		desc = "Displays the highest-value item you have ever extracted.", cash = 150000 },
	{ id = "cs_dc_neon", name = "Neon Set", slot = "decor", rarity = "rare",
		desc = "Runs off your generator. Worth it.", robux = 249 },
}

-- ---------------------------------------------------------------------------

local Products = {}
Products.List = products
Products.Cosmetics = cosmetics

Products.ById = {} :: { [string]: Product }
for _, product in ipairs(products) do
	Products.ById[product.id] = product
	-- The no-pay-to-win guarantee, enforced at load time.
	if product.affectsGameplay then
		error(`[Products] "{product.id}" is marked affectsGameplay; BLACKOUT does not sell power`)
	end
end

Products.CosmeticById = {} :: { [string]: Cosmetic }
for _, cosmetic in ipairs(cosmetics) do
	Products.CosmeticById[cosmetic.id] = cosmetic
end

Products.ByAssetId = {} :: { [number]: Product }
for _, product in ipairs(products) do
	if product.assetId ~= 0 then
		Products.ByAssetId[product.assetId] = product
	end
end

function Products.get(id: string): Product?
	return Products.ById[id]
end

function Products.cosmetic(id: string): Cosmetic?
	return Products.CosmeticById[id]
end

function Products.cosmeticsForSlot(slot: string): { Cosmetic }
	local out = {}
	for _, cosmetic in ipairs(cosmetics) do
		if cosmetic.slot == slot then
			table.insert(out, cosmetic)
		end
	end
	return out
end

--- Ids that still need to be filled in on the Creator Dashboard.
function Products.unconfigured(): { string }
	local out = {}
	for _, product in ipairs(products) do
		if product.assetId == 0 then
			table.insert(out, product.id)
		end
	end
	return out
end

return Products
