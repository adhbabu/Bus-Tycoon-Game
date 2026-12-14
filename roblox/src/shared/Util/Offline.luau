--!strict
-- "Sen yokken kazanç" kuralları (saf): ölçülen sefer gelirinin dakikalık hızı, kuramsal üst sınır ve ayrılık süresinin
-- kazancı. Kurallar (Config.OFFLINE) parametreyle verilir: modül hiçbir şey require etmez (CI testleri de okur).
-- Sunucu tek yetkilidir (Systems/Offline); saat hep sunucunun os.time()'ıdır.
--
-- Kayıttaki durum (Profile.offline; ömür boyu, rebirth'te korunur):
--   rate    : son oynanan yerdeki dakikalık sefer geliri ($/dk; 2x bileti ve arkadaş bonusu hariç, üstel ortalama)
--   seen    : oyuncunun en son oyunda görüldüğü an (os.time; 0 = hiç: eski kayıt ilk girişte kazanç almaz)
--   pending : kasaya henüz girmemiş kazanç ($; "Al" ya da kendiliğinden alınır, hiç kaybolmaz)
--   claims  : alınan "sen yokken" kazancı sayısı (ilk alım sonrası işler için; ör. bildirim izni bir kez sorulur)

export type Rules = {
	OFFLINE: {
		SHARE: number,
		MIN_SECONDS: number,
		MAX_SECONDS: number,
		SMOOTHING: number,
	},
}

export type State = {
	rate: number,
	seen: number,
	pending: number,
	claims: number,
}

local Offline = {}

local MAX_AMOUNT = 1e15
local MAX_RATE = 1e13

local function finite(value: unknown, min: number, max: number): number
	if typeof(value) ~= "number" then
		return min
	end
	local n = value :: number
	if n ~= n then
		return min
	end
	return math.clamp(n, min, max)
end

--- Yeni oyuncunun durumu.
function Offline.default(): State
	return { rate = 0, seen = 0, pending = 0, claims = 0 }
end

--- Kayıttan okunan durum → geçerli durum (bozuk alanlar sıfır).
function Offline.sanitize(raw: unknown): State
	local data: { [string]: any } = if typeof(raw) == "table" then raw :: any else {}
	return {
		rate = finite(data.rate, 0, MAX_RATE),
		seen = math.floor(finite(data.seen, 0, 1e12)),
		pending = math.floor(finite(data.pending, 0, MAX_AMOUNT)),
		claims = math.floor(finite(data.claims, 0, 1e9)),
	}
end

--- Dakikalık örnekle üstel ortalama: rate + (örnek - rate) × SMOOTHING.
function Offline.smooth(rules: Rules, rate: number, sample: number): number
	local weight = math.clamp(rules.OFFLINE.SMOOTHING, 0, 1)
	local value = rate + (math.max(sample, 0) - rate) * weight
	return if value == value then math.clamp(value, 0, MAX_RATE) else 0
end

--- Bir otobüsün kuramsal en çok dakikalık geliri: her ayakta (yön) tam dolu; ayak = uzunluk / hız + bekleme.
function Offline.busRate(capacity: number, speed: number, length: number, dwell: number, fare: number): number
	local leg = math.max(length, 0) / math.max(speed, 1e-3) + math.max(dwell, 0)
	if leg <= 0 or capacity ~= capacity or fare ~= fare then
		return 0
	end
	return math.max(capacity, 0) * math.max(fare, 0) * 60 / leg
end

--- Ayrılık süresi (sn): seen hiç yazılmadıysa ya da saat geri gittiyse 0.
function Offline.away(seen: number, now: number): number
	if seen <= 0 or now <= seen then
		return 0
	end
	return now - seen
end

--- Ayrılığın kazancı: MIN_SECONDS'tan kısaysa 0; en çok MAX_SECONDS sayılır; hız × süre × SHARE, aşağı yuvarlı.
function Offline.earnings(rules: Rules, rate: number, away: number): number
	local options = rules.OFFLINE
	if rate ~= rate or rate <= 0 or away ~= away or away < options.MIN_SECONDS then
		return 0
	end
	local seconds = math.min(away, options.MAX_SECONDS)
	return math.floor(math.min(rate * seconds / 60 * options.SHARE, MAX_AMOUNT))
end

--- Ayrılığın sınırının dolduğu an (os.time): bundan sonra kazanç artmaz (ileride hatırlatma bildirimi için).
function Offline.fullAt(rules: Rules, seen: number): number
	return seen + rules.OFFLINE.MAX_SECONDS
end

return Offline
