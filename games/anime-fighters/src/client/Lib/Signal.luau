--!strict
-- Minimal signal for client-side state changes. connect() returns a
-- disconnect function; keep it and call it when the listener goes away.

export type Signal = {
	connect: (handler: (...any) -> ()) -> () -> (),
	fire: (...any) -> (),
}

local Signal = {}

function Signal.new(): Signal
	local handlers: { [number]: (...any) -> () } = {}
	local nextId = 0
	return {
		connect = function(handler: (...any) -> ()): () -> ()
			nextId += 1
			local id = nextId
			handlers[id] = handler
			return function()
				handlers[id] = nil
			end
		end,
		fire = function(...: any)
			for _, handler in handlers do
				task.spawn(handler, ...)
			end
		end,
	}
end

return Signal
