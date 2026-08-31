--!strict
--[[
	InventoryController — the bag, and whatever is next to it.

	One two-column screen serves every transfer in the game:

	    left    your bag: what you are carrying and can lose
	    right   context: a container you opened, a car boot, your stash, or
	            a vendor's counter

	Keeping it to one screen means "take", "stash" and "sell" are the same
	gesture in the same place, and the weight bar is always visible while you
	make the decision, because weight is the decision.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Blackout = ReplicatedStorage:WaitForChild("Blackout")
local Config = require(Blackout.Config)
local Format = require(Blackout.Lib.Format)
local Net = require(Blackout.Lib.Net)
local Remotes = require(Blackout.Lib.Remotes)

local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Widget = require(script.Parent.Parent.UI.Widget)

local player = Players.LocalPlayer
local Items = Config.Items

local InventoryController = {
	Name = "InventoryController",
	Priority = 50,
}

type Mode = "none" | "container" | "stash"

local gui: ScreenGui
local root: Frame
local bagList: ScrollingFrame
local bagHeader: TextLabel
local bagWeight: Widget.Bar
local sideList: ScrollingFrame
local sideHeader: TextLabel
local sideAction: TextButton
local sidePanel: Frame

local open = false
local mode: Mode = "none"
local containerId: string? = nil

-- ---------------------------------------------------------------------------
-- rows
-- ---------------------------------------------------------------------------

type RowSpec = {
	id: string,
	name: string,
	rarity: string,
	count: number,
	weight: number,
	value: number,
	index: number,
	equipped: boolean?,
}

local function makeRow(spec: RowSpec, parent: Instance, actions: { { label: string, run: () -> () } })
	local row = Widget.frame({
		Size = UDim2.new(1, -4, 0, 44),
		BackgroundColor3 = Theme.Color.SurfaceRaised,
		LayoutOrder = spec.index,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Small, row)

	Widget.frame({
		BackgroundColor3 = Theme.rarityColor(spec.rarity),
		Size = UDim2.new(0, 3, 1, 0),
		parent = row,
	})

	Widget.text({
		Text = spec.count > 1 and `{spec.name}  \u{00D7}{spec.count}` or spec.name,
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Body,
		TextColor3 = spec.equipped and Theme.Color.Amber or Theme.Color.Text,
		Position = UDim2.fromOffset(12, 5),
		Size = UDim2.new(1, -150, 0, 16),
		TextTruncate = Enum.TextTruncate.AtEnd,
		parent = row,
	})

	Widget.text({
		Text = `{Format.weight(spec.weight)}  \u{00B7}  {Format.money(spec.value)}`
			.. (spec.equipped and "  \u{00B7}  EQUIPPED" or ""),
		TextSize = Theme.Text.Tiny,
		TextColor3 = Theme.Color.TextFaint,
		Position = UDim2.fromOffset(12, 23),
		Size = UDim2.new(1, -150, 0, 14),
		parent = row,
	})

	-- Action buttons, right aligned.
	local holder = Widget.group({
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		Size = UDim2.fromOffset(130, 26),
		parent = row,
	})
	Widget.list({
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 4),
		parent = holder,
	})

	for order, action in ipairs(actions) do
		local button = Widget.button({
			Text = action.label,
			TextSize = Theme.Text.Tiny,
			Size = UDim2.fromOffset(40, 24),
			LayoutOrder = order,
			parent = holder,
		})
		Widget.corner(Theme.Radius.Small, button)
		button.Activated:Connect(action.run)
	end
end

-- ---------------------------------------------------------------------------
-- rendering
-- ---------------------------------------------------------------------------

local function isEquipped(stack: any): boolean
	for _, equipped in pairs(State.bag.equipped or {}) do
		if equipped == stack or (equipped and stack.uid and equipped.uid == stack.uid) then
			return true
		end
	end
	return false
end

local function renderBag()
	for _, child in ipairs(bagList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local weight = State.bagWeight()
	local capacity = math.max(State.bag.carry or 30, 1)
	bagHeader.Text = `YOUR BAG  \u{00B7}  {#State.bag.slots}/{Config.Game.Inventory.BagSlots} slots  `
		.. `\u{00B7}  {Format.money(State.bagValue())} at risk`
	bagWeight.set(weight / capacity, `{string.format("%.1f", weight)} / {math.floor(capacity)} kg`)
	bagWeight.fill.BackgroundColor3 = weight > capacity * 0.85 and Theme.Color.Warn or Theme.Color.Weight

	for index, stack in ipairs(State.bag.slots) do
		local item = Items.get(stack.id)
		if not item then
			continue
		end

		local actions = {}
		if item.use then
			table.insert(actions, {
				label = "Use",
				run = function()
					Net.send(Remotes.ToServer.BAG_USE, index)
				end,
			})
		end
		if Config.Weapons.get(stack.id) or item.category == "armor" or item.category == "light" then
			table.insert(actions, {
				label = "Equip",
				run = function()
					Net.send(Remotes.ToServer.BAG_EQUIP, index)
				end,
			})
		end
		if mode == "stash" then
			table.insert(actions, {
				label = "Stash",
				run = function()
					Net.send(Remotes.ToServer.STASH_DEPOSIT, index)
				end,
			})
		else
			table.insert(actions, {
				label = "Drop",
				run = function()
					Net.send(Remotes.ToServer.BAG_DROP, index)
				end,
			})
		end

		makeRow({
			id = stack.id,
			name = item.name,
			rarity = item.rarity,
			count = stack.count,
			weight = item.weight * stack.count,
			value = item.value * stack.count,
			index = index,
			equipped = isEquipped(stack),
		}, bagList, actions)
	end
end

local function renderContainer()
	for _, child in ipairs(sideList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local container = State.openContainer
	if not container then
		sideHeader.Text = "NOTHING OPEN"
		sideAction.Visible = false
		return
	end

	local total = 0
	for _, entry in ipairs(container.items) do
		total += entry.value
	end

	sideHeader.Text = `{container.label:upper()}  \u{00B7}  {#container.items} items  \u{00B7}  {Format.money(total)}`
	sideAction.Visible = #container.items > 0
	sideAction.Text = "TAKE ALL"

	for _, entry in ipairs(container.items) do
		makeRow({
			id = entry.id,
			name = entry.name,
			rarity = entry.rarity,
			count = entry.count,
			weight = entry.weight,
			value = entry.value,
			index = entry.index,
		}, sideList, {
			{
				label = "Take",
				run = function()
					Net.send(Remotes.ToServer.LOOT_TAKE, container.containerId, entry.index)
				end,
			},
		})
	end
end

local function renderStash()
	for _, child in ipairs(sideList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local profile = State.profile
	if not profile then
		return
	end

	local stash = profile.hideout and profile.hideout.stash or {}
	local capacity = State.hideout.stashSlots or Config.Game.Inventory.StashSlotsBase
	local total = 0
	for _, stack in ipairs(stash) do
		total += Items.stackValue(stack.id, stack.count)
	end

	sideHeader.Text = `STASH  \u{00B7}  {#stash}/{capacity} slots  \u{00B7}  {Format.money(total)} secured`
	sideAction.Visible = false

	for index, stack in ipairs(stash) do
		local item = Items.get(stack.id)
		if not item then
			continue
		end
		makeRow({
			id = stack.id,
			name = item.name,
			rarity = item.rarity,
			count = stack.count,
			weight = item.weight * stack.count,
			value = item.value * stack.count,
			index = index,
		}, sideList, {
			{
				label = "Take",
				run = function()
					Net.send(Remotes.ToServer.STASH_WITHDRAW, index)
				end,
			},
		})
	end
end

local function renderSide()
	if mode == "container" then
		renderContainer()
	elseif mode == "stash" then
		renderStash()
	else
		for _, child in ipairs(sideList:GetChildren()) do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		sideHeader.Text = "NOTHING OPEN"
		sideAction.Visible = false
	end
end

-- ---------------------------------------------------------------------------

local function setOpen(value: boolean)
	if open == value then
		return
	end
	open = value
	root.Visible = value

	if value then
		renderBag()
		renderSide()
		root.Position = UDim2.fromScale(0.5, 0.54)
		TweenService:Create(root, TweenInfo.new(Theme.Duration.Normal, Enum.EasingStyle.Quint), {
			Position = UDim2.fromScale(0.5, 0.5),
		}):Play()
	else
		if mode == "container" then
			Net.send(Remotes.ToServer.INTERACT_CANCEL)
		end
		mode = "none"
		containerId = nil
		State.openContainer = nil
	end
end

function InventoryController:Toggle()
	setOpen(not open)
end

function InventoryController:IsOpen(): boolean
	return open
end

-- ---------------------------------------------------------------------------

local function build(parent: Instance)
	root = Widget.frame({
		Name = "Inventory",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(940, 560),
		BackgroundColor3 = Theme.Color.Void,
		BackgroundTransparency = 0.06,
		Visible = false,
		parent = parent,
	})
	Widget.corner(Theme.Radius.Large, root)
	Widget.stroke(Theme.Color.Divider, 1, root)
	Widget.padding(16, root)

	local close = Widget.button({
		Text = "\u{2715}",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = Theme.Color.Surface,
		parent = root,
	})
	Widget.corner(Theme.Radius.Small, close)
	close.Activated:Connect(function()
		setOpen(false)
	end)

	-- left column
	local left = Widget.group({
		Size = UDim2.new(0.5, -10, 1, 0),
		parent = root,
	})
	bagHeader = Widget.text({
		Text = "YOUR BAG",
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextFaint,
		Size = UDim2.new(1, 0, 0, 18),
		parent = left,
	})
	bagWeight = Widget.bar(Theme.Color.Weight, {
		parent = left,
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 10),
	})
	bagList = Widget.scroll({
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.new(1, 0, 1, -42),
		parent = left,
	})
	Widget.list({ Padding = UDim.new(0, 5), parent = bagList })

	-- right column
	sidePanel = Widget.group({
		Position = UDim2.new(0.5, 10, 0, 0),
		Size = UDim2.new(0.5, -10, 1, 0),
		parent = root,
	})
	sideHeader = Widget.text({
		Text = "NOTHING OPEN",
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextFaint,
		Size = UDim2.new(1, -90, 0, 18),
		parent = sidePanel,
	})
	sideAction = Widget.button({
		Text = "TAKE ALL",
		TextSize = Theme.Text.Tiny,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(84, 22),
		BackgroundColor3 = Theme.Color.SurfaceRaised,
		Visible = false,
		parent = sidePanel,
	})
	Widget.corner(Theme.Radius.Small, sideAction)
	sideAction.Activated:Connect(function()
		if containerId then
			Net.send(Remotes.ToServer.LOOT_TAKE_ALL, containerId)
		end
	end)

	sideList = Widget.scroll({
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.new(1, 0, 1, -42),
		parent = sidePanel,
	})
	Widget.list({ Padding = UDim.new(0, 5), parent = sideList })
end

-- ---------------------------------------------------------------------------

function InventoryController:Init()
	gui = Widget.screen("BlackoutInventory", player:WaitForChild("PlayerGui"), 12)
	build(gui)

	ContextActionService:BindAction("BlackoutInventory", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			InventoryController:Toggle()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.Tab, Enum.KeyCode.ButtonSelect)

	ContextActionService:BindAction("BlackoutCloseUI", function(_, inputState)
		if inputState == Enum.UserInputState.Begin and open then
			setOpen(false)
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.Escape)
end

function InventoryController:Start()
	State.BagChanged:Connect(function()
		if open then
			renderBag()
		end
	end)

	State.ProfileChanged:Connect(function()
		if open and mode == "stash" then
			renderSide()
		end
	end)

	Net.on(Remotes.ToClient.LOOT_WINDOW, function(payload)
		State.openContainer = payload
		containerId = payload.containerId
		mode = "container"
		setOpen(true)
		renderSide()

		local audio = (_G.BlackoutControllers or {}).AudioController
		if audio then
			audio:Play("loot")
		end
	end)

	Net.on(Remotes.ToClient.LOOT_WINDOW_CLOSE, function()
		if mode == "container" then
			mode = "none"
			containerId = nil
			State.openContainer = nil
			renderSide()
		end
	end)

	State.HideoutChanged:Connect(function(payload)
		if payload and payload.openStash then
			mode = "stash"
			setOpen(true)
			renderSide()
		elseif payload and payload.inside == false and mode == "stash" then
			mode = "none"
			setOpen(false)
		end
	end)
end

return InventoryController
