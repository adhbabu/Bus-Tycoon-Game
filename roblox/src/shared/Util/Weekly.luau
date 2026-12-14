--!strict
-- Haftalık sıralamanın saf kuralları (Roblox'suz; CI testleri de okur). Ayarlar Config.WEEKLY'de, parametreyle
-- verilir. Sunucu tarafı Systems/Weekly; istemci Hedefler panelindeki "Bu hafta" kartında gösterir.
--
-- Hafta ISO haftasıdır: UTC Pazartesi 00:00'da başlar. Hafta, Pazartesi'nin UTC gün numarasıyla anılır (os.time //
-- 86400; 1970-01-05 Pazartesi = 4). Her haftanın ayrı OrderedDataStore'u vardır: ad öneki + Pazartesi'nin tarihi
-- ("OtobusImparatoru_week_20261214"), anahtar oyuncunun numarası, değer o haftanın sefer geliri (tam sayı).
--
-- Kayıttaki biçim (Types.WeeklyState): { week, earned, check, prior, rewarded }. earned yalnız sefer geliridir (sen
-- yokken kazancı, ödüller, kodlar yazılmaz). Hafta dönünce eski haftanın kazancı varsa o hafta "check"e yazılır: süre
-- bitip son yazılar geldikten sonra (GRACE_SECONDS) o haftanın ilk 10'una bakılır, oyuncu oradaysa bir kez ödül alır
-- ("rewarded" o haftaya ilerler; aynı hafta iki kez ödüllenmez). Bakılmamış bir hafta yenisi gelince düşmez: "prior"a
-- geçer ve önce o çözülür (en çok iki hafta bekler; üçüncüsü gelirse en eskisi düşer).

export type State = {
	week: number, -- sayacın haftası (Pazartesi'nin gün numarası); 0 = hiç
	earned: number, -- o haftanın sefer geliri ($)
	check: number, -- ilk 10 ödülüne bakılacak geçmiş hafta; 0 = yok
	prior: number, -- check'ten önceki, henüz bakılmamış hafta (önce bu çözülür); 0 = yok
	rewarded: number, -- ödülüne bakılmış (verilmiş ya da hak edilmemiş) son hafta; 0 = hiç
}

export type Entry = {
	userId: number,
	amount: number,
}

export type Options = {
	STORE_PREFIX: string,
	TOP: number,
	RANKED: number,
	WRITE_SECONDS: number,
	READ_SECONDS: number,
	GRACE_SECONDS: number,
	REWARDS: { number },
	MAX_BONUS: number,
}

export type Rules = {
	WEEKLY: Options,
	DAILY_INCOME_STEP: number,
}

-- İstemciye giden satır ve kart (Types.WeeklyRow, Types.WeeklyInfo ile aynı biçim)
export type Row = {
	name: string, -- Roblox görünen adı (şirket adı istemcide kurulur: "<ad> Turizm"); "" bilinmiyor
	amount: number,
	me: boolean,
}

export type Info = {
	week: number,
	endsAt: number, -- haftanın bittiği an (os.time)
	top: { Row },
	mine: number, -- oyuncunun bu haftaki sefer geliri
	rank: number, -- sırası; 0 = sırası yok (kazancı yok ya da ilk RANKED'in dışında)
}

local Weekly = {}

Weekly.DAY_SECONDS = 86400
Weekly.WEEK_DAYS = 7
local MONDAY_ZERO = 4 -- 1970-01-05 Pazartesi'nin gün numarası
local MAX_AMOUNT = 1e15
local MAX_DAY = 1e9
local MAX_ROWS = 10

local function finite(value: any, fallback: number): number
	if typeof(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

local function whole(value: any, max: number): number
	return math.clamp(math.floor(finite(value, 0)), 0, max)
end

--- Bu anın haftası: Pazartesi'nin UTC gün numarası (eksi ya da bozuk zaman: 0'a yakın ilk Pazartesi).
function Weekly.weekOf(time: number): number
	local day = math.max(math.floor(finite(time, 0) / Weekly.DAY_SECONDS), 0)
	return day - (day - MONDAY_ZERO) % Weekly.WEEK_DAYS
end

--- Önceki hafta.
function Weekly.previous(week: number): number
	return week - Weekly.WEEK_DAYS
end

--- Haftanın bittiği an (sonraki Pazartesi 00:00 UTC, os.time).
function Weekly.endsAt(week: number): number
	return (week + Weekly.WEEK_DAYS) * Weekly.DAY_SECONDS
end

--- Gün numarasının tarihi (UTC; yıl, ay, gün). Takvim hesabı: H. Hinnant, "civil_from_days".
function Weekly.date(day: number): (number, number, number)
	local z = math.floor(day) + 719468
	local era = (if z >= 0 then z else z - 146096) // 146097
	local doe = z - era * 146097
	local yoe = (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365
	local y = yoe + era * 400
	local doy = doe - (365 * yoe + yoe // 4 - yoe // 100)
	local mp = (5 * doy + 2) // 153
	local d = doy - (153 * mp + 2) // 5 + 1
	local m = if mp < 10 then mp + 3 else mp - 9
	return (if m <= 2 then y + 1 else y), m, d
end

--- Haftanın sıralama deposunun adı: önek + Pazartesi'nin tarihi (YYYYMMDD).
function Weekly.storeName(rules: Rules, week: number): string
	local y, m, d = Weekly.date(week)
	return string.format("%s%04d%02d%02d", rules.WEEKLY.STORE_PREFIX, y, m, d)
end

--- Boş durum.
function Weekly.default(): State
	return { week = 0, earned = 0, check = 0, prior = 0, rewarded = 0 }
end

--- Kayıttan gelen durum (eksik ya da bozuk alanlar sıfır).
function Weekly.sanitize(raw: unknown): State
	local data: any = if typeof(raw) == "table" then raw else {}
	return {
		week = whole(data.week, MAX_DAY),
		earned = whole(data.earned, MAX_AMOUNT),
		check = whole(data.check, MAX_DAY),
		prior = whole(data.prior, MAX_DAY),
		rewarded = whole(data.rewarded, MAX_DAY),
	}
end

--- Sayaç bu haftaya geçer (yerinde). Geçen haftanın kazancı varsa ve ödülüne henüz bakılmadıysa o hafta "check"
--- olur; "check"te bakılmamış daha eski bir hafta varsa o "prior"a geçer (düşmez). Sayaç değiştiyse eski hafta ve
--- kazancı döner (son yazı için), yoksa nil.
function Weekly.roll(state: State, week: number): (number?, number)
	if state.week == week then
		return nil, 0
	end
	local oldWeek, oldEarned = state.week, state.earned
	if oldWeek > 0 and oldWeek < week and oldEarned > 0 and oldWeek > state.rewarded then
		if state.check > state.rewarded and state.check < oldWeek then
			state.prior = state.check
		end
		state.check = oldWeek
	end
	state.week = week
	state.earned = 0
	if oldWeek > 0 and oldEarned > 0 then
		return oldWeek, oldEarned
	end
	return nil, 0
end

--- Bu haftanın sefer gelirine ekler (yerinde; önce roll çağrılmalı).
function Weekly.add(state: State, amount: number)
	local value = math.max(finite(amount, 0), 0)
	state.earned = math.min(math.floor(state.earned + value), MAX_AMOUNT)
end

--- Sıradaki bakılacak hafta: önce "prior" (eski), sonra "check"; 0 = yok.
function Weekly.pending(state: State): number
	return if state.prior > 0 then state.prior else state.check
end

--- Ödül kontrolü zamanı geldi mi: sıradaki hafta bitmiş ve son yazıların beklemesi (GRACE_SECONDS) geçmiş.
function Weekly.due(rules: Rules, state: State, now: number): boolean
	local week = Weekly.pending(state)
	return week > 0 and now >= Weekly.endsAt(week) + rules.WEEKLY.GRACE_SECONDS
end

--- Haftanın ödül kontrolü bitti (yerinde): "rewarded" o haftaya ilerler; o hafta ve daha eskileri bekleyenlerden düşer.
function Weekly.resolve(state: State, week: number)
	state.rewarded = math.max(state.rewarded, week)
	if state.prior <= state.rewarded then
		state.prior = 0
	end
	if state.check <= state.rewarded then
		state.check = 0
	end
end

-- Sıralama düzeni: kazanç büyükten küçüğe, eşitlikte küçük numara önce
local function before(a: Entry, b: Entry): boolean
	if a.amount ~= b.amount then
		return a.amount > b.amount
	end
	return a.userId < b.userId
end

--- Depodan okunan liste ile bu sunucudaki oyuncuların canlı kazancını birleştirir (canlı değer depodakinden büyükse
--- onu alır; kazancı 0 olan girmez), sıralı yeni liste döner.
function Weekly.merge(stored: { Entry }, live: { Entry }): { Entry }
	local byUser: { [number]: number } = {}
	for _, list in { stored, live } do
		for _, entry in list do
			local amount = math.floor(finite(entry.amount, 0))
			if amount > 0 and amount > (byUser[entry.userId] or 0) then
				byUser[entry.userId] = amount
			end
		end
	end
	local merged: { Entry } = {}
	for userId, amount in byUser do
		table.insert(merged, { userId = userId, amount = amount })
	end
	table.sort(merged, before)
	return merged
end

--- Oyuncunun sırası (1'den). Kazancı yoksa ya da ilk RANKED'in dışındaysa 0. `board` sıralı birleşik listedir; depodan
--- en çok RANKED kişi okunur, liste doluysa sonuncusundan geride kalan oyuncunun sırası bilinmez.
function Weekly.rank(rules: Rules, board: { Entry }, userId: number, amount: number): number
	local ranked = rules.WEEKLY.RANKED
	if amount <= 0 then
		return 0
	end
	local ahead = 0
	for index, entry in board do
		if entry.userId == userId then
			return if index <= ranked then index else 0
		end
		if before(entry, { userId = userId, amount = amount }) then
			ahead += 1
		end
	end
	if #board >= ranked and ahead >= ranked then
		return 0
	end
	return ahead + 1
end

--- İlk 10'daki sıranın ödülü ($, 10'a aşağı yuvarlı): REWARDS[sıra] × (1 + günlük ödülle aynı gelir payı). Sıra 1..#REWARDS
--- dışında 0.
function Weekly.reward(rules: Rules, rank: number, income: number): number
	local options = rules.WEEKLY
	local base = options.REWARDS[math.floor(finite(rank, 0))]
	if not base then
		return 0
	end
	local step = math.max(finite(rules.DAILY_INCOME_STEP, 1), 1)
	local share = math.clamp(math.max(finite(income, 0), 0) / step, 0, math.max(finite(options.MAX_BONUS, 0), 0))
	return math.floor(base * (1 + share) / 10) * 10
end

--- İstemci: sunucudan gelen kartı doğrular (bozuk satır düşer, en çok 10 satır).
function Weekly.normalize(raw: unknown): Info
	local data: any = if typeof(raw) == "table" then raw else {}
	local top: { Row } = {}
	if typeof(data.top) == "table" then
		for _, row in data.top do
			if #top >= MAX_ROWS then
				break
			end
			if typeof(row) == "table" and typeof(row.name) == "string" and #row.name <= 64 then
				local entry: Row = {
					name = row.name,
					amount = whole(row.amount, MAX_AMOUNT),
					me = row.me == true,
				}
				table.insert(top, entry)
			end
		end
	end
	return {
		week = whole(data.week, MAX_DAY),
		endsAt = whole(data.endsAt, MAX_DAY * Weekly.DAY_SECONDS),
		top = top,
		mine = whole(data.mine, MAX_AMOUNT),
		rank = whole(data.rank, 1e6),
	}
end

return Weekly
