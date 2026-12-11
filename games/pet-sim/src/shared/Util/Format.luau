--!strict
-- Number formatting for UI: 1500 -> "1.5K", 12480 -> "12,480".

local Format = {}

local SUFFIXES = { "K", "M", "B", "T", "Qa", "Qi" }

function Format.commas(n: number): string
	local s = tostring(math.floor(n))
	local sign, digits = string.match(s, "^(-?)(%d+)$")
	if not digits then
		return s
	end
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return (sign or "") .. out
end

function Format.short(n: number): string
	if n ~= n then
		return "0"
	end
	local abs = math.abs(n)
	if abs < 1000 then
		return tostring(math.floor(n * 10 + 0.5) / 10)
	end
	local tier = 0
	while abs >= 1000 and tier < #SUFFIXES do
		abs /= 1000
		tier += 1
	end
	local rounded = math.floor(abs * 10) / 10
	local text = if rounded >= 100 or rounded == math.floor(rounded)
		then tostring(math.floor(rounded))
		else string.format("%.1f", rounded)
	return (if n < 0 then "-" else "") .. text .. SUFFIXES[tier]
end

-- Commas while it still fits on a phone pill, short form after that.
function Format.coins(n: number): string
	if math.abs(n) < 1_000_000 then
		return Format.commas(n)
	end
	return Format.short(n)
end

function Format.percent(p: number): string
	if p >= 1 then
		return string.format("%g%%", math.floor(p * 10 + 0.5) / 10)
	end
	return string.format("%g%%", p)
end

return table.freeze(Format)
