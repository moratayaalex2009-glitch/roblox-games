--!strict
-- AwakenService: spend world materials + duplicate copies to add a star
-- (+20% power each, up to 5). The client names only the fighter to awaken;
-- the SERVER picks which duplicates to consume (lowest stars first, never
-- equipped ones), so a client can't feed the wrong fighters.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local Guard = require(script.Parent.Parent.Lib.Guard)
local DataService = require(script.Parent.DataService)

type OwnedFighter = Types.OwnedFighter

local AwakenService = {}

local function onAwaken(player: Player, uidArg: unknown)
	local uid = Guard.uid(uidArg)
	local profile = DataService.get(player)
	if not uid or not profile then
		return
	end
	local target = profile.fighters[uid]
	if not target then
		return
	end
	local def = AnimeConfig.Fighters[target.fighterId]
	if not def then
		return
	end
	local cost = AnimeConfig.awakenCost(target.stars)
	if not cost then
		Net.notify(player, "That fighter is fully awakened.", "info")
		return
	end

	local material = AnimeConfig.Worlds[def.world].material
	local have = profile.materials[material.id] or 0
	if have < cost.materials then
		Net.notify(player, `Need {cost.materials} {material.name} (have {have}).`, "error")
		return
	end

	local dupes: { OwnedFighter } = {}
	for otherUid, other in profile.fighters do
		if otherUid ~= uid and other.fighterId == target.fighterId and not table.find(profile.team, otherUid) then
			table.insert(dupes, other)
		end
	end
	if #dupes < cost.duplicates then
		Net.notify(player, `Need {cost.duplicates} unequipped duplicate {def.name} (have {#dupes}).`, "error")
		return
	end
	table.sort(dupes, function(a, b)
		if a.stars ~= b.stars then
			return a.stars < b.stars
		end
		return (tonumber(a.uid) or 0) < (tonumber(b.uid) or 0)
	end)

	for i = 1, cost.duplicates do
		profile.fighters[dupes[i].uid] = nil
	end
	local remaining = have - cost.materials
	profile.materials[material.id] = if remaining > 0 then remaining else nil
	target.stars += 1

	Net.notify(player, `{def.name} awakened to {target.stars} stars!`, "success")
	DataService.markDirty(player, "fighters")
end

function AwakenService.init()
	Net.on("Awaken", 2, 4, onAwaken)
end

return AwakenService
