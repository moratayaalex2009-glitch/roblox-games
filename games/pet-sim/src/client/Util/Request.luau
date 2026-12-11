--!strict
-- Request: call a server RemoteFunction, never error, toast server refusals.
-- The client only asks; the server decides and replies with { ok, message }.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Toast = require(script.Parent.Parent.UI.Toast)

local Request = {}

function Request.invoke(name: Remotes.FunctionName, ...: any): { [string]: any }
	local args = table.pack(...)
	local ok, result = pcall(function()
		return Remotes.func(name):InvokeServer(table.unpack(args, 1, args.n))
	end)
	if not ok or typeof(result) ~= "table" then
		Toast.show("Something went wrong. Try again!")
		return { ok = false }
	end
	if result.ok == false and typeof(result.message) == "string" then
		Toast.show(result.message)
	end
	return result
end

return Request
