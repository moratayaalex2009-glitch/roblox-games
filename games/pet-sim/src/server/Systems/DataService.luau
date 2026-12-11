--!strict
-- DataService: owns every player profile.
--  * Loads with a session lock claimed atomically inside UpdateAsync.
--  * Retries with exponential backoff; kicks instead of playing on a failed load.
--  * Autosaves (staggered), saves + releases on leave and in BindToClose.
--  * Gameplay code only touches the in-memory profile via DataService.get().
--  * Pushes state to the owning client, batched at ~10 Hz.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Constants = require(ReplicatedStorage.Shared.Constants)
local PetMath = require(ReplicatedStorage.Shared.Util.PetMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local Guard = require(script.Parent.Parent.Util.Guard)

type Profile = Types.Profile

local STORE_NAME = "PetSimProfiles"
local SCHEMA_VERSION = 1
local AUTOSAVE_SECONDS = 60
local LOCK_STALE_SECONDS = AUTOSAVE_SECONDS * 3 -- a crashed server's lock self-heals after this
local LOAD_ATTEMPTS = 6
local SAVE_ATTEMPTS = 4
local REPLICATE_SECONDS = 0.1
local SERVER_ID = if game.JobId ~= ""
	then game.JobId
	else "studio-" .. HttpService:GenerateGUID(false)

-- In an unpublished Studio place DataStores are unavailable; fall back to an
-- in-memory store there so the game is still playable (nothing persists).
local function memoryStore(): any
	local values: { [string]: any } = {}
	return {
		UpdateAsync = function(_self: any, key: string, transform: (any) -> any): any
			local result = transform(values[key])
			if result ~= nil then
				values[key] = HttpService:JSONDecode(HttpService:JSONEncode(result))
			end
			return values[key]
		end,
		GetAsync = function(_self: any, key: string): any
			return values[key]
		end,
	}
end

-- `any` because the Studio fallback is not a real DataStore; only UpdateAsync/GetAsync are used.
local store: any
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	elseif RunService:IsStudio() then
		warn(
			`[DataService] DataStores unavailable ({result}); using in-memory data, nothing will save`
		)
		store = memoryStore()
	else
		error(result)
	end
end

type Session = {
	profile: Profile,
	released: boolean,
}

local sessions: { [Player]: Session } = {}
local dirtyFull: { [Player]: boolean } = {}
local dirtyCurrency: { [Player]: boolean } = {}
local releasingUserIds: { [number]: boolean } = {} -- same-server rejoin waits for these
local activeReleases = 0 -- final saves in flight; BindToClose waits for these
local loadedCallbacks: { (Player, Profile) -> () } = {}
local handled: { [Player]: boolean } = {} -- guards double PlayerAdded handling at startup

local DataService = {}

local function today(): number
	return os.time() // 86400
end

local function newProfile(): Profile
	return {
		version = SCHEMA_VERSION,
		coins = 0,
		gems = 0,
		rebirths = 0,
		unlockedWorlds = { 1 },
		currentWorld = 1,
		pets = { { uid = "1", petId = Constants.StarterPetId, tier = "Normal" } },
		equipped = { "1" },
		pity = { sinceEpic = 0, sinceLegendary = 0 },
		dailyQuests = { day = today(), quests = {} },
		nextPetUid = 2,
	}
end

-- version N -> N+1. Add a step here whenever the schema changes; never edit old steps.
local MIGRATIONS: { [number]: (any) -> any } = {}

local function migrate(data: any): any
	if typeof(data.version) ~= "number" then
		data.version = 1
	end
	if data.version > SCHEMA_VERSION then
		error(`profile is schema v{data.version}, this server only knows v{SCHEMA_VERSION}`)
	end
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

-- Fill fields added since the profile was written, and repair anything broken.
local function reconcile(data: any): Profile
	local defaults = newProfile() :: any
	for key, value in defaults do
		if typeof(data[key]) ~= typeof(value) then
			data[key] = value
		end
	end
	if not table.find(data.unlockedWorlds, 1) then
		table.insert(data.unlockedWorlds, 1)
	end
	if not table.find(data.unlockedWorlds, data.currentWorld) then
		data.currentWorld = 1
	end
	if data.dailyQuests.day ~= today() then
		data.dailyQuests = { day = today(), quests = {} }
	end
	return data :: Profile
end

local function keyFor(userId: number): string
	return `player_{userId}`
end

-- Claim the lock and load in one atomic UpdateAsync. nil = could not load.
local function loadProfile(player: Player): Profile?
	local key = keyFor(player.UserId)
	for attempt = 1, LOAD_ATTEMPTS do
		local lockedElsewhere = false
		local loaded: Profile? = nil
		local ok, err = pcall(function()
			store:UpdateAsync(key, function(stored: any): any
				-- may run more than once; never yield in here
				lockedElsewhere = false
				loaded = nil
				local now = os.time()
				local lock = if typeof(stored) == "table" then stored.lock else nil
				if
					typeof(lock) == "table"
					and lock.jobId ~= SERVER_ID
					and typeof(lock.time) == "number"
					and now - lock.time < LOCK_STALE_SECONDS
				then
					lockedElsewhere = true
					return nil -- abort the write
				end
				local data = if typeof(stored) == "table"
						and typeof(stored.data) == "table"
					then migrate(stored.data)
					else newProfile()
				local profile = reconcile(data)
				loaded = profile
				return { data = profile, lock = { jobId = SERVER_ID, time = now } }
			end)
		end)
		if ok and loaded then
			return loaded
		end
		if not ok then
			warn(`[DataService] load attempt {attempt} for {player.UserId} failed: {err}`)
		elseif lockedElsewhere then
			warn(`[DataService] profile {player.UserId} is locked by another server, waiting`)
		end
		if player.Parent ~= Players then
			return nil
		end
		task.wait(math.min(2 ^ attempt, 16))
	end
	return nil
end

-- Write the profile. With release = true the lock is cleared too.
-- An autosave (release = false) for a session that has since been released is
-- dropped, so a late autosave can't re-lock a profile after the final save.
-- Returns false if the write failed or another server owns the lock.
local function writeProfile(
	userId: number,
	profile: Profile,
	release: boolean,
	session: Session?
): boolean
	local key = keyFor(userId)
	for attempt = 1, SAVE_ATTEMPTS do
		local lostLock = false
		local ok, err = pcall(function()
			store:UpdateAsync(key, function(stored: any): any
				lostLock = false
				if not release and session and session.released then
					return nil
				end
				local lock = if typeof(stored) == "table" then stored.lock else nil
				if typeof(lock) == "table" and lock.jobId ~= SERVER_ID then
					lostLock = true
					return nil -- another server claimed it; never overwrite their data
				end
				return {
					data = profile,
					lock = if release then nil else { jobId = SERVER_ID, time = os.time() },
				}
			end)
		end)
		if ok then
			if lostLock then
				warn(`[DataService] lost session lock for {userId}; save skipped`)
			end
			return not lostLock
		end
		warn(`[DataService] save attempt {attempt} for {userId} failed: {err}`)
		if attempt < SAVE_ATTEMPTS then
			task.wait(math.min(2 ^ attempt, 16))
		end
	end
	return false
end

local function release(player: Player)
	local session = sessions[player]
	if not session or session.released then
		return
	end
	session.released = true
	activeReleases += 1
	releasingUserIds[player.UserId] = true
	writeProfile(player.UserId, session.profile, true)
	releasingUserIds[player.UserId] = nil
	activeReleases -= 1
	sessions[player] = nil
	dirtyFull[player] = nil
	dirtyCurrency[player] = nil
end

local function autosaveLoop(player: Player, session: Session)
	-- stagger so a full server does not save on the same tick
	task.wait((player.UserId % AUTOSAVE_SECONDS) + math.random() * 5)
	while not session.released and player.Parent == Players do
		if not writeProfile(player.UserId, session.profile, false, session) then
			-- only kick when the lock really moved; plain outages just retry next round
			local okRead, stored = pcall(function()
				return store:GetAsync(keyFor(player.UserId))
			end)
			if
				okRead
				and typeof(stored) == "table"
				and typeof(stored.lock) == "table"
				and stored.lock.jobId ~= SERVER_ID
			then
				session.released = true
				sessions[player] = nil
				player:Kick("Your data was opened in another server. Please rejoin.")
				return
			end
		end
		task.wait(AUTOSAVE_SECONDS)
	end
end

local function onPlayerAdded(player: Player)
	if handled[player] then
		return
	end
	handled[player] = true
	-- Rejoined this same server before the last session's final save landed:
	-- wait for it, or we would load stale data under our own lock.
	while releasingUserIds[player.UserId] and player.Parent == Players do
		task.wait(0.5)
	end
	local profile = loadProfile(player)
	if not profile then
		if player.Parent == Players then
			player:Kick("We couldn't load your data. Please rejoin in a moment.")
		end
		return
	end
	local session: Session = { profile = profile, released = false }
	if player.Parent ~= Players then
		-- left while loading: give the lock back untouched
		writeProfile(player.UserId, profile, true)
		return
	end
	sessions[player] = session
	-- Studio-only test shortcut: Workspace attribute DevStartCoins tops up coins.
	local devCoins = workspace:GetAttribute("DevStartCoins")
	if RunService:IsStudio() and typeof(devCoins) == "number" and devCoins == devCoins then
		profile.coins = math.max(profile.coins, math.clamp(devCoins, 0, 1e15))
	end
	for _, callback in loadedCallbacks do
		task.spawn(callback, player, profile)
	end
	DataService.markChanged(player, "full")
	task.spawn(autosaveLoop, player, session)
end

local function buildClientState(profile: Profile): Types.ClientState
	return {
		coins = profile.coins,
		gems = profile.gems,
		rebirths = profile.rebirths,
		unlockedWorlds = profile.unlockedWorlds,
		currentWorld = profile.currentWorld,
		pets = profile.pets,
		equipped = profile.equipped,
		pity = profile.pity,
		teamPower = PetMath.teamPower(profile.pets, profile.equipped),
		maxEquipped = Constants.MaxEquipped,
		inventoryCap = Constants.InventoryCap,
	}
end

-- Public API -----------------------------------------------------------------

function DataService.get(player: Player): Profile?
	local session = sessions[player]
	if session and not session.released then
		return session.profile
	end
	return nil
end

-- "currency" = coins/gems only (cheap, frequent). "full" = everything.
function DataService.markChanged(player: Player, kind: "full" | "currency")
	if kind == "full" then
		dirtyFull[player] = true
	else
		dirtyCurrency[player] = true
	end
end

function DataService.onProfileLoaded(callback: (Player, Profile) -> ())
	table.insert(loadedCallbacks, callback)
end

-- Lifecycle ------------------------------------------------------------------

function DataService.init()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player)
		release(player)
		handled[player] = nil
	end)

	Remotes.func("GetState").OnServerInvoke = function(player: Player): Types.ClientState?
		if not Guard.allow(player, "GetState", 2, 5) then
			return nil
		end
		local profile = DataService.get(player)
		return if profile then buildClientState(profile) else nil
	end

	game:BindToClose(function()
		-- release() bumps activeReleases before its first yield, so after this
		-- loop the counter covers these saves and any PlayerRemoving saves too.
		for player in sessions do
			task.spawn(release, player)
		end
		local deadline = os.clock() + (if RunService:IsStudio() then 3 else 25)
		while activeReleases > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

function DataService.start()
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	local stateChanged = Remotes.event("StateChanged")
	local currencyChanged = Remotes.event("CurrencyChanged")
	while true do
		task.wait(REPLICATE_SECONDS)
		for player in dirtyFull do
			local profile = DataService.get(player)
			if profile then
				stateChanged:FireClient(player, buildClientState(profile))
			end
			dirtyCurrency[player] = nil
		end
		table.clear(dirtyFull)
		for player in dirtyCurrency do
			local profile = DataService.get(player)
			if profile then
				currencyChanged:FireClient(player, profile.coins, profile.gems)
			end
		end
		table.clear(dirtyCurrency)
	end
end

return DataService
