--!strict
--[[
	Widget — a thin instance-building layer.

	BLACKOUT builds its interface in code rather than shipping .rbxmx files, so
	every screen is reviewable in a diff. These helpers exist purely so that a
	screen reads as a tree of intent rather than forty lines of property
	assignment.
]]

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local Widget = {}

local function applyProps(instance: Instance, props: { [string]: any })
	local children = props.children
	local parent = props.parent
	for key, value in pairs(props) do
		if key ~= "children" and key ~= "parent" then
			(instance :: any)[key] = value
		end
	end
	if children then
		for _, child in ipairs(children) do
			child.Parent = instance
		end
	end
	if parent then
		instance.Parent = parent
	end
end

function Widget.new<T>(className: string, props: { [string]: any }): any
	local instance = Instance.new(className)
	applyProps(instance, props)
	return instance
end

-- ---------------------------------------------------------------------------
-- containers
-- ---------------------------------------------------------------------------

function Widget.screen(name: string, parent: Instance, displayOrder: number?): ScreenGui
	return Widget.new("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = displayOrder or 1,
		parent = parent,
	})
end

function Widget.frame(props: { [string]: any }): Frame
	local defaults = {
		BackgroundColor3 = Theme.Color.Surface,
		BorderSizePixel = 0,
	}
	for key, value in pairs(defaults) do
		if props[key] == nil then
			props[key] = value
		end
	end
	return Widget.new("Frame", props)
end

--- A transparent frame, for pure layout.
function Widget.group(props: { [string]: any }): Frame
	props.BackgroundTransparency = 1
	return Widget.new("Frame", props)
end

function Widget.scroll(props: { [string]: any }): ScrollingFrame
	local defaults = {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = Theme.Color.Divider,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}
	for key, value in pairs(defaults) do
		if props[key] == nil then
			props[key] = value
		end
	end
	return Widget.new("ScrollingFrame", props)
end

-- ---------------------------------------------------------------------------
-- text
-- ---------------------------------------------------------------------------

function Widget.text(props: { [string]: any }): TextLabel
	local defaults = {
		BackgroundTransparency = 1,
		Font = Theme.Font.Body,
		TextColor3 = Theme.Color.Text,
		TextSize = Theme.Text.Body,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		RichText = false,
	}
	for key, value in pairs(defaults) do
		if props[key] == nil then
			props[key] = value
		end
	end
	return Widget.new("TextLabel", props)
end

function Widget.button(props: { [string]: any }): TextButton
	local defaults = {
		BackgroundColor3 = Theme.Color.SurfaceRaised,
		BorderSizePixel = 0,
		Font = Theme.Font.Heading,
		TextColor3 = Theme.Color.Text,
		TextSize = Theme.Text.Body,
		AutoButtonColor = false,
	}
	for key, value in pairs(defaults) do
		if props[key] == nil then
			props[key] = value
		end
	end
	local button = Widget.new("TextButton", props)

	-- Hover feedback, applied uniformly so no screen has to remember it.
	local base = button.BackgroundColor3
	button.MouseEnter:Connect(function()
		TweenService:Create(button, TweenInfo.new(Theme.Duration.Fast), {
			BackgroundColor3 = Theme.Color.SurfaceHover,
		}):Play()
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(button, TweenInfo.new(Theme.Duration.Fast), {
			BackgroundColor3 = base,
		}):Play()
	end)

	return button
end

-- ---------------------------------------------------------------------------
-- decoration
-- ---------------------------------------------------------------------------

function Widget.corner(radius: UDim?, parent: Instance?): UICorner
	return Widget.new("UICorner", { CornerRadius = radius or Theme.Radius.Medium, parent = parent })
end

function Widget.stroke(color: Color3?, thickness: number?, parent: Instance?): UIStroke
	return Widget.new("UIStroke", {
		Color = color or Theme.Color.Divider,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		parent = parent,
	})
end

function Widget.padding(all: number, parent: Instance?): UIPadding
	return Widget.new("UIPadding", {
		PaddingTop = UDim.new(0, all),
		PaddingBottom = UDim.new(0, all),
		PaddingLeft = UDim.new(0, all),
		PaddingRight = UDim.new(0, all),
		parent = parent,
	})
end

function Widget.list(props: { [string]: any }): UIListLayout
	local defaults = {
		FillDirection = Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
	}
	for key, value in pairs(defaults) do
		if props[key] == nil then
			props[key] = value
		end
	end
	return Widget.new("UIListLayout", props)
end

function Widget.grid(cellSize: UDim2, padding: UDim2, parent: Instance?): UIGridLayout
	return Widget.new("UIGridLayout", {
		CellSize = cellSize,
		CellPadding = padding,
		SortOrder = Enum.SortOrder.LayoutOrder,
		parent = parent,
	})
end

-- ---------------------------------------------------------------------------
-- composite
-- ---------------------------------------------------------------------------

export type Bar = {
	root: Frame,
	fill: Frame,
	label: TextLabel,
	set: (alpha: number, text: string?) -> (),
}

--- A labelled progress bar: health, stamina, extraction, carry weight.
function Widget.bar(color: Color3, props: { [string]: any }): Bar
	local root = Widget.frame({
		BackgroundColor3 = Theme.Color.Void,
		BackgroundTransparency = 0.25,
		Size = props.Size or UDim2.new(1, 0, 0, 10),
		Position = props.Position,
		AnchorPoint = props.AnchorPoint,
		LayoutOrder = props.LayoutOrder,
		parent = props.parent,
	})
	Widget.corner(Theme.Radius.Small, root)

	local fill = Widget.frame({
		BackgroundColor3 = color,
		Size = UDim2.fromScale(1, 1),
		parent = root,
	})
	Widget.corner(Theme.Radius.Small, fill)

	local label = Widget.text({
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromOffset(6, 0),
		TextSize = Theme.Text.Tiny,
		TextColor3 = Theme.Color.Text,
		TextTransparency = 0.15,
		Text = "",
		parent = root,
	})

	local function set(alpha: number, text: string?)
		fill.Size = UDim2.fromScale(math.clamp(alpha, 0, 1), 1)
		label.Text = text or ""
	end

	return { root = root, fill = fill, label = label, set = set }
end

--- A section header with a hairline rule, used across every panel.
function Widget.sectionHeader(text: string, parent: Instance, order: number?): Frame
	local root = Widget.group({
		Size = UDim2.new(1, 0, 0, 22),
		LayoutOrder = order,
		parent = parent,
	})
	Widget.text({
		Text = text:upper(),
		Font = Theme.Font.Heading,
		TextSize = Theme.Text.Small,
		TextColor3 = Theme.Color.TextFaint,
		Size = UDim2.fromScale(1, 1),
		parent = root,
	})
	Widget.frame({
		BackgroundColor3 = Theme.Color.Divider,
		Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.new(0, 0, 1, -1),
		parent = root,
	})
	return root
end

function Widget.tween(instance: Instance, duration: number, goal: { [string]: any }, style: Enum.EasingStyle?): Tween
	local tween = TweenService:Create(
		instance,
		TweenInfo.new(duration, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		goal
	)
	tween:Play()
	return tween
end

return Widget
