--!strict
--[[
	HudController — the permanent overlay.

	Everything on screen at all times answers one of four questions a BLACKOUT
	player is always asking:

	    How long until the lights go out?   (phase banner, top centre)
	    Where am I and is it safe?          (district strip, top left)
	    Can I still run / see / fight?      (vitals, bottom left)
	    How much am I carrying, and is it   (bag readout, bottom right)
	    worth going home for?

	The presence meter is given the same visual weight as health, because at
	night it is the more dangerous of the two.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)

local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer

local HudController = {
	Name = "HudController",
	Priority = 10,
}

local gui: ScreenGui
local phaseLabel: TextLabel
local phaseTimer: TextLabel
local phaseSub: TextLabel
local phaseStrip: Frame
local districtLabel: TextLabel
local zoneLabel: TextLabel
local healthBar: Widget.Bar
local staminaBar: Widget.Bar
local presenceBar: Widget.Bar
local batteryBar: Widget.Bar
local weightBar: Widget.Bar
local valueLabel: TextLabel
local cashLabel: TextLabel
local levelLabel: TextLabel
local trackerFrame: Frame
local trackerLabel: TextLabel

-- ---------------------------------------------------------------------------

local function buildPhaseBanner(parent: Instance)
	local root = Widget.frame({
		Name = "PhaseBanner",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, Theme.Layout.HudMargin),
		Size = UDim2.fromOffset(300, 62),
		BackgroundColor3 = Theme.Color.Surface,
		BackgroundTransparency = 0.15,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Medium, root)
	Widget.stroke(Theme.Color.Divider, 1, root)

	phaseStrip = Widget.frame({
		BackgroundColor3 = Theme.Color.Amber,
		Size = UDim2.new(1, 0, 0, 3),
		parent = root,
	})

	phaseLabel = Widget.text({
		Text = "DAY 1",
		Font = Theme.Font.Display,
		TextSize = Theme.Text.Title,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 8),
		Size = UDim2.new(1, 0, 0, 24),
		parent = root,
	})

	phaseTimer = Widget.text({
		Text = "15:00",
		Font = Theme.Font.Mono,
		TextSize = Theme.Text.Heading,
		TextColor3 = Theme.Color.Amber,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 20),
		parent = root,
	})

	phaseSub = Widget.text({
		Text = "The grid is up",
		TextSize = Theme.Text.Tiny,
		TextColor3 = Theme.Color.TextFaint,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 0, 14),
		parent = root,
	})
end

local function buildDistrictStrip(parent: Instance)
	local root = Widget.frame({
		Name = "DistrictStrip",
		Position = UDim2.fromOffset(Theme.Layout.HudMargin, Theme.Layout.HudMargin),
		Size = UDim2.fromOffset(230, 52),
		BackgroundColor3 = Theme.Color.Surface,
		BackgroundTransparency = 0.2,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Medium, root)
	Widget.padding(9, root)

	districtLabel = Widget.text({
		Text = "\u{2014}",
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Heading,
		Size = UDim2.new(1, 0, 0, 18),
		parent = root,
	})

	zoneLabel = Widget.text({
		Text = "Locating\u{2026}",
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextDim,
		Position = UDim2.fromOffset(0, 19),
		Size = UDim2.new(1, 0, 0, 15),
		parent = root,
	})
end

local function buildVitals(parent: Instance)
	local root = Widget.frame({
		Name = "Vitals",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, Theme.Layout.HudMargin, 1, -Theme.Layout.HudMargin),
		Size = UDim2.fromOffset(258, 128),
		BackgroundColor3 = Theme.Color.Surface,
		BackgroundTransparency = 0.2,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Medium, root)
	Widget.padding(10, root)
	Widget.list({ Padding = UDim.new(0, 7), parent = root })

	levelLabel = Widget.text({
		Text = "LEVEL 1",
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextFaint,
		Size = UDim2.new(1, 0, 0, 14),
		LayoutOrder = 1,
		parent = root,
	})

	healthBar = Widget.bar(Theme.Color.Health, { parent = root, LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 14) })
	staminaBar = Widget.bar(Theme.Color.Stamina, { parent = root, LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 10) })
	presenceBar = Widget.bar(Theme.Color.Presence, { parent = root, LayoutOrder = 4, Size = UDim2.new(1, 0, 0, 10) })
	batteryBar = Widget.bar(Theme.Color.Battery, { parent = root, LayoutOrder = 5, Size = UDim2.new(1, 0, 0, 10) })
end

local function buildBagReadout(parent: Instance)
	local root = Widget.frame({
		Name = "BagReadout",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -Theme.Layout.HudMargin, 1, -Theme.Layout.HudMargin),
		Size = UDim2.fromOffset(226, 96),
		BackgroundColor3 = Theme.Color.Surface,
		BackgroundTransparency = 0.2,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Medium, root)
	Widget.padding(10, root)
	Widget.list({ Padding = UDim.new(0, 6), parent = root })

	Widget.text({
		Text = "CARRYING",
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextFaint,
		Size = UDim2.new(1, 0, 0, 14),
		LayoutOrder = 1,
		parent = root,
	})

	valueLabel = Widget.text({
		Text = "$0",
		Font = Theme.Font.Display,
		TextSize = Theme.Text.Title,
		TextColor3 = Theme.Color.Amber,
		Size = UDim2.new(1, 0, 0, 24),
		LayoutOrder = 2,
		parent = root,
	})

	weightBar = Widget.bar(Theme.Color.Weight, { parent = root, LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 12) })

	cashLabel = Widget.text({
		Text = "Bank $0",
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextDim,
		Size = UDim2.new(1, 0, 0, 14),
		LayoutOrder = 4,
		parent = root,
	})
end

--- The right-hand tracker: currently whatever the server wants everyone
--- looking at (the Black Box, a contested territory, an extraction alert).
local function buildTracker(parent: Instance)
	trackerFrame = Widget.frame({
		Name = "Tracker",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -Theme.Layout.HudMargin, 0, Theme.Layout.HudMargin),
		Size = UDim2.fromOffset(258, 44),
		BackgroundColor3 = Theme.Color.Surface,
		BackgroundTransparency = 0.15,
		Visible = false,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Medium, trackerFrame)
	Widget.stroke(Theme.Color.Danger, 1, trackerFrame)
	Widget.padding(9, trackerFrame)

	trackerLabel = Widget.text({
		Text = "",
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.Danger,
		TextWrapped = true,
		Size = UDim2.fromScale(1, 1),
		parent = trackerFrame,
	})
end

local function buildHints(parent: Instance)
	local root = Widget.group({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -6),
		Size = UDim2.fromOffset(700, 18),
		parent = parent,
	})
	Widget.text({
		Text = "TAB inventory   \u{00B7}   M map   \u{00B7}   J jobs   \u{00B7}   C crew   \u{00B7}   F light   "
			.. "\u{00B7}   SHIFT sprint   \u{00B7}   E interact",
		TextSize = Theme.Text.Tiny,
		TextColor3 = Theme.Color.TextFaint,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		parent = root,
	})
end

-- ---------------------------------------------------------------------------

local PHASE_SUBTITLE: { [string]: string } = {
	day = "The grid is up",
	dusk = "Power failure imminent",
	night = "The city is dark",
	dawn = "Power restored",
	blackout = "TOTAL BLACKOUT \u{2014} no safe zone, no respawn",
}

local function refreshPhase()
	local phase = State.phase
	local color = Theme.phaseColor(phase.phase)

	phaseLabel.Text = phase.phase == "blackout" and "BLACKOUT" or `DAY {phase.day}`
	phaseLabel.TextColor3 = phase.phase == "blackout" and Theme.Color.Danger or Theme.Color.Text
	phaseSub.Text = PHASE_SUBTITLE[phase.phase] or ""
	phaseSub.TextColor3 = phase.phase == "dusk" and Theme.Color.Warn or Theme.Color.TextFaint
	phaseTimer.TextColor3 = color
	phaseStrip.BackgroundColor3 = color
end

local function refreshDistrict()
	local districtId = State.bag.district
	local district = districtId and Config.Districts.ById[districtId]

	districtLabel.Text = district and district.name or "Open ground"

	if State.bag.safe then
		zoneLabel.Text = "SAFE ZONE \u{00B7} no PvP"
		zoneLabel.TextColor3 = Theme.Color.Safe
	elseif districtId then
		local powered = State.power[districtId]
		local danger = string.rep("\u{25AE}", district and district.danger or 1)
		zoneLabel.Text = `{danger}  {powered == false and "NO POWER" or "powered"}`
		zoneLabel.TextColor3 = powered == false and Theme.Color.Danger or Theme.Color.TextDim
	else
		zoneLabel.Text = "Between districts"
		zoneLabel.TextColor3 = Theme.Color.TextDim
	end
end

local function refreshBag()
	local bag = State.bag
	local weight = State.bagWeight()
	local capacity = math.max(bag.carry or 30, 1)

	valueLabel.Text = Format.money(State.bagValue())
	weightBar.set(weight / capacity, `{string.format("%.1f", weight)} / {math.floor(capacity)} kg`)
	weightBar.fill.BackgroundColor3 = weight > capacity * 0.85 and Theme.Color.Warn or Theme.Color.Weight

	local bank = State.profile and State.profile.bank or 0
	cashLabel.Text = `Bank {Format.money(bank)}  \u{00B7}  On hand {Format.money(bag.cash or 0)}`

	batteryBar.set((bag.battery or 0) / 300, `Battery {Format.clock(bag.battery or 0)}`)
	presenceBar.set((bag.presence or 0) / Config.Game.Presence.Max, `Presence {math.floor(bag.presence or 0)}`)
	staminaBar.set((bag.stamina or 0) / Config.Game.Movement.StaminaMax, "Stamina")
end

local function refreshProfile()
	if not State.profile then
		return
	end
	local level, into, needed = Config.Progression.resolve(State.profile.xp or 0)
	levelLabel.Text = `LEVEL {level}   {Format.comma(into)} / {Format.comma(needed)} XP`
end

-- ---------------------------------------------------------------------------

function HudController:SetTracker(text: string?, color: Color3?)
	if not text then
		trackerFrame.Visible = false
		return
	end
	trackerFrame.Visible = true
	trackerLabel.Text = text
	trackerLabel.TextColor3 = color or Theme.Color.Danger
end

function HudController:SetVisible(visible: boolean)
	gui.Enabled = visible
end

function HudController:Init()
	gui = Widget.screen("BlackoutHud", player:WaitForChild("PlayerGui"), 5)

	buildPhaseBanner(gui)
	buildDistrictStrip(gui)
	buildVitals(gui)
	buildBagReadout(gui)
	buildTracker(gui)
	buildHints(gui)
end

function HudController:Start()
	State.PhaseChanged:Connect(refreshPhase)
	State.BagChanged:Connect(function()
		refreshBag()
		refreshDistrict()
	end)
	State.ProfileChanged:Connect(refreshProfile)
	State.PowerChanged:Connect(refreshDistrict)

	State.BlackBoxChanged:Connect(function(payload)
		if not payload then
			return
		end
		if payload.state == "spawned" then
			HudController:SetTracker("THE BLACK BOX IS IN THE CITY", Theme.Color.Danger)
		elseif payload.state == "tracking" then
			HudController:SetTracker(
				`BLACK BOX \u{00B7} {payload.holder} \u{00B7} {payload.districtName or "unknown"}`,
				Theme.Color.Danger
			)
		elseif payload.state == "ended" then
			HudController:SetTracker(nil)
		end
	end)

	refreshPhase()
	refreshDistrict()
	refreshBag()
end

function HudController:Step()
	phaseTimer.Text = Format.clock(State.phaseRemaining())

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.MaxHealth > 0 then
		healthBar.set(
			humanoid.Health / humanoid.MaxHealth,
			`{math.ceil(humanoid.Health)} / {math.floor(humanoid.MaxHealth)}`
		)
	end
end

return HudController
