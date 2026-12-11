--!strict
-- Günlük ödülün saf kuralları (Roblox'suz; CI testleri de okur). Gün, sunucu saatinin (os.time) UTC gün
-- numarasıdır: saniye // 86400. Seri yedi günlüktür: her gün bir sonraki gün alınır, 7. günden sonra seri 1. günden
-- yeniden başlar; bir gün kaçarsa seri 1. güne döner. Aynı gün ikinci alım olmaz (alım son günü bugüne yazar).
-- Tutar = taban (DAILY_REWARDS[gün]) × (1 + gelir payı), 10 TL'ye aşağı yuvarlı. Gelir payı bugünden önceki son
-- oynanan günün sefer gelirinden gelir (bugünkünden değil: tutar gün içinde değişmesin): DAILY_INCOME_STEP başına
-- +1, en çok DAILY_MAX_BONUS. Çarpan bütün günlerde aynı olduğundan 7. gün hep en büyüğüdür.
-- Kurallar (Config) parametreyle verilir: modül hiçbir şey require etmez.
--
-- Kayıttaki iki parça (Types.DailyState ve Types.IncomeLog ile aynı biçim):
--   State  { lastDay, streak, claims }  ömür boyu: rebirth'te korunur (seri bozulmasın, aynı gün iki kez alınmasın)
--   Income { day, today, previous }     tur başına sayaç: rebirth'te sıfırlanabilir (gelir payı küçülür, zararsız)

export type Rules = {
	DAILY_REWARDS: { number },
	DAILY_INCOME_STEP: number,
	DAILY_MAX_BONUS: number,
}

export type State = {
	lastDay: number, -- son alınan günün UTC gün numarası; 0 = hiç alınmadı
	streak: number, -- son alınan ödülün serideki günü (1..CYCLE); 0 = hiç
	claims: number, -- ömür boyu alınan günlük ödül sayısı
}

export type Income = {
	day: number, -- "today" sayacının ait olduğu UTC gün numarası; 0 = hiç kazanılmadı
	today: number, -- o gün seferlerden kazanılan (TL)
	previous: number, -- ondan önceki oynanan günün kazancı (TL)
}

local CYCLE = 7
local DAY_SECONDS = 86400
local MAX_AMOUNT = 1e15
local MAX_DAY = 1e9

local DailyReward = {}

DailyReward.CYCLE = CYCLE
DailyReward.DAY_SECONDS = DAY_SECONDS

-- Sonlu sayı değilse (yanlış tür, NaN, sonsuz) yedek değer
local function finite(value: any, fallback: number): number
	if typeof(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

-- Kayıttan gelen tam sayı: [0, max] aralığında, aşağı yuvarlı
local function whole(value: any, max: number): number
	return math.clamp(math.floor(finite(value, 0)), 0, max)
end

--- os.time() saniyesinden UTC gün numarası (bozuk ya da eksi değer: 0).
function DailyReward.dayOf(time: number): number
	return math.max(math.floor(finite(time, 0) / DAY_SECONDS), 0)
end

--- Bugün alınabilir mi ve serinin hangi günü: (alınabilir, gün 1..CYCLE). Alınamıyorsa gün, bugün alınmış olandır.
--- Saat geri gittiyse (bugün < son alınan gün: sunucular arası saat farkı) alınamaz: aynı gün iki kez verilmez.
function DailyReward.status(state: State, today: number): (boolean, number)
	local last = finite(state.lastDay, 0)
	local streak = whole(state.streak, CYCLE)
	if not (last > 0) then
		return true, 1 -- hiç alınmadı
	end
	if today <= last then
		return false, math.max(streak, 1)
	end
	if today == last + 1 and streak >= 1 then
		return true, streak % CYCLE + 1 -- seri sürüyor; 7. günden sonra 1. gün
	end
	return true, 1 -- bir gün (ya da daha çok) kaçtı: seri baştan
end

--- Bugünün ödülünü alır: (yeni durum, gün); bugün alınamıyorsa (nil, gün). Verilen durum değişmez.
function DailyReward.claim(state: State, today: number): (State?, number)
	local claimable, day = DailyReward.status(state, today)
	if not claimable then
		return nil, day
	end
	local claimed: State = {
		lastDay = today,
		streak = day,
		claims = whole(state.claims, MAX_DAY) + 1,
	}
	return claimed, day
end

--- Serinin gününün ödülü (TL): taban × (1 + gelir payı), 10 TL'ye aşağı yuvarlı. Gün 1..CYCLE dışındaysa sınıra çekilir.
function DailyReward.amount(rules: Rules, day: number, income: number): number
	local rewards = rules.DAILY_REWARDS
	local index = math.clamp(math.floor(finite(day, 1)), 1, math.max(#rewards, 1))
	local base = rewards[index] or 0
	local step = math.max(finite(rules.DAILY_INCOME_STEP, 1), 1)
	local bonus = math.clamp(math.max(finite(income, 0), 0) / step, 0, math.max(finite(rules.DAILY_MAX_BONUS, 0), 0))
	return math.floor(base * (1 + bonus) / 10) * 10
end

--- Serinin bütün günlerinin ödülleri (aynı gelir ölçüsüyle): şeritte gösterilir.
function DailyReward.amounts(rules: Rules, income: number): { number }
	local list: { number } = table.create(#rules.DAILY_REWARDS)
	for day = 1, #rules.DAILY_REWARDS do
		table.insert(list, DailyReward.amount(rules, day, income))
	end
	return list
end

--- Seferden kazanılan gelir bugünün sayacına yazılır (yerinde). Gün ilerlediyse eski sayaç "previous" olur. Saat
--- geri gittiyse (bugün < sayacın günü) kazanç yine açık sayaca yazılır.
function DailyReward.record(income: Income, today: number, amount: number)
	local value = math.max(finite(amount, 0), 0)
	if today > income.day then
		if income.today > 0 then
			income.previous = income.today
		end
		income.day = today
		income.today = 0
	end
	income.today = math.min(income.today + value, MAX_AMOUNT)
end

--- Günlük ödülün gelir ölçüsü: bugünden önceki son oynanan günün sefer geliri.
function DailyReward.reference(income: Income, today: number): number
	if income.day >= today then
		return income.previous -- bugünün sayacı açık: ondan önceki gün
	end
	return income.today -- bugün henüz kazanılmadı: açık sayaç geçmiş bir güne ait
end

--- Kayıttan gelen seri durumu (eksik ya da bozuk alanlar sıfır).
function DailyReward.sanitizeState(raw: any): State
	local data = if typeof(raw) == "table" then raw else {}
	return {
		lastDay = whole(data.lastDay, MAX_DAY),
		streak = whole(data.streak, CYCLE),
		claims = whole(data.claims, MAX_DAY),
	}
end

--- Kayıttan gelen gelir sayacı (eksik ya da bozuk alanlar sıfır).
function DailyReward.sanitizeIncome(raw: any): Income
	local data = if typeof(raw) == "table" then raw else {}
	return {
		day = whole(data.day, MAX_DAY),
		today = whole(data.today, MAX_AMOUNT),
		previous = whole(data.previous, MAX_AMOUNT),
	}
end

return DailyReward
