--!strict
-- Argument validation for remote handlers. Every function takes an `unknown`
-- straight from the network and returns a narrowed value, or nil if the value
-- is the wrong type, NaN, infinite, out of range or oversized.

local Guard = {}

-- Finite integer in [min, max].
function Guard.int(value: unknown, min: number, max: number): number?
	if typeof(value) ~= "number" then
		return nil
	end
	local n = value :: number
	if n ~= n or n == math.huge or n == -math.huge then
		return nil
	end
	if n ~= math.floor(n) or n < min or n > max then
		return nil
	end
	return n
end

function Guard.bool(value: unknown): boolean?
	if typeof(value) ~= "boolean" then
		return nil
	end
	return value :: boolean
end

-- Short string with no control characters.
function Guard.str(value: unknown, maxLen: number): string?
	if typeof(value) ~= "string" then
		return nil
	end
	local s = value :: string
	if #s == 0 or #s > maxLen or string.find(s, "%c") then
		return nil
	end
	return s
end

-- Fighter uids are server-issued decimal counters ("1", "2", ...).
function Guard.uid(value: unknown): string?
	local s = Guard.str(value, 12)
	if not s or not string.match(s, "^%d+$") then
		return nil
	end
	return s
end

return Guard
