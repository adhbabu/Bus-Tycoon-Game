--!strict
-- Sayı ve para biçimleri. Para birimi dolar, simge başta: "$" (Config.CURRENCY ile aynı, tests/run.luau denetler).
-- Türkçe: binlik ayırıcı nokta, ondalık virgül ("$12.500", "$12,5 B"). İngilizce: binlik virgül, ondalık nokta
-- ("$12,500", "$12.5K"). Saf modül.
-- Dil her çağrıda verilebilir; verilmezse varsayılan dil (istemci açılışta oyuncunun diline ayarlar, sunucuda Türkçe).

export type Lang = "tr" | "en"

local Format = {}

local defaultLang: Lang = "tr"

--- Varsayılan dil (yalnız istemci: tek oyuncu var; sunucu her çağrıda dili kendisi verir).
function Format.setDefault(lang: Lang)
	defaultLang = lang
end

local function pick(lang: Lang?): Lang
	if lang == "en" or lang == "tr" then
		return lang :: Lang
	end
	return defaultLang
end

--- 1234567 → "1.234.567" (en: "1,234,567"); tam sayıya yuvarlanır, eksi işareti korunur.
function Format.thousands(value: number, lang: Lang?): string
	local rounded = math.round(value)
	local negative = rounded < 0
	local digits = string.format("%.0f", math.abs(rounded)) -- tostring büyük sayıda üslü yazabilir (1e+15)
	local parts = {}
	local first = #digits % 3
	if first > 0 then
		table.insert(parts, string.sub(digits, 1, first))
	end
	for i = first + 1, #digits, 3 do
		table.insert(parts, string.sub(digits, i, i + 2))
	end
	local separator = if pick(lang) == "en" then "," else "."
	return (if negative then "-" else "") .. table.concat(parts, separator)
end

local SYMBOL = "$"

-- Simge sayının önüne, eksi işaretinin arkasına: "-12.500" → "-$12.500".
local function withSymbol(text: string): string
	if string.sub(text, 1, 1) == "-" then
		return "-" .. SYMBOL .. string.sub(text, 2)
	end
	return SYMBOL .. text
end

--- 12500 → "$12.500" (en: "$12,500"); eksi tutar "-$12.500".
function Format.money(value: number, lang: Lang?): string
	return withSymbol(Format.thousands(value, lang))
end

local function oneDecimal(value: number, lang: Lang): string
	local scaled = math.floor(value * 10 + 0.5) / 10
	if scaled == math.floor(scaled) then
		return tostring(math.floor(scaled))
	end
	local text = string.format("%.1f", scaled)
	if lang == "en" then
		return text
	end
	return (string.gsub(text, "%.", ","))
end

--- Bir ondalıklı sayı (çarpan): 1.5 → "1,5" (en: "1.5"), 2 → "2".
function Format.decimal(value: number, lang: Lang?): string
	return oneDecimal(value, pick(lang))
end

--- Para birimsiz kısa sayı (dar kutular için): 950 → "950", 1500 → "1.500", 12500 → "12,5 B", 3400000 → "3,4 Mn",
--- 2e9 → "2 Mr" (en: "1,500", "12.5K", "3.4M", "2B").
function Format.short(value: number, lang: Lang?): string
	local l: Lang = pick(lang) :: Lang
	local abs = math.abs(value)
	local sign = if value < 0 then "-" else ""
	local en = l == "en"
	if abs >= 1e9 then
		return sign .. oneDecimal(abs / 1e9, l) .. (if en then "B" else " Mr")
	elseif abs >= 1e6 then
		return sign .. oneDecimal(abs / 1e6, l) .. (if en then "M" else " Mn")
	elseif abs >= 1e4 then
		return sign .. oneDecimal(abs / 1e3, l) .. (if en then "K" else " B")
	end
	return Format.thousands(value, l)
end

--- Kısa para biçimi: 950 → "$950", 12500 → "$12,5 B", 3400000 → "$3,4 Mn", 2e9 → "$2 Mr"
--- (en: "$12.5K", "$3.4M", "$2B").
function Format.compact(value: number, lang: Lang?): string
	return withSymbol(Format.short(value, lang))
end

--- Süre: 75 → "1 dk 15 sn", 40 → "40 sn" (en: "1 min 15 s", "40 s").
function Format.duration(seconds: number, lang: Lang?): string
	local en = pick(lang) == "en"
	local min, sec = if en then "min" else "dk", if en then "s" else "sn"
	local total = math.max(math.floor(seconds + 0.5), 0)
	local minutes, rest = total // 60, total % 60
	if minutes == 0 then
		return `{rest} {sec}`
	elseif rest == 0 then
		return `{minutes} {min}`
	end
	return `{minutes} {min} {rest} {sec}`
end

return Format
