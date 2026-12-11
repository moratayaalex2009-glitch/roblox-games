--!strict
-- Client side of the remote API. The server creates every remote; the client
-- only waits for them. Requests sent here are suggestions: the server decides.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

type RemoteName = Remotes.RemoteName

local Net = {}

local folder = ReplicatedStorage:WaitForChild(Remotes.FolderName)

function Net.fire(name: RemoteName, ...: any)
	local remote = folder:WaitForChild(name)
	if remote:IsA("RemoteEvent") then
		remote:FireServer(...)
	end
end

function Net.on(name: RemoteName, handler: (...any) -> ()): RBXScriptConnection?
	local remote = folder:WaitForChild(name)
	if remote:IsA("RemoteEvent") then
		return remote.OnClientEvent:Connect(handler)
	elseif remote:IsA("UnreliableRemoteEvent") then
		return remote.OnClientEvent:Connect(handler)
	end
	return nil
end

return Net
