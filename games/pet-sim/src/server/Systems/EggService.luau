--!strict
-- EggService: HatchEgg remote. The server picks the egg price, rolls the pets
-- with its own Random, updates the Lucky meter and grants the pets.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local DataService = require(script.Parent.DataService)
local PetService = require(script.Parent.PetService)
local Guard = require(script.Parent.Parent.Util.Guard)

type HatchResult = Types.HatchResult

local MAX_HATCH = math.max(table.unpack(Constants.HatchCounts))
local rng = Random.new() -- one per server, never seeded from client input

local EggService = {}

local function fail(message: string): HatchResult
	return { ok = false, message = message }
end

-- No yields between the checks and the mutation, so two invokes can't race.
local function onHatch(player: Player, eggIdArg: unknown, countArg: unknown): HatchResult
	if not Guard.allow(player, "HatchEgg", 2, 3) then
		return fail("Slow down!")
	end
	local eggId = Guard.str(eggIdArg, 32)
	local count = Guard.int(countArg, 1, MAX_HATCH)
	if not eggId or not count or not table.find(Constants.HatchCounts, count) then
		return fail("Invalid request")
	end
	local egg = GameConfig.Eggs[eggId]
	if not egg then
		return fail("Unknown egg")
	end
	local profile = DataService.get(player)
	if not profile then
		return fail("Your data is still loading")
	end
	if not table.find(profile.unlockedWorlds, egg.world) then
		return fail(`Unlock {GameConfig.Worlds[egg.world].name} first`)
	end
	local cost = egg.price * count
	if profile.coins < cost then
		return fail("Not enough coins")
	end
	if #profile.pets + count > Constants.InventoryCap then
		return fail(`Your pet bag is full ({Constants.InventoryCap}). Fuse or delete pets.`)
	end

	profile.coins -= cost
	local hatched = {}
	for _ = 1, count do
		-- rollEgg reads/updates only this egg's meter in profile.pity (saved with the profile)
		local petId = GameConfig.rollEgg(egg.id, rng, profile.pity)
		table.insert(hatched, PetService.grant(profile, petId, "Normal"))
	end
	DataService.markChanged(player, "full")
	return { ok = true, pets = hatched }
end

function EggService.init()
	Remotes.func("HatchEgg").OnServerInvoke = onHatch
end

return EggService
