--!strict
-- BattleService: the server runs every fight. A session belongs to a host and
-- can hold up to 4 party members in the same world. Each 0.5s tick, every
-- member deals damage from their OWN server-side team power (10% crit for 3x).
-- Ultimate deals 10x a normal hit on a server cooldown. 10 waves of 3 enemies,
-- then a timed boss. The client never sends damage, hits or kills: it can only
-- start, join, leave, toggle Auto and request an Ultimate.
--
-- Enemies are pure server state. Clients render enemy models locally from the
-- BattleState they receive (see client/Controllers/BattleController).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local Guard = require(script.Parent.Parent.Lib.Guard)
local DataService = require(script.Parent.DataService)

type BattlePhase = Types.BattlePhase
type Rewards = { coins: number, gems: number, material: string?, materialCount: number }

type Participant = {
	player: Player,
	ultimateReadyAt: number,
}

type Session = {
	id: number,
	host: Player,
	world: number,
	participants: { Participant },
	phase: BattlePhase,
	wave: number,
	enemyIndex: number,
	enemyName: string,
	enemyHp: number,
	enemyMaxHp: number,
	bossEndsAt: number?,
	pauseUntil: number,
	auto: boolean,
	restartAt: number?,
}

local B = AnimeConfig.Battle

local BattleService = {}

local rng = Random.new()
local sessions: { [number]: Session } = {}
local sessionOf: { [Player]: Session } = {}
local nextSessionId = 1

local function now(): number
	return workspace:GetServerTimeNow()
end

--------------------------------------------------------------------------------
-- Replication
--------------------------------------------------------------------------------

local function partyUserIds(session: Session): { number }
	local ids: { number } = {}
	for _, p in session.participants do
		table.insert(ids, p.player.UserId)
	end
	return ids
end

local function stateFor(session: Session, participant: Participant, rewards: Rewards?): Types.BattleState
	return {
		sessionId = session.id,
		world = session.world,
		phase = session.phase,
		wave = session.wave,
		enemyIndex = session.enemyIndex,
		enemyName = session.enemyName,
		enemyHp = session.enemyHp,
		enemyMaxHp = session.enemyMaxHp,
		bossEndsAt = session.bossEndsAt,
		auto = session.auto,
		ultimateReadyAt = participant.ultimateReadyAt,
		hostUserId = session.host.UserId,
		partyUserIds = partyUserIds(session),
		rewards = rewards,
	}
end

local function broadcastState(session: Session, rewardsByPlayer: { [Player]: Rewards }?)
	for _, p in session.participants do
		local rewards = if rewardsByPlayer then rewardsByPlayer[p.player] else nil
		Net.fire(p.player, "BattleState", stateFor(session, p, rewards))
	end
end

local function sendEnded(player: Player, session: Session)
	local ended: Types.BattleState = {
		sessionId = session.id,
		world = session.world,
		phase = "Ended",
		wave = session.wave,
		enemyIndex = session.enemyIndex,
		enemyName = session.enemyName,
		enemyHp = 0,
		enemyMaxHp = session.enemyMaxHp,
		bossEndsAt = nil,
		auto = false,
		ultimateReadyAt = 0,
		hostUserId = session.host.UserId,
		partyUserIds = {},
		rewards = nil,
	}
	Net.fire(player, "BattleState", ended)
end

-- Attributes let other clients show "Join <name>" buttons. Public by design.
local function setHostAttributes(session: Session, hosting: boolean)
	session.host:SetAttribute("BattleHosting", if hosting then session.world else nil)
	session.host:SetAttribute("BattlePartySize", if hosting then #session.participants else nil)
end

--------------------------------------------------------------------------------
-- Session lifecycle
--------------------------------------------------------------------------------

local function setEnemy(session: Session)
	if session.phase == "Boss" then
		local boss = AnimeConfig.boss(session.world)
		session.enemyName = boss.name
		session.enemyMaxHp = boss.hp
	else
		session.enemyName = AnimeConfig.enemyName(session.world, session.wave, session.enemyIndex)
		session.enemyMaxHp = AnimeConfig.enemyHp(session.world, session.wave)
	end
	session.enemyHp = session.enemyMaxHp
end

local function resetRun(session: Session)
	session.phase = "Waves"
	session.wave = 1
	session.enemyIndex = 1
	session.bossEndsAt = nil
	session.restartAt = nil
	session.pauseUntil = now() + B.waveBreakSeconds
	setEnemy(session)
end

local function destroySession(session: Session)
	setHostAttributes(session, false)
	for _, p in session.participants do
		if sessionOf[p.player] == session then
			sessionOf[p.player] = nil
		end
	end
	table.clear(session.participants)
	sessions[session.id] = nil
end

local function removeParticipant(player: Player)
	local session = sessionOf[player]
	if not session then
		return
	end
	sessionOf[player] = nil
	for i, p in session.participants do
		if p.player == player then
			table.remove(session.participants, i)
			break
		end
	end
	sendEnded(player, session)

	if #session.participants == 0 then
		destroySession(session)
		return
	end
	if session.host == player then
		setHostAttributes(session, false)
		session.host = session.participants[1].player
	end
	setHostAttributes(session, true)
	broadcastState(session)
end

function BattleService.leave(player: Player)
	removeParticipant(player)
end

function BattleService.isInBattle(player: Player): boolean
	return sessionOf[player] ~= nil
end

--------------------------------------------------------------------------------
-- Combat
--------------------------------------------------------------------------------

local function baseHit(player: Player): number
	local profile = DataService.get(player)
	if not profile then
		return 0
	end
	return AnimeConfig.teamPower(profile.fighters, profile.team) * B.damagePerPower
end

local function grantCoins(player: Player, amount: number): number
	local profile = DataService.get(player)
	if not profile then
		return 0
	end
	local coins = math.floor(amount * AnimeConfig.coinMultiplier(profile.rebirths))
	profile.coins += coins
	DataService.markDirty(player, "stats")
	return coins
end

local function finish(session: Session, phase: "Cleared" | "Failed", rewardsByPlayer: { [Player]: Rewards }?)
	session.phase = phase
	session.bossEndsAt = nil
	if session.auto then
		session.restartAt = now() + B.autoRestartSeconds
		broadcastState(session, rewardsByPlayer)
	else
		broadcastState(session, rewardsByPlayer)
		-- Without Auto the run is over: the client shows results + a Fight button.
		destroySession(session)
	end
end

local function clearBoss(session: Session)
	local boss = AnimeConfig.boss(session.world)
	local material = AnimeConfig.Worlds[session.world].material
	local rewardsByPlayer: { [Player]: Rewards } = {}
	for _, p in session.participants do
		local profile = DataService.get(p.player)
		if profile then
			local coins = grantCoins(p.player, boss.coins)
			profile.gems += boss.gems
			profile.stats.bossKills += 1
			local dropped = rng:NextNumber() < boss.materialChance
			if dropped then
				profile.materials[material.id] = (profile.materials[material.id] or 0) + boss.materialAmount
			end
			rewardsByPlayer[p.player] = {
				coins = coins,
				gems = boss.gems,
				material = if dropped then material.name else nil,
				materialCount = if dropped then boss.materialAmount else 0,
			}
			DataService.markDirty(p.player, "stats")
		end
	end
	finish(session, "Cleared", rewardsByPlayer)
end

local function onEnemyDefeated(session: Session)
	if session.phase == "Boss" then
		clearBoss(session)
		return
	end
	if session.enemyIndex < B.enemiesPerWave then
		session.enemyIndex += 1
		setEnemy(session)
		broadcastState(session)
		return
	end

	-- Wave cleared: pay everyone in the party.
	local coins = AnimeConfig.waveCoins(session.world, session.wave)
	for _, p in session.participants do
		grantCoins(p.player, coins)
	end
	session.enemyIndex = 1
	session.pauseUntil = now() + B.waveBreakSeconds
	if session.wave < B.wavesPerWorld then
		session.wave += 1
	else
		session.phase = "Boss"
		session.bossEndsAt = session.pauseUntil + AnimeConfig.boss(session.world).timeSeconds
	end
	setEnemy(session)
	broadcastState(session)
end

-- Applies hits, replicates them, and resolves a kill. Returns nothing; all
-- numbers come from the server.
local function applyHits(session: Session, hits: { { number } }, total: number)
	if #hits == 0 then
		return
	end
	session.enemyHp = math.max(0, session.enemyHp - total)
	local payload: Types.BattleHit = { sessionId = session.id, enemyHp = session.enemyHp, hits = hits }
	for _, p in session.participants do
		Net.fireUnreliable(p.player, "BattleHit", payload)
	end
	if session.enemyHp <= 0 then
		onEnemyDefeated(session)
	end
end

local function ultimateHit(p: Participant, t: number): number
	p.ultimateReadyAt = t + B.ultimateCooldown
	return math.floor(baseHit(p.player) * B.ultimateMultiplier)
end

local function tickSession(session: Session, t: number)
	if session.phase == "Cleared" or session.phase == "Failed" then
		if session.restartAt and t >= session.restartAt then
			resetRun(session)
			broadcastState(session)
		end
		return
	end
	if t < session.pauseUntil then
		return
	end
	if session.phase == "Boss" and session.bossEndsAt and t >= session.bossEndsAt then
		finish(session, "Failed", nil)
		return
	end

	local hits: { { number } } = {}
	local total = 0
	local ultimateUsed = false
	for _, p in session.participants do
		local base = baseHit(p.player)
		if base > 0 then
			local crit = rng:NextNumber() < B.critChance
			local damage = math.max(1, math.floor(base * (if crit then B.critMultiplier else 1)))
			total += damage
			table.insert(hits, { p.player.UserId, damage, if crit then 1 else 0, 0 })
			if session.auto and t >= p.ultimateReadyAt then
				local ult = ultimateHit(p, t)
				total += ult
				ultimateUsed = true
				table.insert(hits, { p.player.UserId, ult, 0, 1 })
			end
		end
	end
	applyHits(session, hits, total)
	if ultimateUsed and sessions[session.id] and session.phase ~= "Cleared" then
		broadcastState(session) -- new Ultimate cooldowns
	end
end

--------------------------------------------------------------------------------
-- Remote handlers
--------------------------------------------------------------------------------

local function onStart(player: Player)
	local profile = DataService.get(player)
	if not profile or sessionOf[player] then
		return
	end
	if AnimeConfig.teamPower(profile.fighters, profile.team) <= 0 then
		Net.notify(player, "Equip a fighter first.", "error")
		return
	end
	local session: Session = {
		id = nextSessionId,
		host = player,
		world = profile.currentWorld,
		participants = { { player = player, ultimateReadyAt = now() } },
		phase = "Waves",
		wave = 1,
		enemyIndex = 1,
		enemyName = "",
		enemyHp = 0,
		enemyMaxHp = 0,
		bossEndsAt = nil,
		pauseUntil = 0,
		auto = false,
		restartAt = nil,
	}
	nextSessionId += 1
	sessions[session.id] = session
	sessionOf[player] = session
	resetRun(session)
	setHostAttributes(session, true)
	broadcastState(session)
end

local function onJoin(player: Player, hostArg: unknown)
	local hostUserId = Guard.int(hostArg, 1, 2 ^ 53)
	local profile = DataService.get(player)
	if not hostUserId or not profile or sessionOf[player] then
		return
	end
	local host = Players:GetPlayerByUserId(hostUserId)
	local session = if host then sessionOf[host] else nil
	if not session or session.host ~= host then
		Net.notify(player, "That battle has ended.", "error")
		return
	end
	if session.world ~= profile.currentWorld then
		Net.notify(player, "Travel to that world to join.", "error")
		return
	end
	-- Joining is only allowed during waves, so nobody leeches a nearly-dead boss.
	if session.phase ~= "Waves" or #session.participants >= B.maxPartySize then
		Net.notify(player, "That party can't take new members right now.", "error")
		return
	end
	table.insert(session.participants, { player = player, ultimateReadyAt = now() })
	sessionOf[player] = session
	setHostAttributes(session, true)
	broadcastState(session)
end

local function onUltimate(player: Player)
	local session = sessionOf[player]
	if not session or (session.phase ~= "Waves" and session.phase ~= "Boss") then
		return
	end
	local t = now()
	if t < session.pauseUntil then
		return
	end
	for _, p in session.participants do
		if p.player == player then
			if t < p.ultimateReadyAt then
				return -- still cooling down; the client button is only a hint
			end
			local damage = ultimateHit(p, t)
			if damage > 0 then
				applyHits(session, { { player.UserId, damage, 0, 1 } }, damage)
			end
			if sessions[session.id] and sessionOf[player] == session then
				Net.fire(player, "BattleState", stateFor(session, p, nil))
			end
			return
		end
	end
end

local function onSetAuto(player: Player, enabledArg: unknown)
	local enabled = Guard.bool(enabledArg)
	local session = sessionOf[player]
	if enabled == nil or not session then
		return
	end
	session.auto = enabled
	if not enabled and (session.phase == "Cleared" or session.phase == "Failed") then
		-- The run already ended and was only waiting to auto-restart: close it.
		for _, p in table.clone(session.participants) do
			removeParticipant(p.player)
		end
		return
	end
	broadcastState(session)
end

function BattleService.init()
	Net.on("StartBattle", 1, 2, onStart)
	Net.on("JoinBattle", 1, 2, onJoin)
	Net.on("LeaveBattle", 1, 2, function(player)
		removeParticipant(player)
	end)
	Net.on("UseUltimate", 2, 3, onUltimate)
	Net.on("SetAuto", 2, 4, onSetAuto)
	Players.PlayerRemoving:Connect(removeParticipant)
end

function BattleService.start()
	-- One loop for every session; work happens only on the 0.5s tick.
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < B.tickSeconds then
			return
		end
		accumulator -= B.tickSeconds
		if accumulator > B.tickSeconds then
			accumulator = 0 -- server hitch: drop missed ticks rather than burst them
		end
		local t = now()
		for _, session in sessions do
			tickSession(session, t)
		end
	end)
end

return BattleService
