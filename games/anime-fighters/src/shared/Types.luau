--!strict
-- Types that cross the client/server boundary: the saved profile and the
-- payloads the server sends to clients. Types are compile-time only; the
-- server still validates every value a client sends.

export type Rarity = "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary" | "Mythic"

export type Pity = {
	sinceEpic: number, -- gem summons since the last Epic or better
	sinceLegendary: number, -- gem summons since the last Legendary or better
}

-- One fighter the player owns. Several can share a fighterId (duplicates).
export type OwnedFighter = {
	uid: string,
	fighterId: string,
	stars: number, -- awakening stars, 0..AnimeConfig.Awaken.maxStars
}

export type Profile = {
	version: number,
	coins: number,
	gems: number,
	rebirths: number,
	unlockedWorlds: { number }, -- sorted world indices, always contains 1
	currentWorld: number,
	fighters: { [string]: OwnedFighter }, -- uid -> fighter
	nextUid: number,
	team: { string }, -- equipped uids, at most AnimeConfig.teamSlots(rebirths)
	pity: Pity,
	materials: { [string]: number }, -- materialId -> count
	stats: {
		summons: number,
		bossKills: number,
	},
}

-- Server -> client: small, sent on any currency/progress change.
export type StatsSnapshot = {
	coins: number,
	gems: number,
	rebirths: number,
	unlockedWorlds: { number },
	currentWorld: number,
	pity: Pity,
	materials: { [string]: number },
	teamPower: number,
	teamSlots: number,
	fighterCount: number,
}

-- Server -> client: sent when the inventory or team changes.
export type FightersSnapshot = {
	fighters: { OwnedFighter },
	team: { string },
}

export type SummonResult = {
	bannerId: string,
	results: { OwnedFighter }, -- in reveal order
}

export type BattlePhase = "Waves" | "Boss" | "Cleared" | "Failed" | "Ended"

export type EnemyRole = "Wave" | "Elite" | "MiniBoss" | "Boss"

export type AbilityId =
	"Rush"
	| "Split"
	| "Copy"
	| "ToadStomp"
	| "Charge"
	| "FireWall"
	| "HealOnce"
	| "Ranged"
	| "HealAllies"
	| "Rage"
	| "DodgeStance"

-- Timed effects an enemy ability puts on the fight, shown as HUD chips.
export type EffectId = "Stunned" | "Burned" | "Copied" | "Vulnerable" | "Dodge" | "Rage"
export type Effect = { id: EffectId, endsAt: number } -- endsAt 0 = until the enemy dies

export type BattleRewards = { coins: number, gems: number, material: string?, materialCount: number }

-- Server -> client: sent when the battle state changes (not every tick).
export type BattleState = {
	sessionId: number,
	world: number,
	phase: BattlePhase,
	wave: number, -- 1..AnimeConfig.Battle.waves (wave 10 = boss)
	enemyId: string, -- for picking a model: Assets/Enemies/<enemyId>
	enemyName: string,
	enemyRole: EnemyRole,
	enemyAbility: AbilityId?,
	enemySerial: number, -- changes whenever a new enemy steps up
	enemyHp: number,
	enemyMaxHp: number,
	enemiesLeft: number, -- alive enemies in this wave, including the current one
	effects: { Effect },
	bossEndsAt: number?, -- workspace:GetServerTimeNow() deadline during the boss wave
	auto: boolean,
	ultimateReadyAt: number, -- server time this player's Ultimate is ready
	hostUserId: number,
	partyUserIds: { number },
	rewards: BattleRewards?,
	event: string?, -- one-off ability callout, e.g. "Moon Demon healed!"
}

-- Hit flags (bitmask) in BattleHit.hits.
export type HitFlag = number -- 1 = crit, 2 = ultimate, 4 = miss

-- Server -> client (unreliable): one damage tick. Compact array per hit:
-- { userId, damage, flags }, plus the enemy's HP after the tick so a dropped
-- packet self-corrects.
export type BattleHit = {
	sessionId: number,
	enemySerial: number,
	enemyHp: number,
	hits: { { number } },
}

export type NotifyKind = "info" | "success" | "error"

return table.freeze({})
