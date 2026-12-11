--!strict
-- DevService: chat commands for testing, ONLY in Studio. On live servers this
-- module does nothing (no remotes, no listeners), so it can't be exploited.
--
--   !dev coins 1e9          set coins
--   !dev gems 5000          set gems
--   !dev worlds 5           unlock worlds 1..5
--   !dev mats 20            +20 of every awakening material
--   !dev fighter ToadSage 3 grant 3 copies of a fighter id
--   !dev pity 149 1499      set the Lucky meter (epic, legendary)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Net = require(script.Parent.Parent.Lib.Net)
local DataService = require(script.Parent.DataService)

local DevService = {}

local MAX_GRANT = 50

local function run(player: Player, message: string)
	local args = string.split(message, " ")
	if args[1] ~= "!dev" then
		return
	end
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local command = args[2]
	local n = tonumber(args[3])
	if command == "coins" and n then
		profile.coins = math.max(0, n)
	elseif command == "gems" and n then
		profile.gems = math.max(0, n)
	elseif command == "worlds" and n then
		for w = 1, math.clamp(math.floor(n), 1, AnimeConfig.WorldCount) do
			if not table.find(profile.unlockedWorlds, w) then
				table.insert(profile.unlockedWorlds, w)
			end
		end
		table.sort(profile.unlockedWorlds)
	elseif command == "mats" and n then
		for _, world in AnimeConfig.Worlds do
			profile.materials[world.material.id] = (profile.materials[world.material.id] or 0) + math.floor(n)
		end
	elseif command == "fighter" and args[3] and AnimeConfig.Fighters[args[3]] then
		local count = math.clamp(math.floor(tonumber(args[4]) or 1), 1, MAX_GRANT)
		for _ = 1, count do
			DataService.grantFighter(profile, args[3])
		end
	elseif command == "pity" and n then
		profile.pity.sinceEpic = math.max(0, math.floor(n))
		profile.pity.sinceLegendary = math.max(0, math.floor(tonumber(args[4]) or 0))
	else
		Net.notify(player, "Unknown !dev command", "error")
		return
	end
	Net.notify(player, `dev: {command} ok`, "info")
	DataService.markDirty(player, "fighters")
end

function DevService.init()
	if not RunService:IsStudio() then
		return
	end
	warn("[DevService] Studio dev commands enabled (!dev ...)")
	local function hook(player: Player)
		player.Chatted:Connect(function(message)
			run(player, message)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, player in Players:GetPlayers() do
		hook(player)
	end
end

return DevService
