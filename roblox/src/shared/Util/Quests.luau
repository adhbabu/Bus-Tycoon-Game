--!strict
-- Günlük görevlerin saf kuralları (Roblox'suz; CI testleri de okur). Ayarlar Config.QUESTS'te, parametreyle verilir:
-- modül hiçbir şey require etmez. Sunucu tek yetkilidir (Systems/Quests); istemci yalnız Hedefler panelinde gösterir.
--
-- Her UTC gününde (sunucu saati, DailyReward.dayOf) oyuncuya üç görev çıkar; seçim kullanıcı numarası ve günden
-- belirlenir (aynı gün hangi sunucuda olursa olsun aynı görevler). İkisi oynadıkça dolan "akış" görevidir (yolcu
-- taşı, seferlerden kazan, sefer tamamla), biri bir iştir (bir hatta 3 otobüs, durak yükselt, hat aç, hat seviyesi).
-- Alım/satım döngüsüyle dolan görev yoktur: araç alıp satmak hiçbir sayacı ilerletmez; hat açmak ruhsat, yükseltmeler
-- bedel ister. Hedefler gün başında oyuncunun filosu ve ölçülen gelir hızıyla kurulur ve gün boyu değişmez.
-- Ödül = REWARD × (1 + gelir payı), üçü de bitince ek BONUS × aynı pay; gelir payı günlük ödülünkiyle aynıdır (son
-- oynanan günün sefer geliri / DAILY_INCOME_STEP, en çok MAX_BONUS). Ödüller tamamlanınca "Al" ile alınır. Gün
-- dönünce tamamlanmış ama alınmamış ödüller kaybolmaz: toplamları "owed"a (dünden kalan) geçer ve yeni günde ayrı bir
-- satırdan "Al" ile alınır (para hiçbir zaman oyuncu istemeden kasaya girmez).
--
-- Kayıttaki biçim (Types.QuestState ile aynı): { day, list = { { id, target, progress, reward, status } }, bonus,
-- bonusStatus, owed }. Liste en çok COUNT görevdir; bilinmeyen kimlik ve bozuk alan sanitize'da düşer.

export type Status = "active" | "done" | "claimed"

export type Quest = {
	id: string, -- Quests.KINDS
	target: number,
	progress: number,
	reward: number, -- $
	status: Status,
}

export type State = {
	day: number, -- görevlerin ait olduğu UTC gün numarası; 0 = hiç
	list: { Quest },
	bonus: number, -- üçü de bitince ek ödül ($)
	bonusStatus: Status,
	owed: number, -- önceki günlerden kalan, alınmamış ödüller ($)
}

-- Görevleri kurarken oyuncunun o anki durumu
export type Context = {
	buses: number, -- filodaki otobüs
	lines: number, -- açık hat
	lineBuses: number, -- tek bir hatta çalışan en çok otobüs
	canLevel: boolean, -- seviyesi yükseltilebilecek ya da açılabilecek hat var mı
	rate: number, -- ölçülen dakikalık sefer geliri ($/dk; Profile.offline.rate)
	income: number, -- günlük ödülün gelir ölçüsü (DailyReward.reference)
}

export type Options = {
	REWARD: number,
	BONUS: number,
	MAX_BONUS: number,
	PAX_PER_BUS: number,
	PAX_MIN: number,
	PAX_MAX: number,
	TRIPS_PER_BUS: number,
	TRIPS_MIN: number,
	TRIPS_MAX: number,
	EARN_MINUTES: number,
	EARN_MIN: number,
	EARN_MAX: number,
	LINE_BUSES: number,
	LEVEL_MIN_BUSES: number,
}

export type Rules = {
	QUESTS: Options,
	DAILY_INCOME_STEP: number,
	MAX_LINES: number,
}

-- İstemciye giden satır (Types.QuestInfo ile aynı biçim)
export type Info = {
	id: string,
	progress: number,
	target: number,
	reward: number,
	status: Status,
}

export type View = {
	day: number,
	list: { Info },
	bonus: number,
	bonusStatus: Status,
	owed: number,
}

local Quests = {}

Quests.COUNT = 3
Quests.BONUS_ID = "bonus"
Quests.OWED_ID = "owed" -- dünden kalan ödüllerin satırı
-- Oynadıkça dolan görevler (sayaçları seferden gelir) ve iş görevleri
Quests.FLOW = table.freeze({ "pax", "earn", "trips" })
Quests.ACTIONS = table.freeze({ "line3", "stopUp", "lineOpen", "lineUp" })
Quests.KINDS = table.freeze({ "pax", "earn", "trips", "line3", "stopUp", "lineOpen", "lineUp" })

local MODULUS = 2147483647 -- Park–Miller (31 bit): bütün ara sonuçlar 2^53'ün altında, her yerde aynı dizi
local MAX_VALUE = 1e15
local MAX_DAY = 1e9

local function finite(value: any, fallback: number): number
	if typeof(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

local function whole(value: any, max: number): number
	return math.clamp(math.floor(finite(value, 0)), 0, max)
end

local function status(value: any): Status
	if value == "done" then
		return "done"
	elseif value == "claimed" then
		return "claimed"
	end
	return "active"
end

--- Bilinen görev kimliği mi?
function Quests.known(id: unknown): boolean
	return typeof(id) == "string" and table.find(Quests.KINDS, id :: string) ~= nil
end

--- Görev bir sayaçla mı dolar (yoksa durumdan mı: "line3")?
function Quests.counted(id: string): boolean
	return id ~= "line3"
end

--- Kullanıcı ve günden sözde rastgele dizinin tohumu (1..MODULUS-1; aynı girdi her yerde aynı tohum).
function Quests.seed(userId: number, day: number): number
	local user = math.floor(math.abs(finite(userId, 0))) % (MODULUS - 1) + 1
	local value = (user * 16807 + (whole(day, MAX_DAY) % MODULUS) * 48271) % MODULUS
	for _ = 1, 3 do -- art arda günlerin tohumları birbirinden uzaklaşsın
		value = (value * 48271) % MODULUS
	end
	return if value == 0 then 1 else value
end

local function nextValue(value: number): number
	return (value * 48271) % MODULUS
end

-- Bu oyuncuya bugün çıkabilecek iş görevleri (yapılamayacak olanlar çıkmaz)
local function actions(rules: Rules, context: Context): { string }
	local options = rules.QUESTS
	local list: { string } = {}
	for _, id in Quests.ACTIONS do
		local ok = true
		if id == "line3" then
			ok = context.lineBuses < options.LINE_BUSES -- zaten öyleyse bedava olurdu
		elseif id == "lineOpen" then
			ok = context.lines < rules.MAX_LINES
		elseif id == "lineUp" then
			ok = context.buses >= options.LEVEL_MIN_BUSES and context.canLevel
		end
		if ok then
			table.insert(list, id)
		end
	end
	if #list == 0 then
		table.insert(list, "stopUp")
	end
	return list
end

--- Bugünün görev kimlikleri: iki akış görevi ve bir iş görevi (sırayla).
function Quests.pick(rules: Rules, userId: number, day: number, context: Context): { string }
	local value = Quests.seed(userId, day)
	local flow = table.clone(Quests.FLOW) :: { string }
	local picked: { string } = {}
	for _ = 1, 2 do
		value = nextValue(value)
		table.insert(picked, table.remove(flow, value % #flow + 1) :: string)
	end
	local choices = actions(rules, context)
	value = nextValue(value)
	table.insert(picked, choices[value % #choices + 1])
	return picked
end

-- Okunaklı yuvarlama: 100'ün altı tam sayı, üstü iki anlamlı basamak (93 456 → 93 000)
local function nice(value: number): number
	if value < 100 then
		return math.floor(value)
	end
	local step = 10 ^ (math.floor(math.log10(value)) - 1)
	return math.floor(value / step) * step
end

--- Görevin hedefi (oyuncunun o anki durumuyla).
function Quests.target(rules: Rules, id: string, context: Context): number
	local options = rules.QUESTS
	local buses = math.max(finite(context.buses, 0), 0)
	if id == "pax" then
		return nice(math.clamp(buses * options.PAX_PER_BUS, options.PAX_MIN, options.PAX_MAX))
	elseif id == "trips" then
		return nice(math.clamp(buses * options.TRIPS_PER_BUS, options.TRIPS_MIN, options.TRIPS_MAX))
	elseif id == "earn" then
		local rate = math.max(finite(context.rate, 0), 0)
		return nice(math.clamp(rate * options.EARN_MINUTES, options.EARN_MIN, options.EARN_MAX))
	elseif id == "line3" then
		return options.LINE_BUSES
	end
	return 1 -- bir kez yapılacak iş
end

--- Görev ödülü ve "üçü de" bonusu ($, 10'a aşağı yuvarlı): taban × (1 + gelir payı).
function Quests.rewards(rules: Rules, income: number): (number, number)
	local options = rules.QUESTS
	local step = math.max(finite(rules.DAILY_INCOME_STEP, 1), 1)
	local share = math.clamp(math.max(finite(income, 0), 0) / step, 0, math.max(finite(options.MAX_BONUS, 0), 0))
	local each = math.floor(options.REWARD * (1 + share) / 10) * 10
	local bonus = math.floor(options.BONUS * (1 + share) / 10) * 10
	return each, bonus
end

--- Boş durum (hiç görev yok).
function Quests.default(): State
	return { day = 0, list = {}, bonus = 0, bonusStatus = "active", owed = 0 }
end

--- Günün görevlerini kurar (yeni durum; ilerleme sıfır).
function Quests.generate(rules: Rules, userId: number, day: number, context: Context): State
	local each, bonus = Quests.rewards(rules, context.income)
	local list: { Quest } = {}
	for _, id in Quests.pick(rules, userId, day, context) do
		local quest: Quest = {
			id = id,
			target = Quests.target(rules, id, context),
			progress = 0,
			reward = each,
			status = "active",
		}
		table.insert(list, quest)
	end
	return { day = whole(day, MAX_DAY), list = list, bonus = bonus, bonusStatus = "active", owed = 0 }
end

-- Üç görev de bittiyse bonus açılır
local function settleBonus(state: State)
	if state.bonusStatus ~= "active" or #state.list == 0 then
		return
	end
	for _, quest in state.list do
		if quest.status == "active" then
			return
		end
	end
	state.bonusStatus = "done"
end

--- Sayaçlı görevleri ilerletir (yerinde): kind görev kimliğidir ("pax", "earn", "trips", "stopUp", "lineOpen",
--- "lineUp"). Yeni tamamlanan görevlerin kimlikleri döner.
function Quests.record(state: State, kind: string, amount: number): { string }
	local done: { string } = {}
	local value = math.max(finite(amount, 0), 0)
	if value <= 0 or not Quests.counted(kind) then
		return done
	end
	for _, quest in state.list do
		if quest.id == kind and quest.status == "active" then
			quest.progress = math.min(quest.progress + value, quest.target)
			if quest.progress >= quest.target then
				quest.status = "done"
				table.insert(done, quest.id)
			end
		end
	end
	settleBonus(state)
	return done
end

--- Durumdan dolan görevler (yerinde): "line3" tek bir hatta çalışan en çok otobüse bakar. Yeni tamamlananlar döner.
function Quests.observe(state: State, lineBuses: number): { string }
	local done: { string } = {}
	for _, quest in state.list do
		if quest.id == "line3" and quest.status == "active" then
			quest.progress = math.clamp(math.floor(finite(lineBuses, 0)), 0, quest.target)
			if quest.progress >= quest.target then
				quest.status = "done"
				table.insert(done, quest.id)
			end
		end
	end
	settleBonus(state)
	return done
end

--- Tamamlanmış görevin, "bonus"un ya da dünden kalanların ("owed") ödülünü alır (yerinde: "claimed"); alınamıyorsa nil.
function Quests.claim(state: State, id: string): number?
	if id == Quests.OWED_ID then
		local owed = state.owed
		if owed <= 0 then
			return nil
		end
		state.owed = 0
		return owed
	end
	if id == Quests.BONUS_ID then
		if state.bonusStatus ~= "done" then
			return nil
		end
		state.bonusStatus = "claimed"
		return state.bonus
	end
	for _, quest in state.list do
		if quest.id == id and quest.status == "done" then
			quest.status = "claimed"
			return quest.reward
		end
	end
	return nil
end

--- Tamamlanmış ama alınmamış ödüllerin toplamı; hepsi "claimed" işaretlenir (gün dönümünde "owed"a geçer).
function Quests.collect(state: State): number
	local total = 0
	for _, quest in state.list do
		if quest.status == "done" then
			quest.status = "claimed"
			total += quest.reward
		end
	end
	if state.bonusStatus == "done" then
		state.bonusStatus = "claimed"
		total += state.bonus
	end
	return total
end

--- Yeni günün görevleri: eskilerin alınmamış ödülleri (ve önceden kalanlar) yeni durumun "owed"una geçer.
function Quests.roll(rules: Rules, old: State, userId: number, day: number, context: Context): State
	local owed = math.min(Quests.collect(old) + old.owed, MAX_VALUE)
	local state = Quests.generate(rules, userId, day, context)
	state.owed = owed
	return state
end

--- QA: bütün görevleri tamamlar (yerinde; alınmış olanlar kalır).
function Quests.complete(state: State)
	for _, quest in state.list do
		if quest.status == "active" then
			quest.progress = quest.target
			quest.status = "done"
		end
	end
	settleBonus(state)
end

--- Kayıttan gelen durum (eksik ya da bozuk alanlar varsayılana; bilinmeyen ve yinelenen görev düşer).
function Quests.sanitize(raw: unknown): State
	local state = Quests.default()
	if typeof(raw) ~= "table" then
		return state
	end
	local data = raw :: any
	state.day = whole(data.day, MAX_DAY)
	local seen: { [string]: boolean } = {}
	if typeof(data.list) == "table" then
		for _, quest in data.list do
			if #state.list >= Quests.COUNT then
				break
			end
			if typeof(quest) == "table" and Quests.known(quest.id) and not seen[quest.id] then
				seen[quest.id] = true
				local target = math.max(whole(quest.target, MAX_VALUE), 1)
				local entry: Quest = {
					id = quest.id :: string,
					target = target,
					progress = math.min(whole(quest.progress, MAX_VALUE), target),
					reward = whole(quest.reward, MAX_VALUE),
					status = status(quest.status),
				}
				table.insert(state.list, entry)
			end
		end
	end
	state.bonus = whole(data.bonus, MAX_VALUE)
	state.bonusStatus = status(data.bonusStatus)
	state.owed = whole(data.owed, MAX_VALUE)
	if #state.list == 0 then
		state.day = 0 -- görevsiz gün yeniden kurulsun
		state.bonusStatus = "active"
	end
	return state
end

--- İstemciye giden görünüm (kopya).
function Quests.view(state: State): View
	local list: { Info } = table.create(#state.list)
	for _, quest in state.list do
		local info: Info = {
			id = quest.id,
			progress = quest.progress,
			target = quest.target,
			reward = quest.reward,
			status = quest.status,
		}
		table.insert(list, info)
	end
	return { day = state.day, list = list, bonus = state.bonus, bonusStatus = state.bonusStatus, owed = state.owed }
end

--- İstemci: sunucudan gelen görünümü doğrular (bozuksa boş).
function Quests.normalize(raw: unknown): View
	local state = Quests.sanitize(raw)
	return Quests.view(state)
end

--- Ödülü alınabilecek görev sayısı (bonus ve dünden kalan dahil): Hedefler düğmesinin rozeti.
function Quests.pending(view: View): number
	local count = (if view.bonusStatus == "done" then 1 else 0) + (if view.owed > 0 then 1 else 0)
	for _, quest in view.list do
		if quest.status == "done" then
			count += 1
		end
	end
	return count
end

--- Önceki görünümden bu yana yeni tamamlanan görevler (aynı gün; istemcinin kısa bildirimi).
function Quests.newlyDone(old: View?, new: View): { string }
	local done: { string } = {}
	if not old or old.day ~= new.day then
		return done
	end
	local before: { [string]: Status } = {}
	for _, quest in old.list do
		before[quest.id] = quest.status
	end
	for _, quest in new.list do
		if quest.status == "done" and before[quest.id] == "active" then
			table.insert(done, quest.id)
		end
	end
	return done
end

return Quests
