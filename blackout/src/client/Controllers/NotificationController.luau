--!strict
--[[
	NotificationController — toasts, server-wide alerts, and the kill feed.

	Three tiers, deliberately different in weight:

	    toast   corner, stacked, short. "+$4,200", "Bag full", "Battery dead".
	    alert   full-width, centred, unmissable. The siren, the blackout, the
	            Black Box, somebody extracting half a million dollars.
	    feed    bottom-right ticker. Who killed whom, and what they dropped.

	Alerts are rationed on purpose: if everything is an alert, the moment the
	lights go out stops landing.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Format = require(Blackout.Lib.Format)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer

local NotificationController = {
	Name = "NotificationController",
	Priority = 15,
}

local MAX_TOASTS = 5
local MAX_FEED = 6

local gui: ScreenGui
local toastHolder: Frame
local feedHolder: Frame
local alertFrame: Frame
local alertTitle: TextLabel
local alertBody: TextLabel

local toasts: { Frame } = {}
local feedEntries: { Frame } = {}
local alertQueue: { any } = {}
local alertShowing = false

-- ---------------------------------------------------------------------------

local function pushToast(payload: any)
	local kind = payload.kind or "info"
	local color = Theme.kindColor(kind)

	local card = Widget.frame({
		Size = UDim2.new(1, 0, 0, payload.body ~= "" and payload.body ~= nil and 54 or 34),
		BackgroundColor3 = Theme.Color.Surface,
		BackgroundTransparency = 0.08,
		LayoutOrder = -os.clock() // 1,
		parent = toastHolder,
	})
	Widget.corner(Theme.Radius.Medium, card)

	Widget.frame({
		BackgroundColor3 = color,
		Size = UDim2.new(0, 3, 1, 0),
		parent = card,
	})

	Widget.text({
		Text = payload.title or "",
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Body,
		TextColor3 = color,
		Position = UDim2.fromOffset(12, 7),
		Size = UDim2.new(1, -20, 0, 17),
		TextTruncate = Enum.TextTruncate.AtEnd,
		parent = card,
	})

	if payload.body and payload.body ~= "" then
		Widget.text({
			Text = payload.body,
			TextSize = Theme.Text.Small,
			TextColor3 = Theme.Color.TextDim,
			TextWrapped = true,
			Position = UDim2.fromOffset(12, 24),
			Size = UDim2.new(1, -20, 0, 26),
			parent = card,
		})
	end

	-- Slide in from the left edge.
	card.Position = UDim2.fromOffset(-30, 0)
	TweenService:Create(card, TweenInfo.new(Theme.Duration.Normal, Enum.EasingStyle.Quint), {
		Position = UDim2.fromOffset(0, 0),
	}):Play()

	table.insert(toasts, card)
	while #toasts > MAX_TOASTS do
		local oldest = table.remove(toasts, 1)
		if oldest then
			oldest:Destroy()
		end
	end

	task.delay(payload.duration or 5, function()
		local index = table.find(toasts, card)
		if index then
			table.remove(toasts, index)
		end
		if card.Parent then
			local fade = TweenService:Create(card, TweenInfo.new(Theme.Duration.Normal), {
				BackgroundTransparency = 1,
			})
			fade:Play()
			fade.Completed:Wait()
			card:Destroy()
		end
	end)
end

-- ---------------------------------------------------------------------------

local function showAlert(payload: any)
	alertShowing = true
	local color = Theme.kindColor(payload.kind or "info")

	alertTitle.Text = payload.title or ""
	alertTitle.TextColor3 = color
	alertBody.Text = payload.body or ""

	alertFrame.Visible = true
	alertFrame.BackgroundTransparency = 1
	alertTitle.TextTransparency = 1
	alertBody.TextTransparency = 1

	TweenService:Create(alertFrame, TweenInfo.new(Theme.Duration.Slow), { BackgroundTransparency = 0.12 }):Play()
	TweenService:Create(alertTitle, TweenInfo.new(Theme.Duration.Slow), { TextTransparency = 0 }):Play()
	TweenService:Create(alertBody, TweenInfo.new(Theme.Duration.Slow), { TextTransparency = 0.15 }):Play()

	-- The siren and the blackout pulse, because they are the two moments the
	-- player must not miss.
	if payload.kind == "warning" or payload.kind == "blackout" then
		task.spawn(function()
			for _ = 1, 6 do
				if not alertFrame.Visible then
					break
				end
				TweenService:Create(alertTitle, TweenInfo.new(0.28), { TextTransparency = 0.55 }):Play()
				task.wait(0.28)
				TweenService:Create(alertTitle, TweenInfo.new(0.28), { TextTransparency = 0 }):Play()
				task.wait(0.28)
			end
		end)
	end

	task.delay(payload.duration or 8, function()
		local fade = TweenService:Create(alertFrame, TweenInfo.new(Theme.Duration.Slow), {
			BackgroundTransparency = 1,
		})
		TweenService:Create(alertTitle, TweenInfo.new(Theme.Duration.Slow), { TextTransparency = 1 }):Play()
		TweenService:Create(alertBody, TweenInfo.new(Theme.Duration.Slow), { TextTransparency = 1 }):Play()
		fade:Play()
		fade.Completed:Wait()
		alertFrame.Visible = false
		alertShowing = false

		local next = table.remove(alertQueue, 1)
		if next then
			showAlert(next)
		end
	end)
end

local function pushAlert(payload: any)
	if alertShowing then
		table.insert(alertQueue, payload)
		-- Never let the queue back up more than a couple deep; a stale alert
		-- is worse than a dropped one.
		while #alertQueue > 2 do
			table.remove(alertQueue, 1)
		end
		return
	end
	showAlert(payload)
end

-- ---------------------------------------------------------------------------

local function pushFeed(payload: any)
	local text: string
	if payload.killer then
		text = `{payload.killer}  \u{2192}  {payload.victim}`
	else
		text = `{payload.victim} died`
	end
	if payload.value and payload.value > 0 then
		text ..= `   ({Format.money(payload.value)} dropped)`
	end

	local entry = Widget.text({
		Text = text,
		TextSize = Theme.Text.Small,
		TextColor3 = payload.killer == player.DisplayName and Theme.Color.Safe or Theme.Color.TextDim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(1, 0, 0, 16),
		LayoutOrder = -os.clock() // 1,
		parent = feedHolder,
	})

	table.insert(feedEntries, entry)
	while #feedEntries > MAX_FEED do
		local oldest = table.remove(feedEntries, 1)
		if oldest then
			oldest:Destroy()
		end
	end

	task.delay(14, function()
		local index = table.find(feedEntries, entry)
		if index then
			table.remove(feedEntries, index)
		end
		if entry.Parent then
			entry:Destroy()
		end
	end)
end

-- ---------------------------------------------------------------------------

function NotificationController:Toast(title: string, body: string?, kind: string?)
	pushToast({ title = title, body = body, kind = kind or "info" })
end

function NotificationController:Init()
	gui = Widget.screen("BlackoutNotifications", player:WaitForChild("PlayerGui"), 20)

	toastHolder = Widget.group({
		Name = "Toasts",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, Theme.Layout.HudMargin, 0.5, 0),
		Size = UDim2.fromOffset(300, 340),
		parent = gui,
	})
	Widget.list({
		Padding = UDim.new(0, 6),
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		parent = toastHolder,
	})

	feedHolder = Widget.group({
		Name = "KillFeed",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -Theme.Layout.HudMargin, 0, 74),
		Size = UDim2.fromOffset(320, 120),
		parent = gui,
	})
	Widget.list({
		Padding = UDim.new(0, 3),
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		parent = feedHolder,
	})

	alertFrame = Widget.frame({
		Name = "Alert",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 96),
		Size = UDim2.fromOffset(660, 96),
		BackgroundColor3 = Theme.Color.Void,
		BackgroundTransparency = 0.12,
		Visible = false,
		parent = gui,
	})
	Widget.corner(Theme.Radius.Medium, alertFrame)
	Widget.padding(14, alertFrame)

	alertTitle = Widget.text({
		Text = "",
		Font = Theme.Font.Display,
		TextSize = Theme.Text.Display,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 40),
		parent = alertFrame,
	})

	alertBody = Widget.text({
		Text = "",
		TextSize = Theme.Text.Body,
		TextColor3 = Theme.Color.TextDim,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.new(1, 0, 0, 30),
		parent = alertFrame,
	})
end

function NotificationController:Start()
	Net.on(Remotes.ToClient.NOTIFY, pushToast)
	Net.on(Remotes.ToClient.ALERT, pushAlert)
	Net.on(Remotes.ToClient.KILL_FEED, pushFeed)
end

return NotificationController
