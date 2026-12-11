--!strict
-- Components: code templates for the Candy Pop look. Every size is Scale; the
-- only Offsets are stroke widths and grid cells computed from AbsoluteSize.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local Colors = Theme.Colors

local Components = {}

-- Small decorators ------------------------------------------------------------

function Components.corner(parent: GuiObject, radius: UDim?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius or Theme.Corner
	corner.Parent = parent
	return corner
end

-- Border stroke (for frames/buttons). Text outlines use Components.textOutline.
function Components.stroke(parent: GuiObject, thickness: number?, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = thickness or Theme.Stroke
	stroke.Color = color or Colors.Outline
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = parent
	return stroke
end

function Components.textOutline(label: TextLabel, thickness: number?)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.Thickness = thickness or 2
	stroke.Color = Colors.Outline
	stroke.Parent = label
end

function Components.aspect(parent: GuiObject, ratio: number): UIAspectRatioConstraint
	local constraint = Instance.new("UIAspectRatioConstraint")
	constraint.AspectRatio = ratio
	constraint.Parent = parent
	return constraint
end

function Components.list(
	parent: GuiObject,
	direction: Enum.FillDirection,
	gap: number,
	align: Enum.HorizontalAlignment?
): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = direction
	layout.Padding = UDim.new(gap, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = align or Enum.HorizontalAlignment.Left
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Parent = parent
	return layout
end

-- Scale pop for rewards and presses (needs no layout changes thanks to UIScale).
function Components.pop(target: GuiObject, amount: number?)
	local scale: UIScale
	local existing = target:FindFirstChildOfClass("UIScale")
	if existing then
		scale = existing
	else
		scale = Instance.new("UIScale")
		scale.Parent = target
	end
	scale.Scale = amount or 1.12
	TweenService:Create(scale, Theme.Tween.Pop, { Scale = 1 }):Play()
end

-- fullScreen = true for overlays that must cover notches and the top bar.
function Components.screenGui(name: string, displayOrder: number, fullScreen: boolean?): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = displayOrder
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.IgnoreGuiInset = fullScreen == true
	gui.ScreenInsets = if fullScreen
		then Enum.ScreenInsets.None
		else Enum.ScreenInsets.CoreUISafeInsets
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return gui
end

-- Text ------------------------------------------------------------------------

export type LabelProps = {
	text: string,
	size: UDim2,
	position: UDim2?,
	anchor: Vector2?,
	color: Color3?,
	alignX: Enum.TextXAlignment?,
	maxText: number?,
	outlined: boolean?,
	layoutOrder: number?,
	name: string?,
}

function Components.label(parent: Instance, props: LabelProps): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = props.name or "Label"
	label.BackgroundTransparency = 1
	label.Size = props.size
	label.Position = props.position or UDim2.new()
	label.AnchorPoint = props.anchor or Vector2.zero
	label.Font = Theme.Font
	label.Text = props.text
	label.TextColor3 = props.color or Colors.Outline
	label.TextScaled = true
	label.TextWrapped = true
	label.TextXAlignment = props.alignX or Enum.TextXAlignment.Center
	label.LayoutOrder = props.layoutOrder or 0
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = props.maxText or Theme.MaxText
	limit.MinTextSize = Theme.MinText
	limit.Parent = label
	if props.outlined then
		Components.textOutline(label)
	end
	label.Parent = parent
	return label
end

-- Chunky blocks: a transparent root holding a solid shadow and a face that
-- sits above it. Buttons push the face down onto the shadow when pressed.

export type BlockProps = {
	name: string?,
	size: UDim2,
	position: UDim2?,
	anchor: Vector2?,
	color: Color3?,
	layoutOrder: number?,
	corner: UDim?,
}

local function makeRoot(parent: Instance, props: BlockProps): Frame
	local root = Instance.new("Frame")
	root.Name = props.name or "Block"
	root.BackgroundTransparency = 1
	root.Size = props.size
	root.Position = props.position or UDim2.new()
	root.AnchorPoint = props.anchor or Vector2.zero
	root.LayoutOrder = props.layoutOrder or 0
	root.Parent = parent

	local shadow = Instance.new("Frame")
	shadow.Name = "Shadow"
	shadow.BorderSizePixel = 0
	shadow.BackgroundColor3 = Colors.Shadow
	shadow.Size = UDim2.fromScale(1, 1 - Theme.ShadowDrop)
	shadow.Position = UDim2.fromScale(0, Theme.ShadowDrop)
	Components.corner(shadow, props.corner)
	shadow.Parent = root
	return root
end

local function styleFace(face: GuiObject, props: BlockProps)
	face.Name = "Face"
	face.BorderSizePixel = 0
	face.BackgroundColor3 = props.color or Colors.Panel
	face.Size = UDim2.fromScale(1, 1 - Theme.ShadowDrop)
	face.ZIndex = 2
	Components.corner(face, props.corner)
	Components.stroke(face)
end

export type Block = { root: Frame, face: Frame }

function Components.block(parent: Instance, props: BlockProps): Block
	local root = makeRoot(parent, props)
	local face = Instance.new("Frame")
	styleFace(face, props)
	face.Parent = root
	return { root = root, face = face }
end

export type ClickBlock = { root: Frame, face: TextButton }

-- A chunky block whose face is clickable (cards, slots). No label inside.
function Components.clickBlock(parent: Instance, props: BlockProps): ClickBlock
	local root = makeRoot(parent, props)
	local face = Instance.new("TextButton")
	styleFace(face, props)
	face.Text = ""
	face.AutoButtonColor = false
	face.Parent = root
	return { root = root, face = face }
end

export type ButtonProps = BlockProps & {
	text: string,
	textColor: Color3?,
	maxText: number?,
}

export type Button = {
	root: Frame,
	face: TextButton,
	label: TextLabel,
	onClick: (callback: () -> ()) -> (),
	setEnabled: (enabled: boolean) -> (),
	setText: (text: string) -> (),
	setColor: (color: Color3) -> (),
}

function Components.button(parent: Instance, props: ButtonProps): Button
	local root = makeRoot(parent, props)
	local face = Instance.new("TextButton")
	styleFace(face, props)
	face.Text = ""
	face.AutoButtonColor = false
	face.Parent = root

	local label = Components.label(face, {
		text = props.text,
		size = UDim2.fromScale(0.86, 0.7),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = props.textColor or Colors.ButtonText,
		maxText = props.maxText,
	})
	label.ZIndex = 3

	local enabled = true
	local color = props.color or Colors.Button
	local upPosition = UDim2.fromScale(0, 0)
	local downPosition = UDim2.fromScale(0, Theme.ShadowDrop)

	local function press(down: boolean)
		TweenService
			:Create(
				face,
				Theme.Tween.Press,
				{ Position = if down then downPosition else upPosition }
			)
			:Play()
	end
	face.MouseButton1Down:Connect(function()
		if enabled then
			press(true)
		end
	end)
	face.MouseButton1Up:Connect(function()
		press(false)
	end)
	face.MouseLeave:Connect(function()
		press(false)
	end)

	local button: Button
	button = {
		root = root,
		face = face,
		label = label,
		onClick = function(callback: () -> ())
			face.Activated:Connect(function()
				if enabled then
					Components.pop(root, 1.08)
					callback()
				end
			end)
		end,
		setEnabled = function(value: boolean)
			enabled = value
			face.BackgroundColor3 = if value then color else Colors.Disabled
			label.TextTransparency = if value then 0 else 0.35
		end,
		setText = function(text: string)
			label.Text = text
		end,
		setColor = function(newColor: Color3)
			color = newColor
			if enabled then
				face.BackgroundColor3 = newColor
			end
		end,
	}
	return button
end

-- Panels ----------------------------------------------------------------------

export type Panel = {
	root: CanvasGroup,
	body: Frame,
	title: TextLabel,
	show: () -> (),
	hide: () -> (),
	isOpen: () -> boolean,
	onClose: (callback: () -> ()) -> (),
}

local PANEL_OPEN = UDim2.fromScale(0.5, 0.52)
local PANEL_CLOSED = UDim2.fromScale(0.5, 0.58)

-- A centered panel. The CanvasGroup root fades everything with one property.
function Components.panel(gui: ScreenGui, title: string, aspect: number?): Panel
	local root = Instance.new("CanvasGroup")
	root.Name = title .. "Panel"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = PANEL_CLOSED
	root.Size = UDim2.fromScale(0.66, 0.82)
	root.BackgroundTransparency = 1
	root.GroupTransparency = 1
	root.Visible = false
	Components.aspect(root, aspect or 1.45)
	root.Parent = gui

	-- inset so the outline and shadow stay inside the CanvasGroup bounds
	local frame = Components.block(root, {
		name = "Frame",
		size = UDim2.fromScale(0.98, 0.98),
		position = UDim2.fromScale(0.01, 0.01),
		corner = UDim.new(0.06, 0),
	})
	local face = frame.face
	local faceStroke = face:FindFirstChildOfClass("UIStroke")
	if faceStroke then
		faceStroke.Thickness = Theme.Stroke + 1
	end

	local header = Components.block(face, {
		name = "Header",
		size = UDim2.fromScale(0.6, 0.15),
		position = UDim2.fromScale(0.5, 0.025),
		anchor = Vector2.new(0.5, 0),
		color = Colors.Header,
		corner = UDim.new(0.5, 0),
	})
	local titleLabel = Components.label(header.face, {
		text = title,
		size = UDim2.fromScale(0.85, 0.72),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Colors.White,
		outlined = true,
	})

	local close = Components.button(face, {
		name = "Close",
		text = "X",
		size = UDim2.fromScale(0.1, 0.13),
		position = UDim2.fromScale(0.975, 0.03),
		anchor = Vector2.new(1, 0),
		color = Colors.Danger,
		textColor = Colors.White,
	})
	Components.aspect(close.root, 1)

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromScale(0.03, 0.2)
	body.Size = UDim2.fromScale(0.94, 0.75)
	body.Parent = face

	local open = false
	local tweens: { Tween } = {}
	local closeCallbacks: { () -> () } = {}

	local function play(goalPosition: UDim2, goalTransparency: number): Tween
		for _, tween in tweens do
			tween:Cancel()
		end
		local move = TweenService:Create(root, Theme.Tween.Pop, { Position = goalPosition })
		local fade =
			TweenService:Create(root, Theme.Tween.Fade, { GroupTransparency = goalTransparency })
		tweens = { move, fade }
		move:Play()
		fade:Play()
		return fade
	end

	local panel: Panel
	panel = {
		root = root,
		body = body,
		title = titleLabel,
		show = function()
			open = true
			root.Visible = true
			play(PANEL_OPEN, 0)
		end,
		hide = function()
			if not open then
				return
			end
			open = false
			local fade = play(PANEL_CLOSED, 1)
			fade.Completed:Once(function(state)
				if state == Enum.PlaybackState.Completed and not open then
					root.Visible = false
				end
			end)
			for _, callback in closeCallbacks do
				callback()
			end
		end,
		isOpen = function()
			return open
		end,
		onClose = function(callback: () -> ())
			table.insert(closeCallbacks, callback)
		end,
	}
	close.onClick(function()
		panel.hide()
	end)
	return panel
end

-- Lists and grids -----------------------------------------------------------

function Components.scroller(parent: Instance, size: UDim2, position: UDim2): ScrollingFrame
	local scroller = Instance.new("ScrollingFrame")
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.Size = size
	scroller.Position = position
	scroller.CanvasSize = UDim2.new()
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.ScrollBarThickness = 6
	scroller.ScrollBarImageColor3 = Colors.Outline
	scroller.Parent = parent
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 4)
	padding.PaddingBottom = UDim.new(0, 8)
	padding.PaddingLeft = UDim.new(0, 4)
	padding.PaddingRight = UDim.new(0, 10)
	padding.Parent = scroller
	return scroller
end

-- Grid whose cells keep `cellAspect` (width / height) and fill `columns` across.
-- Cell sizes come from the scroller's AbsoluteSize, so it scales on every screen
-- without the AutomaticCanvasSize feedback loop that Scale cells cause.
function Components.grid(
	scroller: ScrollingFrame,
	columns: number,
	cellAspect: number,
	gap: number
): UIGridLayout
	local layout = Instance.new("UIGridLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroller
	local function resize()
		local width = scroller.AbsoluteSize.X - 14 -- padding + scrollbar
		local gapPx = math.floor(width * gap)
		local cell = math.max(10, math.floor((width - gapPx * (columns - 1)) / columns))
		layout.CellPadding = UDim2.fromOffset(gapPx, gapPx)
		layout.CellSize = UDim2.fromOffset(cell, math.floor(cell / cellAspect))
	end
	scroller:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	resize()
	return layout
end

export type Bar = { root: Frame, set: (fraction: number, text: string) -> () }

function Components.bar(parent: Instance, props: BlockProps & { fill: Color3 }): Bar
	local block = Components.block(parent, props)
	local face = block.face
	face.ClipsDescendants = true
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = props.fill
	fill.Size = UDim2.fromScale(0, 1)
	fill.ZIndex = 2
	Components.corner(fill, props.corner)
	fill.Parent = face
	local label = Components.label(face, {
		text = "",
		size = UDim2.fromScale(0.94, 0.7),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Colors.White,
		outlined = true,
	})
	label.ZIndex = 3
	return {
		root = block.root,
		set = function(fraction: number, text: string)
			label.Text = text
			TweenService:Create(
				fill,
				Theme.Tween.Fast,
				{ Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1) }
			):Play()
		end,
	}
end

return table.freeze(Components)
