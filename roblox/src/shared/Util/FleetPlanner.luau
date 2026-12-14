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

-- Hattın gereken taşıması (yolcu/dk): durağın ortak yolcusu o duraktan geçen bütün hatlara (başka oyuncularınki
-- dahil), yalnız oyuncuya gelen ek yolcu oyuncunun hatlarına bölünür. Döner: gereken (tepe × (1 − pay), en az MIN_NEED),
-- tepe, toplam.
local function needOf(
	rules: Rules,
	snapshot: Snapshot,
	line: LineEntry,
	weightOf: (stopId: string) -> number,
	sharedOf: ((stopId: string) -> number)?
): (number, number, number)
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
	return math.max(peak * (1 - slack(rules)), MIN_NEED), peak, demand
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

	local need, _, demand = needOf(rules, snapshot, line, weightOf, sharedOf)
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

-- ---------------------------------------------------------------- "Hepsini ayarla"

--- Planı girdinin üstüne uygular (sunucunun Systems/AutoFleet'te uyguladığı gibi): garajdan çıkanlar hatta, dönenler
--- garaja, yeni otobüsler (kimliklerini `newId` verir) hatta; bedel paradan düşer.
function FleetPlanner.applyTo(snapshot: Snapshot, plan: Plan, newId: (modelId: string) -> string)
	local byId: { [string]: BusEntry } = {}
	for _, bus in snapshot.buses do
		byId[bus.id] = bus
	end
	for _, busId in plan.assign do
		local bus = byId[busId]
		if bus then
			bus.line = plan.line
		end
	end
	for _, busId in plan.release do
		local bus = byId[busId]
		if bus then
			bus.line = nil
		end
	end
	for _, modelId in plan.buy do
		table.insert(snapshot.buses, { id = newId(modelId), model = modelId, line = plan.line })
	end
	snapshot.money = math.max(finite(snapshot.money, 0) - plan.cost, 0)
end

FleetPlanner.ALL_ROUNDS = 3

--- "Hepsini ayarla": bütün hatlara sırayla kendi planı ("Otobüsleri ayarla") uygulanır; her plan bir öncekinin
--- sonucunu görür. 1. tur parasızdır ve yalnız hattı tam karşılayan planları uygular (fazlalıklar garaja döner, garajdaki
--- boş otobüsler talebi tek başına karşıladıkları hatta çıkar: bir hattan dönen otobüs başka hatta para harcanmadan
--- çalışsın; yarım kalan hat bir sonraki turda parayla bütün olarak planlanır), sonraki turlar parayla (en çok ALL_ROUNDS tur; bir tur hiçbir
--- şey değiştirmezse biter). Harcanan toplam `budget`'ı aşmaz. snapshotOf() her plandan önce güncel girdiyi verir
--- (para alanı burada değiştirilir: kopya olmalı); applyPlan(plan) planı uygular, uygulandıysa true. İstemci aynı
--- işlevi kendi kopyasıyla (önizleme), sunucu kayıtla (uygulama) çalıştırır. Döner: uygulanan planlar, sırayla.
function FleetPlanner.runAll(
	rules: Rules,
	lineIds: { string },
	snapshotOf: () -> Snapshot,
	weightOf: (stopId: string) -> number,
	sharedOf: ((stopId: string) -> number)?,
	budget: number,
	applyPlan: (plan: Plan) -> boolean
): { Plan }
	local steps: { Plan } = {}
	local left = math.max(finite(budget, 0), 0)
	for round = 1, FleetPlanner.ALL_ROUNDS do
		local changed = false
		for _, lineId in lineIds do
			local snapshot = snapshotOf()
			local money = math.max(finite(snapshot.money, 0), 0)
			snapshot.money = if round == 1 then 0 else math.min(money, left)
			local plan = FleetPlanner.plan(rules, snapshot, lineId, weightOf, sharedOf)
			local whole = round > 1 or plan ~= nil and plan.limit == nil
			if plan and whole and FleetPlanner.changes(plan) and plan.cost <= left + EPS and applyPlan(plan) then
				left = math.max(left - plan.cost, 0)
				table.insert(steps, plan)
				changed = true
			end
		end
		if round > 1 and not changed then
			break
		end
	end
	return steps
end

export type AllSummary = {
	steps: number, -- uygulanan plan
	lines: number, -- değişen hat
	added: number, -- hatta çıkan otobüs (garajdan ve yeni)
	fromGarage: number,
	bought: number,
	released: number, -- garaja dönen
	cost: number,
}

--- Planların özeti (bir otobüs bir hattan dönüp başka hatta çıkarsa ikisinde de sayılır).
function FleetPlanner.summarize(steps: { Plan }): AllSummary
	local lines: { [string]: boolean } = {}
	local summary: AllSummary =
		{ steps = #steps, lines = 0, added = 0, fromGarage = 0, bought = 0, released = 0, cost = 0 }
	for _, plan in steps do
		if not lines[plan.line] then
			lines[plan.line] = true
			summary.lines += 1
		end
		summary.fromGarage += #plan.assign
		summary.bought += #plan.buy
		summary.released += #plan.release
		summary.cost += plan.cost
	end
	summary.added = summary.fromGarage + summary.bought
	return summary
end

--- İstemcinin önizlemesi: snapshot'ın kopyası üstünde runAll (snapshot değişmez). Döner: planlar ve özeti.
function FleetPlanner.planAll(
	rules: Rules,
	snapshot: Snapshot,
	weightOf: (stopId: string) -> number,
	sharedOf: ((stopId: string) -> number)?
): ({ Plan }, AllSummary)
	local buses: { BusEntry } = table.create(#snapshot.buses)
	for _, bus in snapshot.buses do
		table.insert(buses, { id = bus.id, model = bus.model, line = bus.line })
	end
	local work: Snapshot = {
		money = snapshot.money,
		slots = snapshot.slots,
		garageLevel = snapshot.garageLevel,
		passes = snapshot.passes,
		buses = buses,
		lines = snapshot.lines,
	}
	local lineIds: { string } = table.create(#snapshot.lines)
	for _, line in snapshot.lines do
		table.insert(lineIds, line.id)
	end
	local counter = 0
	local function newId(_modelId: string): string
		counter += 1
		return `~{counter}` -- önizlemenin geçici kimliği (sunucu gerçek kimlik verir)
	end
	local steps = FleetPlanner.runAll(
		rules,
		lineIds,
		function(): Snapshot
			return table.clone(work)
		end,
		weightOf,
		sharedOf,
		work.money,
		function(plan: Plan): boolean
			FleetPlanner.applyTo(work, plan, newId)
			return true
		end
	)
	return steps, FleetPlanner.summarize(steps)
end

-- ---------------------------------------------------------------- "Otomatik" dağıtım

export type Move = {
	bus: string,
	from: string?, -- nil: garajdan
	to: string,
}

type LineState = {
	id: string,
	need: number,
	carried: number,
	count: number,
	carryOf: { [string]: number }, -- model → bu hattaki taşıma
	blocked: boolean, -- bu turda verilecek otobüs bulunamadı
}

--- "Otomatik" dağıtım (para harcamaz, otobüs almaz/satmaz): talebinin altında taşıyan hatlardan en çok eksiği olana
--- sırayla bir otobüs verilir: önce garajda boş bekleyenlerden, yoksa açıkça fazla taşıyan hatlardan (otobüs gidince
--- de talebin `excess` katını taşıyan, en az iki otobüslü hat). Eksiği tek başına kapatan en küçük otobüs, yoksa en
--- büyüğü seçilir (plan'ın 2. adımı gibi). held[busId] olan otobüse (oyuncu az önce elle taşıdı) dokunulmaz; bir
--- otobüs bir turda bir kez taşınır; hat başına sınır (AUTO_FLEET_MAX_PER_LINE) aşılmaz; en çok maxMoves taşıma.
--- Talep plan'daki gibi hesaplanır (yoğun saat gibi geçici artışlar sayılmaz). snapshot.buses'ın hatları yerinde
--- değişir (kopya verilmeli).
function FleetPlanner.dispatch(
	rules: Rules,
	snapshot: Snapshot,
	weightOf: (stopId: string) -> number,
	sharedOf: ((stopId: string) -> number)?,
	held: { [string]: boolean },
	excess: number,
	maxMoves: number
): { Move }
	local limitPerLine = maxPerLine(rules)
	local margin = math.max(finite(excess, 1.25), 1)
	local states: { LineState } = {}
	local byLine: { [string]: LineState } = {}
	for _, line in snapshot.lines do
		local need = needOf(rules, snapshot, line, weightOf, sharedOf)
		local carryOf: { [string]: number } = {}
		for _, model in rules.BUSES do
			carryOf[model.id] = FleetPlanner.throughput(rules, model, line.length)
		end
		local state: LineState =
			{ id = line.id, need = need, carried = 0, count = 0, carryOf = carryOf, blocked = false }
		table.insert(states, state)
		byLine[line.id] = state
	end
	for _, bus in snapshot.buses do
		local busLine = bus.line
		local state = if busLine then byLine[busLine] else nil
		if state then
			state.carried += state.carryOf[bus.model] or 0
			state.count += 1
		end
	end

	local moves: { Move } = {}
	local moved: { [string]: boolean } = {}
	local limit = math.max(math.floor(finite(maxMoves, 0)), 0)
	while #moves < limit do
		-- en çok eksiği olan hat
		local target: LineState? = nil
		for _, state in states do
			local missing = state.need - state.carried
			if not state.blocked and state.count < limitPerLine and missing > EPS then
				local best = target
				if
					not best
					or missing > best.need - best.carried + EPS
					or (math.abs(missing - (best.need - best.carried)) <= EPS and state.id < best.id)
				then
					target = state
				end
			end
		end
		if not target then
			break
		end
		local goal: LineState = target
		local missing = goal.need - goal.carried

		-- adaylar: önce garajdakiler, yoksa fazla taşıyan hatlardakiler
		local function choose(fromLines: boolean): (BusEntry?, number)
			local pick: BusEntry? = nil
			local pickCarry, fits = 0, false
			for _, bus in snapshot.buses do
				local busLine = bus.line
				local carry = goal.carryOf[bus.model] or 0
				local eligible = carry > 0 and not held[bus.id] and not moved[bus.id] and busLine ~= goal.id
				if eligible then
					if fromLines then
						local donor = if busLine then byLine[busLine] else nil
						eligible = donor ~= nil
							and donor.count >= 2
							and donor.carried - (donor.carryOf[bus.model] or 0) >= donor.need * margin - EPS
					else
						eligible = busLine == nil or busLine == ""
					end
				end
				if eligible then
					local covers = carry >= missing - EPS
					local better: boolean
					if not pick then
						better = true
					elseif covers then
						better = not fits or carry < pickCarry - EPS
					else
						better = not fits and carry > pickCarry + EPS
					end
					if better then
						pick, pickCarry, fits = bus, carry, covers
					end
				end
			end
			return pick, pickCarry
		end
		local bus, carry = choose(false)
		if not bus then
			bus, carry = choose(true)
		end
		if not bus then
			goal.blocked = true
		else
			local from = bus.line
			local donor = if from then byLine[from] else nil
			if donor then
				donor.carried -= donor.carryOf[bus.model] or 0
				donor.count -= 1
			end
			bus.line = goal.id
			goal.carried += carry
			goal.count += 1
			moved[bus.id] = true
			table.insert(moves, { bus = bus.id, from = if from == "" then nil else from, to = goal.id })
		end
	end
	return moves
end

return FleetPlanner
