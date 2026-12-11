--!strict
-- SummonService: x1 / x10 summons on gem and coin banners.
-- Server checks banner, world unlock, price (from AnimeConfig, never the
-- client), inventory cap, then rolls with a server-owned Random and saves the
-- Lucky meter in the profile.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local Guard = require(script.Parent.Parent.Lib.Guard)
local DataService = require(script.Parent.DataService)

local SummonService = {}

local rng = Random.new()

local function announce(player: Player, fighterId: string)
	local def = AnimeConfig.Fighters[fighterId]
	for _, other in Players:GetPlayers() do
		Net.notify(other, `{player.DisplayName} summoned {def.rarity} {def.name}!`, "success")
	end
end

local function onSummon(player: Player, bannerArg: unknown, countArg: unknown)
	local bannerId = Guard.str(bannerArg, 24)
	local count = Guard.int(countArg, 1, 10)
	if not bannerId or (count ~= 1 and count ~= 10) then
		return
	end
	local banner = AnimeConfig.Banners[bannerId]
	local profile = DataService.get(player)
	if not banner or not profile or not count then
		return
	end
	if not table.find(profile.unlockedWorlds, banner.world) then
		Net.notify(player, "Unlock that world first.", "error")
		return
	end
	local cost = if count == 10 then banner.cost10 else banner.cost1
	local balance = if banner.currency == "gems" then profile.gems else profile.coins
	if balance < cost then
		Net.notify(player, `Not enough {banner.currency}.`, "error")
		return
	end
	if DataService.fighterCount(profile) + count > AnimeConfig.Summon.inventoryCap then
		Net.notify(player, "Inventory full. Release or awaken fighters to make room.", "error")
		return
	end

	-- Everything below runs without yielding, so it can't interleave with
	-- another request from the same player.
	if banner.currency == "gems" then
		profile.gems -= cost
	else
		profile.coins -= cost
	end
	local results: { Types.OwnedFighter } = {}
	for _ = 1, count do
		local fighterId = AnimeConfig.rollSummon(banner.id, rng, profile.pity)
		table.insert(results, DataService.grantFighter(profile, fighterId))
	end
	profile.stats.summons += count

	local result: Types.SummonResult = { bannerId = banner.id, results = results }
	Net.fire(player, "SummonResult", result)
	DataService.markDirty(player, "fighters")

	for _, owned in results do
		local rank = AnimeConfig.rarityRank(AnimeConfig.Fighters[owned.fighterId].rarity)
		if rank >= AnimeConfig.rarityRank("Legendary") then
			announce(player, owned.fighterId)
		end
	end
end

function SummonService.init()
	-- Clients also block input during the reveal; this is the real limit.
	Net.on("Summon", 1, 3, onSummon)
end

return SummonService
