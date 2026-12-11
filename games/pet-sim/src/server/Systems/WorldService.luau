--!strict
-- WorldService: unlock worlds (coins AND team power) and travel between
-- unlocked worlds. currentWorld is the server's truth for which crates a
-- player may hit, so walking into another world's area earns nothing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local DataService = require(script.Parent.DataService)
local PetService = require(script.Parent.PetService)
local Guard = require(script.Parent.Parent.Util.Guard)

type ActionResult = Types.ActionResult

local WorldService = {}

local characterConnections: { [Player]: RBXScriptConnection } = {}

local function fail(message: string): ActionResult
	return { ok = false, message = message }
end

local function findSpawn(world: number): BasePart?
	local spawnPart = workspace:FindFirstChild(`World{world}Spawn`, true)
	if spawnPart and spawnPart:IsA("BasePart") then
		return spawnPart
	end
	return nil
end

-- Moves the character to World<N>Spawn if that part exists.
function WorldService.moveCharacter(player: Player, world: number)
	local character = player.Character
	local spawnPart = findSpawn(world)
	if not character or not spawnPart then
		return
	end
	character:PivotTo(spawnPart.CFrame + Vector3.new(0, 4, 0))
end

-- Server-side travel; callers have already checked the world is unlocked.
function WorldService.travel(player: Player, world: number)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	profile.currentWorld = world
	WorldService.moveCharacter(player, world)
	DataService.markChanged(player, "full")
end

local function onUnlock(player: Player, worldArg: unknown): ActionResult
	if not Guard.allow(player, "UnlockWorld", 1, 3) then
		return fail("Slow down!")
	end
	local world = Guard.int(worldArg, 1, #GameConfig.Worlds)
	if not world then
		return fail("Invalid request")
	end
	local profile = DataService.get(player)
	if not profile then
		return fail("Your data is still loading")
	end
	if table.find(profile.unlockedWorlds, world) then
		return fail("Already unlocked")
	end
	if not table.find(profile.unlockedWorlds, world - 1) then
		return fail(`Unlock {GameConfig.Worlds[world - 1].name} first`)
	end
	local def = GameConfig.Worlds[world]
	if PetService.teamPower(profile) < def.powerNeeded then
		return fail("Your team needs more power")
	end
	if profile.coins < def.unlockCost then
		return fail("Not enough coins")
	end
	profile.coins -= def.unlockCost
	table.insert(profile.unlockedWorlds, world)
	WorldService.travel(player, world)
	return { ok = true }
end

local function onTeleport(player: Player, worldArg: unknown): ActionResult
	if not Guard.allow(player, "TeleportWorld", 1, 3) then
		return fail("Slow down!")
	end
	local world = Guard.int(worldArg, 1, #GameConfig.Worlds)
	if not world then
		return fail("Invalid request")
	end
	local profile = DataService.get(player)
	if not profile then
		return fail("Your data is still loading")
	end
	if not table.find(profile.unlockedWorlds, world) then
		return fail("That world is locked")
	end
	WorldService.travel(player, world)
	return { ok = true }
end

local function onCharacterAdded(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not root then
		return
	end
	task.wait() -- let the default spawn finish placing the character
	local profile = DataService.get(player)
	if profile and player.Character == character then
		WorldService.moveCharacter(player, profile.currentWorld)
	end
end

function WorldService.init()
	Remotes.func("UnlockWorld").OnServerInvoke = onUnlock
	Remotes.func("TeleportWorld").OnServerInvoke = onTeleport

	DataService.onProfileLoaded(function(player)
		if player.Parent ~= Players then
			return
		end
		local old = characterConnections[player]
		if old then
			old:Disconnect()
		end
		characterConnections[player] = player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		local character = player.Character
		if character then
			onCharacterAdded(player, character)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		local connection = characterConnections[player]
		if connection then
			connection:Disconnect()
			characterConnections[player] = nil
		end
	end)
end

return WorldService
