--!strict
-- Server side of the remote API. Creates every remote listed in Shared/Remotes
-- (the client never creates remotes) and wraps handlers with a per-player,
-- per-remote token-bucket rate limit. Handlers still validate their own args.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

type RemoteName = Remotes.RemoteName
type Bucket = { tokens: number, last: number }

export type Handler = (player: Player, a: unknown, b: unknown) -> ()

local Net = {}

local folder = Instance.new("Folder")
folder.Name = Remotes.FolderName

local reliable: { [string]: RemoteEvent } = {}
local unreliable: { [string]: UnreliableRemoteEvent } = {}

for _, name in Remotes.Reliable do
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = folder
	reliable[name] = remote
end
for _, name in Remotes.Unreliable do
	local remote = Instance.new("UnreliableRemoteEvent")
	remote.Name = name
	remote.Parent = folder
	unreliable[name] = remote
end
folder.Parent = ReplicatedStorage

local buckets: { [Player]: { [string]: Bucket } } = {}
local dropped: { [Player]: number } = {}

Players.PlayerRemoving:Connect(function(player)
	buckets[player] = nil
	dropped[player] = nil
end)

local function allow(player: Player, key: string, ratePerSec: number, burst: number): boolean
	local now = os.clock()
	local playerBuckets = buckets[player]
	if not playerBuckets then
		playerBuckets = {}
		buckets[player] = playerBuckets
	end
	local bucket = playerBuckets[key]
	if not bucket then
		bucket = { tokens = burst, last = now }
		playerBuckets[key] = bucket
	end
	bucket.tokens = math.min(burst, bucket.tokens + (now - bucket.last) * ratePerSec)
	bucket.last = now
	if bucket.tokens < 1 then
		local count = (dropped[player] or 0) + 1
		dropped[player] = count
		if count % 100 == 0 then
			-- Telemetry only. Never auto-ban on rate limits (lag and retries trip them).
			warn(`[Net] {player.Name} ({player.UserId}) has hit rate limits {count} times`)
		end
		return false
	end
	bucket.tokens -= 1
	return true
end

-- Listen to a client -> server remote. `ratePerSec`/`burst` bound how often
-- one player may call it. Extra arguments arrive as `unknown`: validate them.
function Net.on(name: RemoteName, ratePerSec: number, burst: number, handler: Handler)
	local remote = reliable[name]
	assert(remote, `unknown remote {name}`)
	remote.OnServerEvent:Connect(function(player: Player, a: unknown, b: unknown)
		if not allow(player, name, ratePerSec, burst) then
			return
		end
		handler(player, a, b)
	end)
end

function Net.fire(player: Player, name: RemoteName, ...: any)
	local remote = reliable[name]
	assert(remote, `unknown remote {name}`)
	if player.Parent then
		remote:FireClient(player, ...)
	end
end

function Net.fireUnreliable(player: Player, name: RemoteName, ...: any)
	local remote = unreliable[name]
	assert(remote, `unknown unreliable remote {name}`)
	if player.Parent then
		remote:FireClient(player, ...)
	end
end

function Net.notify(player: Player, message: string, kind: ("info" | "success" | "error")?)
	Net.fire(player, "Notify", message, kind or "info")
end

return Net
