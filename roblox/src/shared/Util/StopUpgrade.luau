--!strict
-- Durak yükseltmeleri (saf): bedel, ek yolcu akışı, biniş payı, yoğunluk ve kayıt temizliği. Kurallar (Config)
-- parametreyle verilir: modül hiçbir şey require etmez, CI'da düz Luau ile test edilir.
--
-- Model: her durağın herkese ortak bir bekleyen havuzu vardır (Systems/Passengers). Bir oyuncu durağı yükseltince
-- o oyuncu için ayrı bir küçük havuz dolar: saniyede PASSENGER_RATE × ağırlık × bonus(seviye), en çok
-- PASSENGER_CAP × bonus(seviye). Oyuncunun aracı durakta önce ortak havuzdan yükseltme yokmuş gibi alır (Economy.board),
-- boş kalan yeri kendi havuzundan doldurur (topUp). Böylece ortak havuz yükseltmeden hiç etkilenmez: başka oyuncunun
-- yükseltmesi senin yolcunu ne alır ne de sana yolcu verir.
-- Bedel durağın ağırlığıyla orantılıdır (ek yolcu da öyle): geri ödeme süresi her durakta aynıdır.

export type Level = {
	name: string, -- Türkçe ("Bank")
	nameEn: string, -- İngilizce ("Bench")
	bonus: number, -- toplam ek yolcu payı (ortak geliş hızının katı; seviyeyle birikir)
	cost: number, -- bu seviyeyi kurmanın bedeli, ağırlığı 1 olan durakta ($)
}

export type Rules = {
	STOP_UPGRADES: { Level },
	STOP_UPGRADE_MIN_WEIGHT: number,
	STOP_UPGRADE_ROUND: number,
	STOP_BUSY_STEP: number,
	PASSENGER_RATE: number,
	PASSENGER_CAP: number,
}

-- Kayıtta durak → seviye (yalnız 1..en üst; 0 yazılmaz)
export type Levels = { [string]: number }

local StopUpgrade = {}

StopUpgrade.MAX_STOPS = 256 -- kayıtta en çok bu kadar yükseltilmiş durak (bozuk kayıt şişmesin)
StopUpgrade.BUSY_MAX = 5 -- yoğunluk noktası sayısı
local MAX_ID_LENGTH = 24

local function finite(value: number, fallback: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

--- En üst seviye (seviye sayısı).
function StopUpgrade.maxLevel(rules: Rules): number
	return #rules.STOP_UPGRADES
end

--- Herhangi bir değeri geçerli seviyeye çevirir: tam sayı, 0..en üst (bozuksa 0).
function StopUpgrade.level(rules: Rules, value: unknown): number
	if typeof(value) ~= "number" then
		return 0
	end
	local n = value :: number
	if n ~= n then
		return 0
	end
	return math.clamp(math.floor(n), 0, StopUpgrade.maxLevel(rules))
end

--- `level` seviyesini (1..en üst) kurmanın bedeli; sınır dışında nil. Ağırlıkla orantılı, en az MIN_WEIGHT kadar;
--- STOP_UPGRADE_ROUND'un katına yuvarlanır.
function StopUpgrade.cost(rules: Rules, weight: number, level: number): number?
	local entry = rules.STOP_UPGRADES[level]
	if not entry or level ~= math.floor(level) then
		return nil
	end
	local w = math.max(finite(weight, 0), rules.STOP_UPGRADE_MIN_WEIGHT)
	local step = math.max(rules.STOP_UPGRADE_ROUND, 1)
	return math.max(math.floor(entry.cost * w / step + 0.5) * step, step)
end

--- Şimdiki seviyeden bir sonrakinin bedeli; en üst seviyedeyse nil.
function StopUpgrade.nextCost(rules: Rules, weight: number, current: number): number?
	return StopUpgrade.cost(rules, weight, StopUpgrade.level(rules, current) + 1)
end

--- Seviyenin toplam ek yolcu payı (0. seviye 0).
function StopUpgrade.bonus(rules: Rules, level: number): number
	local entry = rules.STOP_UPGRADES[StopUpgrade.level(rules, level)]
	return if entry then math.max(entry.bonus, 0) else 0
end

--- Seviyenin adı oyuncunun dilinde ("en" İngilizce, diğer her şey Türkçe); 0. seviyede boş.
function StopUpgrade.name(rules: Rules, level: number, lang: string): string
	local entry = rules.STOP_UPGRADES[StopUpgrade.level(rules, level)]
	if not entry then
		return ""
	end
	return if lang == "en" then entry.nameEn else entry.name
end

--- Yükseltmenin ek yolcu akışı (yolcu/sn), yalnız sahibine.
function StopUpgrade.rate(rules: Rules, weight: number, level: number): number
	return math.max(rules.PASSENGER_RATE, 0) * math.max(finite(weight, 0), 0) * StopUpgrade.bonus(rules, level)
end

--- Ek havuzun üst sınırı (yolcu).
function StopUpgrade.cap(rules: Rules, level: number): number
	return math.max(rules.PASSENGER_CAP, 0) * StopUpgrade.bonus(rules, level)
end

--- Ek havuzu `dt` saniye doldurur (sınırda durur; bozuk değer 0'dan başlar).
function StopUpgrade.fill(rules: Rules, weight: number, level: number, pool: number, dt: number): number
	local current = math.max(finite(pool, 0), 0)
	local step = math.max(finite(dt, 0), 0)
	return math.min(current + StopUpgrade.rate(rules, weight, level) * step, StopUpgrade.cap(rules, level))
end

--- Ortak havuzdan `boarded` yolcu binmiş araca ek havuzdan binen (boş yer kadar, havuzun tam sayısı kadar).
function StopUpgrade.topUp(capacity: number, boarded: number, pool: number): number
	local free = math.max(math.floor(finite(capacity, 0)) - math.max(math.floor(finite(boarded, 0)), 0), 0)
	return math.clamp(math.floor(finite(pool, 0)), 0, free)
end

--- Bu oyuncu için durağa dakikada gelen yolcu: (ortak, yükseltmeden gelen ek).
function StopUpgrade.perMinute(rules: Rules, weight: number, level: number): (number, number)
	local shared = 60 * math.max(rules.PASSENGER_RATE, 0) * math.max(finite(weight, 0), 0)
	return shared, 60 * StopUpgrade.rate(rules, weight, level)
end

--- "Otobüsleri ayarla" için durağın bu oyuncudaki etkin ağırlığı (ortak + ek akış).
function StopUpgrade.effectiveWeight(rules: Rules, weight: number, level: number): number
	return math.max(finite(weight, 0), 0) * (1 + StopUpgrade.bonus(rules, level))
end

--- Yoğunluk noktası (1..5): dakikada gelen yolcunun STOP_BUSY_STEP'te biri, yukarı yuvarlanır.
function StopUpgrade.busy(rules: Rules, perMinute: number): number
	local step = math.max(rules.STOP_BUSY_STEP, 1)
	return math.clamp(math.ceil(math.max(finite(perMinute, 0), 0) / step), 1, StopUpgrade.BUSY_MAX)
end

--- Kayıttan gelen seviyeleri temizler: kimlik biçiminde anahtar, 1..en üst tam sayı, en çok MAX_STOPS durak.
--- Durağın şehirde olup olmadığına bakmaz (başka şehrin sunucusunda yüklenen kayıt düşmesin; bilinmeyen durak
--- oyunda hiçbir şey yapmaz).
function StopUpgrade.sanitize(rules: Rules, raw: unknown): Levels
	local levels: Levels = {}
	if typeof(raw) ~= "table" then
		return levels
	end
	local keys: { string } = {}
	for key, value in raw :: { [any]: any } do
		if
			typeof(key) == "string"
			and #key > 0
			and #key <= MAX_ID_LENGTH
			and string.match(key, "^[%w_]+$") ~= nil
			and StopUpgrade.level(rules, value) > 0
		then
			table.insert(keys, key)
		end
	end
	table.sort(keys) -- sınırı aşan kayıtta hangilerinin kalacağı belirli olsun
	for index, key in keys do
		if index > StopUpgrade.MAX_STOPS then
			break
		end
		levels[key] = StopUpgrade.level(rules, (raw :: any)[key])
	end
	return levels
end

--- Tur başına ilerlemeyi siler (rebirth): bütün durak yükseltmeleri kalkar. Yerinde değiştirir.
function StopUpgrade.reset(profile: { stopLevels: Levels })
	profile.stopLevels = {}
end

return StopUpgrade
