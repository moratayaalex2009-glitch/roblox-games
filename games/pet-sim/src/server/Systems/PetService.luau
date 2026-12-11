--!strict
-- PetService: owns the pet inventory. Equip/unequip, equip best, fuse, delete.
-- Every handler re-checks ownership against the server profile.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PetMath = require(ReplicatedStorage.Shared.Util.PetMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local DataService = require(script.Parent.DataService)
local Guard = require(script.Parent.Parent.Util.Guard)

type Profile = Types.Profile
type OwnedPet = Types.OwnedPet
type ActionResult = Types.ActionResult

local MAX_UID_LEN = 12

local PetService = {}

local function fail(message: string): ActionResult
	return { ok = false, message = message }
end

local OK: ActionResult = { ok = true }

local function indexOf(profile: Profile, uid: string): number?
	for i, pet in profile.pets do
		if pet.uid == uid then
			return i
		end
	end
	return nil
end

local function isEquipped(profile: Profile, uid: string): boolean
	return table.find(profile.equipped, uid) ~= nil
end

-- Removes a pet; returns true if it was equipped.
local function removePet(profile: Profile, uid: string): boolean
	local index = indexOf(profile, uid)
	if index then
		table.remove(profile.pets, index)
	end
	local slot = table.find(profile.equipped, uid)
	if slot then
		table.remove(profile.equipped, slot)
		return true
	end
	return false
end

-- Adds a pet to the profile (caller checks the inventory cap).
function PetService.grant(profile: Profile, petId: string, tier: Types.PetTier): OwnedPet
	assert(GameConfig.Pets[petId], `unknown pet {petId}`)
	local pet: OwnedPet = { uid = tostring(profile.nextPetUid), petId = petId, tier = tier }
	profile.nextPetUid += 1
	table.insert(profile.pets, pet)
	return pet
end

function PetService.teamPower(profile: Profile): number
	return PetMath.teamPower(profile.pets, profile.equipped)
end

local function onEquip(player: Player, uidArg: unknown, equipArg: unknown): ActionResult
	if not Guard.allow(player, "EquipPet", 8, 12) then
		return fail("Slow down!")
	end
	local uid = Guard.str(uidArg, MAX_UID_LEN)
	if not uid or typeof(equipArg) ~= "boolean" then
		return fail("Invalid request")
	end
	local profile = DataService.get(player)
	if not profile then
		return fail("Your data is still loading")
	end
	if not indexOf(profile, uid) then
		return fail("You don't own that pet")
	end
	local slot = table.find(profile.equipped, uid)
	if equipArg then
		if slot then
			return OK
		end
		if #profile.equipped >= Constants.MaxEquipped then
			return fail(`You can equip {Constants.MaxEquipped} pets`)
		end
		table.insert(profile.equipped, uid)
	elseif slot then
		table.remove(profile.equipped, slot)
	end
	DataService.markChanged(player, "full")
	return OK
end

local function onEquipBest(player: Player): ActionResult
	if not Guard.allow(player, "EquipBest", 1, 3) then
		return fail("Slow down!")
	end
	local profile = DataService.get(player)
	if not profile then
		return fail("Your data is still loading")
	end
	local sorted = table.clone(profile.pets)
	table.sort(sorted, function(a, b)
		return PetMath.petPower(a) > PetMath.petPower(b)
	end)
	local equipped = {}
	for i = 1, math.min(Constants.MaxEquipped, #sorted) do
		equipped[i] = sorted[i].uid
	end
	profile.equipped = equipped
	DataService.markChanged(player, "full")
	return OK
end

-- Fuse: the chosen pet + 4 more of the same petId and tier -> 1 pet of the next tier.
-- Unequipped copies are used first; if any equipped copy is used, the result is equipped.
local function onFuse(player: Player, uidArg: unknown): ActionResult
	if not Guard.allow(player, "FusePet", 3, 5) then
		return fail("Slow down!")
	end
	local uid = Guard.str(uidArg, MAX_UID_LEN)
	if not uid then
		return fail("Invalid request")
	end
	local profile = DataService.get(player)
	if not profile then
		return fail("Your data is still loading")
	end
	local index = indexOf(profile, uid)
	if not index then
		return fail("You don't own that pet")
	end
	local base = profile.pets[index]
	local nextTier: Types.PetTier? = PetMath.nextTier(base.tier)
	if not nextTier then
		return fail("Rainbow pets can't be fused further")
	end

	local need = GameConfig.Fusion.countNeeded
	local chosen = { base.uid }
	for pass = 1, 2 do
		local wantEquipped = pass == 2
		for _, other in profile.pets do
			if #chosen >= need then
				break
			end
			if
				other.uid ~= base.uid
				and other.petId == base.petId
				and other.tier == base.tier
				and isEquipped(profile, other.uid) == wantEquipped
			then
				table.insert(chosen, other.uid)
			end
		end
	end
	if #chosen < need then
		return fail(`Need {need} of the same pet to fuse ({#chosen}/{need})`)
	end

	local usedEquipped = false
	for _, chosenUid in chosen do
		if removePet(profile, chosenUid) then
			usedEquipped = true
		end
	end
	local fused = PetService.grant(profile, base.petId, nextTier)
	if usedEquipped then
		table.insert(profile.equipped, fused.uid)
	end
	DataService.markChanged(player, "full")
	return OK
end

local function onDelete(player: Player, uidArg: unknown): ActionResult
	if not Guard.allow(player, "DeletePet", 5, 10) then
		return fail("Slow down!")
	end
	local uid = Guard.str(uidArg, MAX_UID_LEN)
	if not uid then
		return fail("Invalid request")
	end
	local profile = DataService.get(player)
	if not profile then
		return fail("Your data is still loading")
	end
	if not indexOf(profile, uid) then
		return fail("You don't own that pet")
	end
	removePet(profile, uid)
	DataService.markChanged(player, "full")
	return OK
end

function PetService.init()
	Remotes.func("EquipPet").OnServerInvoke = onEquip
	Remotes.func("EquipBest").OnServerInvoke = onEquipBest
	Remotes.func("FusePet").OnServerInvoke = onFuse
	Remotes.func("DeletePet").OnServerInvoke = onDelete
end

return PetService
