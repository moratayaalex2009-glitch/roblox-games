--!strict
-- Pet Sim client entry point (the only LocalScript). Waits for the initial
-- replication, then init() every controller before start() any of them.

if not game:IsLoaded() then
	game.Loaded:Wait()
end
game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Controllers = script:WaitForChild("Controllers")

local loaded: { [string]: any } = {}
for _, child in Controllers:GetChildren() do
	if child:IsA("ModuleScript") then
		loaded[child.Name] = require(child) :: any
	end
end

for _, controller in loaded do
	if typeof(controller.init) == "function" then
		controller.init()
	end
end

for _, controller in loaded do
	if typeof(controller.start) == "function" then
		task.spawn(controller.start)
	end
end
