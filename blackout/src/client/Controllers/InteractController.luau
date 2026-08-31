--!strict
--[[
	InteractController — BLACKOUT's own prompt UI on top of ProximityPrompt.

	The engine handles what it is genuinely good at (proximity, occlusion, hold
	input, gamepad parity) and this draws it, so a locked safe, a car boot and
	an extraction pad all read as the same verb-noun-hold language.

	The hold ring matters more than it looks: forcing a lock takes 3.5 seconds
	and makes noise, and watching that ring fill while you listen for footsteps
	is most of what searching a building feels like.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer

local InteractController = {
	Name = "InteractController",
	Priority = 20,
}

local active: { [ProximityPrompt]: BillboardGui } = {}

-- ---------------------------------------------------------------------------

--- Colour a prompt by what it does, so players learn the palette rather than
--- reading every label.
local function colorFor(prompt: ProximityPrompt): Color3
	local action = prompt.ActionText:lower()
	if action:find("extract") then
		return Theme.Color.Safe
	elseif action:find("force") or action:find("keycard") then
		return Theme.Color.Warn
	elseif action:find("enter") or action:find("leave") then
		return Theme.Color.Cold
	end
	return Theme.Color.Amber
end

local function build(prompt: ProximityPrompt): BillboardGui
	local color = colorFor(prompt)
	local adornee = prompt.Parent :: BasePart

	local billboard = Widget.new("BillboardGui", {
		Name = "PromptUI",
		Size = UDim2.fromOffset(230, 64),
		StudsOffsetWorldSpace = Vector3.new(0, 2.2, 0),
		AlwaysOnTop = true,
		MaxDistance = prompt.MaxActivationDistance + 6,
		Adornee = adornee,
		parent = player:WaitForChild("PlayerGui"),
	})

	local card = Widget.frame({
		Name = "Card",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(214, 48),
		BackgroundColor3 = Theme.Color.Void,
		BackgroundTransparency = 0.2,
		parent = billboard,
	})
	Widget.corner(Theme.Radius.Medium, card)
	Widget.stroke(color, 1, card)

	-- Keycap
	local key = Widget.frame({
		Name = "Key",
		Position = UDim2.fromOffset(8, 12),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = color,
		parent = card,
	})
	Widget.corner(Theme.Radius.Small, key)

	local isGamepad = UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled
	Widget.text({
		Text = isGamepad and "X" or "E",
		Font = Theme.Font.Display,
		TextSize = Theme.Text.Body,
		TextColor3 = Theme.Color.Void,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		parent = key,
	})

	Widget.text({
		Name = "Action",
		Text = prompt.ActionText,
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Body,
		TextColor3 = Theme.Color.Text,
		Position = UDim2.fromOffset(40, 8),
		Size = UDim2.new(1, -48, 0, 16),
		TextTruncate = Enum.TextTruncate.AtEnd,
		parent = card,
	})

	Widget.text({
		Name = "Object",
		Text = prompt.ObjectText,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextDim,
		Position = UDim2.fromOffset(40, 24),
		Size = UDim2.new(1, -48, 0, 14),
		TextTruncate = Enum.TextTruncate.AtEnd,
		parent = card,
	})

	-- Hold progress: a bar along the bottom edge of the card.
	local progress = Widget.frame({
		Name = "Progress",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(0, 0, 0, 3),
		BackgroundColor3 = color,
		parent = card,
	})
	Widget.corner(Theme.Radius.Small, progress)

	-- Appear
	card.Size = UDim2.fromOffset(214, 40)
	TweenService:Create(card, TweenInfo.new(Theme.Duration.Fast, Enum.EasingStyle.Back), {
		Size = UDim2.fromOffset(214, 48),
	}):Play()

	return billboard
end

-- ---------------------------------------------------------------------------

function InteractController:Init() end

function InteractController:Start()
	ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
		if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
			return
		end
		if active[prompt] then
			return
		end
		active[prompt] = build(prompt)
	end)

	ProximityPromptService.PromptHidden:Connect(function(prompt)
		local billboard = active[prompt]
		if billboard then
			active[prompt] = nil
			billboard:Destroy()
		end
	end)

	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt)
		local billboard = active[prompt]
		if not billboard or prompt.HoldDuration <= 0 then
			return
		end
		local progress = billboard:FindFirstChild("Card") and (billboard.Card :: any):FindFirstChild("Progress")
		if progress then
			TweenService:Create(progress, TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear), {
				Size = UDim2.new(1, 0, 0, 3),
			}):Play()
		end
	end)

	ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt)
		local billboard = active[prompt]
		if not billboard then
			return
		end
		local progress = billboard:FindFirstChild("Card") and (billboard.Card :: any):FindFirstChild("Progress")
		if progress then
			TweenService:Create(progress, TweenInfo.new(Theme.Duration.Fast), {
				Size = UDim2.new(0, 0, 0, 3),
			}):Play()
		end
	end)

	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		local billboard = active[prompt]
		if not billboard then
			return
		end
		local card = billboard:FindFirstChild("Card")
		if card then
			TweenService:Create(card, TweenInfo.new(Theme.Duration.Fast), {
				BackgroundTransparency = 0,
			}):Play()
		end
	end)

	-- Walking away from a container closes its window server-side too.
	player.CharacterRemoving:Connect(function()
		Net.send(Remotes.ToServer.INTERACT_CANCEL)
	end)
end

return InteractController
