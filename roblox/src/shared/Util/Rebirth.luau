--!strict
-- Rebirth kuralları (saf): eşik, kalıcı gelir çarpanı, ilerleme ve profilin tur başına alanlarının sıfırlanması.
-- Kurallar (Config) ve bölge kimliği parametreyle verilir: modül hiçbir şey require etmez, CI'da düz Luau ile test
-- edilir. Sunucu tek yetkilidir (Systems/Progress); istemci yalnız panelde ilerlemeyi göstermek için okur.
--
-- Eşik: bu turda seferlerden kazanılan (runEarned) REBIRTH_BASE × REBIRTH_GROWTH^rebirths dolara varınca rebirth
-- açılır. İlk eşik olağan oyunla ~45–75 dakikada aşılır (tests/run.luau aynı ekonomi modeliyle denetler).
-- Etki: para başlangıca döner; otobüsler, hatlar, garaj seviyesi ve durak yükseltmeleri sıfırlanır; rebirths 1
-- artar; 1. rebirth Avrupa'yı açar, sonrakilerde oyuncu kilitli bölgelerden birini seçer (chooseRegion).
-- Korunanlar (ömür boyu): Robux geçişleri (Roblox'ta), ayarlar, rehber, günlük seri, toplam kazanç, taşınan yolcu,
-- hedefler (alınmış ödül bir daha alınmaz). Kalıcı çarpan: 1 + REBIRTH_BONUS × rebirths; yalnız sefer gelirine
-- uygulanır (günlük ödül ve hedef ödülüne değil).

export type Rules = {
	START_MONEY: number,
	REBIRTH_BASE: number,
	REBIRTH_GROWTH: number,
	REBIRTH_BONUS: number,
}

-- Oyuncunun seçim durumu: "none" şehrinde oynuyor; "start" yeni oyuncu başlangıç şehrini seçecek; "region" rebirth
-- sonrası açacağı bölgeyi seçecek (2. rebirth'ten sonra); "travel" rebirth sonrası nerede oynayacağını seçecek
export type Pick = "none" | "start" | "region" | "travel"

-- Sıfırlanan profilin rebirth'le ilgili alanları (Types.Profile'ın alt kümesi)
export type Resettable = {
	money: number,
	garageLevel: number,
	buses: { any },
	lines: { any },
	income: { day: number, today: number, previous: number },
	runEarned: number,
	stopLevels: { [string]: number },
	rebirths: number,
	regions: { string },
	pick: Pick,
}

local Rebirth = {}

Rebirth.MAX = 1000 -- kayıtta tutulan en çok rebirth (bozuk kayda karşı)

local PICKS: { [string]: boolean } = { none = true, start = true, region = true, travel = true }

--- n. rebirth'ten sonraki eşik (n = şimdiye dek yapılan rebirth): bu turda kazanılması gereken para ($).
function Rebirth.requirement(rules: Rules, rebirths: number): number
	local n = math.max(0, math.floor(rebirths))
	return math.floor(rules.REBIRTH_BASE * rules.REBIRTH_GROWTH ^ n)
end

--- Kalıcı gelir çarpanı: 1 + REBIRTH_BONUS × rebirths.
function Rebirth.multiplier(rules: Rules, rebirths: number): number
	return 1 + rules.REBIRTH_BONUS * math.max(0, math.floor(rebirths))
end

--- Sefer gelirinin toplam çarpanı: 2x geçişi (varsa) × kalıcı rebirth çarpanı.
function Rebirth.incomeMultiplier(rules: Rules, doubleIncome: boolean, rebirths: number): number
	return (if doubleIncome then 2 else 1) * Rebirth.multiplier(rules, rebirths)
end

--- Eşiğe ilerleme (0..1).
function Rebirth.progress(rules: Rules, rebirths: number, runEarned: number): number
	local need = Rebirth.requirement(rules, rebirths)
	if need <= 0 then
		return 1
	end
	return math.clamp(math.max(runEarned, 0) / need, 0, 1)
end

--- Rebirth yapılabilir mi (bu turun kazancı eşiğe vardı mı)?
function Rebirth.ready(rules: Rules, rebirths: number, runEarned: number): boolean
	return runEarned == runEarned and runEarned >= Rebirth.requirement(rules, rebirths)
end

--- Kayıttaki seçim durumu (bozuksa "none").
function Rebirth.pick(value: unknown): Pick
	if typeof(value) == "string" and PICKS[value] then
		return value :: Pick
	end
	return "none"
end

--- Kayıt geçişi v5 → v6: çok şehir ve rebirth. Eski oyuncu İstanbul'daki ilerlemesiyle sürer: şehri
--- `defaultCity`, rebirth 0, açılmış bölge yok, bu turun kazancı şimdiye dek kazandığı (eşiğe eski ilerlemesi
--- sayılır), seçim yok.
function Rebirth.migrate(data: any, defaultCity: string): any
	data.cityId = defaultCity
	data.rebirths = 0
	data.regions = {}
	local total = data.totalEarned
	data.runEarned = if typeof(total) == "number" and total == total and total >= 0 then total else 0
	data.pick = "none"
	return data
end

--- Rebirth'i profile uygular (yerinde). `region`: kendiliğinden açılan bölge (1. rebirth'te Avrupa; sonra nil).
--- `choices`: oyuncunun seçebileceği kilitli bölgeler (Cities.regionChoices; rebirth'ten önceki açık bölgelere göre).
--- Kendiliğinden bölge yoksa ve seçenek varsa oyuncu önce bölgesini seçer (pick = "region"), değilse nerede
--- oynayacağını (pick = "travel").
function Rebirth.apply(profile: Resettable, rules: Rules, region: string?, choices: { string }?)
	profile.money = rules.START_MONEY
	profile.garageLevel = 1
	profile.buses = {}
	profile.lines = {}
	profile.income = { day = 0, today = 0, previous = 0 }
	profile.runEarned = 0
	profile.stopLevels = {} -- durak yükseltmeleri tur başına (StopUpgrade.reset ile aynı)
	profile.rebirths = math.min(profile.rebirths + 1, Rebirth.MAX)
	if region and not table.find(profile.regions, region) then
		table.insert(profile.regions, region)
	end
	profile.pick = if region == nil and choices and #choices > 0 then "region" else "travel"
end

--- Bölge seçimi (pick = "region"): `region` seçeneklerden biriyse açılır, oyuncu nerede oynayacağını seçmeye geçer.
--- Geçersiz seçim (seçim beklenmiyor, seçeneklerde yok, zaten açık): false, profil değişmez.
function Rebirth.chooseRegion(profile: Resettable, region: string, choices: { string }): boolean
	if profile.pick ~= "region" or not table.find(choices, region) or table.find(profile.regions, region) then
		return false
	end
	table.insert(profile.regions, region)
	profile.pick = "travel"
	return true
end

return Rebirth
