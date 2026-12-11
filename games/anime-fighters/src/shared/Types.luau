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

-- Server -> client: sent when the battle state changes (not every tick).
export type BattleState = {
	sessionId: number,
	world: number,
	phase: BattlePhase,
	wave: number, -- 1..wavesPerWorld (boss phase keeps the last wave number)
	enemyIndex: number, -- 1..enemiesPerWave within the wave, 1 for the boss
	enemyName: string,
	enemyHp: number,
	enemyMaxHp: number,
	bossEndsAt: number?, -- workspace:GetServerTimeNow() deadline during Boss phase
	auto: boolean,
	ultimateReadyAt: number, -- server time this player's Ultimate is ready
	hostUserId: number,
	partyUserIds: { number },
	rewards: { coins: number, gems: number, material: string?, materialCount: number }?,
}

-- Server -> client (unreliable): one damage tick. Compact array per hit:
-- { userId, damage, isCrit (1/0), isUltimate (1/0) }, plus the enemy's HP after.
export type BattleHit = {
	sessionId: number,
	enemyHp: number,
	hits: { { number } },
}

export type NotifyKind = "info" | "success" | "error"

return table.freeze({})
