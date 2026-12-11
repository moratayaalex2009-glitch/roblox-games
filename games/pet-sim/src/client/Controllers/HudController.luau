--!strict
-- HudController: coins / gems / power pills (top-left) and the menu buttons
-- (left side). Coins count up smoothly and pop when crates pay out.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Format = require(ReplicatedStorage.Shared.Util.Format)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Components = require(script.Parent.Parent.UI.Components)
local Panels = require(script.Parent.Parent.UI.Panels)
local Theme = require(script.Parent.Parent.UI.Theme)
local Toast = require(script.Parent.Parent.UI.Toast)
local StateController = require(script.Parent.StateController)

local Colors = Theme.Colors

local MAX_FLOATERS = 4

local HudController = {}

type Pill = { root: Frame, value: TextLabel }

local function makePill(
	parent: Instance,
	name: string,
	iconColor: Color3,
	iconText: string,
	order: number,
	aspect: number
): Pill
	local block = Components.block(parent, {
		name = name,
		size = UDim2.fromScale(0.32, 1),
		layoutOrder = order,
		corner = UDim.new(0.5, 0),
	})
	Components.aspect(block.root, aspect)

	local icon = Instance.new("Frame")
	icon.Name = "Icon"
	icon.BackgroundColor3 = iconColor
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.fromScale(0.04, 0.5)
	icon.Size = UDim2.fromScale(0.8, 0.8)
	Components.aspect(icon, 1)
	Components.corner(icon, UDim.new(0.5, 0))
	Components.stroke(icon, 2)
	icon.Parent = block.face
	Components.label(icon, {
		text = iconText,
		size = UDim2.fromScale(0.7, 0.7),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
	})

	local value = Components.label(block.face, {
		name = "Value",
		text = "0",
		size = UDim2.fromScale(0.6, 0.62),
		position = UDim2.fromScale(0.92, 0.5),
		anchor = Vector2.new(1, 0.5),
		alignX = Enum.TextXAlignment.Right,
	})
	return { root = block.root, value = value }
end

local function floatText(gui: ScreenGui, from: Frame, text: string)
	if #gui:GetChildren() > MAX_FLOATERS + 2 then
		return
	end
	local label = Components.label(gui, {
		name = "Floater",
		text = text,
		size = UDim2.fromScale(0.12, 0.05),
		position = UDim2.new(
			0,
			from.AbsolutePosition.X + from.AbsoluteSize.X,
			0,
			from.AbsolutePosition.Y + from.AbsoluteSize.Y
		),
		color = Colors.Coin,
		outlined = true,
	})
	label.TextXAlignment = Enum.TextXAlignment.Left
	local goal = label.Position + UDim2.fromScale(0, 0.06)
	TweenService:Create(label, Theme.Tween.Count, { Position = goal }):Play()
	local fade = TweenService:Create(
		label,
		TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.3),
		{ TextTransparency = 1 }
	)
	fade:Play()
	fade.Completed:Once(function()
		label:Destroy()
	end)
end

function HudController.start()
	local gui = Components.screenGui("HUD", 5)

	-- Currency pills, top-left
	local top = Instance.new("Frame")
	top.Name = "Currency"
	top.BackgroundTransparency = 1
	top.Position = UDim2.fromScale(0.012, 0.02)
	top.Size = UDim2.fromScale(0.5, 0.075)
	top.Parent = gui
	Components.list(top, Enum.FillDirection.Horizontal, 0.015)

	local coins = makePill(top, "Coins", Colors.Coin, "$", 1, 3.4)
	local gems = makePill(top, "Gems", Colors.Gem, "G", 2, 2.6)
	local power = makePill(top, "Power", Colors.Power, "P", 3, 3)

	-- Menu buttons, left side
	local menu = Instance.new("Frame")
	menu.Name = "Menu"
	menu.BackgroundTransparency = 1
	menu.AnchorPoint = Vector2.new(0, 0.5)
	menu.Position = UDim2.fromScale(0.012, 0.52)
	menu.Size = UDim2.fromScale(0.09, 0.56)
	menu.Parent = gui
	Components.list(menu, Enum.FillDirection.Vertical, 0.03)

	local entries: { { text: string, action: () -> () } } = {
		{
			text = "Shop",
			action = function()
				Panels.toggle("Shop")
			end,
		},
		{
			text = "Pets",
			action = function()
				Panels.toggle("Pets")
			end,
		},
		{
			text = "Quests",
			action = function()
				Toast.show("Daily quests are coming soon!")
			end,
		},
		{
			text = "Worlds",
			action = function()
				Panels.toggle("Worlds")
			end,
		},
	}
	for i, entry in entries do
		local button = Components.button(menu, {
			name = entry.text,
			text = entry.text,
			size = UDim2.fromScale(1, 0.22),
			layoutOrder = i,
			corner = UDim.new(0.25, 0),
		})
		Components.aspect(button.root, 1)
		button.onClick(entry.action)
	end

	-- Count-up coins via a tweened NumberValue
	local shownCoins = Instance.new("NumberValue")
	shownCoins.Changed:Connect(function(value: number)
		coins.value.Text = Format.coins(value)
	end)
	local coinTween: Tween? = nil
	StateController.onCurrency(function(coinCount: number, gemCount: number)
		if coinTween then
			coinTween:Cancel()
		end
		local tween = TweenService:Create(shownCoins, Theme.Tween.Count, { Value = coinCount })
		coinTween = tween
		tween:Play()
		gems.value.Text = Format.coins(gemCount)
	end)
	StateController.onChanged(function(state)
		power.value.Text = Format.short(state.teamPower)
	end)

	Remotes.event("CoinsEarned").OnClientEvent:Connect(function(amount: number)
		Components.pop(coins.root, 1.1)
		floatText(gui, coins.root, "+" .. Format.short(amount))
	end)
end

return HudController
