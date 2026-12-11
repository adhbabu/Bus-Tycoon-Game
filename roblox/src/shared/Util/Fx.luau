--!strict
-- Görsel efektlerin saf kuralları (Roblox'suz; tests/run.luau denetler, istemci Controllers/Effects, Celebrate ve
-- CityLife kullanır). Oyuncunun efekt düzeyi Util/Settings'te ("full" tam, "low" az, "off" kapalı; seçmediyse
-- cihaza göre: Fx.defaultLevel). Burada: düzeyin bütçeleri, uçan para yazısının kademesi, yazıların birleşmesi ve
-- sınırı, uçan paraların ve gelir sesinin sıklığı, kamera uzaklığına göre araba / yolcu / dron / uçak sayıları.
-- Bütün sayılar düzeyle ölçeklenir; "off" yeni efektlerin hepsini kapatır (yalnız sade "+$" yazısı kalır).

export type Level = "full" | "low" | "off" -- Util/Settings.EffectLevel ile aynı (saf modüller birbirini require etmez)

export type Budget = {
	popups: number, -- aynı anda görünen para yazısı
	sparkles: number, -- duraktaki altın kıvılcım (madeni para) sayısı
	flightGap: number, -- uçan para seferleri arası en az (sn)
	flightCoins: number, -- bir seferdeki en çok madeni para
	confetti: number, -- kutlamadaki konfeti parçası
	bursts: number, -- havai fişek patlaması
	cars: number, -- yakın görünümde en çok araba
	people: number, -- bütün duraklarda en çok yolcu figürü
	perStop: number, -- bir durakta en çok yolcu figürü
	drones: number, -- yakın görünümde gökteki dron
	planes: number, -- dünya haritası: uçak
	highway: number, -- dünya haritası: otoyolda kayan araba ışığı
}

export type Slot = {
	key: string, -- durak (konum ızgarası) anahtarı
	amount: number,
	born: number, -- ilk göründüğü an (sn)
	last: number, -- son birleşme (sn)
}

export type Gate = {
	last: number, -- son geçiş (sn); hiç geçmediyse -math.huge
}

export type Streak = {
	count: number, -- art arda gelen kazanç sayısı
	last: number, -- son kazanç (sn)
}

local Fx = {}

Fx.BUDGETS = table.freeze({
	full = table.freeze({
		popups = 8,
		sparkles = 8,
		flightGap = 0.6,
		flightCoins = 5,
		confetti = 36,
		bursts = 3,
		cars = 40,
		people = 72,
		perStop = 6,
		drones = 4,
		planes = 4,
		highway = 12,
	} :: Budget),
	low = table.freeze({
		popups = 4,
		sparkles = 4,
		flightGap = 1.2,
		flightCoins = 3,
		confetti = 12,
		bursts = 1,
		cars = 14,
		people = 24,
		perStop = 3,
		drones = 0,
		planes = 2,
		highway = 4,
	} :: Budget),
	off = table.freeze({
		popups = 6, -- sade, parlamayan "+$" yazısı (eskisi gibi; bilgi olarak kalır)
		sparkles = 0,
		flightGap = math.huge,
		flightCoins = 0,
		confetti = 0,
		bursts = 0,
		cars = 0,
		people = 0,
		perStop = 0,
		drones = 0,
		planes = 0,
		highway = 0,
	} :: Budget),
})

Fx.MERGE_WINDOW = 0.45 -- aynı durağın yazısı bu kadar sn içinde gelen kazancı yutar (tutarlar toplanır)
Fx.POPUP_LIFE = 1.6 -- yazının ömrü (sn): bitmeyen yazılar sınırı doldurur
Fx.POPUP_CELL = 8 -- durak anahtarının ızgarası (stud): aynı duraktaki iki otobüs aynı yazıyı büyütür
Fx.STREAK_WINDOW = 1.5 -- gelir sesi: bundan kısa arayla gelen kazanç diziyi sürdürür
Fx.STREAK_STEP = 0.06 -- dizideki her kazanç sesi bu kadar tizleştirir
Fx.STREAK_MAX = 8 -- en tiz: 1 + 7 × 0,06 = 1,42
Fx.AVERAGE_WEIGHT = 0.15 -- kademe ortalamasının yeni kazanca verdiği ağırlık
Fx.GOLD_RATIO = 1.25 -- ortalamanın bu katı ve üstü altın yazı
Fx.RAINBOW_RATIO = 2.5 -- bu katı ve üstü gökkuşağı yazı

-- Kamera uzaklığı bantları (stud). Şehir: 120–6 800, dünya: 320–11 000 (Style)
Fx.CARS_NEAR = 700 -- bundan yakında tam araba bütçesi
Fx.CARS_FAR = 1800 -- bundan uzakta araba yok
Fx.CARS_FAR_SHARE = 0.25 -- CARS_FAR sınırında bütçenin bu payı kalır (aradaki doğrusal)
Fx.PEOPLE_NEAR = 900 -- yolcu figürleri bundan yakında
Fx.DRONES_NEAR = 1000 -- dronlar bundan yakında
Fx.HIGHWAY_FAR = 7000 -- dünya haritası: otoyol ışıkları bundan yakında
Fx.PLANES_FAR = 10000 -- dünya haritası: uçaklar bundan yakında
Fx.PER_PERSON = 4 -- tam düzeyde her figür bu kadar bekleyeni temsil eder (az düzeyde iki katı)
Fx.SMALL_SCREEN = 600 -- kısa kenarı bundan küçük dokunmatik ekran "küçük" sayılır

--- Düzeyin bütçesi (bilinmeyen düzey: tam).
function Fx.budget(level: Level): Budget
	return Fx.BUDGETS[level] or Fx.BUDGETS.full
end

--- Başka oyuncuların kazanç yazılarına ayrılan yer (kendi yazılarının sınırından ayrı: komşuların kazancı oyuncunun
--- kendi "+$" yazısını, kıvılcımını ve uçan parasını hiç engellemez). Kendi sınırının dörtte biri, en az 1.
function Fx.otherPopups(budget: Budget): number
	return math.max(1, budget.popups // 4)
end

--- Oyuncu seçmediyse cihaza göre düzey: klavyesiz dokunmatik ve kısa kenarı SMALL_SCREEN'den küçük ekran (telefon)
--- "low", öteki her şey "full". Roblox'ta güvenilir bir cihaz sınıfı yok: bu, yaygın "telefon" sezgisidir; yanılsa da
--- yalnız varsayılanı değiştirir, oyuncu menüden seçer.
function Fx.defaultLevel(touch: boolean, keyboard: boolean, width: number, height: number): Level
	if touch and not keyboard and math.min(width, height) < Fx.SMALL_SCREEN then
		return "low"
	end
	return "full"
end

--- Geçerli düzey: oyuncunun seçimi, yoksa (ya da geçersizse) cihazın varsayılanı.
function Fx.resolve(chosen: unknown, fallback: Level): Level
	if chosen == "full" then
		return "full"
	elseif chosen == "low" then
		return "low"
	elseif chosen == "off" then
		return "off"
	end
	return fallback
end

-- ---------------------------------------------------------------- uçan para yazısı

--- Kazancın kademesi: 1 beyaz, 2 altın, 3 gökkuşağı. Oyuncunun son kazançlarının ortalamasına göre (oyun ilerledikçe
--- tutarlar büyür; kademe görelidir). Ortalama yoksa (ilk kazanç) 1.
function Fx.tier(amount: number, average: number): number
	if average <= 0 or amount ~= amount then
		return 1
	end
	local ratio = amount / average
	if ratio >= Fx.RAINBOW_RATIO then
		return 3
	elseif ratio >= Fx.GOLD_RATIO then
		return 2
	end
	return 1
end

--- Kademe ortalamasını yeni kazançla günceller (üstel ortalama; ilk kazanç ortalamanın kendisi olur).
function Fx.average(previous: number, amount: number): number
	if previous <= 0 then
		return amount
	end
	return previous + (amount - previous) * Fx.AVERAGE_WEIGHT
end

--- Kademenin yazı yüksekliği (piksel) ve madeni para sayısı (uçan paralar: 3–5).
function Fx.tierSize(tier: number): number
	return if tier >= 3 then 40 elseif tier == 2 then 34 else 28
end

function Fx.tierCoins(tier: number, budget: Budget): number
	return math.min(budget.flightCoins, 2 + math.clamp(tier, 1, 3))
end

--- Konumun durak anahtarı (POPUP_CELL ızgarası).
function Fx.popupKey(x: number, z: number): string
	return `{math.floor(x / Fx.POPUP_CELL + 0.5)}:{math.floor(z / Fx.POPUP_CELL + 0.5)}`
end

--- Yeni kazancın yeri: aynı duraktaki yazı MERGE_WINDOW içinde doğduysa ona eklenir ("merge", sırası); değilse sınıra
--- yer varsa yeni yazı ("new"); yoksa atlanır ("skip"; para yine sayılır, yalnız yazı çıkmaz). Birleşen yazı baştan
--- oynar: ömrü son birleşmeden sayılır; ömrü biten yazılar listeden çıkar. Liste yerinde değişir.
function Fx.place(slots: { Slot }, key: string, amount: number, now: number, cap: number): (string, number?)
	for index = #slots, 1, -1 do
		if now - slots[index].last >= Fx.POPUP_LIFE then
			table.remove(slots, index)
		end
	end
	for index, slot in slots do
		if slot.key == key and now - slot.born < Fx.MERGE_WINDOW then
			slot.amount += amount
			slot.last = now
			return "merge", index
		end
	end
	if #slots >= cap then
		return "skip", nil
	end
	table.insert(slots, { key = key, amount = amount, born = now, last = now })
	return "new", #slots
end

-- ---------------------------------------------------------------- sıklık kapıları

function Fx.gate(): Gate
	return { last = -math.huge }
end

--- En az `gap` sn geçtiyse geçer (ve kapıyı kapatır); geçmeyen istek kapıyı değiştirmez. Sonsuz aralık hiç geçmez.
function Fx.pass(gate: Gate, now: number, gap: number): boolean
	if gap == math.huge or now - gate.last < gap then
		return false
	end
	gate.last = now
	return true
end

function Fx.streak(): Streak
	return { count = 0, last = -math.huge }
end

--- Yeni kazanç: dizi STREAK_WINDOW içinde sürdüyse bir artar, değilse 1'den başlar. Dizinin uzunluğunu döndürür.
function Fx.bump(streak: Streak, now: number): number
	if now - streak.last <= Fx.STREAK_WINDOW then
		streak.count = math.min(streak.count + 1, Fx.STREAK_MAX)
	else
		streak.count = 1
	end
	streak.last = now
	return streak.count
end

--- Dizinin gelir sesi perdesi (PlaybackSpeed): 1, 1,06, 1,12 … en çok 1,42.
function Fx.streakPitch(count: number): number
	return 1 + (math.clamp(count, 1, Fx.STREAK_MAX) - 1) * Fx.STREAK_STEP
end

-- ---------------------------------------------------------------- yaşayan şehir

--- Kamera uzaklığına göre araba sayısı: CARS_NEAR'dan yakında bütçe, CARS_FAR'a dek bütçenin CARS_FAR_SHARE payına
--- iner, daha uzakta 0.
function Fx.cars(budget: Budget, distance: number): number
	if budget.cars <= 0 or distance > Fx.CARS_FAR then
		return 0
	end
	if distance <= Fx.CARS_NEAR then
		return budget.cars
	end
	local t = (distance - Fx.CARS_NEAR) / (Fx.CARS_FAR - Fx.CARS_NEAR)
	local share = 1 - t * (1 - Fx.CARS_FAR_SHARE)
	return math.max(1, math.floor(budget.cars * share + 0.5))
end

--- Bir duraktaki yolcu figürü: bekleyen sayısıyla orantılı (tam: her 4 bekleyene bir, az: her 8'e bir), durak başına
--- en çok budget.perStop.
function Fx.people(budget: Budget, waiting: number): number
	if budget.perStop <= 0 or waiting <= 0 then
		return 0
	end
	local per = if budget.perStop >= Fx.BUDGETS.full.perStop then Fx.PER_PERSON else Fx.PER_PERSON * 2
	return math.min(budget.perStop, math.ceil(waiting / per))
end

--- Yolcu figürleri görünür mü (kamera yakın mı)?
function Fx.peopleVisible(budget: Budget, distance: number): boolean
	return budget.people > 0 and distance <= Fx.PEOPLE_NEAR
end

function Fx.drones(budget: Budget, distance: number): number
	return if distance <= Fx.DRONES_NEAR then budget.drones else 0
end

function Fx.highway(budget: Budget, distance: number): number
	return if distance <= Fx.HIGHWAY_FAR then budget.highway else 0
end

function Fx.planes(budget: Budget, distance: number): number
	return if distance <= Fx.PLANES_FAR then budget.planes else 0
end

--- Arabaların doğduğu alanın yarıçapı (bakılan noktanın çevresi, stud): ekranın kısa yarısı kadar.
function Fx.spawnRadius(distance: number, world: boolean): number
	if world then
		return math.clamp(distance * 0.45, 400, 4000)
	end
	return math.clamp(distance * 0.42, 70, 700)
end

return Fx
