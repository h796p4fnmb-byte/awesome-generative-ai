--!strict
--[[
	CombatController — aiming, firing, and the feedback that sells a hit.

	The client's part in a firefight is small and entirely cosmetic plus input:
	it sends a direction when you click, and it draws the crosshair, the hit
	marker, the damage vignette and the tracer. Every number that matters is
	decided on the server.

	The crosshair opens up when you move and when you fire, because it is the
	only honest way to communicate that a moving shooter is a worse shooter.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local CombatController = {
	Name = "CombatController",
	Priority = 30,
}

local gui: ScreenGui
local crosshair: Frame
local arms: { Frame } = {}
local hitMarker: Frame
local vignette: Frame
local ammoLabel: TextLabel

local firing = false
local lastSendAt = 0
local recoilKick = 0
local currentSpread = 0

-- ---------------------------------------------------------------------------

local function buildCrosshair(parent: Instance)
	crosshair = Widget.group({
		Name = "Crosshair",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(64, 64),
		parent = parent,
	})

	-- Four arms plus a centre dot: it reads at any spread and never occludes
	-- the target the way a full circle does.
	local specs = {
		{ anchor = Vector2.new(0.5, 1), pos = UDim2.fromScale(0.5, 0.5), size = UDim2.fromOffset(2, 8) },
		{ anchor = Vector2.new(0.5, 0), pos = UDim2.fromScale(0.5, 0.5), size = UDim2.fromOffset(2, 8) },
		{ anchor = Vector2.new(1, 0.5), pos = UDim2.fromScale(0.5, 0.5), size = UDim2.fromOffset(8, 2) },
		{ anchor = Vector2.new(0, 0.5), pos = UDim2.fromScale(0.5, 0.5), size = UDim2.fromOffset(8, 2) },
	}
	for _, spec in ipairs(specs) do
		table.insert(arms, Widget.frame({
			AnchorPoint = spec.anchor,
			Position = spec.pos,
			Size = spec.size,
			BackgroundColor3 = Theme.Color.Text,
			BackgroundTransparency = 0.25,
			parent = crosshair,
		}))
	end

	Widget.frame({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(2, 2),
		BackgroundColor3 = Theme.Color.Text,
		BackgroundTransparency = 0.4,
		parent = crosshair,
	})

	hitMarker = Widget.group({
		Name = "HitMarker",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(26, 26),
		Visible = false,
		parent = parent,
	})
	for _, rotation in ipairs({ 45, -45 }) do
		Widget.frame({
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(20, 2),
			Rotation = rotation,
			BackgroundColor3 = Theme.Color.Text,
			parent = hitMarker,
		})
	end
end

local function buildVignette(parent: Instance)
	vignette = Widget.frame({
		Name = "DamageVignette",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Color.Danger,
		BackgroundTransparency = 1,
		ZIndex = 0,
		parent = parent,
	})

	local gradient = Instance.new("UIGradient")
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.42, 0.85),
		NumberSequenceKeypoint.new(0.58, 0.85),
		NumberSequenceKeypoint.new(1, 0),
	})
	gradient.Parent = vignette
end

local function buildAmmo(parent: Instance)
	ammoLabel = Widget.text({
		Name = "Ammo",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -Theme.Layout.HudMargin, 1, -118),
		Size = UDim2.fromOffset(226, 30),
		Text = "",
		Font = Theme.Font.Mono,
		TextSize = Theme.Text.Title,
		TextColor3 = Theme.Color.Text,
		TextXAlignment = Enum.TextXAlignment.Right,
		parent = parent,
	})
end

-- ---------------------------------------------------------------------------

local function activeWeapon()
	local equipped = State.bag.equipped
	if not equipped then
		return nil, nil
	end
	for _, slot in ipairs({ "primary", "secondary", "melee" }) do
		local stack = equipped[slot]
		if stack then
			local weapon = Config.Weapons.get(stack.id)
			if weapon then
				return stack, weapon
			end
		end
	end
	return nil, nil
end

local function aimDirection(): Vector3
	local mouseLocation = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mouseLocation.X, mouseLocation.Y)
	return ray.Direction.Unit
end

local function fire()
	local stack, weapon = activeWeapon()
	if not stack or not weapon then
		return
	end

	local now = os.clock()

	if weapon.slot == "melee" then
		if now - lastSendAt < (weapon.swing or 1) then
			return
		end
		lastSendAt = now
		Net.send(Remotes.ToServer.MELEE)
		return
	end

	local interval = Config.Weapons.fireInterval(weapon)
	if now - lastSendAt < interval then
		return
	end
	lastSendAt = now

	if (stack.ammo or 0) <= 0 then
		Net.send(Remotes.ToServer.RELOAD)
		return
	end

	Net.send(Remotes.ToServer.FIRE_WEAPON, aimDirection())

	-- Local feedback: kick the crosshair and the camera a little.
	recoilKick = math.min(recoilKick + weapon.recoil * 2.4, 26)
	currentSpread = math.min(currentSpread + weapon.recoil * 3, 34)
end

local function showHitMarker(payload: any)
	hitMarker.Visible = true
	for _, arm in ipairs(hitMarker:GetChildren()) do
		if arm:IsA("Frame") then
			arm.BackgroundColor3 = payload.fatal and Theme.Color.Danger
				or (payload.headshot and Theme.Color.Warn or Theme.Color.Text)
		end
	end
	hitMarker.Size = UDim2.fromOffset(18, 18)
	TweenService:Create(hitMarker, TweenInfo.new(0.12, Enum.EasingStyle.Back), {
		Size = UDim2.fromOffset(28, 28),
	}):Play()
	task.delay(0.16, function()
		hitMarker.Visible = false
	end)
end

local function showDamage(payload: any)
	local severity = math.clamp((payload.amount or 10) / 60, 0.15, 0.9)
	vignette.BackgroundTransparency = 1 - severity
	TweenService:Create(vignette, TweenInfo.new(0.7), { BackgroundTransparency = 1 }):Play()
end

-- ---------------------------------------------------------------------------

function CombatController:Init()
	gui = Widget.screen("BlackoutCombat", player:WaitForChild("PlayerGui"), 4)
	buildVignette(gui)
	buildCrosshair(gui)
	buildAmmo(gui)

	ContextActionService:BindAction("BlackoutFire", function(_, inputState)
		firing = inputState == Enum.UserInputState.Begin
		if firing then
			fire()
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)

	ContextActionService:BindAction("BlackoutReload", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			Net.send(Remotes.ToServer.RELOAD)
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.R, Enum.KeyCode.ButtonX)
	ContextActionService:SetTitle("BlackoutReload", "Reload")
end

function CombatController:Start()
	Net.on(Remotes.ToClient.HIT_CONFIRM, showHitMarker)
	Net.on(Remotes.ToClient.DAMAGE_TAKEN, showDamage)
end

function CombatController:Step(deltaTime: number)
	-- Held fire, for automatic weapons.
	local stack, weapon = activeWeapon()
	if firing and weapon and weapon.automatic then
		fire()
	end

	-- Ammo readout.
	if stack and weapon and weapon.ammo then
		local reserve = 0
		for _, slot in ipairs(State.bag.slots) do
			if slot.id == weapon.ammo then
				reserve += slot.count
			end
		end
		ammoLabel.Text = `{stack.ammo or 0} / {reserve}`
		ammoLabel.TextColor3 = (stack.ammo or 0) == 0 and Theme.Color.Danger or Theme.Color.Text
	else
		ammoLabel.Text = stack and "\u{2014}" or ""
	end

	-- Crosshair spread: movement, then recoil, decaying back to rest.
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local moving = root ~= nil and root.AssemblyLinearVelocity.Magnitude > 6

	local base = weapon and (moving and weapon.spreadMoving or weapon.spread) or 1
	local targetGap = 6 + base * 3 + currentSpread
	currentSpread = math.max(0, currentSpread - deltaTime * 40)

	for index, arm in ipairs(arms) do
		local offset = targetGap
		if index == 1 then
			arm.Position = UDim2.new(0.5, 0, 0.5, -offset)
		elseif index == 2 then
			arm.Position = UDim2.new(0.5, 0, 0.5, offset)
		elseif index == 3 then
			arm.Position = UDim2.new(0.5, -offset, 0.5, 0)
		else
			arm.Position = UDim2.new(0.5, offset, 0.5, 0)
		end
	end

	-- Recoil settles the camera back down.
	if recoilKick > 0 then
		local applied = math.min(recoilKick, deltaTime * 90)
		recoilKick -= applied
		camera.CFrame = camera.CFrame * CFrame.Angles(math.rad(applied * 0.06), 0, 0)
	end
end

return CombatController
