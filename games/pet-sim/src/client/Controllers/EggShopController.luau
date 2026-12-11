--!strict
-- EggShopController: Egg Shop panel. Shows every egg with price, its rarest
-- odds and (premium eggs) that egg's own Lucky meter. Hatch x1 / x3 ask the
-- server via HatchController.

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
	epicBar: Components.Bar?, -- premium eggs only: this egg's own Lucky meter
	legendaryBar: Components.Bar?,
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
	icon.Position = UDim2.fromScale(0.03, 0.07)
	icon.Size = UDim2.fromScale(0.2, 0.6)
	Components.aspect(icon, 0.8)
	Components.corner(icon, UDim.new(0.5, 0))
	Components.stroke(icon)
	icon.Parent = face

	Components.label(face, {
		text = egg.name,
		size = UDim2.fromScale(0.46, 0.2),
		position = UDim2.fromScale(0.26, 0.05),
		alignX = Enum.TextXAlignment.Left,
	})
	local odds = Components.label(face, {
		text = oddsLine(egg),
		size = UDim2.fromScale(0.71, 0.13),
		position = UDim2.fromScale(0.26, 0.27),
		alignX = Enum.TextXAlignment.Left,
		color = Theme.Rarity.Epic,
		maxText = 18,
	})
	odds.TextWrapped = false
	local price = Components.label(face, {
		text = "",
		size = UDim2.fromScale(0.32, 0.17),
		position = UDim2.fromScale(0.26, 0.45),
		alignX = Enum.TextXAlignment.Left,
	})

	local x1 = Components.button(face, {
		name = "Hatch1",
		text = "x1",
		size = UDim2.fromScale(0.17, 0.3),
		position = UDim2.fromScale(0.6, 0.42),
	})
	local x3 = Components.button(face, {
		name = "Hatch3",
		text = "x3",
		size = UDim2.fromScale(0.17, 0.3),
		position = UDim2.fromScale(0.8, 0.42),
		color = Colors.Pink,
		textColor = Colors.White,
	})
	x1.onClick(function()
		HatchController.hatch(egg.id, 1)
	end)
	x3.onClick(function()
		HatchController.hatch(egg.id, 3)
	end)

	-- Each premium egg has its own Lucky meter (Epic and Legendary guarantees).
	local epicBar: Components.Bar? = nil
	local legendaryBar: Components.Bar? = nil
	if egg.premium then
		local tag = Components.block(face, {
			name = "Lucky",
			size = UDim2.fromScale(0.22, 0.18),
			position = UDim2.fromScale(0.97, 0.05),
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
		epicBar = Components.bar(face, {
			name = "EpicMeter",
			size = UDim2.fromScale(0.46, 0.18),
			position = UDim2.fromScale(0.03, 0.77),
			fill = Theme.Rarity.Epic,
			corner = UDim.new(0.5, 0),
		})
		legendaryBar = Components.bar(face, {
			name = "LegendaryMeter",
			size = UDim2.fromScale(0.46, 0.18),
			position = UDim2.fromScale(0.51, 0.77),
			fill = Theme.Rarity.Legendary,
			corner = UDim.new(0.5, 0),
		})
	else
		Components.label(face, {
			text = "No Lucky meter",
			size = UDim2.fromScale(0.5, 0.13),
			position = UDim2.fromScale(0.03, 0.8),
			alignX = Enum.TextXAlignment.Left,
			color = Theme.Rarity.Common,
			maxText = 16,
		})
	end
	return {
		egg = egg,
		x1 = x1,
		x3 = x3,
		price = price,
		epicBar = epicBar,
		legendaryBar = legendaryBar,
	}
end

function EggShopController.start()
	local gui = Components.screenGui("EggShop", 10)
	local panel = Components.panel(gui, "Egg Shop")
	local body = panel.body

	local scroller = Components.scroller(body, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0))
	Components.grid(scroller, 2, 2, 0.025)

	local cards: { Card } = {}
	for i, egg in sortedEggs() do
		table.insert(cards, makeCard(scroller, egg, i))
	end

	local pityRules = GameConfig.Pity

	local function refresh()
		local state = StateController.get()
		if not state then
			return
		end
		for _, card in cards do
			local egg = card.egg
			local unlocked = table.find(state.unlockedWorlds, egg.world) ~= nil
			if unlocked then
				card.price.Text = "$ " .. Format.short(egg.price)
			else
				card.price.Text = "Unlock " .. GameConfig.Worlds[egg.world].name
			end
			card.x1.setEnabled(unlocked and state.coins >= egg.price)
			card.x3.setEnabled(unlocked and state.coins >= egg.price * 3)

			local meter = state.pity[egg.id]
			local sinceEpic = if meter then meter.sinceEpic else 0
			local sinceLegendary = if meter then meter.sinceLegendary else 0
			if card.epicBar then
				card.epicBar.set(
					sinceEpic / pityRules.epicAfter,
					`Epic in {pityRules.epicAfter - sinceEpic}`
				)
			end
			if card.legendaryBar then
				card.legendaryBar.set(
					sinceLegendary / pityRules.legendaryAfter,
					`Legendary in {pityRules.legendaryAfter - sinceLegendary}`
				)
			end
		end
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
