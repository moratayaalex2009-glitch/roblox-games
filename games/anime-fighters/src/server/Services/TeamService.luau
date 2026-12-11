--!strict
-- TeamService: equip / unequip / equip-best / release fighters, and team power.
-- The client sends only fighter uids; the server checks ownership, slots and
-- the team, then replicates the new inventory snapshot.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local Guard = require(script.Parent.Parent.Lib.Guard)
local DataService = require(script.Parent.DataService)

type Profile = Types.Profile

local TeamService = {}

function TeamService.teamPower(profile: Profile): number
	return AnimeConfig.teamPower(profile.fighters, profile.team)
end

local function equip(player: Player, uidArg: unknown)
	local uid = Guard.uid(uidArg)
	local profile = DataService.get(player)
	if not uid or not profile then
		return
	end
	local owned = profile.fighters[uid]
	if not owned or not AnimeConfig.Fighters[owned.fighterId] or table.find(profile.team, uid) then
		return
	end
	if #profile.team >= AnimeConfig.teamSlots(profile.rebirths) then
		Net.notify(player, "Team is full. Unequip someone first.", "error")
		return
	end
	table.insert(profile.team, uid)
	DataService.markDirty(player, "fighters")
end

local function unequip(player: Player, uidArg: unknown)
	local uid = Guard.uid(uidArg)
	local profile = DataService.get(player)
	if not uid or not profile then
		return
	end
	local index = table.find(profile.team, uid)
	if not index then
		return
	end
	table.remove(profile.team, index)
	DataService.markDirty(player, "fighters")
end

-- Fill every slot with the strongest fighters owned.
local function equipBest(player: Player)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local ranked: { { uid: string, power: number } } = {}
	for uid, owned in profile.fighters do
		table.insert(ranked, { uid = uid, power = AnimeConfig.fighterPower(owned.fighterId, owned.stars) })
	end
	table.sort(ranked, function(a, b)
		if a.power ~= b.power then
			return a.power > b.power
		end
		return (tonumber(a.uid) or 0) < (tonumber(b.uid) or 0)
	end)
	local team: { string } = {}
	for i = 1, math.min(#ranked, AnimeConfig.teamSlots(profile.rebirths)) do
		if ranked[i].power > 0 then
			table.insert(team, ranked[i].uid)
		end
	end
	profile.team = team
	DataService.markDirty(player, "fighters")
end

-- Delete a fighter to free inventory space. Equipped fighters and the last
-- fighter can't be released.
local function release(player: Player, uidArg: unknown)
	local uid = Guard.uid(uidArg)
	local profile = DataService.get(player)
	if not uid or not profile or not profile.fighters[uid] then
		return
	end
	if table.find(profile.team, uid) then
		Net.notify(player, "Unequip that fighter before releasing it.", "error")
		return
	end
	if DataService.fighterCount(profile) <= 1 then
		return
	end
	profile.fighters[uid] = nil
	DataService.markDirty(player, "fighters")
end

function TeamService.init()
	Net.on("EquipFighter", 6, 10, equip)
	Net.on("UnequipFighter", 6, 10, unequip)
	Net.on("EquipBest", 1, 2, equipBest)
	Net.on("ReleaseFighter", 6, 12, release)
end

return TeamService
