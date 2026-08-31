--!strict
--[[
	LootService — what is inside every container in the city.

	Contents are rolled lazily, the first time someone opens a container, and
	are then *shared*: if you and another crew both run for the same safe, the
	first one there empties it. That is deliberate. Instanced loot removes the
	reason to race, and racing is where the stories come from.

	Containers refresh at dawn, so a district that was stripped bare during the
	night is worth walking again in the morning.

	Nothing about a container's contents exists on the client until the server
	sends it, and the server re-checks distance on every take.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Inventory = require(Blackout.Data.Inventory)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)
local Rng = require(Blackout.Lib.Rng)
local Signal = require(Blackout.Lib.Signal)
local Types = require(Blackout.Types)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("LootService")

local Items = Config.Items
local LootTables = Config.LootTables
local Clues = Config.Clues
local GameConfig = Config.Game
local Progression = Config.Progression

local LootService = {
	Name = "LootService",
	Priority = 35,
}

LootService.ContainerSearched = Signal.new()
LootService.ItemLooted = Signal.new()

local MAX_INTERACT_DISTANCE = 18 -- generous; the prompt itself is tighter

type LiveContainer = {
	id: string,
	districtId: string,
	contents: { Types.Stack },
	rolled: boolean,
	position: Vector3,
	lootTableId: string?,
	locked: boolean,
	dynamic: boolean,
	model: Model?,
	expiresAt: number?,
	label: string?,
	viewers: { [Player]: boolean },
}

local containers: { [string]: LiveContainer } = {}
local rng = Rng.new()
local dynamicCounter = 0

-- ---------------------------------------------------------------------------
-- rolling
-- ---------------------------------------------------------------------------

local RARITY_RANK = Items.RarityOrder

--- Rolls one container's contents. `quality` scales how often a roll is
--- allowed to keep a high-rarity result.
local function rollContents(districtId: string, lootTableId: string?, quality: number): { Types.Stack }
	local tableId = lootTableId
	if not tableId then
		local mix = LootTables.DistrictMix[districtId] or LootTables.DistrictMix.suburbs
		tableId = rng:weighted(mix)
	end

	local definition = LootTables.ById[tableId :: string]
	if not definition then
		return {}
	end

	local ceiling = LootTables.RarityCeiling[districtId] or "rare"
	local ceilingRank = RARITY_RANK[ceiling] or 3

	local out: { Types.Stack } = {}
	local rolls = rng:int(definition.rolls.Min, definition.rolls.Max)

	for _ = 1, rolls do
		if rng:chance(definition.emptyChance) then
			continue
		end

		local entries = {}
		for _, entry in ipairs(definition.entries) do
			table.insert(entries, { weight = entry.weight, value = entry })
		end
		local picked = rng:weighted(entries)

		local item = Items.get(picked.id)
		if not item then
			continue
		end

		-- The rarity ceiling: a Suburbs bedside table cannot produce a
		-- Prototype Chip no matter how lucky the roll was. A high district
		-- quality gives one chance to keep an over-ceiling result.
		local rank = RARITY_RANK[item.rarity] or 1
		if rank > ceilingRank and not rng:chance(math.clamp((quality - 1) * 0.5, 0, 0.45)) then
			continue
		end

		local count = rng:int(picked.min, picked.max)
		if count <= 0 then
			continue
		end

		local stack = Inventory.makeStack(picked.id, count)
		if stack then
			table.insert(out, stack)
		end
	end

	-- Clue injection: intel that advances the global investigation rides along
	-- in the same containers, so lore is found by playing, not by a side mode.
	local lore = Registry.find("LoreService")
	local chapter = lore and lore:GetChapter() or 1
	local candidates = Clues.candidatesFor(tableId :: string, chapter)
	if #candidates > 0 and rng:chance(0.05 * quality) then
		local clue = rng:weighted((function()
			local weighted = {}
			for _, candidate in ipairs(candidates) do
				table.insert(weighted, { weight = candidate.weight, value = candidate })
			end
			return weighted
		end)())
		local stack = Inventory.makeStack("in_document", 1)
		if stack then
			stack.skin = clue.id -- carries which clue this document is
			table.insert(out, stack)
		end
	end

	Inventory.compact(out)
	return out
end

local function ensureRolled(container: LiveContainer)
	if container.rolled then
		return
	end
	container.rolled = true

	local district = Config.Districts.ById[container.districtId]
	local cycle = Registry.find("CycleService")
	local quality = (district and district.lootQuality or 1)
		* (cycle and cycle:LootMultiplier(container.districtId) or 1)

	container.contents = rollContents(container.districtId, container.lootTableId, quality)
end

-- ---------------------------------------------------------------------------
-- access
-- ---------------------------------------------------------------------------

local function serialise(container: LiveContainer)
	local out = {}
	for index, stack in ipairs(container.contents) do
		local item = Items.get(stack.id)
		table.insert(out, {
			index = index,
			id = stack.id,
			name = item and item.name or stack.id,
			rarity = item and item.rarity or "common",
			count = stack.count,
			weight = item and item.weight * stack.count or 0,
			value = item and item.value * stack.count or 0,
		})
	end
	return {
		containerId = container.id,
		label = container.label or "Container",
		items = out,
	}
end

local function withinReach(player: Player, position: Vector3): boolean
	local playerService = Registry.get("PlayerService")
	local root = playerService:GetRootPart(player)
	if not root then
		return false
	end
	return (root.Position - position).Magnitude <= MAX_INTERACT_DISTANCE
end

--- Opens a container for a player, rolling its contents if this is the first
--- time anyone has looked inside.
function LootService:Open(player: Player, containerId: string): boolean
	local container = containers[containerId]
	if not container then
		return false
	end
	if not withinReach(player, container.position) then
		return false
	end

	if container.locked then
		local inventory = Registry.get("InventoryService")
		local hasPick = inventory:BagHas(player, "tl_lockpick", 1)
		local hasBreach = inventory:GetEquipped(player, "primary") ~= nil
			and Items.hasTag((inventory:GetEquipped(player, "primary") :: any).id, "breach")
		local hasCrowbar = inventory:BagHas(player, "wp_crowbar", 1)

		if hasPick then
			inventory:RemoveFromBag(player, "tl_lockpick", 1)
		elseif not (hasBreach or hasCrowbar) then
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "warn",
				title = "Locked",
				body = "You need a lockpick, a crowbar or something louder.",
			})
			return false
		else
			-- Forcing a lock is loud.
			Registry.get("PlayerService"):AddPresence(player, GameConfig.Presence.DoorBreach)
		end

		container.locked = false
		if container.model then
			container.model:SetAttribute("Locked", false)
		end
	end

	ensureRolled(container)
	container.viewers[player] = true

	Registry.get("PlayerService"):AddPresence(player, GameConfig.Presence.LootContainer)

	Net.fire(player, Remotes.ToClient.LOOT_WINDOW, serialise(container))

	local data = Registry.get("DataService")
	data:Update(player, function(profile)
		profile.xp += Progression.XpRewards.lootContainer
	end)

	LootService.ContainerSearched:Fire(player, containerId)
	return true
end

--- Takes one entry out of an open container.
function LootService:Take(player: Player, containerId: string, index: number): boolean
	local container = containers[containerId]
	if not container or not container.viewers[player] then
		return false
	end
	if not withinReach(player, container.position) then
		Net.fire(player, Remotes.ToClient.LOOT_WINDOW_CLOSE)
		container.viewers[player] = nil
		return false
	end

	local stack = container.contents[index]
	if not stack then
		return false
	end

	local inventory = Registry.get("InventoryService")
	local moved = table.clone(stack)

	if not inventory:AddStackToBag(player, moved) then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "No room",
			body = "Your bag is full or too heavy.",
		})
		return false
	end

	table.remove(container.contents, index)

	local item = Items.get(stack.id)
	if item and (item.rarity == "epic" or item.rarity == "legendary" or item.rarity == "mythic") then
		local data = Registry.get("DataService")
		data:Update(player, function(profile)
			profile.xp += Progression.XpRewards.lootRareItem
		end)
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "rare",
			title = item.name,
			body = `Worth ${item.value * stack.count}. Now get it home.`,
		})
	end

	-- If this document carries a clue, credit it.
	if stack.skin and Clues.get(stack.skin) then
		local lore = Registry.find("LoreService")
		if lore then
			lore:RecordClue(player, stack.skin)
		end
	end

	LootService.ItemLooted:Fire(player, stack.id, stack.count)

	-- Refresh every viewer's window; contents are shared, so what you took is
	-- gone from everyone else's list too.
	for viewer in pairs(container.viewers) do
		if viewer.Parent then
			Net.fire(viewer, Remotes.ToClient.LOOT_WINDOW, serialise(container))
		end
	end
	return true
end

function LootService:TakeAll(player: Player, containerId: string)
	local container = containers[containerId]
	if not container then
		return
	end
	-- Walk backwards: taking removes entries as we go.
	for index = #container.contents, 1, -1 do
		LootService:Take(player, containerId, index)
	end
end

function LootService:Close(player: Player, containerId: string?)
	if containerId then
		local container = containers[containerId]
		if container then
			container.viewers[player] = nil
		end
	else
		for _, container in pairs(containers) do
			container.viewers[player] = nil
		end
	end
end

-- ---------------------------------------------------------------------------
-- dynamic containers (death bags, NPC drops, blackout caches)
-- ---------------------------------------------------------------------------

--- Spawns a lootable bag in the world. `lifetime` of 0 uses the configured
--- default; the bag despawns when it runs out.
function LootService:CreateDropBag(
	position: Vector3,
	stacks: { Types.Stack },
	lifetime: number,
	label: string
): string
	dynamicCounter += 1
	local id = `drop_{dynamicCounter}`
	local duration = lifetime > 0 and lifetime or GameConfig.Death.DuffelLifetime

	local model = Instance.new("Model")
	model.Name = "DropBag"

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(4, 2.5, 2.5)
	body.CFrame = CFrame.new(position + Vector3.new(0, 1.5, 0))
	body.Color = Color3.fromRGB(56, 52, 46)
	body.Material = Enum.Material.Fabric
	body.Anchored = true
	body.Parent = model

	local glow = Instance.new("PointLight")
	glow.Brightness = 0.8
	glow.Range = 14
	glow.Color = Color3.fromRGB(220, 180, 90)
	glow.Parent = body

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Interact"
	prompt.ActionText = "Loot"
	prompt.ObjectText = label
	prompt.HoldDuration = GameConfig.Death.DuffelLootTime
	prompt.MaxActivationDistance = 12
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.Parent = body
	CollectionService:AddTag(prompt, "ContainerPrompt")

	model:SetAttribute("ContainerId", id)
	model.PrimaryPart = body
	CollectionService:AddTag(model, "Container")
	model.Parent = workspace

	local district = Config.Districts.atPosition(position)
	containers[id] = {
		id = id,
		districtId = district and district.id or "suburbs",
		contents = stacks,
		rolled = true,
		position = body.Position,
		lootTableId = nil,
		locked = false,
		dynamic = true,
		model = model,
		expiresAt = os.clock() + duration,
		label = label,
		viewers = {},
	}

	return id
end

--- A cache that only exists while the city is fully dark.
function LootService:SpawnBlackoutCache(position: Vector3)
	local contents = rollContents("downtown", "blackout_cache", 2.5)
	local id = LootService:CreateDropBag(position, contents, GameConfig.Cycle.BlackoutDuration, "Blackout Cache")
	local container = containers[id]
	if container and container.model then
		local body = container.model:FindFirstChild("Body") :: BasePart?
		if body then
			body.Color = Color3.fromRGB(120, 40, 40)
			body.Material = Enum.Material.Metal
			local light = body:FindFirstChildOfClass("PointLight")
			if light then
				light.Color = Color3.fromRGB(255, 70, 70)
				light.Brightness = 3
				light.Range = 40
			end
		end
	end
end

--- Rolls a corpse drop for a dead NPC.
function LootService:CreateNpcDrop(position: Vector3, lootTableId: string, districtId: string, label: string)
	local contents = rollContents(districtId, lootTableId, 1)
	if #contents == 0 then
		return
	end
	LootService:CreateDropBag(position, contents, 180, label)
end

function LootService:GetContainer(containerId: string): LiveContainer?
	return containers[containerId]
end

-- ---------------------------------------------------------------------------

function LootService:Step()
	-- Expire dynamic containers.
	local now = os.clock()
	for id, container in pairs(containers) do
		if container.dynamic and container.expiresAt and now > container.expiresAt then
			if container.model then
				container.model:Destroy()
			end
			containers[id] = nil
		end
	end
end

function LootService:Init()
	Net.on(Remotes.ToServer.LOOT_TAKE, function(player: Player, containerId: any, index: any)
		if typeof(containerId) == "string" and typeof(index) == "number" then
			LootService:Take(player, containerId, math.floor(index))
		end
	end)

	Net.on(Remotes.ToServer.LOOT_TAKE_ALL, function(player: Player, containerId: any)
		if typeof(containerId) == "string" then
			LootService:TakeAll(player, containerId)
		end
	end)

	Net.on(Remotes.ToServer.INTERACT_CANCEL, function(player: Player)
		LootService:Close(player, nil)
	end)

	Net.setLimit(Remotes.ToServer.LOOT_TAKE, 20, 40)
	Net.setLimit(Remotes.ToServer.LOOT_TAKE_ALL, 4, 8)
end

function LootService:Start()
	local world = Registry.get("WorldService")
	local cycle = Registry.get("CycleService")

	-- Register every generated container. Contents stay unrolled until opened,
	-- so a fresh server does not spend a second rolling 900 loot tables.
	for _, record in ipairs(world:GetContainers()) do
		local override: string? = nil
		if record.kind == "vehicle" then
			override = "vehicle"
		end
		containers[record.id] = {
			id = record.id,
			districtId = record.districtId,
			contents = {},
			rolled = false,
			position = record.position,
			lootTableId = override,
			locked = record.locked,
			dynamic = false,
			model = nil,
			expiresAt = nil,
			label = nil,
			viewers = {},
		}
	end

	-- Facility containers are explicitly tagged with their table by the
	-- generator, which is how Sublevel 3 loot stays out of the district mix.
	for _, model in ipairs(CollectionService:GetTagged("Container")) do
		local id = model:GetAttribute("ContainerId")
		local override = model:GetAttribute("LootTable")
		if typeof(id) == "string" and typeof(override) == "string" and containers[id] then
			containers[id].lootTableId = override
		end
	end

	log:info(`{#world:GetContainers()} containers registered`)

	-- The prompt fires here; distance and lock state are re-checked in Open.
	for _, prompt in ipairs(CollectionService:GetTagged("ContainerPrompt")) do
		prompt.Triggered:Connect(function(player)
			local model = prompt:FindFirstAncestorOfClass("Model")
			local id = model and model:GetAttribute("ContainerId")
			if typeof(id) == "string" then
				LootService:Open(player, id)
			end
		end)
	end
	CollectionService:GetInstanceAddedSignal("ContainerPrompt"):Connect(function(prompt)
		(prompt :: ProximityPrompt).Triggered:Connect(function(player)
			local model = prompt:FindFirstAncestorOfClass("Model")
			local id = model and model:GetAttribute("ContainerId")
			if typeof(id) == "string" then
				LootService:Open(player, id)
			end
		end)
	end)

	-- Dawn restocks the city.
	cycle.PhaseChanged:Connect(function(phase: string)
		if phase ~= "dawn" then
			return
		end
		local restocked = 0
		for _, container in pairs(containers) do
			if not container.dynamic and container.rolled then
				container.rolled = false
				container.contents = {}
				restocked += 1
			end
		end
		log:info(`dawn: {restocked} containers restocked`)
	end)

	-- Blackout caches: rare loot that only exists while the city is dark.
	cycle.PhaseChanged:Connect(function(phase: string)
		if phase ~= "blackout" then
			return
		end
		local nodes = world:GetVehicleNodes()
		if #nodes == 0 then
			return
		end
		local count = math.clamp(#nodes // 8, 4, 14)
		for _ = 1, count do
			local node = nodes[rng:int(1, #nodes)]
			LootService:SpawnBlackoutCache(node.cframe.Position + Vector3.new(0, 1, 0))
		end
		log:info(`blackout: {count} caches spawned`)
	end)
end

return LootService
