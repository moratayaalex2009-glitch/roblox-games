--!strict
-- Guard: rate limiting + argument checks shared by every remote handler.
-- Validate type -> range -> permission -> plausibility, drop bad requests quietly.

local Players = game:GetService("Players")

type Bucket = { tokens: number, last: number }

local buckets: { [Player]: { [string]: Bucket } } = {}

Players.PlayerRemoving:Connect(function(player)
	buckets[player] = nil
end)

local Guard = {}

-- Token bucket per player per key. `ratePerSec` refill, `burst` max tokens.
function Guard.allow(player: Player, key: string, ratePerSec: number, burst: number): boolean
	local now = os.clock()
	local playerBuckets = buckets[player]
	if not playerBuckets then
		playerBuckets = {}
		buckets[player] = playerBuckets
	end
	local bucket = playerBuckets[key]
	if not bucket then
		bucket = { tokens = burst, last = now }
		playerBuckets[key] = bucket
	end
	bucket.tokens = math.min(burst, bucket.tokens + (now - bucket.last) * ratePerSec)
	bucket.last = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

-- Returns the value as an integer in [min, max], or nil (rejects NaN, inf, fractions).
function Guard.int(value: unknown, min: number, max: number): number?
	if typeof(value) ~= "number" then
		return nil
	end
	if value ~= value or value ~= math.floor(value) then
		return nil
	end
	if value < min or value > max then
		return nil
	end
	return value
end

-- Returns the value if it is a string of bounded length, else nil.
function Guard.str(value: unknown, maxLen: number): string?
	if typeof(value) ~= "string" then
		return nil
	end
	if #value == 0 or #value > maxLen then
		return nil
	end
	return value
end

return table.freeze(Guard)
