--!strict
-- "Otobüsleri ayarla" planı (saf): bir hattın yolcu talebi, bir otobüsün o hatta taşıyabileceği yolcu ve hattın
-- otobüslerini talebe göre ayarlayan plan. Kurallar (Config) parametreyle verilir: modül hiçbir şey require etmez,
-- CI'da düz Luau ile test edilir (tests/run.luau). Sunucu planı uygular (Systems/AutoFleet); istemci aynı girdiyle
-- aynı planı hesaplayıp düğmede gösterir (Controllers/AutoFleet).
--
-- Talep (yolcu/dk): durağa gelen yolcu Systems/Passengers'taki gibi saniyede PASSENGER_RATE × durağın ağırlığı.
-- Durağın ortak yolcusu o duraktan geçen BÜTÜN hatlar (oyuncunun ve ortak haritadaki başka oyuncuların; LineEntry
-- othersA/othersB) arasında eşit bölünür (yolcu ilk gelen araca biner). Durak yükseltmesinin yalnız oyuncuya gelen ek
-- yolcusu (ağırlığın ortak ağırlığı aşan kısmı, plan'ın sharedOf'u) yalnız oyuncunun hatlarına bölünür.
-- Taşıma: BusSim'deki gibi bir tur = A'dan B'ye sürüş, B'de bekleme, B'den A'ya, A'da bekleme; araç her durakta en
-- çok kapasitesi kadar bekleyen yolcu alır (Economy.board). Bir otobüs bir duraktan dakikada
-- kapasite × 60 / tur süresi yolcu alır (tur süresi 2 × uzunluk / hız + 2 × DWELL_SECONDS). Hattın iki ucu aynı
-- otobüslerle taşınır: gereken taşıma kalabalık ucun payıdır ("tepe"), toplam değil.
--
-- Plan: hedef, tepe talebin (1 − AUTO_FLEET_SLACK) kadarını taşımaktır (küçük bir eksik için koca bir otobüs
-- alınmasın). Sırayla:
--   1) hatta AUTO_FLEET_MAX_PER_LINE'dan çok otobüs varsa en az taşıyanlar garaja döner;
--   2) eksik varsa önce garajda boşta bekleyen otobüsler hatta çıkar (eksiği tek başına karşılayan en küçüğü, yoksa
--      en büyüğü);
--   3) hâlâ eksik varsa otobüs satın alınır: boş park yeri, hat başına sınır ve para içinde eksiği karşılayan en ucuz
--      takım. Bedel = fiyatlar + her otobüsün kapladığı park yerinin değeri (garajın bir sonraki seviyesinde bir park
--      yerinin bedeli): erken oyunda ucuz küçük araçlar, garaj büyüdükçe büyük araçlar seçilir. Eksik
--      karşılanamıyorsa en çok yolcuyu taşıyan takımlardan en ucuzu alınır (taşıma hedefin %5'lik basamaklarıyla
--      karşılaştırılır: neredeyse aynı yolcuyu taşıyan pahalı takım seçilmez);
--   4) fazlalık: hatta kalanlardan, çıkınca talep yine karşılanan otobüsler (en az taşıyandan başlayarak) garaja döner
--      (satılmaz). Hatta en az bir otobüs kalır.
-- Plan uygulanınca aynı durumda yeniden hesaplanan plan boştur (ikinci basış bir şey değiştirmez).

export type Model = {
	id: string,
	price: number, -- oyun parası ($)
	capacity: number, -- yolcu
	speed: number, -- stud/sn
	pass: string?, -- yalnız bu geçişle satın alınır
}

export type Rules = {
	PASSENGER_RATE: number, -- saniyede gelen yolcu (durağın ağırlığıyla çarpılır)
	DWELL_SECONDS: number, -- durakta bekleme
	AUTO_FLEET_MAX_PER_LINE: number,
	AUTO_FLEET_SLACK: number,
	GARAGE_LEVELS: { { slots: number, cost: number } },
	BUSES: { Model },
}

-- Planın girdisi: oyuncunun durumu (istemcide PlayerState'ten, sunucuda kayıttan aynı biçimde kurulur)
export type BusEntry = {
	id: string,
	model: string,
	line: string?, -- nil: garajda (boşta)
}

export type LineEntry = {
	id: string,
	a: string,
	b: string,
	length: number, -- stud (State'teki gibi aşağı yuvarlanmış)
	othersA: number?, -- başka oyuncuların a durağından geçen hat sayısı (yoksa 0)
	othersB: number?, -- başka oyuncuların b durağından geçen hat sayısı
}

export type Snapshot = {
	money: number,
	slots: number, -- park yeri (geçiş dahil)
	garageLevel: number,
	passes: { [string]: boolean },
	buses: { BusEntry },
	lines: { LineEntry },
}

-- Hat talebi tam karşılanamıyorsa nedeni: para, park yeri, hat başına sınır
export type Limit = "money" | "slots" | "max"

export type Plan = {
	line: string,
	demand: number, -- hattın iki durağına dakikada gelen yolcu (oyuncunun payı)
	current: number, -- şu an hattaki otobüs
	target: number, -- plan uygulanınca hattaki otobüs
	ideal: number, -- para ve park yeri sınırsız olsaydı hattaki otobüs (hat başına sınıra kadar)
	assign: { string }, -- garajdan hatta çıkacak otobüsler (kimlik)
	buy: { string }, -- satın alınacak modeller (her otobüs için bir kimlik)
	release: { string }, -- garaja dönecek otobüsler (kimlik)
	cost: number, -- satın alma bedeli ($)
	limit: Limit?, -- talep karşılanamıyorsa nedeni
}

type Origin = "line" | "garage" | "new"

type Unit = {
	id: string, -- otobüs kimliği ("new": model kimliği)
	carry: number, -- yolcu/dk (bir duraktan)
	origin: Origin,
	price: number,
}

type Option = {
	id: string,
	price: number,
	carry: number,
}

type Outcome = {
	fleet: { Unit },
	released: { Unit },
	cost: number,
	limit: Limit?,
}

local EPS = 1e-9
local MIN_NEED = 0.01 -- talep sıfır olsa da hatta bir otobüs (yolcu/dk)
-- Talep karşılanamıyorsa takımların taşıması hedefin bu payı kadar basamaklarla karşılaştırılır (aynı basamaktaki
-- takımlardan ucuzu seçilir). Böylece ikinci basışta alınacak bir şey kalmaz: kalan para ve park yeriyle bir basamak
-- daha çıkılabilseydi ilk plan onu seçerdi.
local COVER_STEP = 0.05
local ORIGIN_ORDER: { [string]: number } = { garage = 1, line = 2, new = 3 } -- fazlalıkta önce garajdan geleni bırak

local FleetPlanner = {}

local function finite(value: number, fallback: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

local function maxPerLine(rules: Rules): number
	return math.max(math.floor(finite(rules.AUTO_FLEET_MAX_PER_LINE, 1)), 1)
end

local function slack(rules: Rules): number
	return math.clamp(finite(rules.AUTO_FLEET_SLACK, 0), 0, 0.9)
end

--- Bir durağa dakikada gelen yolcu (Systems/Passengers ile aynı geliş hızı).
function FleetPlanner.stopDemand(rules: Rules, weight: number): number
	return 60 * math.max(finite(rules.PASSENGER_RATE, 0), 0) * math.max(finite(weight, 0), 0)
end

--- Hattın talebi (yolcu/dk): durakların yolcusu o duraktan geçen hat sayısına (en az 1) bölünür.
--- Döner: tepe (kalabalık ucun payı: otobüs sayısını bu belirler), toplam (iki ucun payı: gösterim).
function FleetPlanner.lineDemand(
	rules: Rules,
	weightA: number,
	weightB: number,
	linesAtA: number,
	linesAtB: number
): (number, number)
	local shareA = FleetPlanner.stopDemand(rules, weightA) / math.max(finite(linesAtA, 1), 1)
	local shareB = FleetPlanner.stopDemand(rules, weightB) / math.max(finite(linesAtB, 1), 1)
	return math.max(shareA, shareB), shareA + shareB
end

--- Bir tur (A → B → A, iki durakta bekleme) süresi, saniye.
function FleetPlanner.roundTrip(rules: Rules, length: number, speed: number): number
	local distance = math.max(finite(length, 0), 0)
	return 2 * distance / math.max(finite(speed, 1), 1) + 2 * math.max(finite(rules.DWELL_SECONDS, 0), 0)
end

--- Bir otobüsün o hatta bir duraktan dakikada alabileceği bekleyen yolcu (her turda her durakta bir kez).
function FleetPlanner.throughput(rules: Rules, model: Model, length: number): number
	local trip = math.max(FleetPlanner.roundTrip(rules, length, model.speed), 1)
	return math.max(finite(model.capacity, 0), 0) * 60 / trip
end

--- Tek bir modelle tepe talep için kaç otobüs gerekir: en az 1, en çok AUTO_FLEET_MAX_PER_LINE.
function FleetPlanner.busesFor(rules: Rules, peak: number, perBus: number): number
	local need = math.max(finite(peak, 0), 0) * (1 - slack(rules))
	if not (perBus > 0) or perBus == math.huge then
		return 1
	end
	return math.clamp(math.ceil(need / perBus - EPS), 1, maxPerLine(rules))
end

--- Bir park yerinin değeri ($): garajın bir sonraki seviyesinde kazanılan park yeri başına bedel. En üst seviyede
--- son büyütmenin bedeli.
function FleetPlanner.slotValue(rules: Rules, garageLevel: number): number
	local levels = rules.GARAGE_LEVELS
	local count = #levels
	if count < 2 then
		return 0
	end
	local index = math.clamp(math.floor(finite(garageLevel, 1)), 1, count - 1)
	local here, after = levels[index], levels[index + 1]
	local gained = after.slots - here.slots
	return if gained > 0 then math.max(after.cost, 0) / gained else 0
end

-- ---------------------------------------------------------------- satın alma takımı

-- Bu seçenekten en çok kaç tane: kalan park yeri, kalan para ve eksiği aşmayacak kadar
local function mostOf(option: Option, slotsLeft: number, moneyLeft: number, missing: number): number
	local affordable = if option.price > 0 then math.floor(moneyLeft / option.price + EPS) else slotsLeft
	return math.max(math.min(slotsLeft, affordable, math.ceil(missing / option.carry - EPS)), 0)
end

-- 1. geçiş: park yeri ve parayla taşınabilecek en çok yolcu (eksiğe kırpılmış). Seçenekler taşımaya göre büyükten
-- küçüğe sıralı.
local function bestCover(options: { Option }, missing: number, slots: number, money: number): number
	local best = 0
	local function visit(index: number, carried: number, spent: number, used: number)
		local value = math.min(carried, missing)
		if value > best then
			best = value
		end
		if best >= missing - EPS or index > #options or used >= slots then
			return
		end
		local option = options[index]
		-- kalan yerlerin hepsi bununla dolsa da geçilemiyorsa dur
		if math.min(carried + (slots - used) * option.carry, missing) <= best + EPS then
			return
		end
		for count = mostOf(option, slots - used, money - spent, missing - carried), 0, -1 do
			visit(index + 1, carried + count * option.carry, spent + count * option.price, used + count)
			if best >= missing - EPS then
				return
			end
		end
	end
	visit(1, 0, 0, 0)
	return best
end

-- 2. geçiş: en az `floor` yolcu taşıyan en ucuz takım (bedel = fiyat + park yeri değeri); seçenek başına adet
local function cheapestSet(
	options: { Option },
	missing: number,
	slots: number,
	money: number,
	slotValue: number,
	floor: number
): { number }
	local counts: { number } = table.create(#options, 0)
	local best: { number } = table.create(#options, 0)
	local bestCost = math.huge
	local function visit(index: number, carried: number, spent: number, used: number)
		local cost = spent + used * slotValue
		if cost >= bestCost - EPS then
			return -- eklenen her otobüs bedeli artırır
		end
		if math.min(carried, missing) >= floor - EPS then
			bestCost = cost
			table.move(counts, 1, #counts, 1, best)
			return
		end
		if index > #options or used >= slots then
			return
		end
		local option = options[index]
		if math.min(carried + (slots - used) * option.carry, missing) < floor - EPS then
			return
		end
		for count = mostOf(option, slots - used, money - spent, missing - carried), 0, -1 do
			counts[index] = count
			visit(index + 1, carried + count * option.carry, spent + count * option.price, used + count)
		end
		counts[index] = 0
	end
	visit(1, 0, 0, 0)
	return best
end

-- ---------------------------------------------------------------- plan

local function byCarryAscending(a: Unit, b: Unit): boolean
	if math.abs(a.carry - b.carry) > EPS then
		return a.carry < b.carry
	end
	if a.origin ~= b.origin then
		return ORIGIN_ORDER[a.origin] < ORIGIN_ORDER[b.origin]
	end
	return a.id < b.id
end

local function total(units: { Unit }): number
	local sum = 0
	for _, unit in units do
		sum += unit.carry
	end
	return sum
end

-- Planın kendisi: hattaki ve garajdaki otobüslerden, verilen para ve boş park yeriyle
local function solve(
	rules: Rules,
	onLine: { Unit },
	idle: { Unit },
	options: { Option },
	need: number,
	money: number,
	freeSlots: number,
	slotValue: number
): Outcome
	local limitPerLine = maxPerLine(rules)
	local fleet = table.clone(onLine)
	local released: { Unit } = {}

	-- 1) hat başına sınırın üstündekiler: en az taşıyanlar garaja
	if #fleet > limitPerLine then
		table.sort(fleet, byCarryAscending)
		while #fleet > limitPerLine do
			table.insert(released, table.remove(fleet, 1) :: Unit)
		end
	end
	local carried = total(fleet)

	-- 2) garajda boşta bekleyenler: eksiği tek başına karşılayan en küçüğü, yoksa en büyüğü
	local pool = table.clone(idle)
	while carried < need - EPS and #fleet < limitPerLine and #pool > 0 do
		local missing = need - carried
		local pick, fits = 1, false
		for index, unit in pool do
			local candidate = pool[pick]
			if unit.carry >= missing - EPS then
				if not fits or unit.carry < candidate.carry - EPS then
					pick, fits = index, true
				end
			elseif not fits and unit.carry > candidate.carry + EPS then
				pick = index
			end
		end
		local unit = table.remove(pool, pick) :: Unit
		table.insert(fleet, unit)
		carried += unit.carry
	end

	-- 3) satın alma: boş park yeri, hat başına sınır ve para içinde
	local cost = 0
	local bought = 0
	local limit: Limit? = nil
	if carried < need - EPS then
		local missing = need - carried
		local slotsLeft = math.max(math.min(freeSlots, limitPerLine - #fleet), 0)
		if slotsLeft > 0 and #options > 0 then
			local reach = bestCover(options, missing, slotsLeft, money)
			local step = need * COVER_STEP
			local floor = if reach >= missing - EPS then missing else step * math.floor(reach / step + EPS)
			local counts = cheapestSet(options, missing, slotsLeft, money, slotValue, floor)
			for index, option in options do
				for _ = 1, counts[index] or 0 do
					local unit: Unit = { id = option.id, carry = option.carry, origin = "new", price = option.price }
					table.insert(fleet, unit)
					carried += option.carry
					cost += option.price
					bought += 1
				end
			end
		end
		if carried < need - EPS then
			if #fleet >= limitPerLine then
				limit = "max"
			elseif bought >= freeSlots then
				limit = "slots"
			else
				limit = "money"
			end
		end
	end

	-- 4) fazlalık: çıkınca talep yine karşılanıyorsa garaja (en az taşıyandan başlayarak; hatta en az bir otobüs)
	if carried >= need - EPS and #fleet > 1 then
		local order = table.clone(fleet)
		table.sort(order, byCarryAscending)
		for _, unit in order do
			if #fleet <= 1 then
				break
			end
			if carried - unit.carry >= need - EPS then
				carried -= unit.carry
				table.remove(fleet, table.find(fleet, unit) :: number)
				if unit.origin == "line" then
					table.insert(released, unit)
				elseif unit.origin == "new" then
					cost -= unit.price
				end
			end
		end
	end

	return { fleet = fleet, released = released, cost = cost, limit = limit }
end

--- Hattın planı; hat yoksa nil. weightOf: durak kimliği → oyuncunun gördüğü ağırlık (City.STOPS[].weight, durak
--- yükseltmesiyle büyümüş; bilinmeyen durak 0). sharedOf (isteğe bağlı): durağın ortak ağırlığı; aradaki fark yalnız
--- oyuncuya gelen yolcudur ve başka oyuncuların hatlarıyla bölünmez (verilmezse ağırlığın hepsi ortak sayılır).
function FleetPlanner.plan(
	rules: Rules,
	snapshot: Snapshot,
	lineId: string,
	weightOf: (stopId: string) -> number,
	sharedOf: ((stopId: string) -> number)?
): Plan?
	local line: LineEntry? = nil
	for _, candidate in snapshot.lines do
		if candidate.id == lineId then
			line = candidate
			break
		end
	end
	if not line then
		return nil
	end

	-- talep: durağın ortak yolcusu o duraktan geçen bütün hatlara (başka oyuncularınki dahil), yalnız oyuncuya gelen
	-- ek yolcu oyuncunun hatlarına bölünür
	local atA, atB = 0, 0
	for _, other in snapshot.lines do
		if other.a == line.a or other.b == line.a then
			atA += 1
		end
		if other.a == line.b or other.b == line.b then
			atB += 1
		end
	end
	local function share(stopId: string, own: number, others: number?): number
		local weight = math.max(finite(weightOf(stopId), 0), 0)
		local base = if sharedOf then math.clamp(finite(sharedOf(stopId), weight), 0, weight) else weight
		local all = own + math.max(math.floor(finite(others or 0, 0)), 0)
		return FleetPlanner.stopDemand(rules, base) / math.max(all, 1)
			+ FleetPlanner.stopDemand(rules, weight - base) / math.max(own, 1)
	end
	local shareA, shareB = share(line.a, atA, line.othersA), share(line.b, atB, line.othersB)
	local peak, demand = math.max(shareA, shareB), shareA + shareB
	local need = math.max(peak * (1 - slack(rules)), MIN_NEED)
	local length = line.length

	-- modellerin bu hattaki taşıması; satın alınabilenler (geçişi gerekenler yalnız geçişle) seçenek olur
	local carryOf: { [string]: number } = {}
	local options: { Option } = {}
	for _, model in rules.BUSES do
		local carry = FleetPlanner.throughput(rules, model, length)
		carryOf[model.id] = carry
		local pass = model.pass
		local price = finite(model.price, -1)
		if carry > 0 and price >= 0 and (pass == nil or snapshot.passes[pass] == true) then
			local option: Option = { id = model.id, price = price, carry = carry }
			table.insert(options, option)
		end
	end
	table.sort(options, function(a: Option, b: Option): boolean
		if math.abs(a.carry - b.carry) > EPS then
			return a.carry > b.carry
		end
		if a.price ~= b.price then
			return a.price < b.price
		end
		return a.id < b.id
	end)

	local onLine: { Unit } = {}
	local idle: { Unit } = {}
	for _, bus in snapshot.buses do
		local busLine = bus.line
		local carry = carryOf[bus.model] or 0 -- bilinmeyen model yolcu taşımaz
		if busLine == lineId then
			local unit: Unit = { id = bus.id, carry = carry, origin = "line", price = 0 }
			table.insert(onLine, unit)
		elseif busLine == nil or busLine == "" then
			local unit: Unit = { id = bus.id, carry = carry, origin = "garage", price = 0 }
			table.insert(idle, unit)
		end
	end

	local money = math.max(finite(snapshot.money, 0), 0)
	local freeSlots = math.max(math.floor(finite(snapshot.slots, 0)) - #snapshot.buses, 0)
	local slotValue = FleetPlanner.slotValue(rules, snapshot.garageLevel)
	local outcome = solve(rules, onLine, idle, options, need, money, freeSlots, slotValue)
	-- sınırsız para ve park yeriyle kaç otobüs gerekirdi (yalnız talep karşılanamıyorsa hesaplanır)
	local ideal = #outcome.fleet
	if outcome.limit then
		ideal = #solve(rules, onLine, idle, options, need, math.huge, math.huge, slotValue).fleet
	end

	local assign: { string } = {}
	local buy: { string } = {}
	for _, unit in outcome.fleet do
		if unit.origin == "garage" then
			table.insert(assign, unit.id)
		elseif unit.origin == "new" then
			table.insert(buy, unit.id)
		end
	end
	local release: { string } = table.create(#outcome.released)
	for _, unit in outcome.released do
		table.insert(release, unit.id)
	end

	return {
		line = line.id,
		demand = math.round(demand * 10) / 10,
		current = #onLine,
		target = #outcome.fleet,
		ideal = math.max(ideal, #outcome.fleet),
		assign = assign,
		buy = buy,
		release = release,
		cost = outcome.cost,
		limit = outcome.limit,
	}
end

--- Plan bir şey değiştiriyor mu?
function FleetPlanner.changes(plan: Plan): boolean
	return #plan.assign + #plan.buy + #plan.release > 0
end

return FleetPlanner
