--!strict
-- Hat seviyesi (saf): Normal (0) → Hızlı → Ekspres → Süper Ekspres (Config.LINE_LEVELS). Seviyenin bonusu o hattın
-- sefer gelirine eklenir (bilet × (1 + bonus)); bedel hattın biletiyle orantılıdır. Kurallar parametreyle verilir:
-- modül hiçbir şey require etmez (CI testleri de okur). Sunucu tek yetkilidir (Systems/Lines: UpgradeLine); istemci
-- yalnız hatlar panelinde gösterir.

export type Level = { name: string, nameEn: string, bonus: number, cost: number }

export type Rules = {
	LINE_LEVELS: { Level },
	LINE_LEVEL_ROUND: number,
}

local LineLevel = {}

LineLevel.BASE_NAME = "Normal" -- 0. seviye (iki dilde aynı)

--- En üst seviye.
function LineLevel.max(rules: Rules): number
	return #rules.LINE_LEVELS
end

--- Kayıttan ya da durumdan gelen seviye: 0..max tam sayı; bozuksa 0.
function LineLevel.clamp(rules: Rules, value: unknown): number
	if typeof(value) ~= "number" then
		return 0
	end
	local n = value :: number
	if n ~= n or n == math.huge or n == -math.huge then
		return 0
	end
	return math.clamp(math.floor(n), 0, LineLevel.max(rules))
end

--- Seviyenin bilet bonusu (0 = Normal).
function LineLevel.bonus(rules: Rules, level: number): number
	local entry = rules.LINE_LEVELS[LineLevel.clamp(rules, level)]
	return if entry then entry.bonus else 0
end

--- Sefer gelirinin hat çarpanı: 1 + bonus.
function LineLevel.factor(rules: Rules, level: number): number
	return 1 + LineLevel.bonus(rules, level)
end

--- `level` seviyesine çıkma bedeli (1..max), hattın biletine (yolcu başı $) göre; geçersizse nil.
function LineLevel.cost(rules: Rules, level: number, fare: number): number?
	local entry = rules.LINE_LEVELS[level]
	if not entry or level ~= math.floor(level) or fare ~= fare or fare <= 0 or fare == math.huge then
		return nil
	end
	local round = math.max(rules.LINE_LEVEL_ROUND, 1)
	return math.ceil(entry.cost * fare / round) * round
end

--- Bir sonraki seviyenin bedeli; en üstteyse nil.
function LineLevel.nextCost(rules: Rules, current: number, fare: number): number?
	return LineLevel.cost(rules, LineLevel.clamp(rules, current) + 1, fare)
end

--- Seviyenin adı ("Normal", "Hızlı", …; dil "en" İngilizce).
function LineLevel.name(rules: Rules, level: number, lang: string): string
	local entry = rules.LINE_LEVELS[LineLevel.clamp(rules, level)]
	if not entry then
		return LineLevel.BASE_NAME
	end
	return if lang == "en" then entry.nameEn else entry.name
end

--- Dar yerler için kısa ad: ilk sözcük ("Süper Ekspres" → "Süper").
function LineLevel.short(rules: Rules, level: number, lang: string): string
	local name = LineLevel.name(rules, level, lang)
	return string.match(name, "^(%S+)") or name
end

return LineLevel
