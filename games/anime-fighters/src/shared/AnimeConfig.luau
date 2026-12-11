--!strict
-- AnimeConfig: every world, fighter, banner, boss and grind number in one place.
-- The server reads this to roll summons, check unlocks, run battles and pay
-- rewards. The client reads it only to SHOW info (names, odds, prices).
-- This file is replicated, so it is public: never put secrets here, and never
-- trust a client's copy of any number.
--
-- All fighters are original characters, only loosely inspired by anime
-- archetypes. Numbers are starting guesses: tune after playtests.

local Types = require(script.Parent.Types)

type Rarity = Types.Rarity
type Pity = Types.Pity

export type FighterDef = {
	id: string,
	name: string,
	world: number,
	rarity: Rarity,
	power: number, -- base power at 0 stars
}

export type OddsEntry = { fighterId: string, weight: number }

export type BannerDef = {
	id: string,
	name: string,
	world: number,
	currency: "gems" | "coins",
	cost1: number,
	cost10: number,
	fillsPity: boolean, -- gem banners count toward the Lucky meter
	odds: { OddsEntry }, -- ordered, weights in percent
}

export type BossDef = {
	name: string,
	hp: number,
	timeSeconds: number,
	gems: number,
	coins: number, -- before the rebirth coin multiplier
	materialChance: number, -- 0..1
	materialAmount: number,
}

export type WorldDef = {
	index: number,
	name: string,
	unlockCost: number, -- coins
	powerNeeded: number, -- team power gate
	material: { id: string, name: string }, -- awakening material dropped by this world's boss
	coinBase: number, -- coins per wave-enemy before scaling
	waveBaseHp: number, -- HP of a wave-1 enemy
	enemyNames: { string },
	boss: BossDef,
}

local AnimeConfig = {}

AnimeConfig.RarityOrder = table.freeze({ "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" } :: { Rarity })

AnimeConfig.RarityMultiplier = table.freeze({
	Common = 1,
	Uncommon = 2.5,
	Rare = 6,
	Epic = 15,
	Legendary = 50,
	Mythic = 200,
} :: { [Rarity]: number })

-- Base power per world. Roughly 7-8x per world, so old teams fall behind.
local WORLD_BASE_POWER = { 1, 8, 60, 450, 3_500 }

--------------------------------------------------------------------------------
-- Worlds
--------------------------------------------------------------------------------

AnimeConfig.Worlds = table.freeze({
	{
		index = 1,
		name = "Leaf Village",
		unlockCost = 0,
		powerNeeded = 0,
		material = { id = "LeafScroll", name = "Leaf Scroll" },
		coinBase = 10,
		waveBaseHp = 15,
		enemyNames = { "Rogue Genin", "Masked Bandit", "Puppet Thug" },
		boss = { name = "Fox Shade", hp = 20_000, timeSeconds = 90, gems = 10, coins = 1_000, materialChance = 0.35, materialAmount = 1 },
	},
	{
		index = 2,
		name = "Pirate Cove",
		unlockCost = 25_000,
		powerNeeded = 150,
		material = { id = "SeaPearl", name = "Sea Pearl" },
		coinBase = 120,
		waveBaseHp = 750,
		enemyNames = { "Marine Grunt", "Bounty Hunter", "Sea Brute" },
		boss = { name = "Admiral Frostbeard", hp = 170_000, timeSeconds = 105, gems = 15, coins = 12_000, materialChance = 0.35, materialAmount = 1 },
	},
	{
		index = 3,
		name = "Demon Forest",
		unlockCost = 400_000,
		powerNeeded = 2_000,
		material = { id = "MoonShard", name = "Moon Shard" },
		coinBase = 1_500,
		waveBaseHp = 10_000,
		enemyNames = { "Lesser Demon", "Spider Demon", "Drum Demon" },
		boss = { name = "Moon Demon", hp = 2_000_000, timeSeconds = 120, gems = 25, coins = 150_000, materialChance = 0.35, materialAmount = 1 },
	},
	{
		index = 4,
		name = "Spirit City",
		unlockCost = 6_000_000,
		powerNeeded = 25_000,
		material = { id = "SpiritRibbon", name = "Spirit Ribbon" },
		coinBase = 18_000,
		waveBaseHp = 125_000,
		enemyNames = { "Lost Hollow", "Curse Wisp", "Masked Hollow" },
		boss = { name = "Hollow King", hp = 25_000_000, timeSeconds = 150, gems = 35, coins = 1_800_000, materialChance = 0.35, materialAmount = 1 },
	},
	{
		index = 5,
		name = "Saiyan Planet",
		unlockCost = 100_000_000,
		powerNeeded = 300_000,
		material = { id = "KiCrystal", name = "Ki Crystal" },
		coinBase = 250_000,
		waveBaseHp = 1_500_000,
		enemyNames = { "Sprout Minion", "Armored Soldier", "Elite Guard" },
		boss = { name = "Tyrant Emperor", hp = 300_000_000, timeSeconds = 180, gems = 50, coins = 25_000_000, materialChance = 0.35, materialAmount = 1 },
	},
} :: { WorldDef })

AnimeConfig.WorldCount = #AnimeConfig.Worlds

-- materialId -> world index, for validation and UI.
local materialWorld: { [string]: number } = {}
for _, world in AnimeConfig.Worlds do
	materialWorld[world.material.id] = world.index
end
AnimeConfig.MaterialWorld = table.freeze(materialWorld)

--------------------------------------------------------------------------------
-- Fighters (per world, in rarity order; world 5 adds the Mythic secret)
--------------------------------------------------------------------------------

local FIGHTER_NAMES: { { string } } = {
	{ "Genin Kid", "Shadow Twin", "Fox Boy", "Copy Sensei", "Toad Sage" },
	{ "Deckhand", "Navigator", "Stretch Captain", "Three-Blade", "Fire Fist" },
	{ "Corps Recruit", "Boar Mask", "Water Blade", "Flame Pillar", "Moon Demon" },
	{ "Spirit Intern", "Cat Spirit", "Pink Brawler", "Hollow Captain", "Blindfold Sensei" },
	{ "Bald Monk", "Green Sage", "Spiky Prince", "Golden Warrior", "Silver Instinct", "Glitch Kami" },
}

-- "Three-Blade" -> "ThreeBlade". Ids are saved in player data: never rename one
-- without a DataService migration.
local function toId(name: string): string
	return (string.gsub(name, "[^%w]", ""))
end

local fighters: { [string]: FighterDef } = {}
local fighterIdByWorldRarity: { [number]: { [Rarity]: string } } = {}
for world, names in FIGHTER_NAMES do
	fighterIdByWorldRarity[world] = {}
	for i, name in names do
		local rarity = AnimeConfig.RarityOrder[i]
		local id = toId(name)
		assert(fighters[id] == nil, `duplicate fighter id {id}`)
		fighters[id] = {
			id = id,
			name = name,
			world = world,
			rarity = rarity,
			power = WORLD_BASE_POWER[world] * AnimeConfig.RarityMultiplier[rarity],
		}
		fighterIdByWorldRarity[world][rarity] = id
	end
end
AnimeConfig.Fighters = table.freeze(fighters)

function AnimeConfig.fighterIdFor(world: number, rarity: Rarity): string?
	local byRarity = fighterIdByWorldRarity[world]
	return if byRarity then byRarity[rarity] else nil
end

AnimeConfig.StarterFighterId = "GeninKid"

--------------------------------------------------------------------------------
-- Awakening: +1 star = +20% power. Costs world materials + duplicate copies
-- (same fighterId, not equipped). Index = the star you are buying.
--------------------------------------------------------------------------------

AnimeConfig.Awaken = table.freeze({
	maxStars = 5,
	powerPerStar = 0.2,
	costs = table.freeze({
		{ materials = 1, duplicates = 1 },
		{ materials = 2, duplicates = 1 },
		{ materials = 3, duplicates = 1 },
		{ materials = 4, duplicates = 2 },
		{ materials = 5, duplicates = 2 },
	}),
})

function AnimeConfig.awakenCost(currentStars: number): { materials: number, duplicates: number }?
	return AnimeConfig.Awaken.costs[currentStars + 1]
end

function AnimeConfig.fighterPower(fighterId: string, stars: number): number
	local def = AnimeConfig.Fighters[fighterId]
	if not def then
		return 0
	end
	return def.power * (1 + AnimeConfig.Awaken.powerPerStar * stars)
end

-- Sum of equipped fighters' power. Server value is authoritative; the client
-- may call this only to preview.
function AnimeConfig.teamPower(fighters: { [string]: Types.OwnedFighter }, team: { string }): number
	local total = 0
	for _, uid in team do
		local owned = fighters[uid]
		if owned then
			total += AnimeConfig.fighterPower(owned.fighterId, owned.stars)
		end
	end
	return total
end

--------------------------------------------------------------------------------
-- Team slots: 3 to start, +1 at each rebirth milestone.
--------------------------------------------------------------------------------

AnimeConfig.Team = table.freeze({
	baseSlots = 3,
	extraSlotAtRebirths = table.freeze({ 1, 3, 6 }),
})

function AnimeConfig.teamSlots(rebirths: number): number
	local slots = AnimeConfig.Team.baseSlots
	for _, needed in AnimeConfig.Team.extraSlotAtRebirths do
		if rebirths >= needed then
			slots += 1
		end
	end
	return slots
end

--------------------------------------------------------------------------------
-- Summon banners: one gem banner and one coin banner per world.
--------------------------------------------------------------------------------

AnimeConfig.Summon = table.freeze({
	inventoryCap = 200,
	gemCost1 = 50,
	gemCost10 = 450,
	coinCost1 = { 200, 3_000, 45_000, 700_000, 10_000_000 },
	coinTenMultiplier = 9, -- x10 costs 9x a single
	startingGems = 100,
})

-- Lucky meter (pity). Counted on gem summons only, saved per player.
AnimeConfig.Pity = table.freeze({
	epicAfter = 150, -- 150 gem summons with no Epic+ -> next one is Epic
	legendaryAfter = 1_500, -- 1,500 with no Legendary+ -> next one is Legendary
})

local GEM_ODDS = { 60, 28, 9, 2.8, 0.2 }
local COIN_ODDS = { 75, 20, 4.5, 0.5 } -- no Legendary from coins
local MYTHIC_ODDS = 0.001 -- 1 in 100,000, taken from Common (world 5 gem banner only)

local banners: { [string]: BannerDef } = {}
local bannerOrder: { string } = {}
for world = 1, #FIGHTER_NAMES do
	local worldName = AnimeConfig.Worlds[world].name
	for _, currency in { "gems", "coins" } :: { "gems" | "coins" } do
		local isGem = currency == "gems"
		local template = if isGem then GEM_ODDS else COIN_ODDS
		local odds: { OddsEntry } = {}
		for i, weight in template do
			table.insert(odds, { fighterId = toId(FIGHTER_NAMES[world][i]), weight = weight })
		end
		if isGem and world == 5 then
			odds[1].weight -= MYTHIC_ODDS
			table.insert(odds, { fighterId = toId(FIGHTER_NAMES[5][6]), weight = MYTHIC_ODDS })
		end
		local cost1 = if isGem then AnimeConfig.Summon.gemCost1 else AnimeConfig.Summon.coinCost1[world]
		local cost10 = if isGem then AnimeConfig.Summon.gemCost10 else cost1 * AnimeConfig.Summon.coinTenMultiplier
		local id = `W{world}_{if isGem then "Gems" else "Coins"}`
		banners[id] = table.freeze({
			id = id,
			name = `{worldName} {if isGem then "Summon" else "Coin Summon"}`,
			world = world,
			currency = currency,
			cost1 = cost1,
			cost10 = cost10,
			fillsPity = isGem,
			odds = table.freeze(odds),
		})
		table.insert(bannerOrder, id)
	end
end
AnimeConfig.Banners = table.freeze(banners)
AnimeConfig.BannerOrder = table.freeze(bannerOrder)

local function rarityRank(rarity: Rarity): number
	return table.find(AnimeConfig.RarityOrder, rarity) :: number
end
AnimeConfig.rarityRank = rarityRank

-- SERVER ONLY in practice: roll one summon. `rng` is one Random.new() per server.
-- `pity` is the player's saved Lucky meter and is updated in place for gem banners.
-- Returns the fighterId rolled.
function AnimeConfig.rollSummon(bannerId: string, rng: Random, pity: Pity): string
	local banner = AnimeConfig.Banners[bannerId]
	assert(banner, "unknown banner")

	local forced: Rarity? = nil
	if banner.fillsPity then
		if pity.sinceLegendary + 1 >= AnimeConfig.Pity.legendaryAfter then
			forced = "Legendary"
		elseif pity.sinceEpic + 1 >= AnimeConfig.Pity.epicAfter then
			forced = "Epic"
		end
	end

	local result: string? = nil
	if forced then
		result = AnimeConfig.fighterIdFor(banner.world, forced)
	else
		local total = 0
		for _, entry in banner.odds do
			total += entry.weight
		end
		local roll = rng:NextNumber() * total
		for _, entry in banner.odds do
			roll -= entry.weight
			if roll <= 0 then
				result = entry.fighterId
				break
			end
		end
	end
	local fighterId = result or banner.odds[1].fighterId

	if banner.fillsPity then
		local rank = rarityRank(AnimeConfig.Fighters[fighterId].rarity)
		pity.sinceEpic = if rank >= rarityRank("Epic") then 0 else pity.sinceEpic + 1
		pity.sinceLegendary = if rank >= rarityRank("Legendary") then 0 else pity.sinceLegendary + 1
	end
	return fighterId
end

--------------------------------------------------------------------------------
-- Battle: the server runs waves then a boss. Damage comes from team power only.
--------------------------------------------------------------------------------

AnimeConfig.Battle = table.freeze({
	tickSeconds = 0.5,
	damagePerPower = 2, -- damage per tick = teamPower * this
	critChance = 0.1,
	critMultiplier = 3,
	ultimateMultiplier = 10, -- Ultimate = 10x a normal (non-crit) hit
	ultimateCooldown = 20, -- seconds, enforced on the server
	wavesPerWorld = 10,
	enemiesPerWave = 3,
	waveHpGrowth = 1.3, -- each wave's enemies have 1.3x the HP of the last
	waveCoinGrowth = 0.15, -- +15% wave coins per wave
	waveBreakSeconds = 1,
	maxPartySize = 4,
	autoRestartSeconds = 3,
})

function AnimeConfig.enemyHp(world: number, wave: number): number
	local def = AnimeConfig.Worlds[world]
	return math.floor(def.waveBaseHp * AnimeConfig.Battle.waveHpGrowth ^ (wave - 1))
end

function AnimeConfig.enemyName(world: number, wave: number, enemyIndex: number): string
	local names = AnimeConfig.Worlds[world].enemyNames
	return names[((wave + enemyIndex - 2) % #names) + 1]
end

-- Coins for clearing one wave, before the rebirth multiplier.
function AnimeConfig.waveCoins(world: number, wave: number): number
	local def = AnimeConfig.Worlds[world]
	local b = AnimeConfig.Battle
	return math.floor(def.coinBase * b.enemiesPerWave * (1 + b.waveCoinGrowth * (wave - 1)))
end

function AnimeConfig.boss(world: number): BossDef
	return AnimeConfig.Worlds[world].boss
end

--------------------------------------------------------------------------------
-- Rebirth: reset coins (keep fighters, worlds, gems) for +50% coins forever.
--------------------------------------------------------------------------------

AnimeConfig.Rebirth = table.freeze({
	baseCost = 1_000_000,
	costGrowth = 2.5,
	coinBoostPerRebirth = 0.5,
})

function AnimeConfig.rebirthCost(rebirths: number): number
	return math.floor(AnimeConfig.Rebirth.baseCost * AnimeConfig.Rebirth.costGrowth ^ rebirths)
end

function AnimeConfig.coinMultiplier(rebirths: number): number
	return 1 + AnimeConfig.Rebirth.coinBoostPerRebirth * rebirths
end

return table.freeze(AnimeConfig)
