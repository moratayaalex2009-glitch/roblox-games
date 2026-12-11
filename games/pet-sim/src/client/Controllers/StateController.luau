--!strict
-- StateController: the client's read-only copy of its own state, as pushed by
-- the server. UI reads from here and re-renders on change; it never computes
-- rewards or balances itself.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

type ClientState = Types.ClientState

local state: ClientState? = nil
local stateListeners: { (ClientState) -> () } = {}
local currencyListeners: { (coins: number, gems: number) -> () } = {}

local StateController = {}

local function emitState(newState: ClientState)
	state = newState
	for _, listener in stateListeners do
		task.spawn(listener, newState)
	end
	for _, listener in currencyListeners do
		task.spawn(listener, newState.coins, newState.gems)
	end
end

function StateController.get(): ClientState?
	return state
end

-- Called on every full state push (and right away if state is already known).
function StateController.onChanged(listener: (ClientState) -> ())
	table.insert(stateListeners, listener)
	if state then
		task.spawn(listener, state)
	end
end

-- Called whenever coins/gems change (cheap, frequent).
function StateController.onCurrency(listener: (coins: number, gems: number) -> ())
	table.insert(currencyListeners, listener)
	if state then
		task.spawn(listener, state.coins, state.gems)
	end
end

function StateController.init()
	Remotes.event("StateChanged").OnClientEvent:Connect(function(newState: ClientState)
		emitState(newState)
	end)
	Remotes.event("CurrencyChanged").OnClientEvent:Connect(function(coins: number, gems: number)
		local current = state
		if not current then
			return
		end
		current.coins = coins
		current.gems = gems
		for _, listener in currencyListeners do
			task.spawn(listener, coins, gems)
		end
	end)
end

function StateController.start()
	-- The server also pushes state once the profile loads; this covers the
	-- case where that push happened before our listener connected.
	local getState = Remotes.func("GetState")
	while not state do
		local ok, result = pcall(function()
			return getState:InvokeServer()
		end)
		if ok and typeof(result) == "table" and not state then
			emitState(result :: ClientState)
		end
		if not state then
			task.wait(1)
		end
	end
end

return StateController
