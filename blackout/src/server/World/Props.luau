--!strict
--[[
	Props — every small piece of world furniture, and the interaction prompts
	attached to them.

	Interaction uses ProximityPrompt with Style = Custom: the engine handles
	proximity, occlusion and hold input (which is fiddly and easy to get wrong)
	while InteractController draws BLACKOUT's own prompt UI, and the server
	re-validates distance on every Triggered event regardless.
]]

local CollectionService = game:GetService("CollectionService")

local Props = {}

export type PromptSpec = {
	actionText: string,
	objectText: string,
	holdDuration: number?,
	maxDistance: number?,
	tag: string,
	requiresLineOfSight: boolean?,
}

local function makePart(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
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
Props.part = makePart

--- Attaches a tagged interaction prompt to `adornee`.
function Props.addPrompt(adornee: BasePart, spec: PromptSpec): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Interact"
	prompt.ActionText = spec.actionText
	prompt.ObjectText = spec.objectText
	prompt.HoldDuration = spec.holdDuration or 0
	prompt.MaxActivationDistance = spec.maxDistance or 12
	prompt.RequiresLineOfSight = spec.requiresLineOfSight ~= false
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.Parent = adornee
	CollectionService:AddTag(prompt, spec.tag)
	return prompt
end

-- ---------------------------------------------------------------------------
-- Lighting
-- ---------------------------------------------------------------------------

--- A street light. Tagged GridLight, so PowerService can kill every one of
--- them in the same frame when the grid drops.
function Props.streetLight(cframe: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "StreetLight"

	local pole = makePart(
		"Pole",
		Vector3.new(0.8, 22, 0.8),
		cframe * CFrame.new(0, 11, 0),
		Color3.fromRGB(52, 54, 58),
		Enum.Material.Metal
	)
	pole.Parent = model

	local arm = makePart(
		"Arm",
		Vector3.new(0.6, 0.6, 5),
		cframe * CFrame.new(0, 21.6, 2.2),
		Color3.fromRGB(52, 54, 58),
		Enum.Material.Metal
	)
	arm.Parent = model

	local lamp = makePart(
		"Lamp",
		Vector3.new(2.2, 0.7, 4),
		cframe * CFrame.new(0, 21.1, 4.2),
		Color3.fromRGB(240, 226, 186),
		Enum.Material.Neon
	)
	lamp.CastShadow = false
	lamp.Parent = model

	local light = Instance.new("PointLight")
	light.Brightness = 2.6
	light.Range = 42
	light.Color = Color3.fromRGB(255, 236, 200)
	light.Shadows = true
	light.Parent = lamp

	model.PrimaryPart = pole
	CollectionService:AddTag(model, "GridLight")
	return model
end

-- ---------------------------------------------------------------------------
-- Lootables
-- ---------------------------------------------------------------------------

local CONTAINER_LOOKS: { [string]: { size: Vector3, color: Color3, material: Enum.Material, label: string } } = {
	crate = { size = Vector3.new(4, 3.5, 4), color = Color3.fromRGB(122, 96, 62),
		material = Enum.Material.WoodPlanks, label = "Crate" },
	locker = { size = Vector3.new(3, 7, 2), color = Color3.fromRGB(88, 100, 104),
		material = Enum.Material.Metal, label = "Locker" },
	desk = { size = Vector3.new(6, 3, 3), color = Color3.fromRGB(64, 52, 44),
		material = Enum.Material.Wood, label = "Desk" },
	safe = { size = Vector3.new(3.4, 3.4, 3), color = Color3.fromRGB(44, 46, 50),
		material = Enum.Material.DiamondPlate, label = "Safe" },
	dumpster = { size = Vector3.new(9, 5, 5), color = Color3.fromRGB(52, 78, 60),
		material = Enum.Material.CorrodedMetal, label = "Dumpster" },
	toolbox = { size = Vector3.new(4.5, 2.4, 2.6), color = Color3.fromRGB(150, 60, 40),
		material = Enum.Material.Metal, label = "Tool Chest" },
	ammocrate = { size = Vector3.new(5, 3, 3), color = Color3.fromRGB(78, 88, 62),
		material = Enum.Material.Metal, label = "Ammo Crate" },
	medcase = { size = Vector3.new(3.4, 2.4, 2.4), color = Color3.fromRGB(200, 200, 205),
		material = Enum.Material.SmoothPlastic, label = "Medical Case" },
}

Props.ContainerKinds = CONTAINER_LOOKS

--- A searchable container. `containerId` is what the server looks up when the
--- prompt fires; the model itself holds no loot data at all, so a client that
--- reads every part in the workspace still learns nothing about its contents.
function Props.container(cframe: CFrame, kind: string, containerId: string, locked: boolean): Model
	local look = CONTAINER_LOOKS[kind] or CONTAINER_LOOKS.crate
	local model = Instance.new("Model")
	model.Name = "Container"

	local body = makePart("Body", look.size, cframe * CFrame.new(0, look.size.Y / 2, 0), look.color, look.material)
	body.Parent = model

	if locked then
		local lock = makePart(
			"Lock",
			Vector3.new(0.8, 0.8, 0.5),
			cframe * CFrame.new(0, look.size.Y * 0.6, look.size.Z / 2),
			Color3.fromRGB(190, 160, 60),
			Enum.Material.Metal
		)
		lock.CastShadow = false
		lock.Parent = model
	end

	Props.addPrompt(body, {
		actionText = locked and "Force open" or "Search",
		objectText = look.label,
		holdDuration = locked and 3.5 or 1.4,
		maxDistance = 11,
		tag = "ContainerPrompt",
	})

	model.PrimaryPart = body
	model:SetAttribute("ContainerId", containerId)
	model:SetAttribute("Locked", locked)
	CollectionService:AddTag(model, "Container")
	return model
end

--- A wrecked car: scenery that is also a container, and cover in a firefight.
function Props.wreck(cframe: CFrame, containerId: string, rng: any): Model
	local model = Instance.new("Model")
	model.Name = "Wreck"

	local paint = Color3.fromRGB(rng:int(40, 150), rng:int(40, 150), rng:int(40, 150))
	local body = makePart("Body", Vector3.new(6.4, 3.2, 14.5), cframe * CFrame.new(0, 2.6, 0), paint, Enum.Material.CorrodedMetal)
	body.Parent = model

	local cabin = makePart(
		"Cabin",
		Vector3.new(6.0, 2.6, 6.5),
		cframe * CFrame.new(0, 5.2, -0.5),
		Color3.fromRGB(28, 30, 34),
		Enum.Material.Glass
	)
	cabin.Parent = model

	for _, offset in ipairs({
		Vector3.new(3.2, 1.5, 4.6),
		Vector3.new(-3.2, 1.5, 4.6),
		Vector3.new(3.2, 1.5, -4.6),
		Vector3.new(-3.2, 1.5, -4.6),
	}) do
		local wheel = makePart(
			"Wheel",
			Vector3.new(1.4, 3, 3),
			cframe * CFrame.new(offset.X, offset.Y, offset.Z),
			Color3.fromRGB(26, 26, 28),
			Enum.Material.Rubber
		)
		wheel.Shape = Enum.PartType.Cylinder
		wheel.CFrame = wheel.CFrame * CFrame.Angles(0, 0, math.rad(90))
		wheel.CastShadow = false
		wheel.Parent = model
	end

	Props.addPrompt(body, {
		actionText = "Search",
		objectText = "Abandoned Car",
		holdDuration = 1.8,
		maxDistance = 12,
		tag = "ContainerPrompt",
	})

	model.PrimaryPart = body
	model:SetAttribute("ContainerId", containerId)
	model:SetAttribute("Locked", false)
	CollectionService:AddTag(model, "Container")
	return model
end

-- ---------------------------------------------------------------------------
-- Structures
-- ---------------------------------------------------------------------------

--- An extraction point. The pad is deliberately loud-looking: everyone who
--- can see it knows what it is, and using it tells the whole server.
function Props.extractionPad(cframe: CFrame, pointId: string, displayName: string): Model
	local model = Instance.new("Model")
	model.Name = "ExtractionPad"

	local pad = makePart(
		"Pad",
		Vector3.new(18, 0.6, 18),
		cframe * CFrame.new(0, 0.3, 0),
		Color3.fromRGB(28, 32, 30),
		Enum.Material.Concrete
	)
	pad.Parent = model

	local ring = makePart(
		"Ring",
		Vector3.new(19, 0.8, 19),
		cframe * CFrame.new(0, 0.25, 0),
		Color3.fromRGB(96, 220, 130),
		Enum.Material.Neon
	)
	ring.Shape = Enum.PartType.Cylinder
	ring.CFrame = ring.CFrame * CFrame.Angles(0, 0, math.rad(90))
	ring.CanCollide = false
	ring.CastShadow = false
	ring.Transparency = 0.35
	ring.Parent = model

	local beacon = makePart(
		"Beacon",
		Vector3.new(1.2, 14, 1.2),
		cframe * CFrame.new(7, 7, 7),
		Color3.fromRGB(40, 44, 48),
		Enum.Material.Metal
	)
	beacon.Parent = model

	local sign = Instance.new("BillboardGui")
	sign.Name = "Label"
	sign.Size = UDim2.fromScale(14, 3)
	sign.StudsOffsetWorldSpace = Vector3.new(0, 16, 0)
	sign.AlwaysOnTop = false
	sign.MaxDistance = 340
	sign.Parent = beacon

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(120, 240, 160)
	label.TextStrokeTransparency = 0.4
	label.Text = `EXTRACTION \u{2014} {displayName}`
	label.Parent = sign

	Props.addPrompt(pad, {
		actionText = "Extract",
		objectText = displayName,
		holdDuration = 0, -- the real timer is run server-side and can be cancelled
		maxDistance = 14,
		tag = "ExtractionPrompt",
		requiresLineOfSight = false,
	})

	model.PrimaryPart = pad
	model:SetAttribute("PointId", pointId)
	CollectionService:AddTag(model, "ExtractionPoint")
	return model
end

--- A vendor stall. Vendors only trade during the day and only if the player's
--- reputation with their faction is high enough; both checks are server-side.
function Props.vendor(cframe: CFrame, factionId: string, displayName: string): Model
	local model = Instance.new("Model")
	model.Name = "Vendor"

	local counter = makePart(
		"Counter",
		Vector3.new(12, 4, 4),
		cframe * CFrame.new(0, 2, 0),
		Color3.fromRGB(96, 82, 60),
		Enum.Material.WoodPlanks
	)
	counter.Parent = model

	local canopy = makePart(
		"Canopy",
		Vector3.new(14, 0.5, 10),
		cframe * CFrame.new(0, 9, -1),
		Color3.fromRGB(140, 60, 54),
		Enum.Material.Fabric
	)
	canopy.Parent = model

	for _, x in ipairs({ -6.4, 6.4 }) do
		local post = makePart(
			"Post",
			Vector3.new(0.5, 9, 0.5),
			cframe * CFrame.new(x, 4.5, -5),
			Color3.fromRGB(70, 60, 48),
			Enum.Material.Wood
		)
		post.Parent = model
	end

	local sign = Instance.new("BillboardGui")
	sign.Size = UDim2.fromScale(12, 2.4)
	sign.StudsOffsetWorldSpace = Vector3.new(0, 11, 0)
	sign.MaxDistance = 200
	sign.Parent = counter

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(235, 225, 200)
	label.TextStrokeTransparency = 0.5
	label.Text = displayName
	label.Parent = sign

	Props.addPrompt(counter, {
		actionText = "Trade",
		objectText = displayName,
		holdDuration = 0,
		maxDistance = 12,
		tag = "VendorPrompt",
	})

	model.PrimaryPart = counter
	model:SetAttribute("FactionId", factionId)
	CollectionService:AddTag(model, "Vendor")
	return model
end

--- The door to a player's own hideout. Only its owner (and their crew, if the
--- owner allows it) can pass through.
function Props.hideoutDoor(cframe: CFrame, plotIndex: number): Model
	local model = Instance.new("Model")
	model.Name = "HideoutDoor"

	local frame = makePart(
		"Frame",
		Vector3.new(11, 14, 2),
		cframe * CFrame.new(0, 7, 0),
		Color3.fromRGB(58, 56, 54),
		Enum.Material.Concrete
	)
	frame.Parent = model

	local door = makePart(
		"Door",
		Vector3.new(8, 11, 0.8),
		cframe * CFrame.new(0, 5.5, 0.9),
		Color3.fromRGB(84, 72, 60),
		Enum.Material.Metal
	)
	door.Parent = model

	Props.addPrompt(door, {
		actionText = "Enter",
		objectText = "Hideout",
		holdDuration = 0.6,
		maxDistance = 11,
		tag = "HideoutPrompt",
	})

	model.PrimaryPart = frame
	model:SetAttribute("PlotIndex", plotIndex)
	CollectionService:AddTag(model, "HideoutDoor")
	return model
end

--- A locked door that gates a district or the facility.
function Props.securityDoor(cframe: CFrame, doorId: string, keycardId: string, label: string): Model
	local model = Instance.new("Model")
	model.Name = "SecurityDoor"

	local slab = makePart(
		"Slab",
		Vector3.new(20, 18, 2.5),
		cframe * CFrame.new(0, 9, 0),
		Color3.fromRGB(46, 50, 54),
		Enum.Material.DiamondPlate
	)
	slab.Parent = model

	local reader = makePart(
		"Reader",
		Vector3.new(1.6, 2.4, 0.6),
		cframe * CFrame.new(11.5, 7, 0),
		Color3.fromRGB(200, 60, 60),
		Enum.Material.Neon
	)
	reader.CastShadow = false
	reader.Parent = model

	Props.addPrompt(reader, {
		actionText = "Use keycard",
		objectText = label,
		holdDuration = 1.2,
		maxDistance = 12,
		tag = "SecurityDoorPrompt",
	})

	model.PrimaryPart = slab
	model:SetAttribute("DoorId", doorId)
	model:SetAttribute("KeycardId", keycardId)
	CollectionService:AddTag(model, "SecurityDoor")
	return model
end

--- Scenery with no interaction: barriers, bins, pallets, crash barriers.
function Props.clutter(cframe: CFrame, kind: string, rng: any): Part
	if kind == "barrier" then
		return makePart(
			"Barrier",
			Vector3.new(10, 4, 2.4),
			cframe * CFrame.new(0, 2, 0),
			Color3.fromRGB(180, 176, 168),
			Enum.Material.Concrete
		)
	elseif kind == "pallet" then
		return makePart(
			"Pallet",
			Vector3.new(6, 1, 6),
			cframe * CFrame.new(0, 0.5, 0),
			Color3.fromRGB(128, 100, 66),
			Enum.Material.WoodPlanks
		)
	elseif kind == "bin" then
		local bin = makePart(
			"Bin",
			Vector3.new(3, 4.5, 3),
			cframe * CFrame.new(0, 2.25, 0),
			Color3.fromRGB(46, 60, 48),
			Enum.Material.Metal
		)
		bin.Shape = Enum.PartType.Cylinder
		bin.CFrame = bin.CFrame * CFrame.Angles(0, 0, math.rad(90))
		return bin
	end
	-- rubble
	local size = rng:number(2, 5)
	return makePart(
		"Rubble",
		Vector3.new(size, size * 0.5, size),
		cframe * CFrame.new(0, size * 0.25, 0),
		Color3.fromRGB(84, 82, 80),
		Enum.Material.Slate
	)
end

--- A district name board, so players can orient without opening the map.
function Props.districtSign(cframe: CFrame, name: string, tagline: string, color: Color3): Model
	local model = Instance.new("Model")
	model.Name = "DistrictSign"

	local post = makePart("Post", Vector3.new(1, 24, 1), cframe * CFrame.new(0, 12, 0),
		Color3.fromRGB(50, 50, 54), Enum.Material.Metal)
	post.Parent = model

	local board = makePart("Board", Vector3.new(26, 8, 0.6), cframe * CFrame.new(0, 22, 0),
		Color3.fromRGB(24, 26, 30), Enum.Material.Metal)
	board.Parent = model

	local surface = Instance.new("SurfaceGui")
	surface.Face = Enum.NormalId.Front
	surface.PixelsPerStud = 22
	surface.MaxDistance = 420
	surface.Parent = board

	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 0.6)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.TextColor3 = color
	title.Text = name:upper()
	title.Parent = surface

	local sub = Instance.new("TextLabel")
	sub.Position = UDim2.fromScale(0, 0.6)
	sub.Size = UDim2.fromScale(1, 0.4)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.Gotham
	sub.TextScaled = true
	sub.TextColor3 = Color3.fromRGB(170, 170, 176)
	sub.Text = tagline
	sub.Parent = surface

	model.PrimaryPart = post
	return model
end

return Props
