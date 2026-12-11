--!strict
-- SummonController: banner panel (world tabs, gem/coin toggle, odds, Lucky
-- meter) with x1 / x10 buttons. Sends a summon REQUEST; the server rolls,
-- charges and replies with SummonResult, which drives the reveal.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local State = require(script.Parent.Parent.Lib.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Kit = require(script.Parent.Parent.UI.Kit)
local SummonReveal = require(script.Parent.Parent.UI.SummonReveal)

local SummonController = {}

local REQUEST_TIMEOUT = 5

local panel: Kit.Panel
local selectedWorld = 1
local currency: "gems" | "coins" = "gems"
local busy = false
local busyToken = 0

local worldTabs: { TextButton } = {}
local gemTab: TextButton
local coinTab: TextButton
local titleLabel: TextLabel
local featuredLabel: TextLabel
local oddsList: Frame
local luckyFrame: Frame
local epicFill: Frame
local epicText: TextLabel
local legendaryFill: Frame
local legendaryText: TextLabel
local buyOne: TextButton
local buyTen: TextButton

local function bannerId(): string
	return `W{selectedWorld}_{if currency == "gems" then "Gems" else "Coins"}`
end

local function isUnlocked(world: number): boolean
	local stats = State.stats
	return stats ~= nil and table.find(stats.unlockedWorlds, world) ~= nil
end

local function formatOdds(weight: number): string
	if weight >= 1 then
		return string.format("%g%%", weight)
	end
	return string.format("%g%%", math.floor(weight * 10000 + 0.5) / 10000)
end

local function renderOdds(banner: AnimeConfig.BannerDef)
	for _, child in oddsList:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	for i, entry in banner.odds do
		local def = AnimeConfig.Fighters[entry.fighterId]
		local row = Kit.frame(oddsList, {
			size = UDim2.fromScale(1, 0.15),
			color = Theme.Colors.Background,
			transparency = 0.3,
			corner = 0.3,
			order = i,
		})
		Kit.label(row, {
			text = def.name,
			size = UDim2.fromScale(0.62, 0.8),
			pos = UDim2.fromScale(0.04, 0.1),
			textColor = Theme.Rarity[def.rarity],
			xAlign = Enum.TextXAlignment.Left,
			maxText = Theme.TextSize.Small,
		})
		Kit.label(row, {
			text = formatOdds(entry.weight),
			size = UDim2.fromScale(0.3, 0.8),
			pos = UDim2.fromScale(0.66, 0.1),
			xAlign = Enum.TextXAlignment.Right,
			maxText = Theme.TextSize.Small,
		})
	end
end

local function setBar(fill: Frame, fraction: number)
	TweenService:Create(fill, Theme.Tween.Bar, { Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1) }):Play()
end

local function render()
	local stats = State.stats
	local banner = AnimeConfig.Banners[bannerId()]
	if not banner then
		return
	end

	for world, tab in worldTabs do
		local unlocked = isUnlocked(world)
		Kit.setEnabled(tab, unlocked)
		Kit.setButtonColor(tab, if world == selectedWorld then Theme.Colors.Orange else Theme.Colors.PanelLight)
		tab.Text = if unlocked then AnimeConfig.Worlds[world].name else `World {world} (locked)`
	end
	Kit.setButtonColor(gemTab, if currency == "gems" then Theme.Rarity.Mythic else Theme.Colors.PanelLight)
	Kit.setButtonColor(coinTab, if currency == "coins" then Theme.Colors.Gold else Theme.Colors.PanelLight)

	titleLabel.Text = banner.name
	local top = banner.odds[#banner.odds]
	local topDef = AnimeConfig.Fighters[top.fighterId]
	featuredLabel.Text = if banner.fillsPity
		then `Featured {topDef.rarity}: {topDef.name}`
		else "Coin banner: no Legendary, no Lucky meter"
	featuredLabel.TextColor3 = Theme.Rarity[topDef.rarity]
	renderOdds(banner)

	luckyFrame.Visible = banner.fillsPity
	if stats then
		local pity = stats.pity
		local epicLeft = math.max(1, AnimeConfig.Pity.epicAfter - pity.sinceEpic)
		local legLeft = math.max(1, AnimeConfig.Pity.legendaryAfter - pity.sinceLegendary)
		setBar(epicFill, pity.sinceEpic / AnimeConfig.Pity.epicAfter)
		setBar(legendaryFill, pity.sinceLegendary / AnimeConfig.Pity.legendaryAfter)
		epicText.Text = `Epic guaranteed in {epicLeft}`
		legendaryText.Text = `Legendary guaranteed in {legLeft}`
	end

	local balance = if stats then (if banner.currency == "gems" then stats.gems else stats.coins) else 0
	local unit = if banner.currency == "gems" then "Gems" else "Coins"
	buyOne.Text = `Summon x1  {Kit.formatNumber(banner.cost1)} {unit}`
	buyTen.Text = `Summon x10  {Kit.formatNumber(banner.cost10)} {unit}`
	local canAct = not busy and isUnlocked(selectedWorld)
	Kit.setEnabled(buyOne, canAct and balance >= banner.cost1)
	Kit.setEnabled(buyTen, canAct and balance >= banner.cost10)
end

local function summon(count: number)
	if busy then
		return
	end
	busy = true
	busyToken += 1
	local token = busyToken
	render()
	Net.fire("Summon", bannerId(), count)
	-- If the server rejects (not enough currency etc.) no result comes back.
	task.delay(REQUEST_TIMEOUT, function()
		if busy and busyToken == token then
			busy = false
			render()
		end
	end)
end

function SummonController.toggle()
	panel.toggle()
end

function SummonController.init()
	local gui = Kit.screenGui("Summon", 10)
	panel = Kit.panel(gui, "Summon")
	local content = panel.content

	-- Left column: world tabs + currency toggle.
	local left = Kit.frame(content, {
		name = "Tabs",
		size = UDim2.fromScale(0.24, 1),
		transparency = 1,
		corner = 0,
	})
	Kit.list(left, Enum.FillDirection.Vertical, 0.015)
	for world = 1, AnimeConfig.WorldCount do
		local tab = Kit.button(left, {
			text = AnimeConfig.Worlds[world].name,
			size = UDim2.fromScale(1, 0.12),
			color = Theme.Colors.PanelLight,
			order = world,
			maxText = Theme.TextSize.Small,
		})
		tab.Activated:Connect(function()
			if tab.Active then
				selectedWorld = world
				render()
			end
		end)
		worldTabs[world] = tab
	end
	local currencyRow = Kit.frame(left, {
		size = UDim2.fromScale(1, 0.14),
		transparency = 1,
		corner = 0,
		order = 10,
	})
	gemTab = Kit.button(currencyRow, { text = "Gems", size = UDim2.fromScale(0.48, 1), maxText = Theme.TextSize.Small })
	coinTab = Kit.button(currencyRow, {
		text = "Coins",
		size = UDim2.fromScale(0.48, 1),
		pos = UDim2.fromScale(0.52, 0),
		maxText = Theme.TextSize.Small,
	})
	gemTab.Activated:Connect(function()
		currency = "gems"
		render()
	end)
	coinTab.Activated:Connect(function()
		currency = "coins"
		render()
	end)

	-- Right side: banner info.
	local right = Kit.frame(content, {
		name = "Banner",
		size = UDim2.fromScale(0.74, 1),
		pos = UDim2.fromScale(0.26, 0),
		color = Theme.Colors.Background,
		transparency = 0.4,
		corner = 0.05,
		stroke = 2,
	})
	titleLabel = Kit.label(right, {
		size = UDim2.fromScale(0.94, 0.12),
		pos = UDim2.fromScale(0.03, 0.02),
		font = Theme.Fonts.Heading,
		textColor = Theme.Colors.Gold,
		maxText = Theme.TextSize.Heading,
	})
	featuredLabel = Kit.label(right, {
		size = UDim2.fromScale(0.94, 0.08),
		pos = UDim2.fromScale(0.03, 0.14),
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Body,
	})

	oddsList = Kit.frame(right, {
		name = "Odds",
		size = UDim2.fromScale(0.45, 0.52),
		pos = UDim2.fromScale(0.03, 0.24),
		transparency = 1,
		corner = 0,
	})
	Kit.list(oddsList, Enum.FillDirection.Vertical, 0.015)

	luckyFrame = Kit.frame(right, {
		name = "Lucky",
		size = UDim2.fromScale(0.46, 0.52),
		pos = UDim2.fromScale(0.51, 0.24),
		color = Theme.Colors.Panel,
		corner = 0.08,
		stroke = 2,
		strokeColor = Theme.Colors.Gold,
	})
	Kit.label(luckyFrame, {
		text = "LUCKY METER",
		size = UDim2.fromScale(0.9, 0.18),
		pos = UDim2.fromScale(0.05, 0.04),
		font = Theme.Fonts.Heading,
		textColor = Theme.Colors.Gold,
		maxText = Theme.TextSize.Body,
	})
	local _, eFill = Kit.bar(luckyFrame, { size = UDim2.fromScale(0.9, 0.12), pos = UDim2.fromScale(0.05, 0.27) }, Theme.Rarity.Epic)
	epicFill = eFill
	epicText = Kit.label(luckyFrame, {
		size = UDim2.fromScale(0.9, 0.12),
		pos = UDim2.fromScale(0.05, 0.4),
		maxText = Theme.TextSize.Small,
	})
	local _, lFill = Kit.bar(luckyFrame, { size = UDim2.fromScale(0.9, 0.12), pos = UDim2.fromScale(0.05, 0.6) }, Theme.Rarity.Legendary)
	legendaryFill = lFill
	legendaryText = Kit.label(luckyFrame, {
		size = UDim2.fromScale(0.9, 0.12),
		pos = UDim2.fromScale(0.05, 0.73),
		maxText = Theme.TextSize.Small,
	})

	buyOne = Kit.button(right, {
		size = UDim2.fromScale(0.44, 0.16),
		pos = UDim2.fromScale(0.04, 0.8),
		color = Theme.Colors.Orange,
		maxText = Theme.TextSize.Body,
	})
	buyTen = Kit.button(right, {
		size = UDim2.fromScale(0.44, 0.16),
		pos = UDim2.fromScale(0.52, 0.8),
		color = Theme.Colors.Gold,
		textColor = Theme.Colors.White,
		maxText = Theme.TextSize.Body,
	})
	buyOne.Activated:Connect(function()
		if buyOne.Active then
			summon(1)
		end
	end)
	buyTen.Activated:Connect(function()
		if buyTen.Active then
			summon(10)
		end
	end)

	panel.onOpen(function()
		local stats = State.stats
		if stats and not isUnlocked(selectedWorld) then
			selectedWorld = 1
		elseif stats then
			selectedWorld = stats.currentWorld
		end
		render()
	end)
end

function SummonController.start()
	State.statsChanged.connect(function()
		if panel.isOpen() then
			render()
		end
	end)
	Net.on("SummonResult", function(result: Types.SummonResult)
		busy = true -- keep buttons locked through the reveal
		SummonReveal.play(result.results)
		busy = false
		render()
	end)
	render()
end

return SummonController
