--!strict
-- Panels: only one big panel open at a time. Controllers register theirs by name.

local Components = require(script.Parent.Components)

type Entry = { panel: Components.Panel, onOpen: (() -> ())? }

local registry: { [string]: Entry } = {}
local current: string? = nil

local Panels = {}

function Panels.register(name: string, panel: Components.Panel, onOpen: (() -> ())?)
	registry[name] = { panel = panel, onOpen = onOpen }
	panel.onClose(function()
		if current == name then
			current = nil
		end
	end)
end

function Panels.open(name: string)
	local entry = registry[name]
	if not entry then
		return
	end
	if current and current ~= name then
		local previous = registry[current]
		if previous then
			previous.panel.hide()
		end
	end
	current = name
	if entry.onOpen then
		entry.onOpen()
	end
	entry.panel.show()
end

function Panels.close()
	if current then
		local entry = registry[current]
		if entry then
			entry.panel.hide()
		end
	end
end

function Panels.toggle(name: string)
	if current == name then
		Panels.close()
	else
		Panels.open(name)
	end
end

return Panels
