--!strict
-- THE server entry point. Every system is a ModuleScript in Services/.
-- Two phases: init() for all (wire remotes, no long loops), then start() for
-- all (loops, player hooks). Remotes are created when Lib/Net is first required.

local Services = script:WaitForChild("Services")

type System = { init: (() -> ())?, start: (() -> ())? }

local loaded: { [string]: System } = {}
for _, child in Services:GetChildren() do
	if child:IsA("ModuleScript") then
		loaded[child.Name] = (require :: any)(child) :: System
	end
end

for name, system in loaded do
	if system.init then
		local ok, err = pcall(system.init)
		if not ok then
			warn(`[Server] {name}.init failed: {err}`)
		end
	end
end

for _, system in loaded do
	if system.start then
		task.spawn(system.start)
	end
end
