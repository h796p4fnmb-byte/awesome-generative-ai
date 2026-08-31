--!strict
--[[
	BuildingKit — builds a building out of parts, at runtime.

	BLACKOUT ships no modelled map. The city is generated from Districts.luau
	every time a server starts, from a seed, which means:

	  * the whole game is in source control and diffable
	  * a district can be rebalanced by changing two numbers
	  * every server can run the same layout, or a different one, on purpose

	Performance note: tall Downtown towers only get *interiors* for their lower
	floors and their roof. Nobody has ever looted floor 34 of a 40-storey
	building, and generating 40 furnished floors x 34 towers would cost more
	parts than the whole rest of the city.
]]

local CollectionService = game:GetService("CollectionService")

local BuildingKit = {}

local FLOOR_HEIGHT = 13
local WALL_THICKNESS = 1
local MAX_INTERIOR_FLOORS = 4
local DOOR_WIDTH = 9
local DOOR_HEIGHT = 10

export type BuildingParams = {
	cframe: CFrame,
	footprint: Vector2,
	height: number,
	color: Color3,
	material: Enum.Material,
	districtId: string,
	rng: any, -- Rng.Stream
	lootAnchors: number, -- container anchors per interior floor
	roofAccess: boolean,
	name: string?,
}

export type Building = {
	model: Model,
	anchors: { CFrame }, -- where containers can be placed
	doorCFrame: CFrame,
	roofCFrame: CFrame?,
	floors: number,
}

local function part(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local instance = Instance.new("Part")
	instance.Name = name
	instance.Size = size
	instance.CFrame = cframe
	instance.Anchored = true
	instance.Color = color
	instance.Material = material
	instance.TopSurface = Enum.SurfaceType.Smooth
	instance.BottomSurface = Enum.SurfaceType.Smooth
	return instance
end

--- Slight per-part colour jitter. Without it a generated city reads as a
--- single flat colour and looks obviously procedural.
local function jitter(color: Color3, rng: any, amount: number): Color3
	local offset = rng:number(-amount, amount)
	return Color3.new(
		math.clamp(color.R + offset, 0, 1),
		math.clamp(color.G + offset, 0, 1),
		math.clamp(color.B + offset, 0, 1)
	)
end

--- One exterior wall, with an optional doorway gap punched through it.
local function buildWall(
	model: Model,
	center: CFrame,
	width: number,
	height: number,
	color: Color3,
	material: Enum.Material,
	withDoor: boolean
)
	if not withDoor then
		part("Wall", Vector3.new(width, height, WALL_THICKNESS), center, color, material).Parent = model
		return
	end

	-- Left and right of the doorway, then a lintel above it.
	local sideWidth = (width - DOOR_WIDTH) / 2
	if sideWidth > 0.5 then
		local offset = (DOOR_WIDTH + sideWidth) / 2
		part(
			"Wall",
			Vector3.new(sideWidth, height, WALL_THICKNESS),
			center * CFrame.new(-offset, 0, 0),
			color,
			material
		).Parent = model
		part(
			"Wall",
			Vector3.new(sideWidth, height, WALL_THICKNESS),
			center * CFrame.new(offset, 0, 0),
			color,
			material
		).Parent = model
	end

	local lintelHeight = height - DOOR_HEIGHT
	if lintelHeight > 0.5 then
		part(
			"Lintel",
			Vector3.new(DOOR_WIDTH, lintelHeight, WALL_THICKNESS),
			center * CFrame.new(0, (height - lintelHeight) / 2, 0),
			color,
			material
		).Parent = model
	end
end

--- Window bands: cheap, and the single biggest thing that makes a generated
--- block read as a street rather than a row of crates.
local function buildWindows(
	model: Model,
	base: CFrame,
	footprint: Vector2,
	floors: number,
	rng: any
)
	for floor = 1, floors do
		local y = (floor - 0.35) * FLOOR_HEIGHT
		-- A dark band on the long faces. Some are "lit" before the blackout;
		-- LightingService turns every one of them off when the grid drops.
		local lit = rng:chance(0.18)
		local color = lit and Color3.fromRGB(224, 208, 150) or Color3.fromRGB(24, 26, 32)

		for _, sign in ipairs({ 1, -1 }) do
			local band = part(
				"Window",
				Vector3.new(footprint.X * 0.82, FLOOR_HEIGHT * 0.42, 0.4),
				base * CFrame.new(0, y, sign * (footprint.Y / 2)),
				color,
				Enum.Material.Glass
			)
			band.CastShadow = false
			band.CanCollide = false
			band.CanTouch = false
			band.CanQuery = false
			if lit then
				band.Material = Enum.Material.Neon
				CollectionService:AddTag(band, "GridWindow")
			end
			band.Parent = model
		end
	end
end

--- Builds one building and returns it, unparented, with its loot anchors.
function BuildingKit.create(params: BuildingParams): Building
	local rng = params.rng
	local model = Instance.new("Model")
	model.Name = params.name or "Building"

	local footprint = params.footprint
	local height = params.height
	local floors = math.max(1, math.floor(height / FLOOR_HEIGHT))
	local interiorFloors = math.min(floors, MAX_INTERIOR_FLOORS)

	local base = params.cframe
	local color = params.color
	local material = params.material

	-- Ground slab
	local slab = part(
		"Slab",
		Vector3.new(footprint.X + 4, 1, footprint.Y + 4),
		base * CFrame.new(0, 0.5, 0),
		jitter(color, rng, 0.04),
		Enum.Material.Concrete
	)
	slab.Parent = model

	-- Four walls; the door goes on the face pointing at the street (+Z).
	local wallColor = jitter(color, rng, 0.05)
	local halfX, halfZ = footprint.X / 2, footprint.Y / 2
	local wallCenterY = height / 2 + 1

	buildWall(model, base * CFrame.new(0, wallCenterY, halfZ), footprint.X, height, wallColor, material, true)
	buildWall(model, base * CFrame.new(0, wallCenterY, -halfZ), footprint.X, height, wallColor, material, false)
	buildWall(
		model,
		base * CFrame.new(halfX, wallCenterY, 0) * CFrame.Angles(0, math.pi / 2, 0),
		footprint.Y,
		height,
		wallColor,
		material,
		false
	)
	buildWall(
		model,
		base * CFrame.new(-halfX, wallCenterY, 0) * CFrame.Angles(0, math.pi / 2, 0),
		footprint.Y,
		height,
		wallColor,
		material,
		false
	)

	-- Interior floor slabs, only where a player can actually walk.
	local anchors: { CFrame } = {}
	for floor = 1, interiorFloors do
		local y = floor * FLOOR_HEIGHT + 1
		if floor > 1 then
			local deck = part(
				"Floor",
				Vector3.new(footprint.X - WALL_THICKNESS, 0.8, footprint.Y - WALL_THICKNESS),
				base * CFrame.new(0, y, 0),
				jitter(color, rng, 0.03),
				Enum.Material.Concrete
			)
			deck.Parent = model

			-- A hole and a ramp so the floor above is reachable without stairs
			-- modelling: a simple sloped slab against the back wall.
			local ramp = part(
				"Ramp",
				Vector3.new(8, 0.8, FLOOR_HEIGHT * 1.6),
				base * CFrame.new(halfX - 6, y - FLOOR_HEIGHT / 2, -halfZ + FLOOR_HEIGHT * 0.8)
					* CFrame.Angles(math.rad(-32), 0, 0),
				Color3.fromRGB(90, 90, 96),
				Enum.Material.Metal
			)
			ramp.Parent = model
		end

		for _ = 1, params.lootAnchors do
			local spot = rng:unitCircle(math.min(footprint.X, footprint.Y) / 2 - 4)
			table.insert(anchors, base * CFrame.new(spot.X, (floor - 1) * FLOOR_HEIGHT + 3.5, spot.Z))
		end
	end

	-- Roof
	local roof = part(
		"Roof",
		Vector3.new(footprint.X + 2, 1.2, footprint.Y + 2),
		base * CFrame.new(0, height + 1.6, 0),
		jitter(color, rng, -0.06),
		Enum.Material.Concrete
	)
	roof.Parent = model

	buildWindows(model, base, footprint, math.min(floors, 24), rng)

	local roofCFrame: CFrame? = nil
	if params.roofAccess then
		roofCFrame = base * CFrame.new(0, height + 3, 0)
		-- A parapet, so players on the roof do not simply walk off it.
		for _, offset in ipairs({
			CFrame.new(0, height + 3.5, halfZ),
			CFrame.new(0, height + 3.5, -halfZ),
		}) do
			local wall = part("Parapet", Vector3.new(footprint.X + 2, 3, 1), base * offset, color, material)
			wall.Parent = model
		end
		for _, offset in ipairs({
			CFrame.new(halfX, height + 3.5, 0),
			CFrame.new(-halfX, height + 3.5, 0),
		}) do
			local wall = part("Parapet", Vector3.new(1, 3, footprint.Y + 2), base * offset, color, material)
			wall.Parent = model
		end
		-- Anchors on the roof too: the best loot in Downtown is up here.
		table.insert(anchors, base * CFrame.new(0, height + 3.5, 0))
	end

	model.PrimaryPart = slab
	model:SetAttribute("District", params.districtId)
	model:SetAttribute("Floors", floors)

	return {
		model = model,
		anchors = anchors,
		doorCFrame = base * CFrame.new(0, 5, halfZ + 4),
		roofCFrame = roofCFrame,
		floors = floors,
	}
end

BuildingKit.FloorHeight = FLOOR_HEIGHT

return BuildingKit
