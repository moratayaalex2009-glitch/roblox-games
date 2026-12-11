--!strict
-- AnimeConfig: every world, fighter, enemy, banner, boss and grind number in
-- one place. The server reads this to roll summons, check unlocks, run battles
-- and pay rewards. The client reads it only to SHOW info (names, odds, prices).
-- This file is replicated, so it is public: never put secrets here, and never
-- trust a client's copy of any number.
--
-- All fighters are original characters, only loosely inspired by anime
-- archetypes. Numbers are starting guesses: tune after playtests.

local Types = require(script.Parent.Types)

type Rarity = Types.Rarity
type Pity = Types.Pity
type EnemyRole = Types.EnemyRole
type AbilityId = Types.AbilityId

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

-- One enemy type. Worlds 1, 3 and 5 list hand-made enemies (corrupted versions
-- of their own fighters); worlds 2 and 4 use generic scaling enemies for now.
export type EnemyDef = {
	id: string,
	name: string,
	role: EnemyRole,
	hp: number,
	ability: AbilityId?,
}

export type BossRewards = {
	timeSeconds: number, -- boss wave timer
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
	coinBase: number, -- wave coins per enemy slot before scaling
	-- Hand-made enemies (one Wave, one Elite, one MiniBoss, one Boss). When nil,
	-- the world uses generic enemies: `genericNames` with `genericBaseHp` scaling.
	enemies: { EnemyDef }?,
	genericNames: { string }?,
	genericBaseHp: number?,
	boss: EnemyDef, -- the wave-10 boss
	rewards: BossRewards,
}

-- One enemy in a wave, as the server spawns it.
export type EnemySpawn = {
	id: string,
	name: string,
	role: EnemyRole,
	hp: number,
	ability: AbilityId?,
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
-- Enemy abilities. All run on the server (BattleService). There is no team HP:
-- abilities act on the team's damage output (stun, burn, miss, resist) or on
-- the enemies themselves (split, heal). Numbers here; logic in BattleService.
--------------------------------------------------------------------------------

AnimeConfig.Abilities = table.freeze({
	-- Wave enemies come in groups of 5 instead of 3.
	Rush = table.freeze({ groupSize = 5, text = "Rushes in groups of 5" }),
	-- Below 50% HP, a clone with the same HP joins the wave (once).
	Split = table.freeze({ threshold = 0.5, text = "Splits in two below half HP" }),
	-- Every 10s, copies your strongest fighter: that fighter deals no damage for 3s.
	Copy = table.freeze({ interval = 10, duration = 3, text = "Copies your strongest fighter's attack" }),
	-- Every 20s, knocks the team back: no normal hits for 1.5s.
	ToadStomp = table.freeze({ interval = 20, duration = 1.5, text = "Toad Stomp knocks your team back" }),
	-- Every 10s, charges (team stunned 1s), then takes 2x damage for 3s.
	Charge = table.freeze({ interval = 10, windup = 1, duration = 3, multiplier = 2, text = "Charges, then takes 2x damage" }),
	-- Every 15s, a fire wall burns the team: half damage for 5s.
	FireWall = table.freeze({ interval = 15, duration = 5, multiplier = 0.5, text = "Fire wall burns your team" }),
	-- Once, at 50% HP, heals 10% of max HP.
	HealOnce = table.freeze({ threshold = 0.5, fraction = 0.1, text = "Heals 10% once at half HP" }),
	-- Fights from range: normal hits deal 80% (Ultimates hit in full).
	Ranged = table.freeze({ multiplier = 0.8, text = "Ranged: normal hits deal 80%" }),
	-- Every 8s while alive, heals every OTHER enemy in the wave 5% of their max HP.
	HealAllies = table.freeze({ interval = 8, fraction = 0.05, text = "Heals nearby enemies" }),
	-- Below 30% HP its power doubles: your hits deal half.
	Rage = table.freeze({ threshold = 0.3, multiplier = 0.5, text = "2x power below 30% HP" }),
	-- Every 25s, Dodge Stance for 5s: 30% of hits miss (Ultimates never miss).
	DodgeStance = table.freeze({ interval = 25, duration = 5, missChance = 0.3, text = "Dodge Stance: 30% misses" }),
})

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
		enemies = {
			{ id = "RogueGenin", name = "Rogue Genin", role = "Wave", hp = 50, ability = "Rush" },
			{ id = "ShadowTwinClone", name = "Shadow Twin Clone", role = "Elite", hp = 400, ability = "Split" },
			{ id = "CorruptedCopySensei", name = "Corrupted Copy Sensei", role = "MiniBoss", hp = 3_000, ability = "Copy" },
		},
		boss = { id = "CorruptedToadSage", name = "Corrupted Toad Sage", role = "Boss", hp = 25_000, ability = "ToadStomp" },
		rewards = { timeSeconds = 120, gems = 10, coins = 5_000, materialChance = 0.05, materialAmount = 1 },
	},
	{
		index = 2,
		name = "Pirate Cove",
		unlockCost = 25_000,
		powerNeeded = 150,
		material = { id = "SeaPearl", name = "Sea Pearl" },
		coinBase = 120,
		genericNames = { "Marine Grunt", "Bounty Hunter", "Sea Brute" },
		genericBaseHp = 750,
		boss = { id = "AdmiralFrostbeard", name = "Admiral Frostbeard", role = "Boss", hp = 220_000 },
		rewards = { timeSeconds = 120, gems = 15, coins = 15_000, materialChance = 0.03, materialAmount = 1 },
	},
	{
		index = 3,
		name = "Demon Forest",
		unlockCost = 400_000,
		powerNeeded = 2_000,
		material = { id = "MoonShard", name = "Moon Shard" },
		coinBase = 1_500,
		enemies = {
			{ id = "LostRecruit", name = "Lost Recruit", role = "Wave", hp = 25_000 },
			{ id = "BoarMaskBrute", name = "Boar Mask Brute", role = "Elite", hp = 150_000, ability = "Charge" },
			{ id = "CorruptedFlamePillar", name = "Corrupted Flame Pillar", role = "MiniBoss", hp = 600_000, ability = "FireWall" },
		},
		boss = { id = "MoonDemon", name = "Moon Demon", role = "Boss", hp = 2_000_000, ability = "HealOnce" },
		rewards = { timeSeconds = 120, gems = 25, coins = 40_000, materialChance = 0.02, materialAmount = 1 },
	},
	{
		index = 4,
		name = "Spirit City",
		unlockCost = 6_000_000,
		powerNeeded = 25_000,
		material = { id = "SpiritRibbon", name = "Spirit Ribbon" },
		coinBase = 18_000,
		genericNames = { "Lost Hollow", "Curse Wisp", "Masked Hollow" },
		genericBaseHp = 125_000,
		boss = { id = "HollowKing", name = "Hollow King", role = "Boss", hp = 35_000_000 },
		rewards = { timeSeconds = 150, gems = 50, coins = 1_400_000, materialChance = 0.015, materialAmount = 1 },
	},
	{
		index = 5,
		name = "Saiyan Planet",
		unlockCost = 100_000_000,
		powerNeeded = 300_000,
		material = { id = "SaiyanCore", name = "Saiyan Core" },
		coinBase = 250_000,
		enemies = {
			{ id = "RogueMonk", name = "Rogue Monk", role = "Wave", hp = 4_000_000, ability = "Ranged" },
			{ id = "CorruptedGreenSage", name = "Corrupted Green Sage", role = "Elite", hp = 25_000_000, ability = "HealAllies" },
			{ id = "SpikyPrince", name = "Spiky Prince", role = "MiniBoss", hp = 120_000_000, ability = "Rage" },
		},
		boss = { id = "CorruptedSilverInstinct", name = "Corrupted Silver Instinct", role = "Boss", hp = 600_000_000, ability = "DodgeStance" },
		rewards = { timeSeconds = 180, gems = 100, coins = 50_000_000, materialChance = 0.01, materialAmount = 1 },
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

local function rarityRank(rarity: Rarity): number
	return table.find(AnimeConfig.RarityOrder, rarity) :: number
end
AnimeConfig.rarityRank = rarityRank

--------------------------------------------------------------------------------
-- Awakening: +1 star = +20% power. Costs world materials + duplicate copies
-- (same fighterId, not equipped). Index = the star you are buying.
--------------------------------------------------------------------------------

AnimeConfig.Awaken = table.freeze({
	maxStars = 5,
	powerPerStar = 0.2,
	costs = table.freeze({
		{ materials = 1, duplicates = 1 },
		{ materials = 1, duplicates = 1 },
		{ materials = 2, duplicates = 1 },
		{ materials = 2, duplicates = 2 },
		{ materials = 3, duplicates = 2 },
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

-- Power of the single strongest equipped fighter (used by the Copy ability).
function AnimeConfig.strongestFighterPower(fighters: { [string]: Types.OwnedFighter }, team: { string }): number
	local best = 0
	for _, uid in team do
		local owned = fighters[uid]
		if owned then
			best = math.max(best, AnimeConfig.fighterPower(owned.fighterId, owned.stars))
		end
	end
	return best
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
	coinCost1 = table.freeze({ 200, 3_000, 45_000, 700_000, 10_000_000 }),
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
-- Battle: waves 1-9 of regular enemies (wave 5 adds the Mini-boss), wave 10 is
-- the timed Boss. Damage comes from server-side team power only.
--------------------------------------------------------------------------------

AnimeConfig.Battle = table.freeze({
	tickSeconds = 0.5,
	damagePerPower = 2, -- damage per tick = teamPower * this
	critChance = 0.1,
	critMultiplier = 3,
	ultimateMultiplier = 10, -- Ultimate = 10x a normal (non-crit) hit
	ultimateCooldown = 20, -- seconds, enforced on the server
	waves = 10, -- wave 10 is the boss
	miniBossWave = 5,
	groupSize = 3, -- regular enemies per wave (Rush overrides)
	genericHpGrowth = 1.3, -- generic worlds: each wave's enemies have 1.3x HP
	waveCoinGrowth = 0.15, -- +15% wave coins per wave
	waveBreakSeconds = 1,
	maxPartySize = 4,
	autoRestartSeconds = 3,
})

local function findRole(enemies: { EnemyDef }, role: EnemyRole): EnemyDef?
	for _, def in enemies do
		if def.role == role then
			return def
		end
	end
	return nil
end

local function spawnOf(def: EnemyDef): EnemySpawn
	return { id = def.id, name = def.name, role = def.role, hp = def.hp, ability = def.ability }
end

-- Elites per wave for hand-made worlds: 0,1,1,1,2,2,2,3,3 for waves 1..9.
local function eliteCount(wave: number): number
	return (wave + 1) // 3
end

-- The ordered list of enemies for one wave. Shared so the client can preview
-- a wave; the server's copy is the one that counts.
function AnimeConfig.wavePlan(world: number, wave: number): { EnemySpawn }
	local def = AnimeConfig.Worlds[world]
	local B = AnimeConfig.Battle
	if wave >= B.waves then
		return { spawnOf(def.boss) }
	end

	local plan: { EnemySpawn } = {}
	local enemies = def.enemies
	if enemies then
		local regular = findRole(enemies, "Wave")
		local elite = findRole(enemies, "Elite")
		local mini = findRole(enemies, "MiniBoss")
		if regular then
			local count = if regular.ability == "Rush" then AnimeConfig.Abilities.Rush.groupSize else B.groupSize
			for _ = 1, count do
				table.insert(plan, spawnOf(regular))
			end
		end
		if elite then
			-- Spread elites through the wave instead of stacking them at the end.
			local elites = eliteCount(wave)
			for i = 1, elites do
				local at = math.clamp(math.floor(i * (#plan + 1) / (elites + 1)) + i, 1, #plan + 1)
				table.insert(plan, at, spawnOf(elite))
			end
		end
		if mini and wave == B.miniBossWave then
			table.insert(plan, spawnOf(mini))
		end
	else
		local names = def.genericNames or { "Enemy" }
		local hp = math.floor((def.genericBaseHp or 10) * B.genericHpGrowth ^ (wave - 1))
		for i = 1, B.groupSize do
			local name = names[((wave + i - 2) % #names) + 1]
			table.insert(plan, { id = toId(name), name = name, role = "Wave", hp = hp, ability = nil })
		end
	end
	return plan
end

-- Coins for clearing one wave (1..9), before the rebirth multiplier.
function AnimeConfig.waveCoins(world: number, wave: number): number
	local def = AnimeConfig.Worlds[world]
	local b = AnimeConfig.Battle
	return math.floor(def.coinBase * b.groupSize * (1 + b.waveCoinGrowth * (wave - 1)))
end

function AnimeConfig.abilityText(ability: AbilityId?): string?
	if not ability then
		return nil
	end
	local entry = (AnimeConfig.Abilities :: any)[ability]
	return if entry then entry.text else nil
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
