--!strict
--[[
	MovementController — the four inputs that decide how loud you are.

	Sprint, crouch, jump and the flashlight are the entire stealth vocabulary
	of BLACKOUT, so they live together in one small controller and each one
	reports to the server, which owns the consequences.

	The client never sets its own WalkSpeed. It asks; the server decides.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.Parent.Parent.State)

local player = Players.LocalPlayer

local MovementController = {
	Name = "MovementController",
	Priority = 25,
}

local sprinting = false
local crouching = false
local flashlightOn = false

-- ---------------------------------------------------------------------------

local function setSprint(on: boolean)
	if sprinting == on then
		return
	end
	-- No point sprinting on an empty tank; the server would refuse anyway.
	if on and State.bag.stamina <= 5 then
		return
	end
	sprinting = on
	Net.send(Remotes.ToServer.SET_SPRINT, on)
end

local function setCrouch(on: boolean)
	if crouching == on then
		return
	end
	crouching = on
	if on then
		setSprint(false)
	end
	Net.send(Remotes.ToServer.SET_CROUCH, on)
end

local function toggleFlashlight()
	flashlightOn = not flashlightOn
	Net.send(Remotes.ToServer.SET_FLASHLIGHT, flashlightOn)
end

--- Called by AtmosphereController when the server says the light died, so the
--- client's idea of the switch position stays true.
function MovementController:ForceFlashlight(on: boolean)
	flashlightOn = on
end

function MovementController:IsFlashlightOn(): boolean
	return flashlightOn
end

function MovementController:IsSprinting(): boolean
	return sprinting
end

-- ---------------------------------------------------------------------------

function MovementController:Init()
	ContextActionService:BindAction("BlackoutSprint", function(_, inputState)
		setSprint(inputState == Enum.UserInputState.Begin)
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3)

	ContextActionService:BindAction("BlackoutCrouch", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			setCrouch(not crouching)
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.LeftControl, Enum.KeyCode.ButtonB)

	ContextActionService:BindAction("BlackoutLight", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			toggleFlashlight()
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.F, Enum.KeyCode.DPadUp)

	ContextActionService:SetTitle("BlackoutLight", "Light")
end

function MovementController:Start()
	-- Releasing sprint when the window loses focus stops a player sprinting
	-- forever (and generating presence) while alt-tabbed.
	UserInputService.WindowFocusReleased:Connect(function()
		setSprint(false)
	end)

	player.CharacterAdded:Connect(function()
		sprinting = false
		crouching = false
		flashlightOn = false
	end)
end

function MovementController:Step()
	-- Stop sprinting the moment stamina runs out, without waiting for the
	-- server round trip, so the HUD and the input agree.
	if sprinting and State.bag.stamina <= 0 then
		setSprint(false)
	end
end

return MovementController
