--!strict
-- WorldService: unlock worlds (coins + team power gate, in order) and travel
-- between unlocked worlds. Travel moves the character to
-- workspace.Worlds.World<N>.Spawn if that part exists (build it in Studio).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Net = require(script.Parent.Parent.Lib.Net)
local Guard = require(script.Parent.Parent.Lib.Guard)
local DataService = require(script.Parent.DataService)
local BattleService = require(script.Parent.BattleService)

local WorldService = {}

local function spawnPart(world: number): BasePart?
	local worlds = workspace:FindFirstChild("Worlds")
	local folder = worlds and worlds:FindFirstChild(`World{world}`)
	local spawn = folder and folder:FindFirstChild("Spawn")
	if spawn and spawn:IsA("BasePart") then
		return spawn
	end
	return nil
end

local function moveCharacter(player: Player, world: number)
	local spawn = spawnPart(world)
	local character = player.Character
	if not spawn or not character then
		return
	end
	local target = spawn.CFrame + Vector3.new(0, 4, 0)
	-- StreamingEnabled: make sure the destination exists on the client first.
	pcall(function()
		player:RequestStreamAroundAsync(target.Position, 5)
	end)
	if player.Character == character and character.Parent then
		character:PivotTo(target)
	end
end

local function travel(player: Player, world: number)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	BattleService.leave(player)
	profile.currentWorld = world
	player:SetAttribute("CurrentWorld", world)
	DataService.markDirty(player, "stats")
	task.spawn(moveCharacter, player, world)
end

local function onUnlock(player: Player, worldArg: unknown)
	local world = Guard.int(worldArg, 2, AnimeConfig.WorldCount)
	local profile = DataService.get(player)
	if not world or not profile or table.find(profile.unlockedWorlds, world) then
		return
	end
	local def = AnimeConfig.Worlds[world]
	if not table.find(profile.unlockedWorlds, world - 1) then
		Net.notify(player, `Unlock {AnimeConfig.Worlds[world - 1].name} first.`, "error")
		return
	end
	local power = AnimeConfig.teamPower(profile.fighters, profile.team)
	if power < def.powerNeeded then
		Net.notify(player, `Need {def.powerNeeded} team power to enter {def.name}.`, "error")
		return
	end
	if profile.coins < def.unlockCost then
		Net.notify(player, `Need {def.unlockCost} coins to unlock {def.name}.`, "error")
		return
	end
	profile.coins -= def.unlockCost
	table.insert(profile.unlockedWorlds, world)
	table.sort(profile.unlockedWorlds)
	Net.notify(player, `{def.name} unlocked!`, "success")
	travel(player, world)
end

local function onTravel(player: Player, worldArg: unknown)
	local world = Guard.int(worldArg, 1, AnimeConfig.WorldCount)
	local profile = DataService.get(player)
	if not world or not profile or not table.find(profile.unlockedWorlds, world) then
		return
	end
	if world == profile.currentWorld and not BattleService.isInBattle(player) then
		task.spawn(moveCharacter, player, world)
		return
	end
	travel(player, world)
end

function WorldService.init()
	Net.on("UnlockWorld", 1, 2, onUnlock)
	Net.on("TravelWorld", 1, 2, onTravel)

	DataService.onLoaded(function(player, profile)
		player:SetAttribute("CurrentWorld", profile.currentWorld)
		-- Connection dies with the Player instance, so no manual cleanup needed.
		player.CharacterAdded:Connect(function()
			local current = DataService.get(player)
			if current then
				task.defer(moveCharacter, player, current.currentWorld)
			end
		end)
		if player.Character then
			task.spawn(moveCharacter, player, profile.currentWorld)
		end
	end)
end

return WorldService
