--!strict
-- Latest server snapshots, for UI to render. Read-only mirror of server
-- state: changing these tables does nothing on the server.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Net)
local Signal = require(script.Parent.Signal)

local State = {}

State.stats = nil :: Types.StatsSnapshot?
State.fighters = nil :: Types.FightersSnapshot?
State.byUid = {} :: { [string]: Types.OwnedFighter }

State.statsChanged = Signal.new() -- (stats)
State.fightersChanged = Signal.new() -- (fighters)

function State.isEquipped(uid: string): boolean
	local fighters = State.fighters
	return fighters ~= nil and table.find(fighters.team, uid) ~= nil
end

function State.init()
	Net.on("StatsSync", function(snapshot: Types.StatsSnapshot)
		State.stats = snapshot
		State.statsChanged.fire(snapshot)
	end)
	Net.on("FightersSync", function(snapshot: Types.FightersSnapshot)
		State.fighters = snapshot
		local byUid: { [string]: Types.OwnedFighter } = {}
		for _, owned in snapshot.fighters do
			byUid[owned.uid] = owned
		end
		State.byUid = byUid
		State.fightersChanged.fire(snapshot)
	end)
end

return State
