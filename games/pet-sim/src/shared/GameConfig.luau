--!strict
-- GameConfig: every world, egg, pet and grind number in one place.
-- The server reads this to roll hatches, check unlocks and scale rewards.
-- The client reads it only to show info (prices, odds, names). Never trust
-- the client to roll eggs or decide what it can afford.
--
-- All numbers are starting guesses. Tune them after playtests.

export type Rarity = "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary" | "Secret"

export type PetDef = {
	id: string,
	name: string,
	world: number,
	rarity: Rarity,
	power: number, -- base power before Golden/Rainbow
}

export type EggDef = {
	id: string,
	name: string,
	world: number,
	price: number,
	premium: boolean, -- premium eggs fill the Lucky meter
	odds: { [string]: number }, -- petId -> weight (percent)
}

-- One Lucky meter per premium egg, so cheap eggs can't charge an expensive egg's meter.
export type Pity = {
	sinceEpic: number,
	sinceLegendary: number,
}

export type WorldDef = {
	index: number,
	name: string,
	unlockCost: number,
	powerNeeded: number, -- team power gate
	coinBoost: number, -- multiplier on coins earned in this world
	crateHealth: number, -- base HP of breakables
	eggs: { string },
}

local GameConfig = {}

GameConfig.RarityMultiplier = table.freeze({
	Common = 1,
	Uncommon = 2.5,
	Rare = 6,
	Epic = 15,
	Legendary = 50,
	Secret = 200,
} :: { [Rarity]: number })

-- Base power per world. About 7x per world, so old teams fall behind.
local WORLD_BASE = { 1, 8, 60, 450, 3500 }

GameConfig.Worlds = table.freeze({
	{
		index = 1,
		name = "Sunny Meadow",
		unlockCost = 0,
		powerNeeded = 0,
		coinBoost = 1,
		crateHealth = 10,
		eggs = { "MeadowEgg", "SunnyEgg" },
	},
	{
		index = 2,
		name = "Candy Canyon",
		unlockCost = 25_000,
		powerNeeded = 150,
		coinBoost = 6,
		crateHealth = 120,
		eggs = { "GummyEgg", "SugarEgg" },
	},
	{
		index = 3,
		name = "Frost Peaks",
		unlockCost = 400_000,
		powerNeeded = 2_000,
		coinBoost = 40,
		crateHealth = 1_500,
		eggs = { "SnowEgg", "AuroraEgg" },
	},
	{
		index = 4,
		name = "Lava Core",
		unlockCost = 6_000_000,
		powerNeeded = 25_000,
		coinBoost = 250,
		crateHealth = 18_000,
		eggs = { "EmberEgg", "MagmaEgg" },
	},
	{
		index = 5,
		name = "Galaxy Rift",
		unlockCost = 100_000_000,
		powerNeeded = 300_000,
		coinBoost = 1_500,
		crateHealth = 220_000,
		eggs = { "StarEgg", "VoidEgg" },
	},
} :: { WorldDef })

-- Pets per world, in rarity order: Common, Uncommon, Rare, Epic, Legendary (+ Secret in world 5)
local RARITY_ORDER: { Rarity } = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local PET_NAMES = {
	{ "Puppy", "Bunny", "Ladybug", "Sun Fox", "Golden Stag" },
	{ "Gummy Bear", "Lolli Cat", "Cupcake Pup", "Caramel Dragon", "Sugar Unicorn" },
	{ "Penguin", "Snow Owl", "Ice Wolf", "Yeti", "Aurora Phoenix" },
	{ "Magma Slug", "Ember Bat", "Obsidian Golem", "Lava Hydra", "Inferno Dragon" },
	{ "Star Jelly", "Comet Cat", "Nebula Ray", "Void Kraken", "Celestial Titan", "Glitch Cosmo" },
}

local function toId(name: string): string
	return (string.gsub(name, "%s", ""))
end

local pets: { [string]: PetDef } = {}
for world, names in PET_NAMES do
	for i, name in names do
		local rarity: Rarity = RARITY_ORDER[i]
		pets[toId(name)] = {
			id = toId(name),
			name = name,
			world = world,
			rarity = rarity,
			power = WORLD_BASE[world] * GameConfig.RarityMultiplier[rarity],
		}
	end
end
GameConfig.Pets = table.freeze(pets)

-- Odds templates (percent). Basic eggs never drop Legendary.
local BASIC_ODDS: { number } = { 75, 20, 4.5, 0.5 }
local PREMIUM_ODDS: { number } = { 60, 28, 9, 2.8, 0.2 }

type EggRow = { id: string, name: string, world: number, price: number, premium: boolean }

local EGG_DEFS: { EggRow } = {
	{ id = "MeadowEgg", name = "Meadow Egg", world = 1, price = 100, premium = false },
	{ id = "SunnyEgg", name = "Sunny Egg", world = 1, price = 1_500, premium = true },
	{ id = "GummyEgg", name = "Gummy Egg", world = 2, price = 5_000, premium = false },
	{ id = "SugarEgg", name = "Sugar Egg", world = 2, price = 40_000, premium = true },
	{ id = "SnowEgg", name = "Snow Egg", world = 3, price = 80_000, premium = false },
	{ id = "AuroraEgg", name = "Aurora Egg", world = 3, price = 650_000, premium = true },
	{ id = "EmberEgg", name = "Ember Egg", world = 4, price = 1_200_000, premium = false },
	{ id = "MagmaEgg", name = "Magma Egg", world = 4, price = 10_000_000, premium = true },
	{ id = "StarEgg", name = "Star Egg", world = 5, price = 20_000_000, premium = false },
	{ id = "VoidEgg", name = "Void Egg", world = 5, price = 150_000_000, premium = true },
}

local eggs: { [string]: EggDef } = {}
for _, def in EGG_DEFS do
	local id, name, world, price, premium = def.id, def.name, def.world, def.price, def.premium
	local template: { number } = if premium then PREMIUM_ODDS else BASIC_ODDS
	local odds: { [string]: number } = {}
	for i, weight in template do
		odds[toId(PET_NAMES[world][i])] = weight
	end
	-- Galaxy Rift's Void Egg hides the Secret pet: 1 in 100,000, taken from Common.
	if id == "VoidEgg" then
		odds[toId(PET_NAMES[5][6])] = 0.001
		odds[toId(PET_NAMES[5][1])] -= 0.001
	end
	eggs[id] =
		{ id = id, name = name, world = world, price = price, premium = premium, odds = odds }
end
GameConfig.Eggs = table.freeze(eggs)

-- Lucky meter (pity). Counted per player AND per premium egg, saved in their data.
GameConfig.Pity = table.freeze({
	epicAfter = 150, -- 150 hatches of one premium egg with no Epic+ -> next one is Epic
	legendaryAfter = 1_500, -- 1,500 with no Legendary -> next one is Legendary
})

function GameConfig.rarityRank(rarity: Rarity): number
	return table.find(RARITY_ORDER, rarity) or 1
end

-- Fusion: 5 of the same pet -> Golden, 5 Goldens -> Rainbow.
GameConfig.Fusion = table.freeze({
	countNeeded = 5,
	goldenMultiplier = 3,
	rainbowMultiplier = 10,
})

-- Rebirth: reset coins (keep pets) for a permanent coin boost.
GameConfig.Rebirth = table.freeze({
	baseCost = 1_000_000,
	costGrowth = 2.5,
	coinBoostPerRebirth = 0.5, -- +50% each
})

function GameConfig.rebirthCost(rebirths: number): number
	return math.floor(GameConfig.Rebirth.baseCost * GameConfig.Rebirth.costGrowth ^ rebirths)
end

function GameConfig.coinMultiplier(world: number, rebirths: number): number
	return GameConfig.Worlds[world].coinBoost
		* (1 + GameConfig.Rebirth.coinBoostPerRebirth * rebirths)
end

-- Server-only: roll one hatch. `rng` should be one Random.new() per server.
-- `pityByEgg` is the player's saved Lucky meters, keyed by egg id. Only this
-- egg's meter is read and updated (created on first premium hatch).
function GameConfig.rollEgg(eggId: string, rng: Random, pityByEgg: { [string]: Pity }): string
	local egg = GameConfig.Eggs[eggId]
	assert(egg, "unknown egg")

	local pity: Pity = pityByEgg[eggId] or { sinceEpic = 0, sinceLegendary = 0 }
	local forced: Rarity? = nil
	if egg.premium then
		if pity.sinceLegendary + 1 >= GameConfig.Pity.legendaryAfter then
			forced = "Legendary"
		elseif pity.sinceEpic + 1 >= GameConfig.Pity.epicAfter then
			forced = "Epic"
		end
	end

	local result: string
	if forced then
		result = toId(PET_NAMES[egg.world][table.find(RARITY_ORDER, forced) :: number])
	else
		local total = 0
		for _, w in egg.odds do
			total += w
		end
		local roll = rng:NextNumber() * total
		result = ""
		for petId, w in egg.odds do
			roll -= w
			if roll <= 0 then
				result = petId
				break
			end
		end
		if result == "" then
			result = toId(PET_NAMES[egg.world][1])
		end
	end

	if egg.premium then
		local rank = GameConfig.rarityRank(GameConfig.Pets[result].rarity)
		pity.sinceEpic = if rank >= GameConfig.rarityRank("Epic") then 0 else pity.sinceEpic + 1
		pity.sinceLegendary = if rank >= GameConfig.rarityRank("Legendary")
			then 0
			else pity.sinceLegendary + 1
		pityByEgg[eggId] = pity
	end
	return result
end

return table.freeze(GameConfig)
