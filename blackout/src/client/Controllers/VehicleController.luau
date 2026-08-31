--!strict
--[[
	VehicleController — the dashboard.

	A car in BLACKOUT is a resource with two gauges and a lock, so the panel
	shows exactly those: fuel, condition, and whether the thing is yours yet.
	The fuel readout turns amber then red as it drains, because "do I have
	enough to get home" is the question the vehicle system exists to ask.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer

local VehicleController = {
	Name = "VehicleController",
	Priority = 65,
}

local gui: ScreenGui
local panel: Frame
local nameLabel: TextLabel
local statusLabel: TextLabel
local fuelBar: Widget.Bar
local hintLabel: TextLabel

local currentPlate: string? = nil

-- ---------------------------------------------------------------------------

local function seatedInVehicle(): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false
	end
	local seat = humanoid.SeatPart
	return seat ~= nil and seat:IsA("VehicleSeat")
end

local function refresh()
	local data = State.vehicle
	if not data or not seatedInVehicle() then
		panel.Visible = false
		return
	end

	panel.Visible = true
	currentPlate = data.plate
	nameLabel.Text = data.name or "Vehicle"

	local capacity = math.max(data.fuelCapacity or 1, 1)
	local fraction = (data.fuel or 0) / capacity
	fuelBar.set(fraction, `{math.floor(data.fuel or 0)} / {math.floor(capacity)} L`)
	fuelBar.fill.BackgroundColor3 = if fraction < 0.12
		then Theme.Color.Danger
		elseif fraction < 0.35 then Theme.Color.Warn
		else Theme.Color.Safe

	if data.locked then
		statusLabel.Text = "LOCKED \u{2014} hold H to hotwire"
		statusLabel.TextColor3 = Theme.Color.Danger
	elseif (data.condition or 0) > 0 then
		statusLabel.Text = `ENGINE DEAD \u{2014} {data.condition} repair kit(s), press G`
		statusLabel.TextColor3 = Theme.Color.Warn
	elseif fraction <= 0 then
		statusLabel.Text = "EMPTY TANK \u{2014} use a jerry can"
		statusLabel.TextColor3 = Theme.Color.Danger
	else
		statusLabel.Text = "Running"
		statusLabel.TextColor3 = Theme.Color.Safe
	end

	hintLabel.Text = State.isDark() and "L headlights \u{00B7} lights are the loudest thing you own"
		or "L headlights \u{00B7} K lock"
end

local function action(name: string)
	if currentPlate then
		Net.send(Remotes.ToServer.VEHICLE_ACTION, currentPlate, name)
	end
end

-- ---------------------------------------------------------------------------

function VehicleController:Init()
	gui = Widget.screen("BlackoutVehicle", player:WaitForChild("PlayerGui"), 6)

	panel = Widget.frame({
		Name = "Dashboard",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -32),
		Size = UDim2.fromOffset(300, 92),
		BackgroundColor3 = Theme.Color.Surface,
		BackgroundTransparency = 0.15,
		Visible = false,
		parent = gui,
	})
	Widget.corner(Theme.Radius.Medium, panel)
	Widget.padding(11, panel)

	nameLabel = Widget.text({
		Text = "Vehicle",
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Heading,
		Size = UDim2.new(1, 0, 0, 18),
		parent = panel,
	})

	statusLabel = Widget.text({
		Text = "",
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextDim,
		Position = UDim2.fromOffset(0, 20),
		Size = UDim2.new(1, 0, 0, 16),
		parent = panel,
	})

	fuelBar = Widget.bar(Theme.Color.Safe, {
		parent = panel,
		Position = UDim2.fromOffset(0, 40),
		Size = UDim2.new(1, 0, 0, 12),
	})

	hintLabel = Widget.text({
		Text = "",
		TextSize = Theme.Text.Tiny,
		TextColor3 = Theme.Color.TextFaint,
		Position = UDim2.fromOffset(0, 58),
		Size = UDim2.new(1, 0, 0, 14),
		parent = panel,
	})

	ContextActionService:BindAction("BlackoutHotwire", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			action("hotwire")
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.H)

	ContextActionService:BindAction("BlackoutRepair", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			action("repair")
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.G)

	ContextActionService:BindAction("BlackoutHeadlights", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			action("lights")
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.L)

	ContextActionService:BindAction("BlackoutLock", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			action("lock")
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.K)
end

function VehicleController:Start()
	State.VehicleChanged:Connect(refresh)
	State.PhaseChanged:Connect(refresh)
end

function VehicleController:Step()
	if panel.Visible and not seatedInVehicle() then
		panel.Visible = false
		currentPlate = nil
	end
end

return VehicleController
