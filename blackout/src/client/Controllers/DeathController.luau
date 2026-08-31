--!strict
--[[
	DeathController — the screen you see after it goes wrong.

	The message it has to land, every single time, is the reason players come
	back: you lost the run, not the account. So the screen states plainly what
	dropped, and directly underneath it, what did not.

	During a Total Blackout there is no respawn, so the same screen becomes a
	spectate timer instead of a button.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Format = require(Blackout.Lib.Format)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer

local DeathController = {
	Name = "DeathController",
	Priority = 70,
}

local gui: ScreenGui
local root: Frame
local titleLabel: TextLabel
local lostLabel: TextLabel
local keptLabel: TextLabel
local actionButton: TextButton
local timerLabel: TextLabel

local spectateUntil = 0
local visible = false

-- ---------------------------------------------------------------------------

local function show(lostText: string)
	visible = true
	root.Visible = true
	root.BackgroundTransparency = 1
	TweenService:Create(root, TweenInfo.new(0.8), { BackgroundTransparency = 0.08 }):Play()

	titleLabel.Text = "YOU DIED"
	lostLabel.Text = lostText

	local profile = State.profile
	keptLabel.Text = profile
			and (
				`Still yours: {Format.money(profile.bank)} banked \u{00B7} `
				.. `{#(profile.hideout and profile.hideout.stash or {})} items in the stash \u{00B7} `
				.. `hideout tier {profile.hideout and profile.hideout.tier or 1} \u{00B7} `
				.. `level {State.level()}`
			)
		or "Your stash, bank, hideout and progression are untouched."

	if State.isBlackout() then
		actionButton.Visible = false
		timerLabel.Visible = true
	else
		actionButton.Visible = true
		timerLabel.Visible = false
	end
end

local function hide()
	visible = false
	TweenService:Create(root, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
	task.delay(0.45, function()
		if not visible then
			root.Visible = false
		end
	end)
end

-- ---------------------------------------------------------------------------

function DeathController:Init()
	gui = Widget.screen("BlackoutDeath", player:WaitForChild("PlayerGui"), 30)

	root = Widget.frame({
		Name = "DeathScreen",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Color.Void,
		BackgroundTransparency = 1,
		Visible = false,
		parent = gui,
	})

	local panel = Widget.group({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 260),
		parent = root,
	})

	titleLabel = Widget.text({
		Text = "YOU DIED",
		Font = Theme.Font.Display,
		TextSize = 52,
		TextColor3 = Theme.Color.Danger,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 60),
		parent = panel,
	})

	lostLabel = Widget.text({
		Text = "",
		TextSize = Theme.Text.Heading,
		TextColor3 = Theme.Color.TextDim,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Position = UDim2.fromOffset(0, 66),
		Size = UDim2.new(1, 0, 0, 44),
		parent = panel,
	})

	keptLabel = Widget.text({
		Text = "",
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.Safe,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Position = UDim2.fromOffset(0, 116),
		Size = UDim2.new(1, 0, 0, 40),
		parent = panel,
	})

	actionButton = Widget.button({
		Text = "BACK INTO THE CITY",
		Font = Theme.Font.Display,
		TextSize = Theme.Text.Heading,
		TextColor3 = Theme.Color.Void,
		BackgroundColor3 = Theme.Color.Amber,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 178),
		Size = UDim2.fromOffset(260, 44),
		parent = panel,
	})
	Widget.corner(Theme.Radius.Medium, actionButton)
	actionButton.Activated:Connect(function()
		Net.send(Remotes.ToServer.REQUEST_SPAWN)
		hide()
	end)

	timerLabel = Widget.text({
		Text = "",
		Font = Theme.Font.Mono,
		TextSize = Theme.Text.Title,
		TextColor3 = Theme.Color.Warn,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 182),
		Size = UDim2.new(1, 0, 0, 36),
		Visible = false,
		parent = panel,
	})
end

function DeathController:Start()
	player.CharacterAdded:Connect(function(character)
		hide()
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
		if not humanoid then
			return
		end
		humanoid.Died:Connect(function()
			show("Whatever was in your bag is on the ground where you fell.")
		end)
	end)

	Net.on(Remotes.ToClient.SPECTATE, function(payload)
		spectateUntil = os.clock() + (payload.until_ or 0)
		show("No respawns during a Total Blackout. You are watching until the grid comes back.")
	end)
end

function DeathController:Step()
	if visible and timerLabel.Visible then
		local remaining = math.max(0, spectateUntil - os.clock())
		timerLabel.Text = `GRID RESTORED IN {Format.clock(remaining)}`
		if remaining <= 0 then
			timerLabel.Visible = false
			actionButton.Visible = true
		end
	end
end

return DeathController
