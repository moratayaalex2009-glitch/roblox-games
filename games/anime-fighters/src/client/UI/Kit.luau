--!strict
-- Small UI kit: themed frames, labels, buttons and pop-up panels built in code.
-- All sizes are Scale-based; squares use UIAspectRatioConstraint; text is
-- TextScaled with a UITextSizeConstraint so it reads on phones and desktops.
-- Static chrome and dynamic lists are both generated here (single source of
-- truth: code), so there is no Studio-made GUI to keep in sync.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

export type Props = {
	name: string?,
	size: UDim2?,
	pos: UDim2?,
	anchor: Vector2?,
	color: Color3?,
	transparency: number?,
	z: number?,
	order: number?,
	visible: boolean?,
	text: string?,
	font: Enum.Font?,
	textColor: Color3?,
	maxText: number?,
	xAlign: Enum.TextXAlignment?,
	corner: number?, -- UICorner radius as scale (0..0.5); 0 for none
	stroke: number?, -- UIStroke thickness in px (hairline outlines are Offset by nature)
	strokeColor: Color3?,
	aspect: number?, -- UIAspectRatioConstraint ratio (width / height)
}

export type Panel = {
	root: Frame,
	content: Frame,
	title: TextLabel,
	isOpen: () -> boolean,
	open: () -> (),
	close: () -> (),
	toggle: () -> (),
	onOpen: (callback: () -> ()) -> (),
}

local Kit = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

--------------------------------------------------------------------------------
-- Builders
--------------------------------------------------------------------------------

local function decorate(gui: GuiObject, p: Props)
	if p.name then
		gui.Name = p.name
	end
	gui.Size = p.size or UDim2.fromScale(1, 1)
	gui.Position = p.pos or UDim2.fromScale(0, 0)
	gui.AnchorPoint = p.anchor or Vector2.zero
	gui.BackgroundColor3 = p.color or Theme.Colors.Panel
	gui.BackgroundTransparency = p.transparency or 0
	gui.BorderSizePixel = 0
	gui.ZIndex = p.z or 1
	gui.LayoutOrder = p.order or 0
	gui.Visible = if p.visible == nil then true else p.visible
	local radius = p.corner or 0.15
	if radius > 0 then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(radius, 0)
		corner.Parent = gui
	end
	if p.stroke and p.stroke > 0 then
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = p.stroke
		stroke.Color = p.strokeColor or Theme.Colors.White
		stroke.Parent = gui
	end
	if p.aspect then
		local ratio = Instance.new("UIAspectRatioConstraint")
		ratio.AspectRatio = p.aspect
		ratio.Parent = gui
	end
end

local function styleText(gui: TextLabel | TextButton, p: Props, defaultFont: Enum.Font)
	gui.Text = p.text or ""
	gui.Font = p.font or defaultFont
	gui.TextColor3 = p.textColor or Theme.Colors.White
	gui.TextScaled = true
	gui.TextWrapped = true
	gui.TextXAlignment = p.xAlign or Enum.TextXAlignment.Center
	-- Dark text outline for the comic look.
	gui.TextStrokeColor3 = Theme.Colors.Outline
	gui.TextStrokeTransparency = 0.2
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = p.maxText or Theme.TextSize.Body
	limit.MinTextSize = 8
	limit.Parent = gui
end

function Kit.screenGui(name: string, displayOrder: number): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = displayOrder
	gui.IgnoreGuiInset = false -- keep controls clear of the top bar / notches
	gui.Parent = playerGui
	return gui
end

function Kit.frame(parent: Instance, p: Props): Frame
	local frame = Instance.new("Frame")
	decorate(frame, p)
	frame.Parent = parent
	return frame
end

function Kit.label(parent: Instance, p: Props): TextLabel
	local label = Instance.new("TextLabel")
	decorate(label, {
		name = p.name,
		size = p.size,
		pos = p.pos,
		anchor = p.anchor,
		color = p.color,
		transparency = p.transparency or 1,
		z = p.z,
		order = p.order,
		visible = p.visible,
		corner = p.corner or 0,
		aspect = p.aspect,
	})
	styleText(label, p, Theme.Fonts.Body)
	label.Parent = parent
	return label
end

-- Press feel: shrink on press, pop back on release.
local function addPressFeel(button: GuiButton)
	local scale = Instance.new("UIScale")
	scale.Parent = button
	local function to(value: number, info: TweenInfo)
		TweenService:Create(scale, info, { Scale = value }):Play()
	end
	button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if button.Active then
				to(0.92, Theme.Tween.Press)
			end
		end
	end)
	button.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			to(1, Theme.Tween.Pop)
		end
	end)
end

function Kit.button(parent: Instance, p: Props): TextButton
	local button = Instance.new("TextButton")
	decorate(button, {
		name = p.name,
		size = p.size,
		pos = p.pos,
		anchor = p.anchor,
		color = p.color or Theme.Colors.Orange,
		transparency = p.transparency,
		z = p.z,
		order = p.order,
		visible = p.visible,
		corner = p.corner or 0.25,
		stroke = p.stroke or 3,
		strokeColor = p.strokeColor or Theme.Colors.White,
		aspect = p.aspect,
	})
	styleText(button, p, Theme.Fonts.Heading)
	button.AutoButtonColor = false
	button:SetAttribute("BaseColor", button.BackgroundColor3)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0.06, 0)
	padding.PaddingRight = UDim.new(0.06, 0)
	padding.PaddingTop = UDim.new(0.12, 0)
	padding.PaddingBottom = UDim.new(0.12, 0)
	padding.Parent = button
	addPressFeel(button)
	button.Parent = parent
	return button
end

-- Disabled buttons are desaturated and ignore input.
function Kit.setEnabled(button: TextButton, enabled: boolean)
	button.Active = enabled
	local base = button:GetAttribute("BaseColor")
	if typeof(base) == "Color3" then
		button.BackgroundColor3 = if enabled then base else Theme.Colors.Disabled
	end
	button.TextTransparency = if enabled then 0 else 0.35
end

function Kit.setButtonColor(button: TextButton, color: Color3)
	button:SetAttribute("BaseColor", color)
	if button.Active then
		button.BackgroundColor3 = color
	end
end

function Kit.list(parent: Instance, direction: Enum.FillDirection, padding: number, align: Enum.HorizontalAlignment?): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = direction
	layout.Padding = UDim.new(padding, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = align or Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Parent = parent
	return layout
end

function Kit.padding(parent: Instance, scale: number)
	local padding = Instance.new("UIPadding")
	local u = UDim.new(scale, 0)
	padding.PaddingLeft, padding.PaddingRight, padding.PaddingTop, padding.PaddingBottom = u, u, u, u
	padding.Parent = parent
end

function Kit.gradient(parent: Instance, top: Color3, bottom: Color3)
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(top, bottom)
	gradient.Rotation = 90
	gradient.Parent = parent
end

-- A horizontal progress bar. Returns the outer frame and the fill frame.
function Kit.bar(parent: Instance, p: Props, fillColor: Color3): (Frame, Frame)
	local outer = Kit.frame(parent, {
		name = p.name,
		size = p.size,
		pos = p.pos,
		anchor = p.anchor,
		color = Theme.Colors.Background,
		order = p.order,
		corner = 0.5,
		stroke = 2,
	})
	outer.ClipsDescendants = true
	local fill = Kit.frame(outer, { name = "Fill", size = UDim2.fromScale(0, 1), color = fillColor, corner = 0.5 })
	return outer, fill
end

--------------------------------------------------------------------------------
-- Juice
--------------------------------------------------------------------------------

local function scaleOf(gui: GuiObject): UIScale
	local existing = gui:FindFirstChildOfClass("UIScale")
	if existing then
		return existing
	end
	local scale = Instance.new("UIScale")
	scale.Parent = gui
	return scale
end
Kit.scaleOf = scaleOf

-- Quick 1.12x pop and back, for rewards and value changes.
function Kit.pop(gui: GuiObject, amount: number?)
	local scale = scaleOf(gui)
	local up = TweenService:Create(scale, Theme.Tween.Press, { Scale = amount or 1.12 })
	up.Completed:Once(function()
		TweenService:Create(scale, Theme.Tween.Pop, { Scale = 1 }):Play()
	end)
	up:Play()
end

--------------------------------------------------------------------------------
-- Panels: one open at a time, scale-in with a Back ease.
--------------------------------------------------------------------------------

local currentPanel: Panel? = nil

function Kit.closeAllPanels()
	if currentPanel then
		currentPanel.close()
	end
end

function Kit.panel(gui: ScreenGui, title: string): Panel
	local root = Kit.frame(gui, {
		name = title,
		size = UDim2.fromScale(0.86, 0.8),
		pos = UDim2.fromScale(0.5, 0.52),
		anchor = Vector2.new(0.5, 0.5),
		color = Theme.Colors.Panel,
		corner = 0.04,
		stroke = 4,
		visible = false,
		aspect = 1.75, -- landscape phone-friendly; shrinks to fit on narrow screens
		z = 5,
	})
	Kit.gradient(root, Theme.Colors.PanelLight, Theme.Colors.Panel)

	local header = Kit.label(root, {
		name = "Title",
		text = string.upper(title),
		size = UDim2.fromScale(0.6, 0.11),
		pos = UDim2.fromScale(0.03, 0.02),
		font = Theme.Fonts.Heading,
		textColor = Theme.Colors.Gold,
		xAlign = Enum.TextXAlignment.Left,
		maxText = Theme.TextSize.Heading,
		z = 6,
	})
	local closeButton = Kit.button(root, {
		name = "Close",
		text = "X",
		size = UDim2.fromScale(0.09, 0.09),
		pos = UDim2.fromScale(0.985, 0.025),
		anchor = Vector2.new(1, 0),
		color = Theme.Colors.Red,
		aspect = 1,
		z = 7,
	})
	local content = Kit.frame(root, {
		name = "Content",
		size = UDim2.fromScale(0.96, 0.84),
		pos = UDim2.fromScale(0.02, 0.14),
		transparency = 1,
		corner = 0,
		z = 6,
	})

	local scale = scaleOf(root)
	local tween: Tween? = nil
	local openCallbacks: { () -> () } = {}
	local panel: Panel

	local function play(info: TweenInfo, target: number): Tween
		if tween then
			tween:Cancel()
		end
		local t = TweenService:Create(scale, info, { Scale = target })
		tween = t
		t:Play()
		return t
	end

	panel = {
		root = root,
		content = content,
		title = header,
		isOpen = function()
			return currentPanel == panel
		end,
		open = function()
			if currentPanel == panel then
				return
			end
			if currentPanel then
				currentPanel.close()
			end
			currentPanel = panel
			root.Visible = true
			scale.Scale = 0.6
			play(Theme.Tween.Open, 1)
			for _, callback in openCallbacks do
				task.spawn(callback)
			end
		end,
		close = function()
			if currentPanel ~= panel then
				return
			end
			currentPanel = nil
			local t = play(Theme.Tween.Close, 0.6)
			t.Completed:Once(function(state)
				if state == Enum.PlaybackState.Completed and currentPanel ~= panel then
					root.Visible = false
				end
			end)
		end,
		toggle = function()
			if currentPanel == panel then
				panel.close()
			else
				panel.open()
			end
		end,
		onOpen = function(callback: () -> ())
			table.insert(openCallbacks, callback)
		end,
	}
	closeButton.Activated:Connect(panel.close)
	return panel
end

--------------------------------------------------------------------------------
-- Formatting
--------------------------------------------------------------------------------

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx" }

-- 1234 -> "1.23K", 2500000 -> "2.5M". Small fractional values keep one decimal.
function Kit.formatNumber(n: number): string
	if n ~= n then
		return "0"
	end
	if math.abs(n) < 1000 then
		if n ~= math.floor(n) and math.abs(n) < 100 then
			return string.format("%.1f", n)
		end
		return tostring(math.floor(n))
	end
	local tier = math.min(math.floor(math.log10(math.abs(n)) / 3), #SUFFIXES - 1)
	local scaled = n / 10 ^ (tier * 3)
	local text = if math.abs(scaled) >= 100
		then string.format("%d", math.floor(scaled))
		elseif math.abs(scaled) >= 10 then string.format("%.1f", scaled)
		else string.format("%.2f", scaled)
	if string.find(text, ".", 1, true) then
		text = (string.gsub(text, "0+$", "")) -- "2.50" -> "2.5"
		text = (string.gsub(text, "%.$", "")) -- "2." -> "2"
	end
	return text .. SUFFIXES[tier + 1]
end

function Kit.formatTime(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

return Kit
