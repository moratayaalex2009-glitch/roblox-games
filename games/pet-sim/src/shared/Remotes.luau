--!strict
-- Remotes: the one place remote names live. The server creates the folder and
-- every remote on first use; the client only waits for them. Adding a remote
-- = add its name to one of the lists below.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- Server -> client pushes and client -> server fire-and-forget requests.
export type EventName =
	"StateChanged" -- server -> client: Types.ClientState
	| "CurrencyChanged" -- server -> client: coins, gems
	| "CoinsEarned" -- server -> client: amount, world position
	| "Target" -- client -> server: breakable Instance or nil
	| "TargetCleared" -- server -> client: the server dropped your target (Instance)

-- Client -> server requests that return Types.ActionResult / HatchResult / ClientState.
export type FunctionName =
	"GetState"
	| "HatchEgg"
	| "EquipPet"
	| "EquipBest"
	| "FusePet"
	| "DeletePet"
	| "UnlockWorld"
	| "TeleportWorld"
	| "Rebirth"

local EVENTS: { EventName } =
	{ "StateChanged", "CurrencyChanged", "CoinsEarned", "Target", "TargetCleared" }
local FUNCTIONS: { FunctionName } = {
	"GetState",
	"HatchEgg",
	"EquipPet",
	"EquipBest",
	"FusePet",
	"DeletePet",
	"UnlockWorld",
	"TeleportWorld",
	"Rebirth",
}

local FOLDER_NAME = "Remotes"
local IS_SERVER = RunService:IsServer()

local folder: Folder? = nil

local function getFolder(): Folder
	if folder then
		return folder
	end
	if IS_SERVER then
		local created = Instance.new("Folder")
		created.Name = FOLDER_NAME
		for _, name in EVENTS do
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = created
		end
		for _, name in FUNCTIONS do
			local remote = Instance.new("RemoteFunction")
			remote.Name = name
			remote.Parent = created
		end
		created.Parent = ReplicatedStorage
		folder = created
		return created
	end
	local found = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	assert(found:IsA("Folder"), "Remotes must be a Folder")
	folder = found
	return found
end

local Remotes = {}

function Remotes.event(name: EventName): RemoteEvent
	local remote = if IS_SERVER
		then getFolder():FindFirstChild(name)
		else getFolder():WaitForChild(name)
	assert(remote and remote:IsA("RemoteEvent"), `missing RemoteEvent {name}`)
	return remote
end

function Remotes.func(name: FunctionName): RemoteFunction
	local remote = if IS_SERVER
		then getFolder():FindFirstChild(name)
		else getFolder():WaitForChild(name)
	assert(remote and remote:IsA("RemoteFunction"), `missing RemoteFunction {name}`)
	return remote
end

return Remotes
