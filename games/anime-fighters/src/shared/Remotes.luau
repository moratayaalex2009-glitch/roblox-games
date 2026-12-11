--!strict
-- The full list of remotes. The SERVER creates them at startup (server/Lib/Net);
-- the client only waits for them (client/Lib/Net). Adding a remote = one line here.
--
-- Client -> server remotes are requests. The server validates and rate-limits
-- every one of them and decides the outcome itself.

export type RemoteName =
	-- client -> server
	"Summon" -- (bannerId: string, count: 1 | 10)
	| "EquipFighter" -- (uid: string)
	| "UnequipFighter" -- (uid: string)
	| "EquipBest" -- ()
	| "ReleaseFighter" -- (uid: string)
	| "Awaken" -- (uid: string)
	| "UnlockWorld" -- (world: number)
	| "TravelWorld" -- (world: number)
	| "Rebirth" -- ()
	| "StartBattle" -- ()
	| "JoinBattle" -- (hostUserId: number)
	| "LeaveBattle" -- ()
	| "UseUltimate" -- ()
	| "SetAuto" -- (enabled: boolean)
	| "RequestSync" -- ()
	-- server -> client
	| "StatsSync" -- (Types.StatsSnapshot)
	| "FightersSync" -- (Types.FightersSnapshot)
	| "SummonResult" -- (Types.SummonResult)
	| "BattleState" -- (Types.BattleState)
	| "BattleHit" -- (Types.BattleHit) unreliable
	| "Notify" -- (message: string, kind: Types.NotifyKind)

local Remotes = {}

Remotes.FolderName = "Remotes"

Remotes.Reliable = table.freeze({
	"Summon",
	"EquipFighter",
	"UnequipFighter",
	"EquipBest",
	"ReleaseFighter",
	"Awaken",
	"UnlockWorld",
	"TravelWorld",
	"Rebirth",
	"StartBattle",
	"JoinBattle",
	"LeaveBattle",
	"UseUltimate",
	"SetAuto",
	"RequestSync",
	"StatsSync",
	"FightersSync",
	"SummonResult",
	"BattleState",
	"Notify",
} :: { RemoteName })

-- Loss-tolerant, high-frequency events. Each carries full state (enemy HP) so a
-- dropped packet self-corrects on the next one.
Remotes.Unreliable = table.freeze({
	"BattleHit",
} :: { RemoteName })

return table.freeze(Remotes)
