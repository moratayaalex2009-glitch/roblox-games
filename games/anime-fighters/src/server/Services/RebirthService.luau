--!strict
-- RebirthService: pay rebirthCost(n) coins, reset coins to 0, keep fighters,
-- worlds, gems and materials. Each rebirth gives +50% coins forever and some
-- unlock extra team slots (AnimeConfig.Team).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Net = require(script.Parent.Parent.Lib.Net)
local DataService = require(script.Parent.DataService)

local RebirthService = {}

local function onRebirth(player: Player)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local cost = AnimeConfig.rebirthCost(profile.rebirths)
	if profile.coins < cost then
		Net.notify(player, `Rebirth needs {cost} coins.`, "error")
		return
	end
	local slotsBefore = AnimeConfig.teamSlots(profile.rebirths)
	profile.coins = 0
	profile.rebirths += 1
	local slotsAfter = AnimeConfig.teamSlots(profile.rebirths)

	local boost = math.floor((AnimeConfig.coinMultiplier(profile.rebirths) - 1) * 100 + 0.5)
	local message = `Rebirth {profile.rebirths}! Coins +{boost}%`
	if slotsAfter > slotsBefore then
		message ..= ` and a new team slot ({slotsAfter})`
	end
	Net.notify(player, message, "success")
	DataService.markDirty(player, "stats")
end

function RebirthService.init()
	Net.on("Rebirth", 0.5, 1, onRebirth)
end

return RebirthService
