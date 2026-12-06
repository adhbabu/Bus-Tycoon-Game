--!strict
-- Sayı ve para biçimleri (Türkçe): binlik ayırıcı nokta, ondalık virgül. Saf modül.

local Format = {}

--- 1234567 → "1.234.567" (tam sayıya yuvarlanır; eksi işareti korunur).
function Format.thousands(value: number): string
	local rounded = math.round(value)
	local negative = rounded < 0
	local digits = tostring(math.abs(rounded))
	local parts = {}
	local first = #digits % 3
	if first > 0 then
		table.insert(parts, string.sub(digits, 1, first))
	end
	for i = first + 1, #digits, 3 do
		table.insert(parts, string.sub(digits, i, i + 2))
	end
	return (if negative then "-" else "") .. table.concat(parts, ".")
end

--- 12500 → "12.500 TL".
function Format.money(value: number): string
	return Format.thousands(value) .. " TL"
end

local function oneDecimal(value: number): string
	local scaled = math.floor(value * 10 + 0.5) / 10
	if scaled == math.floor(scaled) then
		return tostring(math.floor(scaled))
	end
	return (string.gsub(string.format("%.1f", scaled), "%.", ","))
end

--- Kısa biçim: 950 → "950 TL", 12500 → "12,5 B TL", 3400000 → "3,4 Mn TL", 2e9 → "2 Mr TL".
function Format.compact(value: number): string
	local abs = math.abs(value)
	local sign = if value < 0 then "-" else ""
	if abs >= 1e9 then
		return sign .. oneDecimal(abs / 1e9) .. " Mr TL"
	elseif abs >= 1e6 then
		return sign .. oneDecimal(abs / 1e6) .. " Mn TL"
	elseif abs >= 1e4 then
		return sign .. oneDecimal(abs / 1e3) .. " B TL"
	end
	return Format.money(value)
end

--- Süre: 75 → "1 dk 15 sn", 40 → "40 sn".
function Format.duration(seconds: number): string
	local total = math.max(math.floor(seconds + 0.5), 0)
	local minutes, rest = total // 60, total % 60
	if minutes == 0 then
		return `{rest} sn`
	elseif rest == 0 then
		return `{minutes} dk`
	end
	return `{minutes} dk {rest} sn`
end

return Format
