--!strict
-- Para hesapları (saf): bilet, sefer geliri, ruhsat, biniş, garaj. Kurallar (Config) parametreyle verilir:
-- modül hiçbir şey require etmez, CI'da düz Luau ile test edilir. Sunucu tek yetkilidir; istemci yalnız
-- arayüzde tahmin göstermek için çağırır.

export type Rules = {
	FARE_BASE: number,
	FARE_PER_STUD: number,
	LINE_BASE_FEE: number,
	LINE_FEE_PER_STUD: number,
	WALK_UP_SHARE: number,
	SELL_REFUND: number,
	BIG_GARAGE_BONUS: number,
	GARAGE_LEVELS: { { slots: number, cost: number } },
}

local Economy = {}

--- Yolcu başına bilet ($), hat uzunluğuna (stud) göre.
function Economy.fare(rules: Rules, distance: number): number
	return rules.FARE_BASE + math.max(distance, 0) * rules.FARE_PER_STUD
end

--- Bir seferin geliri: yolcu × bilet × çarpan (2x geçişi), aşağı yuvarlanmış.
function Economy.tripIncome(rules: Rules, distance: number, passengers: number, multiplier: number): number
	return math.floor(math.max(passengers, 0) * Economy.fare(rules, distance) * math.max(multiplier, 0))
end

--- Hat ruhsatı ($).
function Economy.lineFee(rules: Rules, distance: number): number
	return math.floor(rules.LINE_BASE_FEE + math.max(distance, 0) * rules.LINE_FEE_PER_STUD)
end

--- Biniş: araç kapasitesi ve duraktaki bekleyen yolcuya göre (binen, duraktan eksilen).
--- Durak boş olsa da kapasitenin WALK_UP_SHARE kadarı "yoldan gelen" yolcu olarak biner (yeni oyuncu aç kalmasın).
function Economy.board(rules: Rules, capacity: number, waiting: number): (number, number)
	if capacity ~= capacity then -- NaN
		capacity = 0
	end
	if waiting ~= waiting then
		waiting = 0
	end
	capacity = math.max(math.floor(capacity), 0)
	local taken = math.clamp(math.floor(waiting), 0, capacity)
	local walkUp = math.floor(capacity * rules.WALK_UP_SHARE)
	local boarded = math.min(capacity, taken + walkUp)
	return boarded, taken
end

--- Garajın park yeri sayısı (seviye 1'den başlar; seviye sınır dışındaysa en yakın seviyeye çekilir).
function Economy.slots(rules: Rules, level: number, bigGarage: boolean): number
	local levels = rules.GARAGE_LEVELS
	local index = math.clamp(math.floor(level), 1, #levels)
	return levels[index].slots + (if bigGarage then rules.BIG_GARAGE_BONUS else 0)
end

--- Bir sonraki garaj seviyesinin bedeli; en üst seviyedeyse nil.
function Economy.upgradeCost(rules: Rules, level: number): number?
	local nextLevel = rules.GARAGE_LEVELS[math.floor(level) + 1]
	return if nextLevel then nextLevel.cost else nil
end

--- Aracı olmayan oyuncu bu ruhsatı öderse ilk aracını alamaz mı? Silinen hat iade edilmez, satılacak araç yoktur:
--- rebirth sonrası $5.000 ile uzun hat (dünyada ~2 500 stud üstü) açan oyuncu ertesi günün ödülüne dek kilitlenirdi.
function Economy.strandsFleet(money: number, fee: number, buses: number, starterPrice: number): boolean
	return buses <= 0 and money - fee < starterPrice
end

--- Satılan aracın geri dönen bedeli.
function Economy.sellValue(rules: Rules, price: number): number
	return math.floor(math.max(price, 0) * rules.SELL_REFUND)
end

return Economy
