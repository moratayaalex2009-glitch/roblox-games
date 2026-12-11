--!strict
-- RebirthService: pay GameConfig.rebirthCost(rebirths) coins -> coins reset to 0,
-- worlds reset to {1}, pets/gems/Lucky meter kept, +1 rebirth (permanent coin boost).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local DataService = require(script.Parent.DataService)
local WorldService = require(script.Parent.WorldService)
local Guard = require(script.Parent.Parent.Util.Guard)

local RebirthService = {}

local function onRebirth(player: Player): Types.ActionResult
	if not Guard.allow(player, "Rebirth", 0.5, 2) then
		return { ok = false, message = "Slow down!" }
	end
	local profile = DataService.get(player)
	if not profile then
		return { ok = false, message = "Your data is still loading" }
	end
	local cost = GameConfig.rebirthCost(profile.rebirths)
	if profile.coins < cost then
		return { ok = false, message = "Not enough coins" }
	end
	profile.coins = 0
	profile.rebirths += 1
	profile.unlockedWorlds = { 1 }
	WorldService.travel(player, 1) -- sets currentWorld = 1 and marks state changed
	return { ok = true }
end

function RebirthService.init()
	Remotes.func("Rebirth").OnServerInvoke = onRebirth
end

return RebirthService
