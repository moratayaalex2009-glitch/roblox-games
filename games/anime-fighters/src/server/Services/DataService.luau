--!strict
-- DataService: the ONLY module that touches DataStores.
--
-- Lifecycle per player:
--   PlayerAdded    -> claim session lock + load (UpdateAsync) -> in-memory profile
--   every 60s      -> autosave (staggered per player), refreshes the lock
--   PlayerRemoving -> final save + release lock
--   BindToClose    -> final save + release for everyone, wait up to 25s
--
-- Gameplay services read/mutate the in-memory profile from DataService.get()
-- and call DataService.markDirty() so the client gets a fresh snapshot.
-- If a load fails we KICK rather than play on a blank profile (a blank
-- profile would overwrite the real save).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)

type Profile = Types.Profile
type OwnedFighter = Types.OwnedFighter

local SCHEMA_VERSION = 1
local STORE_NAME = "AnimeFighters_PlayerData"
local AUTOSAVE_INTERVAL = 60
local LOCK_STALE_SECONDS = AUTOSAVE_INTERVAL * 3 -- a crashed server's lock self-heals after this
local LOCK_WAIT_ATTEMPTS = 5 -- times we wait for another server to release
local LOCK_WAIT_SECONDS = 4
local CALL_ATTEMPTS = 5
local SHUTDOWN_BUDGET = 25

type Lock = { jobId: string, time: number }
type Record = {
	profile: Profile,
	key: string,
	nextSave: number,
	saving: boolean,
	releasing: boolean,
}

local DataService = {}

local store: DataStore? = nil
local memoryStore: { [string]: any }? = nil -- Studio without API access only
local storeReady = false
local records: { [Player]: Record } = {}
local releasingUserIds: { [number]: boolean } = {}
local activeReleases = 0
local loadedCallbacks: { (Player, Profile) -> () } = {}

--------------------------------------------------------------------------------
-- Profile defaults, migration, sanitising
--------------------------------------------------------------------------------

local function newProfile(): Profile
	-- Built fresh every call: never share a default table between players.
	return {
		version = SCHEMA_VERSION,
		coins = 0,
		gems = AnimeConfig.Summon.startingGems,
		rebirths = 0,
		unlockedWorlds = { 1 },
		currentWorld = 1,
		fighters = {
			["1"] = { uid = "1", fighterId = AnimeConfig.StarterFighterId, stars = 0 },
		},
		nextUid = 2,
		team = { "1" },
		pity = { sinceEpic = 0, sinceLegendary = 0 },
		materials = {},
		stats = { summons = 0, bossKills = 0 },
	}
end

-- MIGRATIONS[n] upgrades data from version n to n + 1. Example for later:
--   [1] = function(data) data.gearSlots = 1; return data end,
local MIGRATIONS: { [number]: (any) -> any } = {}

local function migrate(data: any): any
	while data.version < SCHEMA_VERSION do
		local step = MIGRATIONS[data.version]
		if not step then
			error(`missing migration from v{data.version}`)
		end
		data = step(data)
		data.version += 1
	end
	return data
end

local function num(value: any, fallback: number): number
	if typeof(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

-- Repair anything missing or malformed so gameplay code can trust the shape.
local function sanitize(data: any): Profile
	local fresh = newProfile()
	local profile: Profile = {
		version = SCHEMA_VERSION,
		coins = math.max(0, num(data.coins, 0)),
		gems = math.max(0, num(data.gems, fresh.gems)),
		rebirths = math.max(0, math.floor(num(data.rebirths, 0))),
		unlockedWorlds = {},
		currentWorld = 1,
		fighters = {},
		nextUid = math.max(1, math.floor(num(data.nextUid, 1))),
		team = {},
		pity = { sinceEpic = 0, sinceLegendary = 0 },
		materials = {},
		stats = { summons = 0, bossKills = 0 },
	}

	if typeof(data.unlockedWorlds) == "table" then
		for _, w in data.unlockedWorlds do
			if typeof(w) == "number" and AnimeConfig.Worlds[w] and not table.find(profile.unlockedWorlds, w) then
				table.insert(profile.unlockedWorlds, w)
			end
		end
	end
	if not table.find(profile.unlockedWorlds, 1) then
		table.insert(profile.unlockedWorlds, 1)
	end
	table.sort(profile.unlockedWorlds)
	local current = num(data.currentWorld, 1)
	profile.currentWorld = if table.find(profile.unlockedWorlds, current) then current else 1

	local maxUid = 0
	if typeof(data.fighters) == "table" then
		for uid, f in data.fighters do
			if typeof(uid) == "string" and typeof(f) == "table" and typeof(f.fighterId) == "string" then
				-- Unknown ids (a fighter removed from config) are kept so nothing is
				-- lost; UI and power code skip them.
				profile.fighters[uid] = {
					uid = uid,
					fighterId = f.fighterId,
					stars = math.clamp(math.floor(num(f.stars, 0)), 0, AnimeConfig.Awaken.maxStars),
				}
				maxUid = math.max(maxUid, tonumber(uid) or 0)
			end
		end
	end
	profile.nextUid = math.max(profile.nextUid, maxUid + 1)

	local slots = AnimeConfig.teamSlots(profile.rebirths)
	if typeof(data.team) == "table" then
		for _, uid in data.team do
			if #profile.team >= slots then
				break
			end
			if typeof(uid) == "string" and profile.fighters[uid] and not table.find(profile.team, uid) then
				table.insert(profile.team, uid)
			end
		end
	end

	if typeof(data.pity) == "table" then
		profile.pity.sinceEpic = math.max(0, math.floor(num(data.pity.sinceEpic, 0)))
		profile.pity.sinceLegendary = math.max(0, math.floor(num(data.pity.sinceLegendary, 0)))
	end
	if typeof(data.materials) == "table" then
		for id, count in data.materials do
			if typeof(id) == "string" and typeof(count) == "number" and count > 0 then
				profile.materials[id] = math.floor(num(count, 0))
			end
		end
	end
	if typeof(data.stats) == "table" then
		profile.stats.summons = math.max(0, num(data.stats.summons, 0))
		profile.stats.bossKills = math.max(0, num(data.stats.bossKills, 0))
	end
	return profile
end

--------------------------------------------------------------------------------
-- DataStore plumbing
--------------------------------------------------------------------------------

-- pcall + exponential backoff. Returns ok and the first result.
local function withRetry(label: string, fn: () -> any): (boolean, any)
	local delaySeconds = 1
	for attempt = 1, CALL_ATTEMPTS do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(`[DataService] {label} attempt {attempt}/{CALL_ATTEMPTS} failed: {result}`)
		if attempt < CALL_ATTEMPTS then
			task.wait(delaySeconds)
			delaySeconds = math.min(delaySeconds * 2, 16)
		end
	end
	return false, nil
end

-- Atomic read-modify-write against the real store, or the Studio memory store.
local function update(key: string, transform: (any) -> any): any
	if memoryStore then
		local nextValue = transform(memoryStore[key])
		if nextValue ~= nil then
			memoryStore[key] = nextValue
		end
		return nextValue
	end
	local ds = store :: DataStore
	return ds:UpdateAsync(key, function(old: any)
		return transform(old)
	end)
end

local function lockIsForeign(lock: any): boolean
	if typeof(lock) ~= "table" or typeof(lock.jobId) ~= "string" or typeof(lock.time) ~= "number" then
		return false
	end
	return lock.jobId ~= game.JobId and os.time() - lock.time < LOCK_STALE_SECONDS
end

type LoadStatus = "ok" | "locked" | "newer" | "error"

local function claimAndLoad(key: string): (LoadStatus, Profile?)
	for _ = 1, LOCK_WAIT_ATTEMPTS do
		local status: LoadStatus = "error"
		local loaded: Profile? = nil
		local ok = withRetry(`load {key}`, function()
			return update(key, function(old: any)
				-- May run more than once: reset outputs every time. Never yield here.
				status, loaded = "error", nil
				local data: any = nil
				if typeof(old) == "table" then
					if lockIsForeign(old.lock) then
						status = "locked"
						return nil -- abort: another server owns this player
					end
					data = old.data
				end
				if typeof(data) == "table" then
					if typeof(data.version) ~= "number" then
						data.version = 1
					end
					if data.version > SCHEMA_VERSION then
						status = "newer" -- saved by a newer server build; do not downgrade
						return nil
					end
					data = sanitize(migrate(data))
				else
					data = newProfile()
				end
				status, loaded = "ok", data
				local lock: Lock = { jobId = game.JobId, time = os.time() }
				return { data = data, lock = lock }
			end)
		end)
		if not ok then
			return "error", nil
		end
		if status ~= "locked" then
			return status, loaded
		end
		task.wait(LOCK_WAIT_SECONDS) -- the other server may be mid-release
	end
	return "locked", nil
end

-- Writes the profile. `release` clears the lock (player left / shutdown).
local function save(record: Record, release: boolean): boolean
	local lostLock = false
	local ok = withRetry(`save {record.key}`, function()
		return update(record.key, function(old: any)
			lostLock = false
			if typeof(old) == "table" and lockIsForeign(old.lock) then
				lostLock = true
				return nil -- another server took over; never overwrite its data
			end
			local lock: Lock? = if release then nil else { jobId = game.JobId, time = os.time() }
			return { data = record.profile, lock = lock }
		end)
	end)
	if lostLock then
		warn(`[DataService] lost session lock for {record.key}; not saving`)
		return false
	end
	return ok
end

local function release(player: Player)
	local record = records[player]
	if not record or record.releasing then
		return
	end
	record.releasing = true
	activeReleases += 1
	releasingUserIds[player.UserId] = true
	while record.saving do
		task.wait(0.1)
	end
	save(record, true)
	records[player] = nil
	releasingUserIds[player.UserId] = nil
	activeReleases -= 1
end

--------------------------------------------------------------------------------
-- Client sync
--------------------------------------------------------------------------------

local function fighterCount(profile: Profile): number
	local n = 0
	for _ in profile.fighters do
		n += 1
	end
	return n
end
DataService.fighterCount = fighterCount

function DataService.statsSnapshot(profile: Profile): Types.StatsSnapshot
	return {
		coins = profile.coins,
		gems = profile.gems,
		rebirths = profile.rebirths,
		unlockedWorlds = profile.unlockedWorlds,
		currentWorld = profile.currentWorld,
		pity = profile.pity,
		materials = profile.materials,
		teamPower = AnimeConfig.teamPower(profile.fighters, profile.team),
		teamSlots = AnimeConfig.teamSlots(profile.rebirths),
		fighterCount = fighterCount(profile),
	}
end

function DataService.fightersSnapshot(profile: Profile): Types.FightersSnapshot
	local list: { OwnedFighter } = {}
	for _, f in profile.fighters do
		table.insert(list, f)
	end
	return { fighters = list, team = profile.team }
end

type Dirty = { stats: boolean, fighters: boolean }
local dirty: { [Player]: Dirty } = {}

local function flush(player: Player)
	local flags = dirty[player]
	dirty[player] = nil
	local record = records[player]
	if not flags or not record then
		return
	end
	if flags.fighters then
		Net.fire(player, "FightersSync", DataService.fightersSnapshot(record.profile))
	end
	-- Fighter changes can change team power, so stats always follow.
	Net.fire(player, "StatsSync", DataService.statsSnapshot(record.profile))
end

-- Queue a snapshot for the end of this frame. Many changes in one frame = one send.
function DataService.markDirty(player: Player, what: "stats" | "fighters")
	local flags = dirty[player]
	if not flags then
		flags = { stats = false, fighters = false }
		dirty[player] = flags
		task.defer(flush, player)
	end
	if what == "fighters" then
		flags.fighters = true
	else
		flags.stats = true
	end
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------

function DataService.get(player: Player): Profile?
	local record = records[player]
	if not record or record.releasing then
		return nil
	end
	return record.profile
end

function DataService.onLoaded(callback: (Player, Profile) -> ())
	table.insert(loadedCallbacks, callback)
	for player, record in records do
		task.spawn(callback, player, record.profile)
	end
end

-- Issue a new fighter uid. Session locking guarantees uniqueness per player.
function DataService.grantFighter(profile: Profile, fighterId: string): OwnedFighter
	local uid = tostring(profile.nextUid)
	profile.nextUid += 1
	local owned: OwnedFighter = { uid = uid, fighterId = fighterId, stars = 0 }
	profile.fighters[uid] = owned
	return owned
end

local function onPlayerAdded(player: Player)
	while not storeReady do
		task.wait(0.1)
	end
	-- Rejoined this same server before the last release finished: wait for it.
	while releasingUserIds[player.UserId] do
		task.wait(0.1)
	end
	if not store and not memoryStore then
		player:Kick("We couldn't reach the save servers. Please rejoin.")
		return
	end
	local key = `player_{player.UserId}`
	local status, profile = claimAndLoad(key)
	if status ~= "ok" or not profile then
		local message = if status == "locked"
			then "Your data is still saving on another server. Please rejoin in a moment."
			elseif status == "newer" then "This server is out of date. Please rejoin to get a newer server."
			else "We couldn't load your data. Please rejoin."
		player:Kick(message)
		return
	end

	local record: Record = {
		profile = profile,
		key = key,
		nextSave = os.clock() + AUTOSAVE_INTERVAL + (player.UserId % AUTOSAVE_INTERVAL),
		saving = false,
		releasing = false,
	}
	records[player] = record

	if not player.Parent then
		-- Left while we were loading: hand the lock straight back.
		release(player)
		return
	end
	for _, callback in loadedCallbacks do
		task.spawn(callback, player, profile)
	end
	DataService.markDirty(player, "fighters")
end

function DataService.init()
	Net.on("RequestSync", 1, 3, function(player)
		if records[player] then
			DataService.markDirty(player, "fighters")
		end
	end)
end

function DataService.start()
	-- Pick the backing store before any player loads.
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	end
	if RunService:IsStudio() then
		local probeOk = ok and pcall(function()
			local ds = store :: DataStore
			ds:GetAsync("__studio_probe")
		end)
		if not probeOk then
			warn("[DataService] DataStores unavailable in Studio (enable API access in Game Settings). Using a memory store: data will NOT save.")
			memoryStore = {}
		end
	elseif not ok then
		-- Live server with no DataStore: refuse to run players on blank profiles.
		warn(`[DataService] GetDataStore failed: {result}`)
	end
	storeReady = true

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		dirty[player] = nil
		release(player)
	end)

	game:BindToClose(function()
		for player in records do
			task.spawn(release, player)
		end
		if memoryStore then
			return -- nothing to flush in Studio memory mode; don't stall Stop
		end
		local deadline = os.clock() + SHUTDOWN_BUDGET
		while activeReleases > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)

	-- Autosave: staggered per player, one save in flight per player.
	while true do
		task.wait(1)
		local now = os.clock()
		for _, record in records do
			if not record.releasing and not record.saving and now >= record.nextSave then
				record.nextSave = now + AUTOSAVE_INTERVAL
				record.saving = true
				task.spawn(function()
					save(record, false)
					record.saving = false
				end)
			end
		end
	end
end

return DataService
