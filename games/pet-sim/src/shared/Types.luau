--!strict
-- Shared types for the profile schema and remote payloads.
-- Types document intent only: the server still validates every remote argument.

export type PetTier = "Normal" | "Golden" | "Rainbow"

export type OwnedPet = {
	uid: string,
	petId: string,
	tier: PetTier,
}

export type Pity = {
	sinceEpic: number,
	sinceLegendary: number,
}

-- Lucky meters keyed by premium egg id (missing = 0/0).
export type PityByEgg = { [string]: Pity }

export type DailyQuest = {
	id: string,
	progress: number,
	goal: number,
	claimed: boolean,
}

export type DailyQuests = {
	day: number, -- os.time() // 86400 when these quests were rolled
	quests: { DailyQuest },
}

-- Saved per player. Must stay JSON-encodable (no Instances, no mixed tables).
export type Profile = {
	version: number,
	coins: number,
	gems: number,
	rebirths: number,
	unlockedWorlds: { number },
	currentWorld: number,
	pets: { OwnedPet },
	equipped: { string }, -- pet uids
	pity: PityByEgg,
	dailyQuests: DailyQuests,
	nextPetUid: number,
}

-- What the client is told about itself (server -> client only).
export type ClientState = {
	coins: number,
	gems: number,
	rebirths: number,
	unlockedWorlds: { number },
	currentWorld: number,
	pets: { OwnedPet },
	equipped: { string },
	pity: PityByEgg,
	teamPower: number,
	maxEquipped: number,
	inventoryCap: number,
}

export type ActionResult = {
	ok: boolean,
	message: string?,
}

export type HatchResult = {
	ok: boolean,
	message: string?,
	pets: { OwnedPet }?,
}

return nil
