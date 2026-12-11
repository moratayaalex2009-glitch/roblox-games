--!strict
-- PetCard: the pet tile used by the inventory grid and the hatch reveal.
-- Rarity band, portrait placeholder (swap for a ViewportFrame once pet models
-- exist), name and power. Golden/Rainbow tint the card.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Util.Format)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PetMath = require(ReplicatedStorage.Shared.Util.PetMath)
local Types = require(ReplicatedStorage.Shared.Types)
local Components = require(script.Parent.Components)
local Theme = require(script.Parent.Theme)

local Colors = Theme.Colors

export type PetCard = {
	root: Frame,
	face: TextButton,
	setEquipped: (equipped: boolean) -> (),
	setSelected: (selected: boolean) -> (),
}

local PetCard = {}

local function rainbow(face: GuiObject)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 35
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromHex("ffd6e8")),
		ColorSequenceKeypoint.new(0.25, Color3.fromHex("fff3c4")),
		ColorSequenceKeypoint.new(0.5, Color3.fromHex("d4ffd9")),
		ColorSequenceKeypoint.new(0.75, Color3.fromHex("d6ecff")),
		ColorSequenceKeypoint.new(1, Color3.fromHex("ead6ff")),
	})
	gradient.Parent = face
end

function PetCard.build(parent: Instance, pet: Types.OwnedPet, props: Components.BlockProps): PetCard
	local def = GameConfig.Pets[pet.petId]
	local rarity = if def then def.rarity else "Common"
	local rarityColor = Theme.Rarity[rarity] or Colors.Outline

	local card = Components.clickBlock(parent, props)
	local face = card.face
	face.BackgroundColor3 = Theme.Tier[pet.tier] or Colors.Panel
	if pet.tier == "Rainbow" then
		rainbow(face)
	end
	local stroke = face:FindFirstChildOfClass("UIStroke")

	local band = Components.block(face, {
		name = "Rarity",
		size = UDim2.fromScale(0.88, 0.16),
		position = UDim2.fromScale(0.5, 0.04),
		anchor = Vector2.new(0.5, 0),
		color = rarityColor,
		corner = UDim.new(0.5, 0),
	})
	Components.label(band.face, {
		text = if pet.tier == "Normal" then rarity else `{pet.tier} {rarity}`,
		size = UDim2.fromScale(0.9, 0.72),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Colors.White,
		outlined = true,
	})

	local portrait = Instance.new("Frame")
	portrait.Name = "Portrait"
	portrait.AnchorPoint = Vector2.new(0.5, 0.5)
	portrait.Position = UDim2.fromScale(0.5, 0.45)
	portrait.Size = UDim2.fromScale(0.52, 0.4)
	portrait.BackgroundColor3 = if def then Theme.World[def.world] else Colors.Disabled
	Components.aspect(portrait, 1)
	Components.corner(portrait, UDim.new(0.5, 0))
	Components.stroke(portrait)
	portrait.Parent = face
	Components.label(portrait, {
		text = if def then string.sub(def.name, 1, 1) else "?",
		size = UDim2.fromScale(0.6, 0.6),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Colors.White,
		outlined = true,
	})

	Components.label(face, {
		text = if def then def.name else pet.petId,
		size = UDim2.fromScale(0.92, 0.13),
		position = UDim2.fromScale(0.5, 0.7),
		anchor = Vector2.new(0.5, 0),
	})
	Components.label(face, {
		text = "Power " .. Format.short(PetMath.petPower(pet)),
		size = UDim2.fromScale(0.86, 0.1),
		position = UDim2.fromScale(0.5, 0.84),
		anchor = Vector2.new(0.5, 0),
		color = rarityColor,
	})

	local badge = Instance.new("Frame")
	badge.Name = "Equipped"
	badge.Visible = false
	badge.AnchorPoint = Vector2.new(0.5, 0.5)
	badge.Position = UDim2.fromScale(0.9, 0.08)
	badge.Size = UDim2.fromScale(0.26, 0.26)
	badge.BackgroundColor3 = Colors.Good
	badge.ZIndex = 4
	Components.aspect(badge, 1)
	Components.corner(badge, UDim.new(0.5, 0))
	Components.stroke(badge, 2)
	badge.Parent = face
	Components.label(badge, {
		text = "E",
		size = UDim2.fromScale(0.6, 0.6),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Colors.White,
		outlined = true,
	}).ZIndex =
		5

	return {
		root = card.root,
		face = face,
		setEquipped = function(equipped: boolean)
			badge.Visible = equipped
		end,
		setSelected = function(selected: boolean)
			if stroke then
				stroke.Color = if selected then Colors.Header else Colors.Outline
				stroke.Thickness = if selected then Theme.Stroke + 2 else Theme.Stroke
			end
		end,
	}
end

return table.freeze(PetCard)
