--!strict
-- One fighter card: rarity-colored, name, rarity, power and stars. Used by the
-- Team inventory grid, the team slots and the summon reveal.
-- Portrait is a placeholder monogram; swap in an ImageLabel or ViewportFrame
-- once fighter art exists (see README).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Theme = require(script.Parent.Theme)
local Kit = require(script.Parent.Kit)

local FighterCard = {}

local function monogram(name: string): string
	local letters = ""
	for word in string.gmatch(name, "%a+") do
		letters ..= string.sub(word, 1, 1)
		if #letters >= 2 then
			break
		end
	end
	return string.upper(letters)
end

function FighterCard.stars(count: number): string
	return string.rep("*", count)
end

-- Builds a card as a TextButton (so the grid can make it clickable).
function FighterCard.new(parent: Instance, owned: Types.OwnedFighter, equipped: boolean, props: Kit.Props?): TextButton
	local def = AnimeConfig.Fighters[owned.fighterId]
	local rarity: Types.Rarity = if def then def.rarity else "Common"
	local color = Theme.Rarity[rarity]
	local p: Kit.Props = props or {}

	local card = Instance.new("TextButton")
	card.Name = owned.uid
	card.Text = ""
	card.AutoButtonColor = false
	card.Size = p.size or UDim2.fromScale(1, 1)
	card.Position = p.pos or UDim2.fromScale(0, 0)
	card.AnchorPoint = p.anchor or Vector2.zero
	card.BackgroundColor3 = color
	card.BorderSizePixel = 0
	card.LayoutOrder = p.order or 0
	card.ZIndex = p.z or 1
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.12, 0)
	corner.Parent = card
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = if equipped then 4 else 2
	stroke.Color = if equipped then Theme.Colors.Orange else Theme.Colors.White
	stroke.Parent = card
	Kit.gradient(card, color, color:Lerp(Theme.Colors.Background, 0.65))

	local z = (p.z or 1) + 1
	local name = if def then def.name else owned.fighterId
	Kit.label(card, {
		text = monogram(name),
		size = UDim2.fromScale(0.9, 0.4),
		pos = UDim2.fromScale(0.05, 0.08),
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Huge,
		z = z,
	})
	Kit.label(card, {
		text = name,
		size = UDim2.fromScale(0.92, 0.18),
		pos = UDim2.fromScale(0.04, 0.5),
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Small,
		z = z,
	})
	Kit.label(card, {
		text = Kit.formatNumber(AnimeConfig.fighterPower(owned.fighterId, owned.stars)),
		size = UDim2.fromScale(0.92, 0.15),
		pos = UDim2.fromScale(0.04, 0.68),
		textColor = Theme.Colors.Gold,
		maxText = Theme.TextSize.Small,
		z = z,
	})
	Kit.label(card, {
		text = if owned.stars > 0 then FighterCard.stars(owned.stars) else string.upper(rarity),
		size = UDim2.fromScale(0.92, 0.13),
		pos = UDim2.fromScale(0.04, 0.84),
		textColor = if owned.stars > 0 then Theme.Colors.Gold else Theme.Colors.White,
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Small,
		z = z,
	})
	if equipped then
		Kit.label(card, {
			text = "E",
			size = UDim2.fromScale(0.26, 0.26),
			pos = UDim2.fromScale(0.97, 0.03),
			anchor = Vector2.new(1, 0),
			color = Theme.Colors.Orange,
			transparency = 0,
			corner = 0.5,
			aspect = 1,
			font = Theme.Fonts.Heading,
			maxText = Theme.TextSize.Small,
			z = z + 1,
		})
	end
	card.Parent = parent
	return card
end

return FighterCard
