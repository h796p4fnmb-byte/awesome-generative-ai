--!nocheck
--[[
	Smoke test assertions.

	Run with `./tools/smoketest.sh`. These exercise the parts of BLACKOUT that
	are pure logic and therefore testable without a running Roblox server:
	config cross-references, inventory maths, the economy, progression curves
	and save migrations.

	The single most valuable line in here is the first one: requiring Config
	runs its validator, which walks every loot table, enemy, mission and
	district and errors on any dangling id.
]]

local passed = 0
local failed = 0

local function check(name: string, ok: boolean, detail: string?)
	if ok then
		passed += 1
	else
		failed += 1
		print(`  FAIL  {name}{detail and ("  \u{2014} " .. detail) or ""}`)
	end
end

local function section(name: string)
	print(`\n{name}`)
end

local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 0.0001)
end

-- ---------------------------------------------------------------------------
section("config loads and validates")
-- ---------------------------------------------------------------------------

local Config = require(Blackout.Config)
check("Config requires without error", Config ~= nil)
check("config is frozen", table.isfrozen(Config))
check("version is set", type(Config.Game.Version) == "string")

local Items = Config.Items
local Weapons = Config.Weapons
local Districts = Config.Districts
local LootTables = Config.LootTables
local Progression = Config.Progression
local Factions = Config.Factions
local Clues = Config.Clues
local Hideout = Config.Hideout
local Products = Config.Products

check("item catalogue is populated", #Items.List >= 60, `{#Items.List} items`)
check("five districts", #Districts.List == 5, `{#Districts.List}`)
check("every weapon has an item", (function()
	for _, weapon in ipairs(Weapons.List) do
		if not Items.get(weapon.id) then
			return false
		end
	end
	return true
end)())

check("no duplicate item ids", (function()
	local seen = {}
	for _, item in ipairs(Items.List) do
		if seen[item.id] then
			return false
		end
		seen[item.id] = true
	end
	return true
end)())

check("every loot table entry resolves", (function()
	for _, definition in ipairs(LootTables.List) do
		for _, entry in ipairs(definition.entries) do
			if not Items.get(entry.id) then
				return false
			end
			if entry.min > entry.max or entry.min < 1 then
				return false
			end
		end
	end
	return true
end)())

check("every district has a loot mix and a rarity ceiling", (function()
	for _, district in ipairs(Districts.List) do
		if not LootTables.DistrictMix[district.id] then
			return false
		end
		if not LootTables.RarityCeiling[district.id] then
			return false
		end
	end
	return true
end)())

check("every district has at least one extraction point", (function()
	for _, district in ipairs(Districts.List) do
		if #district.extractionPoints == 0 then
			return false
		end
	end
	return true
end)())

-- ---------------------------------------------------------------------------
section("geography")
-- ---------------------------------------------------------------------------

local downtown = Districts.ById.downtown
check("position at a district centre resolves to it",
	Districts.atPosition(downtown.center) ~= nil
		and Districts.atPosition(downtown.center).id == "downtown")

check("position far outside the city resolves to nothing",
	Districts.atPosition(Vector3.new(99999, 0, 99999)) == nil)

check("deep positions resolve to the undercity",
	(function()
		local under = Districts.ById.underground
		local found = Districts.atPosition(Vector3.new(under.center.X, -60, under.center.Z))
		return found ~= nil and found.id == "underground"
	end)())

check("surface districts do not overlap each other", (function()
	local list = {}
	for _, district in ipairs(Districts.List) do
		if district.id ~= "underground" then
			table.insert(list, district)
		end
	end
	for i = 1, #list do
		for j = i + 1, #list do
			local a, b = list[i], list[j]
			local overlapX = math.abs(a.center.X - b.center.X) < (a.size.X + b.size.X) / 2
			local overlapZ = math.abs(a.center.Z - b.center.Z) < (a.size.Y + b.size.Y) / 2
			if overlapX and overlapZ then
				return false, `{a.id} overlaps {b.id}`
			end
		end
	end
	return true
end)())

check("extraction points are inside their own district", (function()
	for _, point in ipairs(Districts.allExtractionPoints()) do
		local district = Districts.ById[point.districtId]
		local half = district.size / 2
		local dx = math.abs(point.position.X - district.center.X)
		local dz = math.abs(point.position.Z - district.center.Z)
		if dx > half.X or dz > half.Y then
			return false
		end
	end
	return true
end)())

-- ---------------------------------------------------------------------------
section("inventory")
-- ---------------------------------------------------------------------------

local Inventory = require(Blackout.Data.Inventory)

local bag = {}
local result = Inventory.add(bag, "pw_battery", 5, 24, 100)
check("adds a stackable item", result.added == 5 and result.leftover == 0)
check("one slot used for a stack", #bag == 1)

Inventory.add(bag, "pw_battery", 30, 24, 100)
check("respects max stack size per slot", (function()
	for _, stack in ipairs(bag) do
		if stack.count > Items.get("pw_battery").stack then
			return false
		end
	end
	return true
end)())

local heavy = {}
local heavyResult = Inventory.add(heavy, "vl_bullion", 10, 24, 30)
check("weight limit stops the add",
	heavyResult.added == 2 and heavyResult.leftover == 8,
	`added {heavyResult.added}, left {heavyResult.leftover}`)
check("weight limit reports why", heavyResult.reason == "too heavy")

local slotCapped = {}
for _ = 1, 30 do
	Inventory.add(slotCapped, "wp_pipe", 1, 8, 10000)
end
check("slot limit is enforced", #slotCapped == 8, `{#slotCapped} slots`)

check("weight is computed from the catalogue",
	near(Inventory.weight({ { id = "vl_bullion", count = 2 } }), 24.8))
check("value is computed from the catalogue",
	Inventory.value({ { id = "vl_prototype_chip", count = 1 } }) == 250000)

local removeBag = {}
Inventory.add(removeBag, "am_rifle", 100, 24, 1000)
local removed = Inventory.remove(removeBag, "am_rifle", 40)
check("removes across stacks", removed == 40)
check("count reflects the removal", Inventory.count(removeBag, "am_rifle") == 60)

check("unique items get a uid", (function()
	local stack = Inventory.makeStack("wp_ar", 1)
	return stack ~= nil and stack.uid ~= nil and stack.durability == 1
end)())
check("weapons are created loaded", (function()
	local stack = Inventory.makeStack("wp_ar", 1)
	return stack.ammo == Weapons.get("wp_ar").magazine
end)())
check("unknown ids make no stack", Inventory.makeStack("not_a_real_item", 1) == nil)

-- death split
local deathBag = {}
for _, id in ipairs({ "vl_bullion", "vl_watch", "md_medkit", "pw_battery", "mt_scrap" }) do
	table.insert(deathBag, { id = id, count = 1, uid = id })
end
local dropped, kept = Inventory.splitForDeath(deathBag, 0.6, nil)
check("death drops the configured fraction", #dropped == 3 and #kept == 2,
	`{#dropped} dropped, {#kept} kept`)
check("the most valuable items drop first", dropped[1].id == "vl_bullion")

local protectedDropped, protectedKept = Inventory.splitForDeath(deathBag, 0.6, { vl_bullion = true })
check("protected items are never dropped", (function()
	for _, stack in ipairs(protectedDropped) do
		if stack.id == "vl_bullion" then
			return false
		end
	end
	return #protectedKept >= 2
end)())

-- sanitising hostile input
local dirty = Inventory.sanitise({
	{ id = "pw_battery", count = 99999 },
	{ id = "definitely_not_real", count = 1 },
	{ id = "md_bandage", count = -5 },
	"garbage",
	{ count = 3 },
}, 24)
check("sanitise drops unknown ids", #dirty == 2, `{#dirty} survived`)
check("sanitise clamps counts to the stack size",
	dirty[1].count == Items.get("pw_battery").stack)
check("sanitise floors counts at 1", dirty[2].count == 1)

-- compaction
local messy = {}
for _ = 1, 6 do
	table.insert(messy, { id = "md_bandage", count = 1 })
end
Inventory.compact(messy)
check("compact merges partial stacks", #messy == 1 and messy[1].count == 6)

-- carry capacity
check("capacity grows with level and perks",
	Inventory.capacityFor(1, 0, false) < Inventory.capacityFor(60, 15, true))

-- ---------------------------------------------------------------------------
section("progression")
-- ---------------------------------------------------------------------------

check("xp per level increases", (function()
	for level = 1, 59 do
		if Progression.xpForLevel(level) >= Progression.xpForLevel(level + 1) then
			return false
		end
	end
	return true
end)())

check("resolve round-trips", (function()
	for _, level in ipairs({ 1, 2, 7, 23, 45, 60 }) do
		local total = Progression.totalXpForLevel(level)
		local resolved = Progression.resolve(total)
		if resolved ~= level then
			return false, `level {level} resolved to {resolved}`
		end
	end
	return true
end)())

check("level is capped", Progression.resolve(999999999) == Progression.MaxLevel)

check("perk points cannot buy every perk", (function()
	local available = Progression.perkPointsAt(Progression.MaxLevel)
	local total = 0
	for _, perk in ipairs(Progression.Perks) do
		total += perk.maxRank * perk.costPerRank
	end
	return available < total, `{available} available vs {total} needed`
end)())

check("no perk grants raw damage", (function()
	for _, perk in ipairs(Progression.Perks) do
		local stat = perk.effect.stat:lower()
		if stat:find("damage") or stat:find("firerate") or stat:find("accuracy") then
			return false
		end
	end
	return true
end)())

check("computeStats sums ranks", (function()
	local stats = Progression.computeStats({ pk_mule = 3 })
	return near(stats.carryWeight, 9)
end)())

check("computeStats caps at maxRank", (function()
	local perk = Progression.PerkById.pk_mule
	local stats = Progression.computeStats({ pk_mule = 999 })
	return near(stats.carryWeight, perk.perRank ~= nil and 0 or perk.effect.perRank * perk.maxRank)
end)())

-- ---------------------------------------------------------------------------
section("combat maths")
-- ---------------------------------------------------------------------------

local ar = Weapons.get("wp_ar")
check("damage is flat inside optimal range",
	Weapons.damageAtRange(ar, ar.range - 1) == ar.damage)
check("damage falls off past optimal range",
	Weapons.damageAtRange(ar, ar.range * 1.8) < ar.damage)
check("damage never falls below the falloff floor",
	Weapons.damageAtRange(ar, 99999) >= ar.damage * ar.falloff - 0.001)
check("fire interval matches rpm", near(Weapons.fireInterval(ar), 60 / ar.rpm))

check("no weapon kills in under half a second", (function()
	for _, weapon in ipairs(Weapons.List) do
		if weapon.slot == "melee" then
			continue
		end
		local perSecond = (weapon.damage * weapon.pellets) * (weapon.rpm / 60)
		if perSecond > 400 then
			return false, `{weapon.id} does {math.floor(perSecond)} dps`
		end
	end
	return true
end)())

-- ---------------------------------------------------------------------------
section("factions and reputation")
-- ---------------------------------------------------------------------------

check("standing bands are ordered", (function()
	local previous = -math.huge
	for _, standing in ipairs(Factions.StandingOrder) do
		local threshold = Factions.ById.scavengers.thresholds[standing]
		if threshold < previous then
			return false
		end
		previous = threshold
	end
	return true
end)())

check("high reputation reads as trusted",
	Factions.standingFor("scavengers", 900) == "trusted")
check("very low reputation reads as hunted",
	Factions.standingFor("scavengers", -900) == "hunted")
check("hostile factions shoot on sight",
	Factions.isHostile("scavengers", -400) == true)
check("friendly factions do not",
	Factions.isHostile("scavengers", 400) == false)
check("Delta is hostile until you earn otherwise",
	Factions.isHostile("military", 0) == true)

check("helping one faction costs you with its rivals", (function()
	local changes = Factions.rippleFor("scavengers", 100)
	return changes.scavengers == 100 and (changes.corporate or 0) < 0
end)())

check("losing reputation does not ripple", (function()
	local changes = Factions.rippleFor("scavengers", -100)
	local count = 0
	for _ in pairs(changes) do
		count += 1
	end
	return count == 1
end)())

-- ---------------------------------------------------------------------------
section("investigation")
-- ---------------------------------------------------------------------------

check("chapter thresholds increase", (function()
	local previous = 0
	for _, chapter in ipairs(Clues.Chapters) do
		if chapter.threshold <= previous then
			return false
		end
		previous = chapter.threshold
	end
	return true
end)())

check("a fresh world is on chapter 1", Clues.chapterForGlobalCount(0) == 1)
check("crossing a threshold advances the chapter",
	Clues.chapterForGlobalCount(Clues.Chapters[1].threshold) == 2)
check("chapter never exceeds the last one",
	Clues.chapterForGlobalCount(99999999) == #Clues.Chapters)
check("progress is a 0..1 fraction", (function()
	for _, count in ipairs({ 0, 100, 700, 3000, 9999 }) do
		local progress = Clues.chapterProgress(count)
		if progress < 0 or progress > 1 then
			return false
		end
	end
	return true
end)())

check("every clue belongs to a real chapter", (function()
	for _, clue in ipairs(Clues.List) do
		if not Clues.chapter(clue.chapter) then
			return false
		end
	end
	return true
end)())

check("clue sources are real loot tables", (function()
	for _, clue in ipairs(Clues.List) do
		if clue.source and not LootTables.ById[clue.source] then
			return false
		end
	end
	return true
end)())

-- ---------------------------------------------------------------------------
section("hideout economy")
-- ---------------------------------------------------------------------------

check("ten tiers", Hideout.MaxTier == 10)
check("tier cost increases", (function()
	local previous = -1
	for _, tier in ipairs(Hideout.Tiers) do
		if tier.cost < previous then
			return false
		end
		previous = tier.cost
	end
	return true
end)())
check("stash slots increase with tier", (function()
	local previous = 0
	for _, tier in ipairs(Hideout.Tiers) do
		if tier.stashSlots <= previous then
			return false
		end
		previous = tier.stashSlots
	end
	return true
end)())
check("tier 1 is free", Hideout.get(1).cost == 0)
check("upgrade cost is the next tier's cost",
	Hideout.upgradeCost(1) == Hideout.Tiers[2].cost)
check("there is no upgrade past the last tier",
	Hideout.upgradeCost(Hideout.MaxTier) == nil)
check("features accumulate", (function()
	for tier = 2, Hideout.MaxTier do
		if #Hideout.get(tier).features < #Hideout.get(tier - 1).features then
			return false
		end
	end
	return true
end)())
check("tier 6 powers through a blackout", Hideout.hasFeature(6, "generator"))
check("tier 1 does not", not Hideout.hasFeature(1, "generator"))

-- ---------------------------------------------------------------------------
section("monetisation")
-- ---------------------------------------------------------------------------

check("no purchasable product affects gameplay", (function()
	for _, product in ipairs(Products.List) do
		if product.affectsGameplay then
			return false
		end
	end
	return true
end)())

check("no cosmetic sits in a gameplay slot", (function()
	local allowed = {
		outfit = true, backpack = true, weaponSkin = true, vehicleSkin = true,
		extractionFx = true, emote = true, banner = true, decor = true,
	}
	for _, cosmetic in ipairs(Products.Cosmetics) do
		if not allowed[cosmetic.slot] then
			return false, cosmetic.id
		end
	end
	return true
end)())

check("earned cosmetics are not for sale", (function()
	for _, cosmetic in ipairs(Products.Cosmetics) do
		if cosmetic.earnedBy and (cosmetic.cash or cosmetic.robux) then
			return false
		end
	end
	return true
end)())

-- ---------------------------------------------------------------------------
section("saves")
-- ---------------------------------------------------------------------------

local Schema = require(Blackout.Data.Schema)

local fresh = Schema.default(1234)
check("a new profile is at the current version", fresh.version == Schema.CURRENT_VERSION)
check("a new profile starts at hideout tier 1", fresh.hideout.tier == 1)
check("a new profile has starting cash",
	fresh.bank == Config.Game.Economy.StartingCash)
check("Delta starts hostile to a new player", fresh.reputation.military < 0)

-- a legacy v1 profile: flat reputation, stats at the top level
local legacy = {
	version = 1,
	bank = 5000,
	xp = 900,
	reputation = 120,
	totalExtractions = 7,
	totalDeaths = 3,
	hideout = { tier = 2, stash = {} },
}
local migrated, changed = Schema.migrate(legacy, 1234)
check("migration reports that it changed something", changed)
check("migration lands on the current version", migrated.version == Schema.CURRENT_VERSION)
check("v1 flat reputation becomes a table",
	type(migrated.reputation) == "table" and migrated.reputation.scavengers == 120)
check("v2 top-level stats move into stats",
	migrated.stats.extractions == 7 and migrated.stats.deaths == 3)
check("migration keeps existing values", migrated.bank == 5000 and migrated.xp == 900)
check("migration keeps the hideout tier", migrated.hideout.tier == 2)
check("migration fills in missing fields",
	migrated.cosmeticsOwned ~= nil and migrated.missions ~= nil)

local garbage, garbageChanged = Schema.migrate("not a profile", 1234)
check("garbage saves fall back to a fresh profile",
	garbage.version == Schema.CURRENT_VERSION and garbageChanged)

local twice = Schema.migrate(Schema.default(1), 1)
check("migrating a current profile is stable", twice.version == Schema.CURRENT_VERSION)

-- ---------------------------------------------------------------------------
section("formatting")
-- ---------------------------------------------------------------------------

local Format = require(Blackout.Lib.Format)
check("comma groups thousands", Format.comma(1234567) == "1,234,567")
check("comma handles small numbers", Format.comma(42) == "42")
check("money abbreviates millions", Format.money(1234567) == "$1.23M")
check("money abbreviates thousands", Format.money(45000) == "$45.0K")
check("money leaves small values exact", Format.money(850) == "$850")
check("money handles negatives", Format.money(-1500000):sub(1, 2) == "-$")
check("clock formats mm:ss", Format.clock(95) == "1:35")
check("clock floors at zero", Format.clock(-10) == "0:00")
check("percent formats", Format.percent(0.42) == "42%")
check("truncate shortens long names",
	utf8.len(Format.truncate("aaaaaaaaaaaaaaaaaaaa", 8)) <= 8)
check("truncate leaves short names alone", Format.truncate("short", 20) == "short")
check("truncate never splits a multi-byte character", (function()
	local name = string.rep("\u{3042}", 12) -- twelve 3-byte characters
	local cut = Format.truncate(name, 6)
	return utf8.len(cut) ~= nil and utf8.len(cut) <= 6
end)())

-- ---------------------------------------------------------------------------
section("rng")
-- ---------------------------------------------------------------------------

local Rng = require(Blackout.Lib.Rng)
check("the same seed gives the same sequence", (function()
	local a, b = Rng.stream(42), Rng.stream(42)
	for _ = 1, 20 do
		if a:int(1, 1000) ~= b:int(1, 1000) then
			return false
		end
	end
	return true
end)())

check("different seeds diverge", (function()
	local a, b = Rng.stream(1), Rng.stream(2)
	for _ = 1, 20 do
		if a:int(1, 1000000) ~= b:int(1, 1000000) then
			return true
		end
	end
	return false
end)())

check("weighted picks respect weights", (function()
	local stream = Rng.stream(7)
	local counts = { heavy = 0, light = 0 }
	local entries = {
		{ weight = 95, value = "heavy" },
		{ weight = 5, value = "light" },
	}
	for _ = 1, 2000 do
		local picked = stream:weighted(entries)
		counts[picked] += 1
	end
	return counts.heavy > counts.light * 4, `{counts.heavy} vs {counts.light}`
end)())

check("shuffle keeps every element", (function()
	local list = {}
	for index = 1, 50 do
		list[index] = index
	end
	Rng.stream(3):shuffle(list)
	local seen = {}
	for _, value in ipairs(list) do
		seen[value] = true
	end
	for index = 1, 50 do
		if not seen[index] then
			return false
		end
	end
	return #list == 50
end)())

check("hash is stable", Rng.hash("downtown") == Rng.hash("downtown"))
check("hash distinguishes strings", Rng.hash("downtown") ~= Rng.hash("suburbs"))

-- ---------------------------------------------------------------------------
section("table utilities")
-- ---------------------------------------------------------------------------

local TableKit = require(Blackout.Lib.TableKit)
check("deepCopy is deep", (function()
	local source = { nested = { value = 1 } }
	local copy = TableKit.deepCopy(source)
	copy.nested.value = 2
	return source.nested.value == 1
end)())
check("reconcile fills missing keys", (function()
	local target = { a = 1 }
	TableKit.reconcile(target, { a = 9, b = 2, c = { d = 3 } })
	return target.a == 1 and target.b == 2 and target.c.d == 3
end)())
check("deepFreeze freezes nested tables", (function()
	local frozen = TableKit.deepFreeze({ nested = { value = 1 } })
	return table.isfrozen(frozen) and table.isfrozen(frozen.nested)
end)())

-- ---------------------------------------------------------------------------

print(`\n{string.rep("-", 52)}`)
if failed == 0 then
	print(`OK: {passed} assertions passed.`)
else
	print(`{failed} of {passed + failed} assertions FAILED.`)
	error("smoke test failed", 0)
end
