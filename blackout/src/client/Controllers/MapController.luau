--!strict
--[[
	MapController — a drawn map, not a rendered one.

	The city is generated from a seed, and the map is drawn from the same
	district table the generator used, so it always agrees with the world
	without replicating any geometry to the client.

	What it deliberately does not show: other players. Knowing where everyone
	is would dissolve the tension the whole game runs on. It shows where you
	are, where the exits are, and which districts have lost power.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)

local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer

local MapController = {
	Name = "MapController",
	Priority = 55,
}

local gui: ScreenGui
local root: Frame
local canvas: Frame
local playerDot: Frame
local legend: TextLabel
local districtBlocks: { [string]: Frame } = {}
local extractionDots: { { dot: Frame, position: Vector3 } } = {}

local open = false

--- World bounds, computed from the district table at build time.
local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge

local MAP_SIZE = 620
local PADDING = 40

-- ---------------------------------------------------------------------------

local function computeBounds()
	for _, district in ipairs(Config.Districts.List) do
		if district.id == "underground" then
			continue
		end
		minX = math.min(minX, district.center.X - district.size.X / 2)
		maxX = math.max(maxX, district.center.X + district.size.X / 2)
		minZ = math.min(minZ, district.center.Z - district.size.Y / 2)
		maxZ = math.max(maxZ, district.center.Z + district.size.Y / 2)
	end
	minX -= PADDING
	maxX += PADDING
	minZ -= PADDING
	maxZ += PADDING
end

--- World position -> map offset, in pixels.
local function project(position: Vector3): UDim2
	local x = (position.X - minX) / math.max(maxX - minX, 1)
	local z = (position.Z - minZ) / math.max(maxZ - minZ, 1)
	return UDim2.fromOffset(x * MAP_SIZE, z * MAP_SIZE)
end

local function projectSize(size: Vector2): UDim2
	return UDim2.fromOffset(
		size.X / math.max(maxX - minX, 1) * MAP_SIZE,
		size.Y / math.max(maxZ - minZ, 1) * MAP_SIZE
	)
end

-- ---------------------------------------------------------------------------

local function build(parent: Instance)
	root = Widget.frame({
		Name = "Map",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(MAP_SIZE + 40, MAP_SIZE + 96),
		BackgroundColor3 = Theme.Color.Void,
		BackgroundTransparency = 0.05,
		Visible = false,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Large, root)
	Widget.stroke(Theme.Color.Divider, 1, root)
	Widget.padding(20, root)

	Widget.text({
		Text = "THE CITY",
		Font = Theme.Font.Display,
		TextSize = Theme.Text.Title,
		Size = UDim2.new(1, 0, 0, 26),
		parent = root,
	})

	legend = Widget.text({
		Text = "",
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextDim,
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, 16),
		parent = root,
	})

	canvas = Widget.frame({
		Name = "Canvas",
		Position = UDim2.fromOffset(0, 50),
		Size = UDim2.fromOffset(MAP_SIZE, MAP_SIZE),
		BackgroundColor3 = Theme.Color.Surface,
		parent = root,
	})
	Widget.corner(Theme.Radius.Medium, canvas)
	Widget.new("UIStroke", { Color = Theme.Color.Divider, Thickness = 1, parent = canvas })

	-- District blocks.
	for _, district in ipairs(Config.Districts.List) do
		if district.id == "underground" then
			continue
		end
		local size = projectSize(district.size)
		local block = Widget.frame({
			Name = district.id,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = project(district.center),
			Size = size,
			BackgroundColor3 = district.groundColor,
			BackgroundTransparency = 0.35,
			parent = canvas,
		})
		Widget.corner(Theme.Radius.Small, block)
		districtBlocks[district.id] = block

		Widget.text({
			Text = district.name:upper(),
			Font = Theme.Font.Heading,
			TextSize = Theme.Text.Tiny,
			TextColor3 = Theme.Color.Text,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTransparency = 0.15,
			Size = UDim2.fromScale(1, 1),
			parent = block,
		})
	end

	-- Extraction points.
	for _, point in ipairs(Config.Districts.allExtractionPoints()) do
		local dot = Widget.frame({
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = project(point.position),
			Size = UDim2.fromOffset(9, 9),
			BackgroundColor3 = Theme.Color.Safe,
			parent = canvas,
		})
		Widget.corner(Theme.Radius.Pill, dot)
		table.insert(extractionDots, { dot = dot, position = point.position })
	end

	-- Safe zone ring.
	local suburbs = Config.Districts.ById.suburbs
	local safeCentre = suburbs.center + Vector3.new(0, 0, -120)
	local safeRing = Widget.frame({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = project(safeCentre),
		Size = projectSize(Vector2.new(210, 210)),
		BackgroundColor3 = Theme.Color.Safe,
		BackgroundTransparency = 0.82,
		parent = canvas,
	})
	Widget.corner(Theme.Radius.Pill, safeRing)

	playerDot = Widget.frame({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(11, 11),
		BackgroundColor3 = Theme.Color.Amber,
		ZIndex = 5,
		parent = canvas,
	})
	Widget.corner(Theme.Radius.Pill, playerDot)
	Widget.stroke(Theme.Color.Void, 2, playerDot)

	Widget.text({
		Text = "Amber: you   \u{00B7}   Green: extraction points   \u{00B7}   Dimmed district: no power"
			.. "   \u{00B7}   The Undercity is not mapped.",
		TextSize = Theme.Text.Tiny,
		TextColor3 = Theme.Color.TextFaint,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, MAP_SIZE + 54),
		Size = UDim2.new(1, 0, 0, 16),
		parent = root,
	})
end

local function refreshPower()
	for districtId, block in pairs(districtBlocks) do
		local powered = State.power[districtId]
		block.BackgroundTransparency = powered == false and 0.72 or 0.35
	end
end

-- ---------------------------------------------------------------------------

function MapController:Toggle()
	open = not open
	root.Visible = open
	if open then
		refreshPower()
	end
end

function MapController:Init()
	computeBounds()
	gui = Widget.screen("BlackoutMap", player:WaitForChild("PlayerGui"), 11)
	build(gui)

	ContextActionService:BindAction("BlackoutMap", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			MapController:Toggle()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.M, Enum.KeyCode.DPadDown)
end

function MapController:Start()
	State.PowerChanged:Connect(refreshPower)
end

function MapController:Step()
	if not open then
		return
	end

	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if rootPart then
		playerDot.Position = project(rootPart.Position)
		-- Underground: the map cannot see you, and says so.
		playerDot.BackgroundTransparency = rootPart.Position.Y < -25 and 0.7 or 0
	end

	local phase = State.phase
	legend.Text = `Day {phase.day} \u{00B7} {phase.phase:upper()}`
		.. (phase.phase == "day" and ` \u{00B7} blackout in {phase.nextBlackoutInDays} night(s)` or "")
end

return MapController
