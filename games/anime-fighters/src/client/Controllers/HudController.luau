--!strict
-- HudController: currency/power pills (count-up + pop on change), the current
-- world label, the left menu (Summon / Team / Worlds) and toast notifications.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local State = require(script.Parent.Parent.Lib.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Kit = require(script.Parent.Parent.UI.Kit)
local SummonController = require(script.Parent.SummonController)
local TeamController = require(script.Parent.TeamController)
local WorldController = require(script.Parent.WorldController)

local HudController = {}

local MAX_TOASTS = 4
local TOAST_SECONDS = 3

local gui: ScreenGui
local toastHolder: Frame
local worldLabel: TextLabel
local toastCounter = 0

type Pill = { frame: Frame, label: TextLabel, value: NumberValue, last: number }
local pills: { [string]: Pill } = {}

local function makePill(parent: Instance, key: string, letter: string, color: Color3, order: number): Pill
	local frame = Kit.frame(parent, {
		name = key,
		size = UDim2.fromScale(0.32, 1),
		color = Theme.Colors.Panel,
		corner = 0.5,
		stroke = 3,
		order = order,
	})
	local icon = Kit.label(frame, {
		text = letter,
		size = UDim2.fromScale(1, 1.15),
		pos = UDim2.fromScale(-0.04, 0.5),
		anchor = Vector2.new(0, 0.5),
		color = color,
		transparency = 0,
		corner = 0.5,
		aspect = 1,
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Body,
		z = 2,
	})
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = 3
	stroke.Color = Theme.Colors.White
	stroke.Parent = icon
	local label = Kit.label(frame, {
		text = "0",
		size = UDim2.fromScale(0.66, 0.8),
		pos = UDim2.fromScale(0.3, 0.1),
		font = Theme.Fonts.Heading,
		xAlign = Enum.TextXAlignment.Left,
		maxText = Theme.TextSize.Body,
	})
	local value = Instance.new("NumberValue")
	value.Parent = frame
	value.Changed:Connect(function(v)
		label.Text = Kit.formatNumber(v)
	end)
	return { frame = frame, label = label, value = value, last = 0 }
end

-- Count-up tween + pop when the number grows.
local function setPill(key: string, target: number)
	local pill = pills[key]
	if not pill or pill.last == target then
		return
	end
	if target > pill.last then
		Kit.pop(pill.frame, 1.08)
	end
	pill.last = target
	TweenService:Create(pill.value, Theme.Tween.Slow, { Value = target }):Play()
end

function HudController.toast(message: string, kind: Types.NotifyKind?)
	toastCounter += 1
	local color = if kind == "error" then Theme.Colors.Red elseif kind == "success" then Theme.Colors.Green else Theme.Colors.PanelLight
	local toasts: { Frame } = {}
	for _, child in toastHolder:GetChildren() do
		if child:IsA("Frame") then
			table.insert(toasts, child)
		end
	end
	if #toasts >= MAX_TOASTS then
		table.sort(toasts, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		toasts[1]:Destroy()
	end
	local frame = Kit.frame(toastHolder, {
		size = UDim2.fromScale(1, 0.22),
		color = color,
		corner = 0.4,
		stroke = 2,
		order = toastCounter,
	})
	Kit.label(frame, {
		text = message,
		size = UDim2.fromScale(0.94, 0.8),
		pos = UDim2.fromScale(0.03, 0.1),
		maxText = Theme.TextSize.Body,
	})
	Kit.pop(frame, 1.1)
	task.delay(TOAST_SECONDS, function()
		if frame.Parent then
			frame:Destroy()
		end
	end)
end

local function renderStats(stats: Types.StatsSnapshot)
	setPill("coins", stats.coins)
	setPill("gems", stats.gems)
	setPill("power", stats.teamPower)
	local world = AnimeConfig.Worlds[stats.currentWorld]
	worldLabel.Text = if world then `World {world.index}: {world.name}` else ""
	if stats.rebirths > 0 then
		worldLabel.Text ..= `  |  Rebirth {stats.rebirths}`
	end
end

function HudController.init()
	gui = Kit.screenGui("Hud", 1)

	local bar = Kit.frame(gui, {
		name = "Currency",
		size = UDim2.fromScale(0.5, 0.07),
		pos = UDim2.fromScale(0.5, 0.015),
		anchor = Vector2.new(0.5, 0),
		transparency = 1,
		corner = 0,
	})
	Kit.list(bar, Enum.FillDirection.Horizontal, 0.02)
	pills.coins = makePill(bar, "coins", "C", Theme.Colors.Gold, 1)
	pills.gems = makePill(bar, "gems", "G", Theme.Rarity.Mythic, 2)
	pills.power = makePill(bar, "power", "P", Theme.Colors.Orange, 3)

	worldLabel = Kit.label(gui, {
		name = "World",
		size = UDim2.fromScale(0.4, 0.035),
		pos = UDim2.fromScale(0.5, 0.09),
		anchor = Vector2.new(0.5, 0),
		textColor = Theme.Colors.Gold,
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Small,
	})

	toastHolder = Kit.frame(gui, {
		name = "Toasts",
		size = UDim2.fromScale(0.3, 0.3),
		pos = UDim2.fromScale(0.99, 0.12),
		anchor = Vector2.new(1, 0),
		transparency = 1,
		corner = 0,
		z = 20,
	})
	local toastLayout = Kit.list(toastHolder, Enum.FillDirection.Vertical, 0.03)
	toastLayout.VerticalAlignment = Enum.VerticalAlignment.Top

	local menu = Kit.frame(gui, {
		name = "Menu",
		size = UDim2.fromScale(0.09, 0.5),
		pos = UDim2.fromScale(0.01, 0.5),
		anchor = Vector2.new(0, 0.5),
		transparency = 1,
		corner = 0,
	})
	Kit.list(menu, Enum.FillDirection.Vertical, 0.04)
	type MenuEntry = { label: string, color: Color3, onClick: () -> () }
	local entries: { MenuEntry } = {
		{ label = "Summon", color = Theme.Colors.Orange, onClick = SummonController.toggle },
		{ label = "Team", color = Theme.Colors.Gold, onClick = TeamController.toggle },
		{ label = "Worlds", color = Theme.Colors.Blue, onClick = WorldController.toggle },
	}
	for i, entry in entries do
		local button = Kit.button(menu, {
			name = entry.label,
			text = entry.label,
			size = UDim2.fromScale(1, 0.3),
			color = entry.color,
			aspect = 1,
			order = i,
			maxText = Theme.TextSize.Small,
		})
		button.Activated:Connect(entry.onClick)
	end
end

function HudController.start()
	State.statsChanged.connect(renderStats)
	if State.stats then
		renderStats(State.stats)
	end
	Net.on("Notify", function(message: unknown, kind: unknown)
		if typeof(message) == "string" then
			local k: Types.NotifyKind = if kind == "error" then "error" elseif kind == "success" then "success" else "info"
			HudController.toast(message, k)
		end
	end)
end

return HudController
