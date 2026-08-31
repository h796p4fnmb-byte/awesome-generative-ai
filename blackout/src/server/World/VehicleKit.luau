--!strict
--[[
	VehicleKit — assembles a driveable vehicle from a Vehicles.luau entry.

	Construction is the standard Roblox constraint chassis:

	    body ──hinge(servo, vertical axis)──▶ steering hub ──hinge(motor)──▶ front wheel
	    body ──hinge(motor,  axle axis)────▶ rear wheel

	Front wheels steer through a hub so the steering angle and the wheel spin
	are separate degrees of freedom. Rear wheels are the drive axle. Nothing
	here reads input: VehicleService owns throttle, steering and fuel, so the
	server stays authoritative over how fast anything can move.
]]

local CollectionService = game:GetService("CollectionService")

local VehicleKit = {}

export type Handle = {
	model: Model,
	body: BasePart,
	seat: VehicleSeat,
	driveMotors: { HingeConstraint },
	steerServos: { HingeConstraint },
	headlights: { SpotLight },
	trunk: BasePart,
	definition: any,
}

local WHEEL_DENSITY = 1.2
local WHEEL_FRICTION = 2.4

local function makePart(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local instance = Instance.new("Part")
	instance.Name = name
	instance.Size = size
	instance.CFrame = cframe
	instance.Color = color
	instance.Material = material
	instance.Anchored = false
	instance.TopSurface = Enum.SurfaceType.Smooth
	instance.BottomSurface = Enum.SurfaceType.Smooth
	return instance
end

local function attach(part: BasePart, name: string, offset: CFrame, axis: Vector3): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.CFrame = offset
	attachment.Axis = axis
	attachment.Parent = part
	return attachment
end

local function weld(a: BasePart, b: BasePart)
	local joint = Instance.new("WeldConstraint")
	joint.Part0 = a
	joint.Part1 = b
	joint.Parent = a
end

--- Builds one wheel, plus the constraint chain that attaches it to the body.
local function buildWheel(
	model: Model,
	body: BasePart,
	offset: Vector3,
	radius: number,
	steers: boolean,
	handle: Handle
)
	local wheelCFrame = body.CFrame * CFrame.new(offset)

	local wheel = makePart(
		"Wheel",
		Vector3.new(radius * 0.9, radius * 2, radius * 2),
		wheelCFrame * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(26, 26, 28),
		Enum.Material.Rubber
	)
	wheel.Shape = Enum.PartType.Cylinder
	wheel.CustomPhysicalProperties = PhysicalProperties.new(WHEEL_DENSITY, WHEEL_FRICTION, 0.1, 2, 1)
	wheel.Parent = model

	local wheelAttachment = attach(wheel, "WheelAxle", CFrame.new(), Vector3.xAxis)

	if steers then
		-- A small massless hub between the body and the wheel carries the
		-- steering angle.
		local hub = makePart(
			"SteeringHub",
			Vector3.new(1, 1, 1),
			wheelCFrame,
			Color3.fromRGB(40, 40, 44),
			Enum.Material.Metal
		)
		hub.Massless = true
		hub.CanCollide = false
		hub.Transparency = 1
		hub.Parent = model

		local bodyPivot = attach(body, "SteerPivot", CFrame.new(offset), Vector3.yAxis)
		local hubPivot = attach(hub, "SteerPivot", CFrame.new(), Vector3.yAxis)

		local steer = Instance.new("HingeConstraint")
		steer.Name = "Steer"
		steer.Attachment0 = bodyPivot
		steer.Attachment1 = hubPivot
		steer.ActuatorType = Enum.ActuatorType.Servo
		steer.ServoMaxTorque = 60000
		steer.AngularSpeed = 8
		steer.TargetAngle = 0
		steer.Parent = hub
		table.insert(handle.steerServos, steer)

		local hubAxle = attach(hub, "Axle", CFrame.new(), Vector3.xAxis)
		local spin = Instance.new("HingeConstraint")
		spin.Name = "Spin"
		spin.Attachment0 = hubAxle
		spin.Attachment1 = wheelAttachment
		spin.ActuatorType = Enum.ActuatorType.None
		spin.Parent = hub
	else
		local bodyAxle = attach(body, "Axle", CFrame.new(offset), Vector3.xAxis)
		local motor = Instance.new("HingeConstraint")
		motor.Name = "Drive"
		motor.Attachment0 = bodyAxle
		motor.Attachment1 = wheelAttachment
		motor.ActuatorType = Enum.ActuatorType.Motor
		motor.MotorMaxTorque = 0 -- raised by VehicleService only when fuelled
		motor.MotorMaxAcceleration = math.huge
		motor.AngularVelocity = 0
		motor.Parent = body
		table.insert(handle.driveMotors, motor)
	end
end

--- Creates a vehicle at `cframe`. `plate` is its persistent identifier: the
--- same plate always refers to the same car in a player's garage.
function VehicleKit.create(definitionId: string, cframe: CFrame, plate: string, definition: any): Handle?
	if not definition then
		return nil
	end

	local model = Instance.new("Model")
	model.Name = `Vehicle_{plate}`

	local size = definition.bodySize
	local body = makePart("Body", size, cframe, definition.color, Enum.Material.Metal)
	body.CustomPhysicalProperties = PhysicalProperties.new(
		definition.mass / (size.X * size.Y * size.Z),
		0.3,
		0.1,
		1,
		1
	)
	body.Parent = model
	model.PrimaryPart = body

	local handle: Handle = {
		model = model,
		body = body,
		seat = nil :: any,
		driveMotors = {},
		steerServos = {},
		headlights = {},
		trunk = nil :: any,
		definition = definition,
	}

	-- Cabin glass, purely visual, welded on.
	local cabin = makePart(
		"Cabin",
		Vector3.new(size.X * 0.94, size.Y * 0.8, size.Z * 0.42),
		cframe * CFrame.new(0, size.Y * 0.8, -size.Z * 0.05),
		Color3.fromRGB(26, 28, 32),
		Enum.Material.Glass
	)
	cabin.CanCollide = false
	cabin.Parent = model
	weld(body, cabin)

	-- Driver seat
	local seat = Instance.new("VehicleSeat")
	seat.Name = "DriverSeat"
	seat.Size = Vector3.new(3, 1, 3)
	seat.CFrame = cframe * CFrame.new(-size.X * 0.22, size.Y * 0.55, -size.Z * 0.12)
	seat.Color = Color3.fromRGB(38, 34, 32)
	seat.Material = Enum.Material.Fabric
	seat.MaxSpeed = definition.topSpeed
	seat.Torque = 0
	seat.TurnSpeed = 0
	seat.HeadsUpDisplay = false
	seat.Parent = model
	weld(body, seat)
	handle.seat = seat

	-- Passenger seats
	for index = 2, definition.seats do
		local passenger = Instance.new("Seat")
		passenger.Name = `PassengerSeat{index}`
		passenger.Size = Vector3.new(3, 1, 3)
		passenger.CFrame = cframe
			* CFrame.new(
				(index % 2 == 0) and size.X * 0.22 or -size.X * 0.22,
				size.Y * 0.55,
				-size.Z * 0.12 + math.floor(index / 2) * 4
			)
		passenger.Color = Color3.fromRGB(38, 34, 32)
		passenger.Material = Enum.Material.Fabric
		passenger.Parent = model
		weld(body, passenger)
	end

	-- Wheels
	local wheelX = size.X / 2 + 0.2
	local wheelZ = size.Z * 0.32
	local wheelY = -size.Y / 2 + definition.wheelRadius * 0.2
	buildWheel(model, body, Vector3.new(wheelX, wheelY, wheelZ), definition.wheelRadius, true, handle)
	buildWheel(model, body, Vector3.new(-wheelX, wheelY, wheelZ), definition.wheelRadius, true, handle)
	buildWheel(model, body, Vector3.new(wheelX, wheelY, -wheelZ), definition.wheelRadius, false, handle)
	buildWheel(model, body, Vector3.new(-wheelX, wheelY, -wheelZ), definition.wheelRadius, false, handle)

	-- Headlights: the loudest thing you can do at night short of firing a gun.
	for _, side in ipairs({ -1, 1 }) do
		local housing = makePart(
			"Headlight",
			Vector3.new(1.6, 1, 0.5),
			cframe * CFrame.new(side * size.X * 0.32, 0, size.Z / 2),
			Color3.fromRGB(240, 236, 220),
			Enum.Material.Neon
		)
		housing.CanCollide = false
		housing.Parent = model
		weld(body, housing)

		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Angle = 62
		light.Brightness = 3
		light.Range = 90
		light.Color = Color3.fromRGB(255, 246, 220)
		light.Enabled = false
		light.Parent = housing
		table.insert(handle.headlights, light)
	end

	-- Trunk: raidable storage. Anyone can open it; that is the point.
	local trunk = makePart(
		"Trunk",
		Vector3.new(size.X * 0.8, 1.5, 2),
		cframe * CFrame.new(0, size.Y * 0.3, -size.Z / 2 - 0.6),
		definition.color,
		Enum.Material.Metal
	)
	trunk.CanCollide = false
	trunk.Parent = model
	weld(body, trunk)
	handle.trunk = trunk

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Interact"
	prompt.ActionText = "Open boot"
	prompt.ObjectText = definition.name
	prompt.HoldDuration = 0.8
	prompt.MaxActivationDistance = 12
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.Parent = trunk
	CollectionService:AddTag(prompt, "TrunkPrompt")

	model:SetAttribute("Plate", plate)
	model:SetAttribute("VehicleId", definitionId)
	CollectionService:AddTag(model, "Vehicle")

	return handle
end

--- Applies drive input. `throttle` and `steer` are -1..1; `fuelled` gates all
--- torque, which is how running dry stops a car without teleporting it.
function VehicleKit.applyInput(handle: Handle, throttle: number, steer: number, fuelled: boolean)
	local definition = handle.definition
	local wheelCircumference = 2 * math.pi * definition.wheelRadius
	local targetRadiansPerSecond = (definition.topSpeed / math.max(wheelCircumference, 0.01)) * math.pi * 2

	for _, motor in ipairs(handle.driveMotors) do
		if fuelled then
			motor.MotorMaxTorque = definition.acceleration
			motor.AngularVelocity = -throttle * targetRadiansPerSecond
		else
			motor.MotorMaxTorque = 0
			motor.AngularVelocity = 0
		end
	end

	for _, servo in ipairs(handle.steerServos) do
		servo.TargetAngle = -steer * definition.handling
	end
end

function VehicleKit.setHeadlights(handle: Handle, on: boolean)
	for _, light in ipairs(handle.headlights) do
		light.Enabled = on
	end
end

return VehicleKit
