--!strict
-- "Yoğun saat" kuralları (saf; Roblox'suz, CI testleri okur). Sunucu çapında kısa olay: ortalama INTERVAL saniyede bir
-- (± JITTER), üstünden en az bir hat geçen bir durakta DURATION saniye boyunca yolcu gelişi FACTOR katı (Systems/RushHour,
-- Systems/Passengers). Durak seçimi ağırlıklı rastgeledir: kalabalık (ağırlığı büyük) ve çok hatlı duraklar daha
-- olası; az önceki durak başka aday varsa yeniden seçilmez.

export type Rules = {
	INTERVAL: number,
	JITTER: number,
	DURATION: number,
	FACTOR: number,
	RETRY: number,
}

export type Candidate = {
	id: string,
	weight: number, -- durağın yolcu ağırlığı (City.STOPS[].weight)
	lines: number, -- duraktan geçen hat sayısı (sunucudaki bütün oyuncuların)
}

local Rush = {}

Rush.MIN_DELAY = 30 -- bozuk ayarda bile olaylar arası en kısa süre (sn)
Rush.MAX_LINES = 4 -- puanda sayılan en çok hat (çok hatlı durak tek başına her şeyi almasın)

local function finite(value: number, fallback: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

--- Sonraki olaya kadar bekleme (sn): INTERVAL ± JITTER; roll [0, 1) aralığında rastgele sayı.
function Rush.delay(rules: Rules, roll: number): number
	local interval = math.max(finite(rules.INTERVAL, 720), 0)
	local jitter = math.clamp(finite(rules.JITTER, 0), 0, interval)
	local t = math.clamp(finite(roll, 0.5), 0, 1)
	return math.max(interval + (t * 2 - 1) * jitter, Rush.MIN_DELAY)
end

--- Olay süresi (sn), en az 1.
function Rush.duration(rules: Rules): number
	return math.max(finite(rules.DURATION, 180), 1)
end

--- Yolcu gelişi çarpanı (en az 1).
function Rush.factor(rules: Rules): number
	return math.max(finite(rules.FACTOR, 1), 1)
end

--- Durağın seçilme puanı: ağırlık × (1 + hat sayısı, en çok MAX_LINES). Hattı olmayan durak 0.
function Rush.score(candidate: Candidate): number
	local lines = math.floor(finite(candidate.lines, 0))
	if lines < 1 then
		return 0
	end
	return math.max(finite(candidate.weight, 0), 0) * (1 + math.min(lines, Rush.MAX_LINES))
end

--- Olayın durağı: puanla ağırlıklı rastgele (roll [0, 1)). Puanı 0 olan durak seçilmez; `last` (az önceki durak)
--- başka aday varsa seçilmez. Aday yoksa nil.
function Rush.pick(candidates: { Candidate }, last: string?, roll: number): string?
	local pool: { Candidate } = {}
	for _, candidate in candidates do
		if Rush.score(candidate) > 0 then
			table.insert(pool, candidate)
		end
	end
	if #pool > 1 and last then
		for index = #pool, 1, -1 do
			if pool[index].id == last then
				table.remove(pool, index)
			end
		end
	end
	if #pool == 0 then
		return nil
	end
	table.sort(pool, function(a: Candidate, b: Candidate): boolean
		return a.id < b.id -- sunucudan sunucuya aynı sıra (sözlük sırası değişebilir)
	end)
	local total = 0
	for _, candidate in pool do
		total += Rush.score(candidate)
	end
	local target = math.clamp(finite(roll, 0), 0, 1) * total
	local sum = 0
	for _, candidate in pool do
		sum += Rush.score(candidate)
		if target < sum then
			return candidate.id
		end
	end
	return pool[#pool].id
end

return Rush
