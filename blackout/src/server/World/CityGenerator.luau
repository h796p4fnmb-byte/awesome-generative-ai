--!strict
--[[
	CityGenerator — builds the entire map at server start, from a seed.

	Output is a manifest: a plain table of positions and ids that the gameplay
	services consume (LootService fills the containers, NPCService spawns onto
	the spawn points, VehicleService uses the vehicle nodes). The generator
	itself owns no gameplay logic and holds no state.

	Everything is deterministic for a given seed, so a private server can be
	handed a seed and reproduce a layout exactly, and the client minimap can
	draw the same block plan the server built without replicating geometry.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Log = require(Blackout.Lib.Log)
local Rng = require(Blackout.Lib.Rng)

local BuildingKit = require(script.Parent.BuildingKit)
local Props = require(script.Parent.Props)

local log = Log.new("CityGenerator")

local CityGenerator = {}

export type ContainerRecord = {
	id: string,
	districtId: string,
	kind: string,
	position: Vector3,
	cframe: CFrame,
	locked: boolean,
	indoors: boolean,
}

export type Manifest = {
	seed: number,
	root: Folder,
	containers: { ContainerRecord },
	extractionPoints: { { id: string, name: string, districtId: string, position: Vector3, model: Model } },
	vehicleNodes: { { districtId: string, cframe: CFrame } },
	npcSpawns: { [string]: { Vector3 } },
	hideoutPlots: { CFrame },
	spawnPoints: { CFrame },
	safeZone: { position: Vector3, radius: number },
	facilityDoor: Model?,
	buildingCount: number,
	lightCount: number,
}

local STREET_WIDTH = 26
local UNDERGROUND_Y = -60
local TUNNEL_HEIGHT = 18
local TUNNEL_WIDTH = 26

-- ---------------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------------

local function folder(name: string, parent: Instance): Folder
	local instance = Instance.new("Folder")
	instance.Name = name
	instance.Parent = parent
	return instance
end

local function slab(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	parent: Instance
): Part
	local instance = Props.part(name, size, cframe, color, material)
	instance.Parent = parent
	return instance
end

--- A corridor tube: floor, two walls and a ceiling between two points.
local function buildCorridor(from: Vector3, to: Vector3, parent: Instance, color: Color3)
	local delta = to - from
	local length = delta.Magnitude
	if length < 1 then
		return
	end
	local center = from + delta / 2
	local look = CFrame.lookAt(center, center + delta.Unit)

	slab("TunnelFloor", Vector3.new(TUNNEL_WIDTH, 1, length), look * CFrame.new(0, -TUNNEL_HEIGHT / 2, 0),
		color, Enum.Material.Concrete, parent)
	slab("TunnelCeiling", Vector3.new(TUNNEL_WIDTH, 1, length), look * CFrame.new(0, TUNNEL_HEIGHT / 2, 0),
		color, Enum.Material.Concrete, parent)
	slab("TunnelWall", Vector3.new(1, TUNNEL_HEIGHT, length), look * CFrame.new(TUNNEL_WIDTH / 2, 0, 0),
		color, Enum.Material.Brick, parent)
	slab("TunnelWall", Vector3.new(1, TUNNEL_HEIGHT, length), look * CFrame.new(-TUNNEL_WIDTH / 2, 0, 0),
		color, Enum.Material.Brick, parent)
end

--- An enclosed ramp descending from the surface to the Undercity.
local function buildAccessShaft(topPosition: Vector3, heading: Vector3, parent: Instance): Vector3
	local drop = -UNDERGROUND_Y
	local run = drop / math.tan(math.rad(24))
	local direction = Vector3.new(heading.X, 0, heading.Z).Unit
	local bottom = topPosition + direction * run + Vector3.new(0, UNDERGROUND_Y, 0)

	local center = (topPosition + bottom) / 2
	local delta = bottom - topPosition
	local length = delta.Magnitude
	local look = CFrame.lookAt(center, center + delta.Unit)

	local color = Color3.fromRGB(58, 58, 62)
	slab("ShaftRamp", Vector3.new(16, 1.2, length), look, color, Enum.Material.Concrete, parent)
	slab("ShaftWall", Vector3.new(1, 16, length), look * CFrame.new(8, 8, 0), color, Enum.Material.Brick, parent)
	slab("ShaftWall", Vector3.new(1, 16, length), look * CFrame.new(-8, 8, 0), color, Enum.Material.Brick, parent)
	slab("ShaftRoof", Vector3.new(17, 1, length), look * CFrame.new(0, 16, 0), color, Enum.Material.Concrete, parent)

	return bottom
end

-- ---------------------------------------------------------------------------
-- district construction
-- ---------------------------------------------------------------------------

local function buildDistrict(district: any, manifest: Manifest, rng: any, cityRoot: Folder)
	local root = folder(district.name, cityRoot)
	local structures = folder("Structures", root)
	local props = folder("Props", root)
	local lights = folder("Lights", root)

	local center = district.center
	local size = district.size
	local half = Vector2.new(size.X / 2, size.Y / 2)

	-- ground
	slab(
		"Ground",
		Vector3.new(size.X, 4, size.Y),
		CFrame.new(center + Vector3.new(0, -2, 0)),
		district.groundColor,
		district.groundMaterial,
		root
	)

	-- ------------------------------------------------------------------ roads
	local spacing = district.roadSpacing
	local cellsX = math.max(1, math.floor(size.X / spacing))
	local cellsZ = math.max(1, math.floor(size.Y / spacing))
	local roadColor = Color3.fromRGB(38, 38, 40)

	for i = 0, cellsX do
		local x = -half.X + i * spacing
		slab(
			"Road",
			Vector3.new(STREET_WIDTH, 0.4, size.Y),
			CFrame.new(center + Vector3.new(x, 0.2, 0)),
			roadColor,
			Enum.Material.Asphalt,
			root
		)
	end
	for j = 0, cellsZ do
		local z = -half.Y + j * spacing
		slab(
			"Road",
			Vector3.new(size.X, 0.4, STREET_WIDTH),
			CFrame.new(center + Vector3.new(0, 0.2, z)),
			roadColor,
			Enum.Material.Asphalt,
			root
		)
	end

	-- --------------------------------------------------------------- lots
	local cells = {}
	for i = 0, cellsX - 1 do
		for j = 0, cellsZ - 1 do
			table.insert(cells, Vector2.new(i, j))
		end
	end
	rng:shuffle(cells)

	local containerIndex = 0
	local function addContainer(cframe: CFrame, kind: string, locked: boolean, indoors: boolean)
		containerIndex += 1
		local id = `c_{district.id}_{containerIndex}`
		local model = Props.container(cframe, kind, id, locked)
		model.Parent = props
		table.insert(manifest.containers, {
			id = id,
			districtId = district.id,
			kind = kind,
			position = cframe.Position,
			cframe = cframe,
			locked = locked,
			indoors = indoors,
		})
	end

	local indoorKinds = { "crate", "locker", "desk", "safe", "toolbox", "medcase", "ammocrate" }
	local buildingsPlaced = 0

	for index = 1, math.min(district.buildingCount, #cells) do
		local cell = cells[index]
		local lotCenter = center
			+ Vector3.new(
				-half.X + (cell.X + 0.5) * spacing,
				0,
				-half.Y + (cell.Y + 0.5) * spacing
			)

		local maxFootprint = spacing - STREET_WIDTH - 12
		local footprintX = math.min(rng:number(district.buildingFootprint.Min, district.buildingFootprint.Max), maxFootprint)
		local footprintZ = math.min(rng:number(district.buildingFootprint.Min, district.buildingFootprint.Max), maxFootprint)
		if footprintX < 14 or footprintZ < 14 then
			continue
		end

		local height = rng:number(district.buildingHeight.Min, district.buildingHeight.Max)
		local rotation = rng:pick({ 0, math.pi / 2, math.pi, -math.pi / 2 })

		local building = BuildingKit.create({
			cframe = CFrame.new(lotCenter) * CFrame.Angles(0, rotation, 0),
			footprint = Vector2.new(footprintX, footprintZ),
			height = height,
			color = district.groundColor:Lerp(Color3.fromRGB(150, 148, 144), rng:number(0.35, 0.8)),
			material = district.id == "industrial" and Enum.Material.Metal or Enum.Material.Concrete,
			districtId = district.id,
			rng = rng,
			lootAnchors = math.max(1, math.round(district.lootDensity)),
			roofAccess = height > 90 and rng:chance(0.5),
			name = `{district.id}_building_{index}`,
		})
		building.model.Parent = structures
		buildingsPlaced += 1

		for _, anchor in ipairs(building.anchors) do
			addContainer(anchor, rng:pick(indoorKinds), rng:chance(0.12), true)
		end

		-- Somewhere to spawn NPCs and park cars: the street outside the door.
		local spawns = manifest.npcSpawns[district.id]
		table.insert(spawns, building.doorCFrame.Position + Vector3.new(0, 3, 0))
	end

	-- ---------------------------------------------------------- street props
	for i = 0, cellsX do
		for j = 0, cellsZ do
			local corner = center + Vector3.new(-half.X + i * spacing, 0, -half.Y + j * spacing)

			if district.streetLights and rng:chance(0.65) then
				local light = Props.streetLight(CFrame.new(corner + Vector3.new(STREET_WIDTH / 2 + 3, 0, 0)))
				light.Parent = lights
				manifest.lightCount += 1
			end

			if rng:chance(0.3) then
				addContainer(CFrame.new(corner + rng:unitCircle(18)), "dumpster", false, false)
			end
			if rng:chance(0.45) then
				local clutter = Props.clutter(CFrame.new(corner + rng:unitCircle(22)), rng:pick({ "barrier", "pallet", "bin", "rubble" }), rng)
				clutter.Parent = props
			end

			-- Abandoned cars are both cover and loot, and mark where a real
			-- driveable vehicle can be spawned by VehicleService.
			if rng:chance(0.4) then
				containerIndex += 1
				local id = `c_{district.id}_{containerIndex}`
				local wreckCFrame = CFrame.new(corner + rng:unitCircle(20)) * CFrame.Angles(0, rng:number(0, math.pi * 2), 0)
				local wreck = Props.wreck(wreckCFrame, id, rng)
				wreck.Parent = props
				table.insert(manifest.containers, {
					id = id,
					districtId = district.id,
					kind = "vehicle",
					position = wreckCFrame.Position,
					cframe = wreckCFrame,
					locked = false,
					indoors = false,
				})
			end
		end
	end

	-- ------------------------------------------------------- vehicle nodes
	for _ = 1, district.vehicleNodes do
		local i = rng:int(0, cellsX)
		local j = rng:int(0, cellsZ)
		local node = center
			+ Vector3.new(-half.X + i * spacing, 2, -half.Y + j * spacing)
			+ Vector3.new(rng:number(-14, 14), 0, rng:number(-14, 14))
		table.insert(manifest.vehicleNodes, {
			districtId = district.id,
			cframe = CFrame.new(node) * CFrame.Angles(0, rng:number(0, math.pi * 2), 0),
		})
	end

	-- ---------------------------------------------------- extraction points
	for pointIndex, point in ipairs(district.extractionPoints) do
		local position = center + point.offset
		local id = `ex_{district.id}_{pointIndex}`
		local pad = Props.extractionPad(CFrame.new(position), id, point.name)
		pad.Parent = root
		table.insert(manifest.extractionPoints, {
			id = id,
			name = point.name,
			districtId = district.id,
			position = position,
			model = pad,
		})
	end

	-- -------------------------------------------------------------- signage
	local sign = Props.districtSign(
		CFrame.new(center + Vector3.new(0, 0, half.Y - 20)) * CFrame.Angles(0, math.pi, 0),
		district.name,
		district.tagline,
		Color3.fromRGB(220, 210, 190)
	)
	sign.Parent = root

	-- ------------------------------------------------ military perimeter
	if district.requiresKeycard then
		local wallColor = Color3.fromRGB(76, 78, 70)
		local wallHeight = 30
		for _, spec in ipairs({
			{ size = Vector3.new(size.X, wallHeight, 4), offset = Vector3.new(0, wallHeight / 2, -half.Y) },
			{ size = Vector3.new(size.X, wallHeight, 4), offset = Vector3.new(0, wallHeight / 2, half.Y) },
			{ size = Vector3.new(4, wallHeight, size.Y), offset = Vector3.new(half.X, wallHeight / 2, 0) },
		}) do
			slab("Perimeter", spec.size, CFrame.new(center + spec.offset), wallColor, Enum.Material.Concrete, root)
		end
		-- West wall, split around the gate.
		local gateWidth = 24
		local segment = (size.Y - gateWidth) / 2
		for _, sign2 in ipairs({ 1, -1 }) do
			slab(
				"Perimeter",
				Vector3.new(4, wallHeight, segment),
				CFrame.new(center + Vector3.new(-half.X, wallHeight / 2, sign2 * (gateWidth + segment) / 2)),
				wallColor,
				Enum.Material.Concrete,
				root
			)
		end

		local gate = Props.securityDoor(
			CFrame.new(center + Vector3.new(-half.X, 0, 0)) * CFrame.Angles(0, math.pi / 2, 0),
			`gate_{district.id}`,
			district.requiresKeycard,
			"Checkpoint Delta \u{2014} Perimeter Gate"
		)
		gate.Parent = root
	end

	log:debug(`{district.name}: {buildingsPlaced} buildings, {containerIndex} containers`)
end

-- ---------------------------------------------------------------------------
-- underground
-- ---------------------------------------------------------------------------

local function buildUnderground(district: any, manifest: Manifest, rng: any, cityRoot: Folder)
	local root = folder("Undercity", cityRoot)
	local tunnels = folder("Tunnels", root)
	local props = folder("Props", root)

	local center = district.center
	local color = Color3.fromRGB(46, 48, 50)

	-- A junction under each surface district, joined into a loop, plus a spur
	-- to the facility. This is the route players take when they are carrying
	-- something they cannot afford to lose on the street.
	local junctions: { [string]: Vector3 } = {
		suburbs = Vector3.new(-560, UNDERGROUND_Y, 300),
		industrial = Vector3.new(100, UNDERGROUND_Y, -560),
		downtown = Vector3.new(280, UNDERGROUND_Y, 140),
		military = Vector3.new(760, UNDERGROUND_Y, -200),
		hub = center,
	}

	local links = {
		{ "suburbs", "hub" },
		{ "hub", "downtown" },
		{ "hub", "industrial" },
		{ "downtown", "military" },
		{ "industrial", "military" },
		{ "suburbs", "downtown" },
	}

	for _, link in ipairs(links) do
		buildCorridor(junctions[link[1]], junctions[link[2]], tunnels, color)
	end

	-- Junction rooms
	for name, position in pairs(junctions) do
		local roomSize = name == "hub" and 90 or 54
		slab("JunctionFloor", Vector3.new(roomSize, 1, roomSize),
			CFrame.new(position - Vector3.new(0, TUNNEL_HEIGHT / 2, 0)), color, Enum.Material.Concrete, tunnels)
		slab("JunctionCeiling", Vector3.new(roomSize, 1, roomSize),
			CFrame.new(position + Vector3.new(0, TUNNEL_HEIGHT / 2, 0)), color, Enum.Material.Concrete, tunnels)
	end

	-- Access shafts down from four surface districts.
	local shafts = {
		{ from = Vector3.new(-560, 0, 420), heading = Vector3.new(0, 0, -1) },
		{ from = Vector3.new(100, 0, -640), heading = Vector3.new(0, 0, 1) },
		{ from = Vector3.new(300, 0, 260), heading = Vector3.new(0, 0, -1) },
		{ from = Vector3.new(880, 0, -200), heading = Vector3.new(-1, 0, 0) },
	}
	for _, shaft in ipairs(shafts) do
		local bottom = buildAccessShaft(shaft.from, shaft.heading, tunnels)
		buildCorridor(bottom, junctions.hub, tunnels, color)
	end

	-- Containers along the tunnels.
	local containerIndex = 0
	local kinds = { "crate", "locker", "toolbox", "medcase" }
	for _, link in ipairs(links) do
		local from, to = junctions[link[1]], junctions[link[2]]
		local steps = math.max(2, math.floor((to - from).Magnitude / 70))
		for step = 1, steps do
			if rng:chance(0.7) then
				containerIndex += 1
				local alpha = step / (steps + 1)
				local spot = from:Lerp(to, alpha)
					+ Vector3.new(rng:number(-9, 9), -TUNNEL_HEIGHT / 2 + 0.5, rng:number(-9, 9))
				local id = `c_underground_{containerIndex}`
				local model = Props.container(CFrame.new(spot), rng:pick(kinds), id, rng:chance(0.25))
				model.Parent = props
				table.insert(manifest.containers, {
					id = id,
					districtId = "underground",
					kind = "crate",
					position = spot,
					cframe = CFrame.new(spot),
					locked = false,
					indoors = true,
				})
			end
		end
	end

	-- --------------------------------------------------------- the facility
	local facilityCenter = center + Vector3.new(0, 0, -420)
	local facilitySize = Vector3.new(160, TUNNEL_HEIGHT + 8, 140)

	buildCorridor(junctions.hub, facilityCenter + Vector3.new(0, 0, 80), tunnels, color)

	local facility = folder("Sublevel3", root)
	local facilityColor = Color3.fromRGB(56, 60, 66)
	slab("FacilityFloor", Vector3.new(facilitySize.X, 2, facilitySize.Z),
		CFrame.new(facilityCenter - Vector3.new(0, facilitySize.Y / 2, 0)), facilityColor, Enum.Material.Metal, facility)
	slab("FacilityCeiling", Vector3.new(facilitySize.X, 2, facilitySize.Z),
		CFrame.new(facilityCenter + Vector3.new(0, facilitySize.Y / 2, 0)), facilityColor, Enum.Material.Metal, facility)
	for _, spec in ipairs({
		{ size = Vector3.new(facilitySize.X, facilitySize.Y, 2), offset = Vector3.new(0, 0, -facilitySize.Z / 2) },
		{ size = Vector3.new(2, facilitySize.Y, facilitySize.Z), offset = Vector3.new(facilitySize.X / 2, 0, 0) },
		{ size = Vector3.new(2, facilitySize.Y, facilitySize.Z), offset = Vector3.new(-facilitySize.X / 2, 0, 0) },
	}) do
		slab("FacilityWall", spec.size, CFrame.new(facilityCenter + spec.offset), facilityColor, Enum.Material.Metal, facility)
	end

	-- The blast door: sealed until the global investigation reaches chapter 4.
	local blastDoor = Props.securityDoor(
		CFrame.new(facilityCenter + Vector3.new(0, 0, facilitySize.Z / 2)),
		"facility_blast_door",
		"keycard_facility",
		"SUBLEVEL 3 \u{2014} CONTAINMENT"
	)
	blastDoor.Parent = facility
	blastDoor:SetAttribute("RequiresChapter", 4)
	manifest.facilityDoor = blastDoor

	for index = 1, 10 do
		containerIndex += 1
		local id = `c_underground_f{index}`
		local spot = facilityCenter
			+ Vector3.new(rng:number(-60, 60), -facilitySize.Y / 2 + 2, rng:number(-50, 50))
		local model = Props.container(CFrame.new(spot), rng:pick({ "safe", "medcase", "ammocrate" }), id, true)
		model.Parent = facility
		model:SetAttribute("LootTable", "facility")
		table.insert(manifest.containers, {
			id = id,
			districtId = "underground",
			kind = "safe",
			position = spot,
			cframe = CFrame.new(spot),
			locked = true,
			indoors = true,
		})
	end

	-- Extraction hatch
	for pointIndex, point in ipairs(district.extractionPoints) do
		local position = center + point.offset
		local id = `ex_underground_{pointIndex}`
		local pad = Props.extractionPad(CFrame.new(position - Vector3.new(0, TUNNEL_HEIGHT / 2 - 0.5, 0)), id, point.name)
		pad.Parent = root
		table.insert(manifest.extractionPoints, {
			id = id,
			name = point.name,
			districtId = "underground",
			position = position,
			model = pad,
		})
	end

	local spawns = manifest.npcSpawns.underground
	for _, position in pairs(junctions) do
		table.insert(spawns, position + Vector3.new(0, -TUNNEL_HEIGHT / 2 + 4, 0))
	end
end

-- ---------------------------------------------------------------------------
-- safe zone, market and hideout row
-- ---------------------------------------------------------------------------

local function buildSafeZone(manifest: Manifest, cityRoot: Folder)
	local suburbs = Config.Districts.ById.suburbs
	local plaza = suburbs.center + Vector3.new(0, 0, -120)
	local root = folder("SafeZone", cityRoot)

	slab("Plaza", Vector3.new(200, 2, 200), CFrame.new(plaza + Vector3.new(0, 0.5, 0)),
		Color3.fromRGB(96, 96, 92), Enum.Material.Pavement, root)

	-- A visible dome so nobody has to guess where the safe zone ends. It is
	-- purely a marker: SafeZoneService owns the actual rule.
	local dome = Props.part("Dome", Vector3.new(210, 210, 210), CFrame.new(plaza), Color3.fromRGB(120, 220, 160), Enum.Material.ForceField)
	dome.Shape = Enum.PartType.Ball
	dome.Transparency = 0.94
	dome.CanCollide = false
	dome.CanTouch = false
	dome.CanQuery = false
	dome.CastShadow = false
	dome.Parent = root
	CollectionService:AddTag(dome, "SafeZoneMarker")

	manifest.safeZone = { position = plaza, radius = 105 }

	-- Vendors, one per faction that trades.
	local angle = 0
	for _, faction in ipairs(Config.Factions.List) do
		if faction.hasVendor then
			local offset = Vector3.new(math.cos(angle) * 70, 0, math.sin(angle) * 70)
			local vendor = Props.vendor(
				CFrame.new(plaza + offset) * CFrame.Angles(0, -angle + math.pi / 2, 0),
				faction.id,
				faction.vendorName or faction.name
			)
			vendor.Parent = root
			angle += math.pi * 2 / 4
		end
	end

	-- Spawn points around the plaza.
	for index = 1, 12 do
		local theta = index / 12 * math.pi * 2
		table.insert(manifest.spawnPoints, CFrame.new(plaza + Vector3.new(math.cos(theta) * 40, 4, math.sin(theta) * 40)))
	end

	-- Hideout row: one door per player slot, along the north edge of the plaza.
	local hideoutRow = folder("HideoutRow", root)
	local perRow = 12
	for index = 1, Config.Game.Server.TargetPlayers + 4 do
		local row = math.floor((index - 1) / perRow)
		local column = (index - 1) % perRow
		local position = plaza + Vector3.new(-((perRow - 1) * 16) / 2 + column * 16, 0, 120 + row * 40)
		local door = Props.hideoutDoor(CFrame.new(position), index)
		door.Parent = hideoutRow
		table.insert(manifest.hideoutPlots, CFrame.new(position))
	end
end

-- ---------------------------------------------------------------------------

--- Builds the city. Call once, on server start.
function CityGenerator.build(seed: number): Manifest
	local startClock = os.clock()
	local rng = Rng.stream(seed)

	local existing = workspace:FindFirstChild("City")
	if existing then
		existing:Destroy()
	end

	local cityRoot = Instance.new("Folder")
	cityRoot.Name = "City"

	local manifest: Manifest = {
		seed = seed,
		root = cityRoot,
		containers = {},
		extractionPoints = {},
		vehicleNodes = {},
		npcSpawns = {},
		hideoutPlots = {},
		spawnPoints = {},
		safeZone = { position = Vector3.zero, radius = 0 },
		facilityDoor = nil,
		buildingCount = 0,
		lightCount = 0,
	}

	for _, district in ipairs(Config.Districts.List) do
		manifest.npcSpawns[district.id] = {}
	end

	-- A base plate spanning the whole city so the districts connect and are
	-- driveable between.
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, district in ipairs(Config.Districts.List) do
		if district.id ~= "underground" then
			minX = math.min(minX, district.center.X - district.size.X / 2)
			maxX = math.max(maxX, district.center.X + district.size.X / 2)
			minZ = math.min(minZ, district.center.Z - district.size.Y / 2)
			maxZ = math.max(maxZ, district.center.Z + district.size.Y / 2)
		end
	end
	local padding = 220
	slab(
		"CityBase",
		Vector3.new(maxX - minX + padding * 2, 6, maxZ - minZ + padding * 2),
		CFrame.new((minX + maxX) / 2, -5, (minZ + maxZ) / 2),
		Color3.fromRGB(52, 54, 52),
		Enum.Material.Asphalt,
		cityRoot
	)

	for _, district in ipairs(Config.Districts.List) do
		if district.id == "underground" then
			buildUnderground(district, manifest, rng, cityRoot)
		else
			buildDistrict(district, manifest, rng, cityRoot)
		end
	end

	buildSafeZone(manifest, cityRoot)

	manifest.buildingCount = 0
	for _, child in ipairs(cityRoot:GetDescendants()) do
		if child:IsA("Model") and child.Name:match("_building_") then
			manifest.buildingCount += 1
		end
	end

	cityRoot.Parent = workspace

	log:info(
		`built city seed={seed} in {string.format("%.2f", os.clock() - startClock)}s: `
			.. `{manifest.buildingCount} buildings, {#manifest.containers} containers, `
			.. `{#manifest.extractionPoints} extraction points, {manifest.lightCount} street lights`
	)

	return manifest
end

CityGenerator.UndergroundY = UNDERGROUND_Y

return CityGenerator
