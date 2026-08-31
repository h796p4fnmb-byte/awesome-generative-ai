--!strict
--[[
	HideoutService — the one place in the city that is yours.

	Each player gets an instanced interior, generated from their tier, parked
	well above the map and reached by teleport from their door on the hideout
	row. Instancing means a hideout can never be griefed by a stranger walking
	in, while the *door* is in the world, in the safe zone, where everyone can
	see who goes in and out.

	The hideout is also an extraction point: walking through your own door with
	a full bag secures it, faster than a public pad, which is the reward for
	having built the thing in the first place.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Log = require(Blackout.Lib.Log)
local Net = require(Blackout.Lib.Net)
local Props = require(script.Parent.Parent.World.Props)
local Remotes = require(Blackout.Lib.Remotes)
local Trove = require(Blackout.Lib.Trove)

local Registry = require(script.Parent.Parent.Registry)

local log = Log.new("HideoutService")

local Hideout = Config.Hideout

local HideoutService = {
	Name = "HideoutService",
	Priority = 55,
}

local INTERIOR_ORIGIN = Vector3.new(0, 4000, 0)
local INTERIOR_SPACING = 180

type Instanced = {
	player: Player,
	slot: number,
	model: Model,
	spawnCFrame: CFrame,
	exitCFrame: CFrame,
	tier: number,
	trove: any,
}

local interiors: { [Player]: Instanced } = {}
local plotByPlayer: { [Player]: number } = {}
local occupants: { [Player]: boolean } = {}
local nextSlot = 0

-- ---------------------------------------------------------------------------

local function interiorFolder(): Folder
	local existing = workspace:FindFirstChild("Hideouts")
	if existing then
		return existing :: Folder
	end
	local folder = Instance.new("Folder")
	folder.Name = "Hideouts"
	folder.Parent = workspace
	return folder
end

--- Builds the interior for a tier. Called again whenever the tier changes, so
--- an upgrade is visible the moment it is bought.
local function buildInterior(player: Player, slot: number, tier: number): Instanced
	local definition = Hideout.get(tier)
	local size = definition.roomSize
	local origin = INTERIOR_ORIGIN + Vector3.new((slot % 8) * INTERIOR_SPACING, 0, math.floor(slot / 8) * INTERIOR_SPACING)

	local model = Instance.new("Model")
	model.Name = `Hideout_{player.UserId}`

	local wallColor = Color3.fromRGB(64, 62, 60)
	local function slab(name: string, partSize: Vector3, offset: Vector3, color: Color3, material: Enum.Material)
		local part = Props.part(name, partSize, CFrame.new(origin + offset), color, material)
		part.Parent = model
		return part
	end

	slab("Floor", Vector3.new(size.X, 2, size.Z), Vector3.new(0, -1, 0), Color3.fromRGB(52, 50, 48), Enum.Material.Concrete)
	slab("Ceiling", Vector3.new(size.X, 2, size.Z), Vector3.new(0, size.Y, 0), wallColor, Enum.Material.Concrete)
	slab("WallN", Vector3.new(size.X, size.Y, 2), Vector3.new(0, size.Y / 2, -size.Z / 2), wallColor, Enum.Material.Brick)
	slab("WallS", Vector3.new(size.X, size.Y, 2), Vector3.new(0, size.Y / 2, size.Z / 2), wallColor, Enum.Material.Brick)
	slab("WallE", Vector3.new(2, size.Y, size.Z), Vector3.new(size.X / 2, size.Y / 2, 0), wallColor, Enum.Material.Brick)
	slab("WallW", Vector3.new(2, size.Y, size.Z), Vector3.new(-size.X / 2, size.Y / 2, 0), wallColor, Enum.Material.Brick)

	-- Light. At tier 6+ the generator keeps it on through a blackout.
	local lamp = slab("Lamp", Vector3.new(4, 0.5, 4), Vector3.new(0, size.Y - 2, 0), Color3.fromRGB(240, 232, 200), Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Brightness = 2.4
	light.Range = math.max(size.X, size.Z)
	light.Color = Color3.fromRGB(255, 240, 210)
	light.Parent = lamp
	if not Hideout.hasFeature(tier, "generator") then
		CollectionService:AddTag(lamp.Parent :: Instance, "GridLight")
	end

	-- Storage: the reason the room exists.
	local storage = Props.part(
		"Storage",
		Vector3.new(8, 5, 4),
		CFrame.new(origin + Vector3.new(-size.X / 2 + 8, 2.5, 0)),
		Color3.fromRGB(84, 78, 60),
		Enum.Material.Metal
	)
	storage.Parent = model
	Props.addPrompt(storage, {
		actionText = "Open stash",
		objectText = `Stash \u{00B7} tier {tier}`,
		holdDuration = 0.4,
		maxDistance = 12,
		tag = "StashPrompt",
	})

	-- Feature furniture, one piece per unlocked feature, so the room visibly
	-- fills up as the player invests in it.
	local featurePlacements: { [string]: { position: Vector3, size: Vector3, color: Color3, label: string } } = {
		bed = { position = Vector3.new(size.X / 2 - 8, 1.5, -size.Z / 2 + 8), size = Vector3.new(6, 2, 10),
			color = Color3.fromRGB(90, 70, 66), label = "Bed" },
		workbench = { position = Vector3.new(0, 2, -size.Z / 2 + 6), size = Vector3.new(12, 4, 4),
			color = Color3.fromRGB(106, 88, 60), label = "Workbench" },
		cameras = { position = Vector3.new(size.X / 2 - 4, size.Y - 4, size.Z / 2 - 4), size = Vector3.new(2, 2, 3),
			color = Color3.fromRGB(40, 44, 48), label = "Cameras" },
		armoury = { position = Vector3.new(size.X / 2 - 6, 4, 10), size = Vector3.new(3, 8, 14),
			color = Color3.fromRGB(56, 60, 52), label = "Armoury" },
		vault = { position = Vector3.new(-size.X / 2 + 8, 3, -size.Z / 2 + 10), size = Vector3.new(7, 6, 5),
			color = Color3.fromRGB(38, 40, 44), label = "Vault" },
		generator = { position = Vector3.new(-size.X / 2 + 8, 2.5, size.Z / 2 - 10), size = Vector3.new(6, 5, 6),
			color = Color3.fromRGB(70, 80, 66), label = "Generator" },
		garage = { position = Vector3.new(0, 0.5, size.Z / 2 - 16), size = Vector3.new(size.X - 12, 1, 20),
			color = Color3.fromRGB(48, 48, 50), label = "Garage" },
		radio = { position = Vector3.new(-10, 3, -size.Z / 2 + 6), size = Vector3.new(4, 6, 3),
			color = Color3.fromRGB(60, 66, 74), label = "Radio" },
		medbay = { position = Vector3.new(10, 2, size.Z / 2 - 8), size = Vector3.new(8, 4, 5),
			color = Color3.fromRGB(200, 200, 205), label = "Medbay" },
		tunnel = { position = Vector3.new(size.X / 2 - 6, 4, size.Z / 2 - 6), size = Vector3.new(8, 8, 3),
			color = Color3.fromRGB(30, 32, 34), label = "Tunnel" },
	}

	for _, feature in ipairs(definition.features) do
		local placement = featurePlacements[feature]
		if placement then
			local part = Props.part(
				placement.label,
				placement.size,
				CFrame.new(origin + placement.position),
				placement.color,
				Enum.Material.Metal
			)
			part.Parent = model
		end
	end

	-- The way out.
	local exitDoor = Props.part(
		"Exit",
		Vector3.new(8, 11, 1),
		CFrame.new(origin + Vector3.new(0, 5.5, size.Z / 2 - 1.5)),
		Color3.fromRGB(96, 80, 64),
		Enum.Material.Metal
	)
	exitDoor.Parent = model
	Props.addPrompt(exitDoor, {
		actionText = "Leave",
		objectText = "Back to the street",
		holdDuration = 0.5,
		maxDistance = 12,
		tag = "HideoutExitPrompt",
	})

	model.Parent = interiorFolder()

	local trove = Trove.new()
	trove:Add(model)

	local plot = plotByPlayer[player]
	local world = Registry.get("WorldService")
	local plotCFrame = plot and world:GetHideoutPlot(plot) or CFrame.new(0, 5, 0)

	return {
		player = player,
		slot = slot,
		model = model,
		spawnCFrame = CFrame.new(origin + Vector3.new(0, 4, size.Z / 2 - 10)),
		exitCFrame = plotCFrame * CFrame.new(0, 4, 6),
		tier = tier,
		trove = trove,
	}
end

local function ensureInterior(player: Player): Instanced?
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return nil
	end

	local existing = interiors[player]
	if existing and existing.tier == profile.hideout.tier then
		return existing
	end

	if existing then
		existing.trove:Destroy()
	end

	local slot = existing and existing.slot or nextSlot
	if not existing then
		nextSlot += 1
	end

	local built = buildInterior(player, slot, profile.hideout.tier)
	interiors[player] = built
	return built
end

-- ---------------------------------------------------------------------------

function HideoutService:IsInsideOwnHideout(player: Player): boolean
	return occupants[player] == true
end

function HideoutService:Enter(player: Player)
	local playerService = Registry.get("PlayerService")
	local character = player.Character
	if not character then
		return
	end

	local interior = ensureInterior(player)
	if not interior then
		return
	end

	occupants[player] = true
	character:PivotTo(interior.spawnCFrame)

	local data = Registry.get("DataService")
	local profile = data:Get(player)
	local tier = profile and Hideout.get(profile.hideout.tier) or Hideout.get(1)

	Net.fire(player, Remotes.ToClient.HIDEOUT_SYNC, {
		inside = true,
		tier = tier.tier,
		tierName = tier.name,
		stashSlots = Registry.get("InventoryService"):StashCapacity(player),
		features = tier.features,
		nextCost = Hideout.upgradeCost(tier.tier),
		nextName = (Hideout.Tiers[tier.tier + 1] or {}).name,
		nextUnlocks = (Hideout.Tiers[tier.tier + 1] or {}).unlocks,
	})

	-- Tier 9+ has a medbay: you arrive healed.
	if profile and Hideout.hasFeature(profile.hideout.tier, "medbay") then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.Health = humanoid.MaxHealth
		end
	end

	-- Walking in with a full bag secures it.
	local state = playerService:GetState(player)
	if state and #state.bag.slots > 0 then
		local extraction = Registry.get("ExtractionService")
		extraction:ExtractAtHideout(player)
	end
end

function HideoutService:Exit(player: Player)
	local interior = interiors[player]
	local character = player.Character
	occupants[player] = nil
	if interior and character then
		character:PivotTo(interior.exitCFrame)
	end
	Net.fire(player, Remotes.ToClient.HIDEOUT_SYNC, { inside = false })
end

--- Buys the next tier, paying from the bank.
function HideoutService:Upgrade(player: Player): boolean
	local data = Registry.get("DataService")
	local profile = data:Get(player)
	if not profile then
		return false
	end

	local current = profile.hideout.tier
	local cost = Hideout.upgradeCost(current)
	if not cost then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Fully upgraded",
			body = "There is nothing left to build.",
		})
		return false
	end

	if profile.bank < cost then
		Net.fire(player, Remotes.ToClient.NOTIFY, {
			kind = "warn",
			title = "Not enough in the bank",
			body = `{Format.money(cost - profile.bank)} short.`,
		})
		return false
	end

	data:Update(player, function(saved)
		saved.bank -= cost
		saved.hideout.tier += 1
	end)
	data:Flush(player)
	data:Sync(player)

	local newTier = Hideout.get(current + 1)
	ensureInterior(player)
	if occupants[player] then
		HideoutService:Enter(player) -- re-place them inside the rebuilt room
	end

	Net.fire(player, Remotes.ToClient.NOTIFY, {
		kind = "good",
		title = `Hideout: {newTier.name}`,
		body = newTier.unlocks,
	})
	log:info(`{player.Name} upgraded hideout to tier {current + 1}`)
	return true
end

-- ---------------------------------------------------------------------------

function HideoutService:Init()
	Net.on(Remotes.ToServer.HIDEOUT_UPGRADE, function(player: Player)
		HideoutService:Upgrade(player)
	end)
	Net.setLimit(Remotes.ToServer.HIDEOUT_UPGRADE, 2, 4)
end

function HideoutService:Start()
	local world = Registry.get("WorldService")

	-- Assign each player a door on the hideout row when they join.
	local function assignPlot(player: Player)
		local used: { [number]: boolean } = {}
		for _, index in pairs(plotByPlayer) do
			used[index] = true
		end
		for index = 1, #world:GetManifest().hideoutPlots do
			if not used[index] then
				plotByPlayer[player] = index
				return
			end
		end
	end

	for _, player in ipairs(Players:GetPlayers()) do
		assignPlot(player)
	end
	Players.PlayerAdded:Connect(assignPlot)
	Players.PlayerRemoving:Connect(function(player)
		plotByPlayer[player] = nil
		occupants[player] = nil
		local interior = interiors[player]
		if interior then
			interior.trove:Destroy()
			interiors[player] = nil
		end
	end)

	local function bind(tag: string, handler: (Player, Instance) -> ())
		local function connect(prompt: Instance)
			(prompt :: ProximityPrompt).Triggered:Connect(function(player)
				handler(player, prompt)
			end)
		end
		for _, prompt in ipairs(CollectionService:GetTagged(tag)) do
			connect(prompt)
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(connect)
	end

	bind("HideoutPrompt", function(player, prompt)
		local model = prompt:FindFirstAncestorOfClass("Model")
		local plotIndex = model and model:GetAttribute("PlotIndex")
		if plotByPlayer[player] ~= plotIndex then
			Net.fire(player, Remotes.ToClient.NOTIFY, {
				kind = "warn",
				title = "Not your door",
				body = "Yours is on the same row.",
			})
			return
		end
		HideoutService:Enter(player)
	end)

	bind("HideoutExitPrompt", function(player)
		HideoutService:Exit(player)
	end)

	bind("StashPrompt", function(player)
		if not occupants[player] then
			return
		end
		local data = Registry.get("DataService")
		data:Sync(player)
		Net.fire(player, Remotes.ToClient.HIDEOUT_SYNC, {
			inside = true,
			openStash = true,
			stashSlots = Registry.get("InventoryService"):StashCapacity(player),
		})
	end)

	log:info("hideouts online")
end

return HideoutService
