--!strict
-- Pure pet math used by both sides. The server's answer is the real one; the
-- client uses this only to label things.

local GameConfig = require(script.Parent.Parent.GameConfig)
local Types = require(script.Parent.Parent.Types)

type OwnedPet = Types.OwnedPet
type PetTier = Types.PetTier

local PetMath = {}

PetMath.TierOrder = table.freeze({ "Normal", "Golden", "Rainbow" } :: { PetTier })

function PetMath.tierMultiplier(tier: PetTier): number
	if tier == "Golden" then
		return GameConfig.Fusion.goldenMultiplier
	elseif tier == "Rainbow" then
		return GameConfig.Fusion.rainbowMultiplier
	end
	return 1
end

function PetMath.nextTier(tier: PetTier): PetTier?
	if tier == "Normal" then
		return "Golden"
	elseif tier == "Golden" then
		return "Rainbow"
	end
	return nil
end

function PetMath.isTier(value: unknown): boolean
	return value == "Normal" or value == "Golden" or value == "Rainbow"
end

function PetMath.petPower(pet: OwnedPet): number
	local def = GameConfig.Pets[pet.petId]
	if not def then
		return 0
	end
	return def.power * PetMath.tierMultiplier(pet.tier)
end

function PetMath.teamPower(pets: { OwnedPet }, equipped: { string }): number
	local total = 0
	for _, pet in pets do
		if table.find(equipped, pet.uid) then
			total += PetMath.petPower(pet)
		end
	end
	return total
end

return table.freeze(PetMath)
