--!strict
--[[
	NpcKit — builds a working R6 rig in code.

	The game ships no character models, so NPCs (and the Stalker) are assembled
	here: correctly named parts, Motor6D joints, and a Humanoid. That means a
	new enemy type is a config entry plus a colour, and the whole roster stays
	in source control.
]]

local NpcKit = {}

export type Rig = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	head: BasePart,
	torso: BasePart,
}

local function makePart(name: string, size: Vector3, color: Color3, transparency: number?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.Transparency = transparency or 0
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = false
	return part
end

local function joint(name: string, part0: BasePart, part1: BasePart, c0: CFrame, c1: CFrame)
	local motor = Instance.new("Motor6D")
	motor.Name = name
	motor.Part0 = part0
	motor.Part1 = part1
	motor.C0 = c0
	motor.C1 = c1
	motor.Parent = part0
end

export type RigOptions = {
	name: string,
	color: Color3,
	health: number,
	walkSpeed: number,
	scale: number?,
	headColor: Color3?,
	glowEyes: boolean?,
}

--- Builds a standing R6 rig at the origin. The caller pivots it into place.
function NpcKit.build(options: RigOptions): Rig
	local scale = options.scale or 1
	local model = Instance.new("Model")
	model.Name = options.name

	local torso = makePart("Torso", Vector3.new(2, 2, 1) * scale, options.color)
	torso.CanCollide = true
	torso.Parent = model

	local root = makePart("HumanoidRootPart", Vector3.new(2, 2, 1) * scale, options.color, 1)
	root.CanCollide = false
	root.Parent = model
	model.PrimaryPart = root

	local head = makePart("Head", Vector3.new(2, 1, 1) * scale, options.headColor or options.color)
	head.Parent = model

	local limbColor = options.color:Lerp(Color3.new(0, 0, 0), 0.25)
	local leftArm = makePart("Left Arm", Vector3.new(1, 2, 1) * scale, limbColor)
	local rightArm = makePart("Right Arm", Vector3.new(1, 2, 1) * scale, limbColor)
	local leftLeg = makePart("Left Leg", Vector3.new(1, 2, 1) * scale, limbColor)
	local rightLeg = makePart("Right Leg", Vector3.new(1, 2, 1) * scale, limbColor)
	for _, limb in ipairs({ leftArm, rightArm, leftLeg, rightLeg }) do
		limb.Parent = model
	end

	joint("RootJoint", root, torso, CFrame.new(0, 0, 0), CFrame.new(0, 0, 0))
	joint("Neck", torso, head, CFrame.new(0, 1 * scale, 0), CFrame.new(0, -0.5 * scale, 0))
	joint("Left Shoulder", torso, leftArm, CFrame.new(-1 * scale, 0.5 * scale, 0), CFrame.new(0, 0.5 * scale, 0))
	joint("Right Shoulder", torso, rightArm, CFrame.new(1 * scale, 0.5 * scale, 0), CFrame.new(0, 0.5 * scale, 0))
	joint("Left Hip", torso, leftLeg, CFrame.new(-0.5 * scale, -1 * scale, 0), CFrame.new(0, 1 * scale, 0))
	joint("Right Hip", torso, rightLeg, CFrame.new(0.5 * scale, -1 * scale, 0), CFrame.new(0, 1 * scale, 0))

	if options.glowEyes then
		local eyes = makePart("Eyes", Vector3.new(1.4, 0.24, 0.2) * scale, Color3.fromRGB(230, 60, 60))
		eyes.Material = Enum.Material.Neon
		eyes.Parent = model
		local weld = Instance.new("Weld")
		weld.Part0 = head
		weld.Part1 = eyes
		weld.C0 = CFrame.new(0, 0.1 * scale, -0.52 * scale)
		weld.Parent = head

		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 60, 60)
		glow.Brightness = 1.2
		glow.Range = 12
		glow.Parent = eyes
	end

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R6
	humanoid.MaxHealth = options.health
	humanoid.Health = options.health
	humanoid.WalkSpeed = options.walkSpeed
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOn
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = model

	return { model = model, humanoid = humanoid, root = root, head = head, torso = torso }
end

--- A name tag so players can tell a Delta soldier from a scavenger at range.
function NpcKit.addNameTag(rig: Rig, text: string, color: Color3)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "NameTag"
	billboard.Size = UDim2.fromScale(6, 1.2)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 3.2, 0)
	billboard.MaxDistance = 160
	billboard.Parent = rig.head

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.5
	label.Text = text
	label.Parent = billboard
end

return NpcKit
