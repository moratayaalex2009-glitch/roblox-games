--!strict
-- TeamController: team slots, inventory grid (keyed by uid, reused across
-- syncs), and a detail pane with Equip / Unequip / Awaken / Release.
-- Every button sends a request; the server validates and replies with a new
-- FightersSync snapshot.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local State = require(script.Parent.Parent.Lib.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Kit = require(script.Parent.Parent.UI.Kit)
local FighterCard = require(script.Parent.Parent.UI.FighterCard)

local TeamController = {}

local RELEASE_CONFIRM_SECONDS = 3

local panel: Kit.Panel
local slotsRow: Frame
local powerLabel: TextLabel
local countLabel: TextLabel
local grid: ScrollingFrame
local detail: Frame
local detailName: TextLabel
local detailInfo: TextLabel
local detailCost: TextLabel
local equipButton: TextButton
local awakenButton: TextButton
local releaseButton: TextButton

type CardEntry = { card: TextButton, signature: string }
local cards: { [string]: CardEntry } = {}
local selectedUid: string? = nil
local releaseArmedUntil = 0

local function powerOf(owned: Types.OwnedFighter): number
	return AnimeConfig.fighterPower(owned.fighterId, owned.stars)
end

local renderDetail: () -> ()

local function selectFighter(uid: string?)
	selectedUid = uid
	releaseArmedUntil = 0
	renderDetail()
end

renderDetail = function()
	local owned = if selectedUid then State.byUid[selectedUid] else nil
	local def = if owned then AnimeConfig.Fighters[owned.fighterId] else nil
	detail.Visible = owned ~= nil and def ~= nil
	if not owned or not def then
		return
	end
	local equipped = State.isEquipped(owned.uid)
	detailName.Text = def.name
	detailName.TextColor3 = Theme.Rarity[def.rarity]
	detailInfo.Text = `{def.rarity}  |  Power {Kit.formatNumber(powerOf(owned))}\nStars {owned.stars}/{AnimeConfig.Awaken.maxStars}  |  {AnimeConfig.Worlds[def.world].name}`

	local cost = AnimeConfig.awakenCost(owned.stars)
	if cost then
		local material = AnimeConfig.Worlds[def.world].material
		local stats = State.stats
		local haveMat = if stats then (stats.materials[material.id] or 0) else 0
		local dupes = 0
		for uid, other in State.byUid do
			if uid ~= owned.uid and other.fighterId == owned.fighterId and not State.isEquipped(uid) then
				dupes += 1
			end
		end
		detailCost.Text = `Awaken: {cost.materials} {material.name} ({haveMat})\n+ {cost.duplicates} duplicate ({dupes})`
		Kit.setEnabled(awakenButton, haveMat >= cost.materials and dupes >= cost.duplicates)
	else
		detailCost.Text = "Fully awakened!"
		Kit.setEnabled(awakenButton, false)
	end

	equipButton.Text = if equipped then "Unequip" else "Equip"
	Kit.setButtonColor(equipButton, if equipped then Theme.Colors.Red else Theme.Colors.Green)
	releaseButton.Text = if os.clock() < releaseArmedUntil then "Sure?" else "Release"
	Kit.setEnabled(releaseButton, not equipped)
end

local function renderSlots()
	for _, child in slotsRow:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local stats = State.stats
	local fighters = State.fighters
	local slots = if stats then stats.teamSlots else AnimeConfig.Team.baseSlots
	for i = 1, slots do
		local uid = if fighters then fighters.team[i] else nil
		local owned = if uid then State.byUid[uid] else nil
		if owned then
			local card = FighterCard.new(slotsRow, owned, true, { size = UDim2.fromScale(0.13, 1), order = i })
			local ratio = Instance.new("UIAspectRatioConstraint")
			ratio.AspectRatio = 0.72
			ratio.Parent = card
			card.Activated:Connect(function()
				selectFighter(owned.uid)
			end)
		else
			Kit.label(slotsRow, {
				text = "+",
				size = UDim2.fromScale(0.13, 1),
				color = Theme.Colors.Background,
				transparency = 0.3,
				corner = 0.12,
				aspect = 0.72,
				font = Theme.Fonts.Heading,
				textColor = Theme.Colors.Muted,
				maxText = Theme.TextSize.Heading,
				order = i,
			})
		end
	end
end

local function renderGrid()
	local fighters = State.fighters
	if not fighters then
		return
	end
	-- Sort: equipped first, then power, then newest.
	local list = table.clone(fighters.fighters)
	table.sort(list, function(a, b)
		local ea, eb = State.isEquipped(a.uid), State.isEquipped(b.uid)
		if ea ~= eb then
			return ea
		end
		local pa, pb = powerOf(a), powerOf(b)
		if pa ~= pb then
			return pa > pb
		end
		return (tonumber(a.uid) or 0) > (tonumber(b.uid) or 0)
	end)

	local seen: { [string]: boolean } = {}
	for i, owned in list do
		seen[owned.uid] = true
		local equipped = State.isEquipped(owned.uid)
		local signature = `{owned.fighterId}|{owned.stars}|{equipped}`
		local existing = cards[owned.uid]
		if existing and existing.signature ~= signature then
			existing.card:Destroy()
			existing = nil
		end
		local entry: CardEntry
		if existing then
			entry = existing
		else
			local card = FighterCard.new(grid, owned, equipped, nil)
			local uid = owned.uid
			card.Activated:Connect(function()
				selectFighter(uid)
			end)
			entry = { card = card, signature = signature }
			cards[owned.uid] = entry
		end
		entry.card.LayoutOrder = i
	end
	for uid, entry in cards do
		if not seen[uid] then
			entry.card:Destroy()
			cards[uid] = nil
		end
	end
	if selectedUid and not seen[selectedUid] then
		selectedUid = nil
	end
	countLabel.Text = `Fighters {#list}/{AnimeConfig.Summon.inventoryCap}`
end

local function renderAll()
	renderSlots()
	renderGrid()
	renderDetail()
	local stats = State.stats
	powerLabel.Text = if stats then `Team Power {Kit.formatNumber(stats.teamPower)}` else ""
end

function TeamController.toggle()
	panel.toggle()
end

function TeamController.init()
	local gui = Kit.screenGui("Team", 10)
	panel = Kit.panel(gui, "Team")
	local content = panel.content

	slotsRow = Kit.frame(content, {
		name = "Slots",
		size = UDim2.fromScale(0.7, 0.24),
		transparency = 1,
		corner = 0,
	})
	local slotsLayout = Kit.list(slotsRow, Enum.FillDirection.Horizontal, 0.015, Enum.HorizontalAlignment.Left)
	slotsLayout.VerticalAlignment = Enum.VerticalAlignment.Center

	powerLabel = Kit.label(content, {
		size = UDim2.fromScale(0.28, 0.1),
		pos = UDim2.fromScale(0.72, 0),
		font = Theme.Fonts.Heading,
		textColor = Theme.Colors.Orange,
		maxText = Theme.TextSize.Body,
	})
	local best = Kit.button(content, {
		text = "Equip Best",
		size = UDim2.fromScale(0.26, 0.12),
		pos = UDim2.fromScale(0.73, 0.11),
		color = Theme.Colors.Green,
		maxText = Theme.TextSize.Body,
	})
	best.Activated:Connect(function()
		Net.fire("EquipBest")
	end)

	countLabel = Kit.label(content, {
		size = UDim2.fromScale(0.4, 0.06),
		pos = UDim2.fromScale(0, 0.25),
		xAlign = Enum.TextXAlignment.Left,
		textColor = Theme.Colors.Muted,
		maxText = Theme.TextSize.Small,
	})

	grid = Instance.new("ScrollingFrame")
	grid.Name = "Inventory"
	grid.Size = UDim2.fromScale(0.64, 0.68)
	grid.Position = UDim2.fromScale(0, 0.32)
	grid.BackgroundTransparency = 1
	grid.BorderSizePixel = 0
	grid.ScrollBarThickness = 6
	grid.ScrollBarImageColor3 = Theme.Colors.Orange
	grid.CanvasSize = UDim2.fromScale(0, 0)
	grid.AutomaticCanvasSize = Enum.AutomaticSize.Y
	grid.ScrollingDirection = Enum.ScrollingDirection.Y
	grid.Parent = content
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromScale(0.18, 0)
	layout.CellPadding = UDim2.fromScale(0.02, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	local cellRatio = Instance.new("UIAspectRatioConstraint")
	cellRatio.AspectRatio = 0.72
	cellRatio.Parent = layout
	Kit.padding(grid, 0.01)

	detail = Kit.frame(content, {
		name = "Detail",
		size = UDim2.fromScale(0.34, 0.74),
		pos = UDim2.fromScale(0.66, 0.26),
		color = Theme.Colors.Background,
		transparency = 0.3,
		corner = 0.06,
		stroke = 2,
		visible = false,
	})
	detailName = Kit.label(detail, {
		size = UDim2.fromScale(0.9, 0.14),
		pos = UDim2.fromScale(0.05, 0.03),
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Heading,
	})
	detailInfo = Kit.label(detail, {
		size = UDim2.fromScale(0.9, 0.18),
		pos = UDim2.fromScale(0.05, 0.18),
		maxText = Theme.TextSize.Small,
	})
	detailCost = Kit.label(detail, {
		size = UDim2.fromScale(0.9, 0.18),
		pos = UDim2.fromScale(0.05, 0.37),
		textColor = Theme.Colors.Gold,
		maxText = Theme.TextSize.Small,
	})
	equipButton = Kit.button(detail, {
		text = "Equip",
		size = UDim2.fromScale(0.9, 0.13),
		pos = UDim2.fromScale(0.05, 0.57),
		color = Theme.Colors.Green,
		maxText = Theme.TextSize.Body,
	})
	awakenButton = Kit.button(detail, {
		text = "Awaken",
		size = UDim2.fromScale(0.9, 0.13),
		pos = UDim2.fromScale(0.05, 0.72),
		color = Theme.Colors.Gold,
		maxText = Theme.TextSize.Body,
	})
	releaseButton = Kit.button(detail, {
		text = "Release",
		size = UDim2.fromScale(0.9, 0.11),
		pos = UDim2.fromScale(0.05, 0.87),
		color = Theme.Colors.PanelLight,
		maxText = Theme.TextSize.Small,
	})

	equipButton.Activated:Connect(function()
		local uid = selectedUid
		if not uid then
			return
		end
		Net.fire(if State.isEquipped(uid) then "UnequipFighter" else "EquipFighter", uid)
	end)
	awakenButton.Activated:Connect(function()
		if selectedUid and awakenButton.Active then
			Net.fire("Awaken", selectedUid)
		end
	end)
	releaseButton.Activated:Connect(function()
		local uid = selectedUid
		if not uid or not releaseButton.Active then
			return
		end
		-- Two taps to release: protects against fat-finger deletes on phones.
		if os.clock() < releaseArmedUntil then
			releaseArmedUntil = 0
			Net.fire("ReleaseFighter", uid)
		else
			releaseArmedUntil = os.clock() + RELEASE_CONFIRM_SECONDS
			task.delay(RELEASE_CONFIRM_SECONDS, renderDetail)
		end
		renderDetail()
	end)

	panel.onOpen(renderAll)
end

function TeamController.start()
	State.fightersChanged.connect(function()
		renderAll()
	end)
	State.statsChanged.connect(function()
		if panel.isOpen() then
			renderDetail()
			renderSlots()
			local stats = State.stats
			powerLabel.Text = if stats then `Team Power {Kit.formatNumber(stats.teamPower)}` else ""
		end
	end)
	if State.fighters then
		renderAll()
	end
end

return TeamController
