--!strict
-- BattleService: the server runs every fight. A session belongs to a host and
-- can hold up to 4 party members in the same world. Each 0.5s tick, every
-- member deals damage from their OWN server-side team power (10% crit for 3x).
-- Ultimate deals 10x a normal hit on a server cooldown. Waves 1-9 are queues
-- of enemies (wave 5 adds the Mini-boss); wave 10 is the timed Boss.
--
-- Enemy abilities (AnimeConfig.Abilities) are resolved here, server-side.
-- There is no team HP: abilities stun, burn or dodge the team's hits, or
-- split/heal enemies. The client never sends damage, hits or kills: it can
-- only start, join, leave, toggle Auto and request an Ultimate.
--
-- Enemies are pure server state. Clients render enemy models locally from the
-- BattleState they receive (see client/Battle/EnemyView).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local Guard = require(script.Parent.Parent.Lib.Guard)
local DataService = require(script.Parent.DataService)

type BattlePhase = Types.BattlePhase
type Rewards = Types.BattleRewards
type EnemySpawn = AnimeConfig.EnemySpawn

type Participant = {
	player: Player,
	ultimateReadyAt: number,
}

type LiveEnemy = {
	spawn: EnemySpawn,
	serial: number,
	hp: number,
	maxHp: number,
	triggered: boolean, -- one-shot abilities (Split, HealOnce, Rage callout)
	nextAbilityAt: number, -- periodic abilities
}

type Session = {
	id: number,
	host: Player,
	world: number,
	participants: { Participant },
	phase: BattlePhase,
	wave: number,
	queue: { LiveEnemy }, -- alive enemies of this wave; queue[1] is being hit
	serialCounter: number,
	bossEndsAt: number?,
	pauseUntil: number,
	auto: boolean,
	restartAt: number?,
	-- timed effects from enemy abilities
	stunUntil: number,
	burnUntil: number,
	copyUntil: number,
	vulnerableUntil: number,
	dodgeUntil: number,
	pendingEvent: string?,
}

local B = AnimeConfig.Battle
local A = AnimeConfig.Abilities

local FLAG_CRIT = 1
local FLAG_ULT = 2
local FLAG_MISS = 4

local BattleService = {}

local rng = Random.new()
local sessions: { [number]: Session } = {}
local sessionOf: { [Player]: Session } = {}
local nextSessionId = 1

local function now(): number
	return workspace:GetServerTimeNow()
end

-- Seconds between uses for abilities that fire on a timer, else nil.
local function abilityInterval(ability: Types.AbilityId?): number?
	if ability == "Copy" then
		return A.Copy.interval
	elseif ability == "ToadStomp" then
		return A.ToadStomp.interval
	elseif ability == "Charge" then
		return A.Charge.interval
	elseif ability == "FireWall" then
		return A.FireWall.interval
	elseif ability == "DodgeStance" then
		return A.DodgeStance.interval
	elseif ability == "HealAllies" then
		return A.HealAllies.interval
	end
	return nil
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

local function activeEffects(session: Session, t: number): { Types.Effect }
	local effects: { Types.Effect } = {}
	local function add(id: Types.EffectId, endsAt: number)
		if endsAt > t then
			table.insert(effects, { id = id, endsAt = endsAt })
		end
	end
	add("Stunned", session.stunUntil)
	add("Burned", session.burnUntil)
	add("Copied", session.copyUntil)
	add("Vulnerable", session.vulnerableUntil)
	add("Dodge", session.dodgeUntil)
	local enemy = session.queue[1]
	if enemy and enemy.spawn.ability == "Rage" and enemy.hp <= enemy.maxHp * A.Rage.threshold then
		table.insert(effects, { id = "Rage", endsAt = 0 })
	end
	return effects
end

local function stateFor(session: Session, participant: Participant, rewards: Rewards?, event: string?): Types.BattleState
	local enemy = session.queue[1]
	return {
		sessionId = session.id,
		world = session.world,
		phase = session.phase,
		wave = session.wave,
		enemyId = if enemy then enemy.spawn.id else "",
		enemyName = if enemy then enemy.spawn.name else "",
		enemyRole = if enemy then enemy.spawn.role else "Wave",
		enemyAbility = if enemy then enemy.spawn.ability else nil,
		enemySerial = if enemy then enemy.serial else 0,
		enemyHp = if enemy then enemy.hp else 0,
		enemyMaxHp = if enemy then enemy.maxHp else 1,
		enemiesLeft = #session.queue,
		effects = activeEffects(session, now()),
		bossEndsAt = session.bossEndsAt,
		auto = session.auto,
		ultimateReadyAt = participant.ultimateReadyAt,
		hostUserId = session.host.UserId,
		partyUserIds = partyUserIds(session),
		rewards = rewards,
		event = event,
	}
end

local function broadcastState(session: Session, rewardsByPlayer: { [Player]: Rewards }?)
	local event = session.pendingEvent
	session.pendingEvent = nil
	for _, p in session.participants do
		local rewards = if rewardsByPlayer then rewardsByPlayer[p.player] else nil
		Net.fire(p.player, "BattleState", stateFor(session, p, rewards, event))
	end
end

local function sendEnded(player: Player, session: Session)
	local ended: Types.BattleState = {
		sessionId = session.id,
		world = session.world,
		phase = "Ended",
		wave = session.wave,
		enemyId = "",
		enemyName = "",
		enemyRole = "Wave",
		enemyAbility = nil,
		enemySerial = 0,
		enemyHp = 0,
		enemyMaxHp = 1,
		enemiesLeft = 0,
		effects = {},
		bossEndsAt = nil,
		auto = false,
		ultimateReadyAt = 0,
		hostUserId = session.host.UserId,
		partyUserIds = {},
		rewards = nil,
		event = nil,
	}
	Net.fire(player, "BattleState", ended)
end

-- Attributes let other clients show "Join <name>" buttons. Public by design.
local function setHostAttributes(session: Session, hosting: boolean)
	session.host:SetAttribute("BattleHosting", if hosting then session.world else nil)
	session.host:SetAttribute("BattlePartySize", if hosting then #session.participants else nil)
end

--------------------------------------------------------------------------------
-- Waves and enemies
--------------------------------------------------------------------------------

local function newEnemy(session: Session, spawn: EnemySpawn, hp: number?): LiveEnemy
	session.serialCounter += 1
	return {
		spawn = spawn,
		serial = session.serialCounter,
		hp = hp or spawn.hp,
		maxHp = spawn.hp,
		triggered = false,
		nextAbilityAt = math.huge,
	}
end

-- Called when an enemy becomes the one being hit: arm its timed ability.
local function engage(session: Session, enemy: LiveEnemy, t: number)
	local interval = abilityInterval(enemy.spawn.ability)
	if interval and enemy.spawn.ability ~= "HealAllies" then
		enemy.nextAbilityAt = math.max(t, session.pauseUntil) + interval
	end
end

local function startWave(session: Session, t: number)
	table.clear(session.queue)
	for _, spawn in AnimeConfig.wavePlan(session.world, session.wave) do
		local enemy = newEnemy(session, spawn, nil)
		if enemy.spawn.ability == "HealAllies" then
			-- Healers work from the back line, so their timer runs from wave start.
			enemy.nextAbilityAt = session.pauseUntil + A.HealAllies.interval
		end
		table.insert(session.queue, enemy)
	end
	local first = session.queue[1]
	if first then
		engage(session, first, t)
	end
end

local function resetRun(session: Session)
	local t = now()
	session.phase = "Waves"
	session.wave = 1
	session.bossEndsAt = nil
	session.restartAt = nil
	session.pauseUntil = t + B.waveBreakSeconds
	session.stunUntil, session.burnUntil, session.copyUntil, session.vulnerableUntil, session.dodgeUntil = 0, 0, 0, 0, 0
	startWave(session, t)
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
-- Rewards
--------------------------------------------------------------------------------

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
	if phase == "Failed" then
		session.pendingEvent = "Time's up!"
	end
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
	local world = AnimeConfig.Worlds[session.world]
	local rewards = world.rewards
	local rewardsByPlayer: { [Player]: Rewards } = {}
	for _, p in session.participants do
		local profile = DataService.get(p.player)
		if profile then
			local coins = grantCoins(p.player, rewards.coins)
			profile.gems += rewards.gems
			profile.stats.bossKills += 1
			local dropped = rng:NextNumber() < rewards.materialChance
			if dropped then
				local id = world.material.id
				profile.materials[id] = (profile.materials[id] or 0) + rewards.materialAmount
			end
			rewardsByPlayer[p.player] = {
				coins = coins,
				gems = rewards.gems,
				material = if dropped then world.material.name else nil,
				materialCount = if dropped then rewards.materialAmount else 0,
			}
			DataService.markDirty(p.player, "stats")
		end
	end
	finish(session, "Cleared", rewardsByPlayer)
end

local function onWaveCleared(session: Session, t: number)
	local coins = AnimeConfig.waveCoins(session.world, session.wave)
	for _, p in session.participants do
		grantCoins(p.player, coins)
	end
	session.wave += 1
	session.pauseUntil = t + B.waveBreakSeconds
	if session.wave >= B.waves then
		session.phase = "Boss"
		session.bossEndsAt = session.pauseUntil + AnimeConfig.Worlds[session.world].rewards.timeSeconds
	end
	startWave(session, t)
end

--------------------------------------------------------------------------------
-- Abilities
--------------------------------------------------------------------------------

-- Fires timed abilities that are due. Returns true if the state changed.
local function runAbilities(session: Session, t: number): boolean
	local changed = false
	local current = session.queue[1]
	if current then
		local ability = current.spawn.ability
		local interval = abilityInterval(ability)
		if interval and ability ~= "HealAllies" and t >= current.nextAbilityAt then
			current.nextAbilityAt = t + interval
			local name = current.spawn.name
			if ability == "Copy" then
				session.copyUntil = t + A.Copy.duration
				session.pendingEvent = `{name} copied your strongest fighter!`
			elseif ability == "ToadStomp" then
				session.stunUntil = math.max(session.stunUntil, t + A.ToadStomp.duration)
				session.pendingEvent = "Toad Stomp! Your team is knocked back!"
			elseif ability == "Charge" then
				session.stunUntil = math.max(session.stunUntil, t + A.Charge.windup)
				session.vulnerableUntil = t + A.Charge.windup + A.Charge.duration
				session.pendingEvent = `{name} charges! Hit it while it's open!`
			elseif ability == "FireWall" then
				session.burnUntil = t + A.FireWall.duration
				session.pendingEvent = "Fire wall! Your team is burning!"
			elseif ability == "DodgeStance" then
				session.dodgeUntil = t + A.DodgeStance.duration
				session.pendingEvent = `{name} enters Dodge Stance!`
			end
			changed = true
		end
	end

	for _, healer in session.queue do
		if healer.spawn.ability == "HealAllies" and t >= healer.nextAbilityAt then
			healer.nextAbilityAt = t + A.HealAllies.interval
			local healed = false
			for _, other in session.queue do
				if other ~= healer and other.hp < other.maxHp then
					other.hp = math.min(other.maxHp, other.hp + other.maxHp * A.HealAllies.fraction)
					healed = true
				end
			end
			if healed then
				session.pendingEvent = `{healer.spawn.name} heals its allies!`
				changed = true
			end
		end
	end
	return changed
end

-- HP-threshold abilities, checked after damage. Returns true if state changed.
local function afterDamage(session: Session, enemy: LiveEnemy): boolean
	if enemy.hp <= 0 or enemy.triggered then
		return false
	end
	local ability = enemy.spawn.ability
	local ratio = enemy.hp / enemy.maxHp
	if ability == "Split" and ratio <= A.Split.threshold then
		enemy.triggered = true
		-- The clone has the same HP but can't split again.
		local cloneSpawn: EnemySpawn = {
			id = enemy.spawn.id,
			name = enemy.spawn.name,
			role = enemy.spawn.role,
			hp = enemy.spawn.hp,
			ability = nil,
		}
		local clone = newEnemy(session, cloneSpawn, enemy.hp)
		clone.triggered = true
		table.insert(session.queue, 2, clone)
		session.pendingEvent = `{enemy.spawn.name} splits in two!`
		return true
	elseif ability == "HealOnce" and ratio <= A.HealOnce.threshold then
		enemy.triggered = true
		enemy.hp = math.min(enemy.maxHp, enemy.hp + enemy.maxHp * A.HealOnce.fraction)
		session.pendingEvent = `{enemy.spawn.name} heals!`
		return true
	elseif ability == "Rage" and ratio <= A.Rage.threshold then
		enemy.triggered = true
		session.pendingEvent = `{enemy.spawn.name} is enraged!`
		return true
	end
	return false
end

-- Damage multiplier from active effects and the current enemy's passives.
local function hitMultiplier(session: Session, enemy: LiveEnemy, t: number, isUltimate: boolean): number
	local m = 1
	if t < session.burnUntil then
		m *= A.FireWall.multiplier
	end
	if t < session.vulnerableUntil then
		m *= A.Charge.multiplier
	end
	local ability = enemy.spawn.ability
	if ability == "Rage" and enemy.hp <= enemy.maxHp * A.Rage.threshold then
		m *= A.Rage.multiplier
	end
	if ability == "Ranged" and not isUltimate then
		m *= A.Ranged.multiplier
	end
	return m
end

--------------------------------------------------------------------------------
-- Combat
--------------------------------------------------------------------------------

-- A participant's normal (non-crit) hit before multipliers, from SERVER data.
local function baseHit(session: Session, player: Player, t: number): number
	local profile = DataService.get(player)
	if not profile then
		return 0
	end
	local power = AnimeConfig.teamPower(profile.fighters, profile.team)
	if t < session.copyUntil then
		power -= AnimeConfig.strongestFighterPower(profile.fighters, profile.team)
	end
	return math.max(0, power) * B.damagePerPower
end

local function ultimateDamage(session: Session, p: Participant, enemy: LiveEnemy, t: number): number
	p.ultimateReadyAt = t + B.ultimateCooldown
	-- Ultimates ignore Copy (they use full team power) and never miss.
	local profile = DataService.get(p.player)
	if not profile then
		return 0
	end
	local base = AnimeConfig.teamPower(profile.fighters, profile.team) * B.damagePerPower
	return math.floor(base * B.ultimateMultiplier * hitMultiplier(session, enemy, t, true))
end

-- Applies hits to the current enemy, replicates them, and resolves kills.
local function applyHits(session: Session, enemy: LiveEnemy, hits: { { number } }, total: number, t: number, stateChanged: boolean)
	if #hits > 0 then
		enemy.hp = math.max(0, enemy.hp - total)
		local payload: Types.BattleHit = {
			sessionId = session.id,
			enemySerial = enemy.serial,
			enemyHp = enemy.hp,
			hits = hits,
		}
		for _, p in session.participants do
			Net.fireUnreliable(p.player, "BattleHit", payload)
		end
	end

	if enemy.hp > 0 then
		if afterDamage(session, enemy) or stateChanged then
			broadcastState(session)
		end
		return
	end

	-- Enemy defeated.
	local index = table.find(session.queue, enemy)
	if index then
		table.remove(session.queue, index)
	end
	if session.phase == "Boss" then
		clearBoss(session)
		return
	end
	local nextEnemy = session.queue[1]
	if nextEnemy then
		engage(session, nextEnemy, t)
	else
		onWaveCleared(session, t)
	end
	broadcastState(session)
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
	local enemy = session.queue[1]
	if not enemy then
		return
	end

	local changed = runAbilities(session, t)
	local stunned = t < session.stunUntil
	local dodging = t < session.dodgeUntil
	local hits: { { number } } = {}
	local total = 0
	for _, p in session.participants do
		if not stunned then
			local base = baseHit(session, p.player, t)
			if base > 0 then
				if dodging and rng:NextNumber() < A.DodgeStance.missChance then
					table.insert(hits, { p.player.UserId, 0, FLAG_MISS })
				else
					local crit = rng:NextNumber() < B.critChance
					local damage = base * hitMultiplier(session, enemy, t, false)
					damage = math.max(1, math.floor(damage * (if crit then B.critMultiplier else 1)))
					total += damage
					table.insert(hits, { p.player.UserId, damage, if crit then FLAG_CRIT else 0 })
				end
			end
		end
		-- Auto mode fires Ultimates as they come off cooldown (even while stunned).
		if session.auto and t >= p.ultimateReadyAt then
			local ult = ultimateDamage(session, p, enemy, t)
			if ult > 0 then
				total += ult
				table.insert(hits, { p.player.UserId, ult, FLAG_ULT })
				changed = true -- new cooldown to replicate
			end
		end
	end
	applyHits(session, enemy, hits, total, t, changed)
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
		queue = {},
		serialCounter = 0,
		bossEndsAt = nil,
		pauseUntil = 0,
		auto = false,
		restartAt = nil,
		stunUntil = 0,
		burnUntil = 0,
		copyUntil = 0,
		vulnerableUntil = 0,
		dodgeUntil = 0,
		pendingEvent = nil,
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
	-- Joining only during regular waves, so nobody leeches a nearly-dead boss.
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
	local enemy = session.queue[1]
	if t < session.pauseUntil or not enemy then
		return
	end
	for _, p in session.participants do
		if p.player == player then
			if t < p.ultimateReadyAt then
				return -- still cooling down; the client button is only a hint
			end
			local damage = ultimateDamage(session, p, enemy, t)
			-- stateChanged = true so this player gets their new cooldown.
			applyHits(session, enemy, { { player.UserId, damage, FLAG_ULT } }, damage, t, true)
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
