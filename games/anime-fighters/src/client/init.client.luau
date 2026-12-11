--!strict
-- THE client entry point. State listens for snapshots first, then every
-- controller builds its UI (init) before any of them start listening/looping
-- (start). Controllers are required dynamically (hence the `any` cast on
-- require); each controller types its own dependencies. Finally we ask the
-- server for a fresh snapshot, in case the first push arrived before our
-- listeners existed.

local State = require(script.Lib.State)
local Net = require(script.Lib.Net)
local Controllers = script.Controllers

type Controller = { init: (() -> ())?, start: (() -> ())? }

State.init()

local loaded: { [string]: Controller } = {}
for _, child in Controllers:GetChildren() do
	if child:IsA("ModuleScript") then
		loaded[child.Name] = (require :: any)(child) :: Controller
	end
end

for name, controller in loaded do
	if controller.init then
		local ok, err = pcall(controller.init)
		if not ok then
			warn(`[Client] {name}.init failed: {err}`)
		end
	end
end

for _, controller in loaded do
	if controller.start then
		task.spawn(controller.start)
	end
end

Net.fire("RequestSync")
