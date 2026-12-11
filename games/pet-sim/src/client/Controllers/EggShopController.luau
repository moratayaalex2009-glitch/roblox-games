--!strict
-- EggShopController: Egg Shop panel. Shows every egg with price, its rarest
-- odds and the Lucky meter; Hatch x1 / x3 ask the server via HatchController.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Util.Format)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Components = require(script.Parent.Parent.UI.Components)
local Panels = require(script.Parent.Parent.UI.Panels)
local Theme = require(script.Parent.Parent.UI.Theme)
local HatchController = require(script.Parent.HatchController)
local StateController = require(script.Parent.StateController)

local Colors = Theme.Colors

local RARITY_RANK: { [string]: number } =
	{ Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Secret = 6 }

type Card = {
	egg: GameConfig.EggDef,
	x1: Components.Button,
	x3: Components.Button,
	price: TextLabel,
}

local EggShopController = {}

local function oddsLine(egg: GameConfig.EggDef): string
	local entries: { { rarity: string, weight: number } } = {}
	for petId, weight in egg.odds do
		local pet = GameConfig.Pets[petId]
		if pet then
			table.insert(entries, { rarity = pet.rarity :: string, weight = weight })
		end
	end
	table.sort(entries, function(a, b)
		return RARITY_RANK[a.rarity] > RARITY_RANK[b.rarity]
	end)
	local parts: { string } = {}
	for i = 1, math.min(3, #entries) do
		table.insert(parts, `{entries[i].rarity} {Format.percent(entries[i].weight)}`)
	end
	return table.concat(parts, " · ")
end

local function sortedEggs(): { GameConfig.EggDef }
	local list: { GameConfig.EggDef } = {}
	for _, egg in GameConfig.Eggs do
		table.insert(list, egg)
	end
	table.sort(list, function(a: GameConfig.EggDef, b: GameConfig.EggDef): boolean
		if a.world ~= b.world then
			return a.world < b.world
		end
		return a.price < b.price
	end)
	return list
end

local function makeCard(parent: Instance, egg: GameConfig.EggDef, order: number): Card
	local block = Components.block(
		parent,
		{ name = egg.id, size = UDim2.fromScale(1, 1), layoutOrder = order }
	)
	local face = block.face

	local icon = Instance.new("Frame")
	icon.Name = "Egg"
	icon.BackgroundColor3 = Theme.World[egg.world]
	icon.Position = UDim2.fromScale(0.03, 0.1)
	icon.Size = UDim2.fromScale(0.22, 0.78)
	Components.aspect(icon, 0.8)
	Components.corner(icon, UDim.new(0.5, 0))
	Components.stroke(icon)
	icon.Parent = face

	Components.label(face, {
		text = egg.name,
		size = UDim2.fromScale(0.44, 0.24),
		position = UDim2.fromScale(0.28, 0.06),
		alignX = Enum.TextXAlignment.Left,
	})
	if egg.premium then
		local tag = Components.block(face, {
			name = "Lucky",
			size = UDim2.fromScale(0.22, 0.22),
			position = UDim2.fromScale(0.97, 0.06),
			anchor = Vector2.new(1, 0),
			color = Colors.Header,
			corner = UDim.new(0.5, 0),
		})
		Components.label(tag.face, {
			text = "LUCKY",
			size = UDim2.fromScale(0.8, 0.7),
			position = UDim2.fromScale(0.5, 0.5),
			anchor = Vector2.new(0.5, 0.5),
			color = Colors.White,
			outlined = true,
		})
	end
	local odds = Components.label(face, {
		text = oddsLine(egg),
		size = UDim2.fromScale(0.69, 0.16),
		position = UDim2.fromScale(0.28, 0.33),
		alignX = Enum.TextXAlignment.Left,
		color = Theme.Rarity.Epic,
		maxText = 18,
	})
	odds.TextWrapped = false
	local price = Components.label(face, {
		text = "",
		size = UDim2.fromScale(0.3, 0.22),
		position = UDim2.fromScale(0.28, 0.6),
		alignX = Enum.TextXAlignment.Left,
	})

	local x1 = Components.button(face, {
		name = "Hatch1",
		text = "x1",
		size = UDim2.fromScale(0.17, 0.4),
		position = UDim2.fromScale(0.6, 0.5),
	})
	local x3 = Components.button(face, {
		name = "Hatch3",
		text = "x3",
		size = UDim2.fromScale(0.17, 0.4),
		position = UDim2.fromScale(0.8, 0.5),
		color = Colors.Pink,
		textColor = Colors.White,
	})
	x1.onClick(function()
		HatchController.hatch(egg.id, 1)
	end)
	x3.onClick(function()
		HatchController.hatch(egg.id, 3)
	end)
	return { egg = egg, x1 = x1, x3 = x3, price = price }
end

function EggShopController.start()
	local gui = Components.screenGui("EggShop", 10)
	local panel = Components.panel(gui, "Egg Shop")
	local body = panel.body

	-- Lucky meter row
	local lucky = Instance.new("Frame")
	lucky.Name = "LuckyMeter"
	lucky.BackgroundTransparency = 1
	lucky.Size = UDim2.fromScale(1, 0.13)
	lucky.Parent = body
	Components.list(lucky, Enum.FillDirection.Horizontal, 0.02)
	Components.label(lucky, {
		text = "Lucky meter",
		size = UDim2.fromScale(0.22, 0.8),
		alignX = Enum.TextXAlignment.Left,
		layoutOrder = 1,
	})
	local epicBar = Components.bar(lucky, {
		size = UDim2.fromScale(0.37, 0.9),
		fill = Theme.Rarity.Epic,
		layoutOrder = 2,
		corner = UDim.new(0.5, 0),
	})
	local legendaryBar = Components.bar(lucky, {
		size = UDim2.fromScale(0.37, 0.9),
		fill = Theme.Rarity.Legendary,
		layoutOrder = 3,
		corner = UDim.new(0.5, 0),
	})

	local scroller = Components.scroller(body, UDim2.fromScale(1, 0.84), UDim2.fromScale(0, 0.16))
	Components.grid(scroller, 2, 2.4, 0.025)

	local cards: { Card } = {}
	for i, egg in sortedEggs() do
		table.insert(cards, makeCard(scroller, egg, i))
	end

	local function refresh()
		local state = StateController.get()
		if not state then
			return
		end
		for _, card in cards do
			local unlocked = table.find(state.unlockedWorlds, card.egg.world) ~= nil
			if unlocked then
				card.price.Text = "$ " .. Format.short(card.egg.price)
			else
				card.price.Text = "Unlock " .. GameConfig.Worlds[card.egg.world].name
			end
			card.x1.setEnabled(unlocked and state.coins >= card.egg.price)
			card.x3.setEnabled(unlocked and state.coins >= card.egg.price * 3)
		end
		local pity = GameConfig.Pity
		epicBar.set(
			state.pity.sinceEpic / pity.epicAfter,
			`Epic in {pity.epicAfter - state.pity.sinceEpic}`
		)
		legendaryBar.set(
			state.pity.sinceLegendary / pity.legendaryAfter,
			`Legendary in {pity.legendaryAfter - state.pity.sinceLegendary}`
		)
	end

	Panels.register("Shop", panel, refresh)
	StateController.onChanged(function()
		if panel.isOpen() then
			refresh()
		end
	end)
	StateController.onCurrency(function()
		if panel.isOpen() then
			refresh()
		end
	end)
end

return EggShopController
