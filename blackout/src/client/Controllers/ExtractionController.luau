--!strict
--[[
	ExtractionController — the twenty seconds the whole game is about.

	While an extraction runs the player is standing still, in the open, on a
	lit pad, having just told the entire server what they are carrying. This
	screen makes that feel like the decision it is: a hard countdown, the value
	at stake in large type, and a visible reminder that a single bullet ends it.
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

local ExtractionController = {
	Name = "ExtractionController",
	Priority = 45,
}

local gui: ScreenGui
local panel: Frame
local titleLabel: TextLabel
local valueLabel: TextLabel
local timerLabel: TextLabel
local warningLabel: TextLabel
local progress: Widget.Bar
local active = false

-- ---------------------------------------------------------------------------

local function build(parent: Instance)
	panel = Widget.frame({
		Name = "Extraction",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.72),
		Size = UDim2.fromOffset(420, 132),
		BackgroundColor3 = Theme.Color.Void,
		BackgroundTransparency = 0.12,
		Visible = false,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Large, panel)
	Widget.stroke(Theme.Color.Safe, 1, panel)
	Widget.padding(14, panel)

	titleLabel = Widget.text({
		Text = "EXTRACTING",
		Font = Theme.Font.Display,
		TextSize = Theme.Text.Title,
		TextColor3 = Theme.Color.Safe,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 26),
		parent = panel,
	})

	valueLabel = Widget.text({
		Text = "$0",
		Font = Theme.Font.Display,
		TextSize = Theme.Text.Display,
		TextColor3 = Theme.Color.Amber,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, 38),
		parent = panel,
	})

	progress = Widget.bar(Theme.Color.Safe, {
		parent = panel,
		Position = UDim2.fromOffset(0, 70),
		Size = UDim2.new(1, 0, 0, 12),
	})

	timerLabel = Widget.text({
		Text = "",
		Font = Theme.Font.Mono,
		TextSize = Theme.Text.Heading,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 86),
		Size = UDim2.new(1, 0, 0, 20),
		parent = panel,
	})

	warningLabel = Widget.text({
		Text = "Stay on the pad. One hit cancels it.",
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextFaint,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 105),
		Size = UDim2.new(1, 0, 0, 16),
		parent = panel,
	})
end

local function show()
	panel.Visible = true
	panel.Size = UDim2.fromOffset(420, 110)
	TweenService:Create(panel, TweenInfo.new(Theme.Duration.Normal, Enum.EasingStyle.Back), {
		Size = UDim2.fromOffset(420, 132),
	}):Play()
end

local function hide()
	active = false
	State.extraction = nil
	State.ExtractionChanged:Fire(nil)
	TweenService:Create(panel, TweenInfo.new(Theme.Duration.Normal), {
		Size = UDim2.fromOffset(420, 110),
	}):Play()
	task.delay(Theme.Duration.Normal, function()
		if not active then
			panel.Visible = false
		end
	end)
end

-- ---------------------------------------------------------------------------

local function onProgress(payload: any)
	if payload.state == "started" then
		active = true
		State.extraction = payload
		State.ExtractionChanged:Fire(payload)

		titleLabel.Text = "EXTRACTING"
		titleLabel.TextColor3 = Theme.Color.Safe
		valueLabel.Text = Format.money(payload.value or 0)
		warningLabel.Text = `{payload.pointName or "Exit"} \u{00B7} stay on the pad, one hit cancels it`
		warningLabel.TextColor3 = Theme.Color.TextFaint
		progress.set(0)
		show()

		local audio = (_G.BlackoutControllers or {}).AudioController
		if audio then
			audio:Play("extract_start")
		end
	elseif payload.state == "progress" then
		progress.set(payload.alpha or 0)
		timerLabel.Text = Format.clock(payload.remaining or 0)
	elseif payload.state == "complete" then
		titleLabel.Text = "SECURED"
		valueLabel.Text = Format.money(payload.value or 0)
		warningLabel.Text = payload.overflow and payload.overflow > 0
				and `{payload.items} items stashed \u{00B7} {payload.overflow} left in your bag (stash full)`
			or `{payload.items} items are now permanently yours`
		warningLabel.TextColor3 = Theme.Color.Safe
		progress.set(1)
		timerLabel.Text = ""

		local audio = (_G.BlackoutControllers or {}).AudioController
		if audio then
			audio:Play("extract_done")
		end
		task.delay(4, hide)
	elseif payload.state == "cancelled" then
		titleLabel.Text = "EXTRACTION FAILED"
		titleLabel.TextColor3 = Theme.Color.Danger
		warningLabel.Text = payload.reason or ""
		warningLabel.TextColor3 = Theme.Color.Danger
		timerLabel.Text = ""
		task.delay(2.5, hide)
	end
end

-- ---------------------------------------------------------------------------

function ExtractionController:IsExtracting(): boolean
	return active
end

function ExtractionController:Cancel()
	if active then
		Net.send(Remotes.ToServer.EXTRACT_CANCEL)
	end
end

function ExtractionController:Init()
	gui = Widget.screen("BlackoutExtraction", player:WaitForChild("PlayerGui"), 8)
	build(gui)
end

function ExtractionController:Start()
	Net.on(Remotes.ToClient.EXTRACTION_PROGRESS, onProgress)
end

return ExtractionController
