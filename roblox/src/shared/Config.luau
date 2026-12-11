--!strict
-- Oyun dengesi: fiyatlar, araçlar, garaj seviyeleri, oyun geçişleri. NOT: istemciye de kopyalanır (herkes
-- okuyabilir); sunucu istemciden gelen hiçbir değere güvenmez, fiyat ve kapasiteyi buradan kendisi okur.
-- Saf veri: Roblox API'si yok (CI testleri de okur).

export type BusModel = {
	id: string,
	name: string, -- Türkçe
	nameEn: string, -- İngilizce (oyuncunun dili Türkçe değilse)
	description: string,
	descriptionEn: string,
	price: number, -- $
	capacity: number, -- yolcu
	speed: number, -- stud/sn (harita ölçeği: 1 stud = 8 m)
	length: number, -- görsel boy (stud)
	color: string, -- gövde rengi (#RRGGBB)
	pass: string?, -- yalnız bu oyun geçişiyle satın alınır
}

-- Hedef (Util/Goals): bir sayaç (stat) hedefe (target) varınca kendiliğinden tamamlanır; ödül (reward) bir kez alınır
export type Goal = {
	id: string, -- kayıttaki anahtar (Guard.id biçiminde: harf, rakam, alt çizgi)
	stat: string, -- "buses" | "lines" | "garage" | "lineBuses" | "passengers" | "earned" (Util/Goals)
	target: number,
	reward: number, -- $
}

-- Garaj seviyesi: park yeri, o seviyeye çıkma bedeli ve binanın adı (World/Depots her seviyede başka bir bina kurar)
export type GarageLevel = {
	slots: number,
	cost: number, -- $ (1. seviye bedelsiz)
	name: string, -- Türkçe
	nameEn: string, -- İngilizce
}

-- Durak yükseltmesi (Util/StopUpgrade): seviyenin adı, toplam ek yolcu payı ve ağırlığı 1 olan duraktaki bedeli
export type StopLevel = {
	name: string, -- Türkçe
	nameEn: string, -- İngilizce
	bonus: number, -- toplam ek yolcu payı: ortak geliş hızının bu katı, yalnız yükseltenin araçlarına
	cost: number, -- $ (durağın ağırlığıyla çarpılır)
}

export type GamePass = {
	key: string,
	id: number, -- Roblox Creator Hub'daki oyun geçişi numarası; 0 = henüz oluşturulmadı ("Yakında")
	name: string,
	nameEn: string,
	description: string,
	descriptionEn: string,
	icon: string, -- arayüzdeki simge (emoji)
}

local Config = {}

Config.CURRENCY = "$" -- para birimi simgesi (dolar): Util/Format tutarın önüne aynısını koyar (tests/run.luau)
Config.START_MONEY = 5000
Config.AUTOSAVE_SECONDS = 60
Config.SELL_REFUND = 0.5 -- satılan aracın fiyatının geri dönen payı
-- İlk dakika rehberini bitirene bir kez verilen başlangıç ödülü (başlangıç parasının %30'u): ilk dolmuş ve ruhsattan
-- artan parayla birlikte ikinci dolmuşu hemen almaya yeter (tests/run.luau denetler)
Config.TUTORIAL_REWARD = 1500

-- Araçlar: fiyat sırasıyla (galeri bu sırayla gösterir)
Config.BUSES = table.freeze({
	{
		id = "dolmus",
		name = "Dolmuş",
		nameEn = "Dolmuş Minibus",
		description = "Sarı dolmuş: ucuz, çevik, az yolcu.",
		descriptionEn = "The yellow dolmuş: cheap, nimble, few seats.",
		price = 2500,
		capacity = 12,
		speed = 26,
		length = 12,
		color = "#F2C230",
	},
	{
		id = "midibus",
		name = "Midibüs",
		nameEn = "Midibus",
		description = "Mahalle aralarının gözdesi.",
		descriptionEn = "The favourite of narrow neighbourhood streets.",
		price = 9000,
		capacity = 25,
		speed = 25,
		length = 15,
		color = "#4FA3D9",
	},
	{
		id = "sehir",
		name = "Şehir Otobüsü",
		nameEn = "City Bus",
		description = "Kalabalık hatların emekçisi.",
		descriptionEn = "The workhorse of busy lines.",
		price = 30000,
		capacity = 50,
		speed = 24,
		length = 20,
		color = "#E0533D",
	},
	{
		id = "koruklu",
		name = "Körüklü Otobüs",
		nameEn = "Articulated Bus",
		description = "İki gövde, dev kapasite.",
		descriptionEn = "Two bodies, huge capacity.",
		price = 90000,
		capacity = 90,
		speed = 22,
		length = 30,
		color = "#3FA66B",
	},
	{
		id = "elektrik",
		name = "Elektrikli Otobüs",
		nameEn = "Electric Bus",
		description = "Sessiz, hızlı ve temiz.",
		descriptionEn = "Quiet, fast and clean.",
		price = 220000,
		capacity = 70,
		speed = 30,
		length = 20,
		color = "#7FD3C8",
	},
	{
		id = "vip_altin",
		name = "Altın İki Katlı",
		nameEn = "Golden Double-Decker",
		description = "VIP geçişine özel: en çok yolcu, göz alıcı altın gövde.",
		descriptionEn = "VIP pass only: the most seats and a dazzling gold body.",
		price = 50000,
		capacity = 110,
		speed = 28,
		length = 22,
		color = "#F4B63E",
		pass = "vipBus",
	},
} :: { BusModel })

-- Garaj seviyeleri: park yeri sayısı, o seviyeye çıkma bedeli (1. seviye bedelsiz) ve garaj binasının adı. Bina her
-- seviyede büyür (World/Depots): kulübe → atölye → peronlu depo → saat kuleli istasyon → kemerli otogar → kubbeli
-- büyük otogar. Boş garaj 1. seviyede görünür. Panel "Sonraki: <ad>" yazar.
Config.GARAGE_LEVELS = table.freeze({
	{ slots = 3, cost = 0, name = "Kulübe", nameEn = "Shed" },
	{ slots = 5, cost = 4000, name = "Atölye", nameEn = "Workshop" },
	{ slots = 8, cost = 15000, name = "Depo", nameEn = "Depot" },
	{ slots = 12, cost = 50000, name = "İstasyon", nameEn = "Station" },
	{ slots = 16, cost = 150000, name = "Otogar", nameEn = "Terminal" },
	{ slots = 20, cost = 400000, name = "Büyük Otogar", nameEn = "Grand Terminal" },
} :: { GarageLevel })
Config.BIG_GARAGE_BONUS = 5 -- "Büyük Garaj" geçişinin eklediği park yeri

-- Hatlar
Config.MAX_LINES = 12
Config.LINE_BASE_FEE = 300 -- ruhsat: sabit + uzunluk başına
Config.LINE_FEE_PER_STUD = 0.5
Config.DWELL_SECONDS = 3 -- durakta bekleme (yolcu iniş-biniş)

-- "Otobüsleri ayarla" (Util/FleetPlanner): hattın otobüslerini yolcu talebine göre ayarlar. Bir hatta en çok bu kadar
-- otobüs önerilir; talebin bu payı açıkta kalabilir (küçük bir eksik için koca bir otobüs alınmasın)
Config.AUTO_FLEET_MAX_PER_LINE = 8
Config.AUTO_FLEET_SLACK = 0.1

-- Bilet: yolcu başına sabit + mesafe başına
Config.FARE_BASE = 4
Config.FARE_PER_STUD = 0.03

-- Duraktaki yolcular (tüm oyuncular aynı duraktan alır)
Config.PASSENGER_RATE = 1.5 -- saniyede gelen yolcu (durağın ağırlığıyla çarpılır)
Config.PASSENGER_CAP = 60 -- durakta en çok bekleyen
Config.WALK_UP_SHARE = 0.25 -- kalabalık olmasa da araç kapasitesinin bu kadarı mutlaka biner

-- Rebirth (Util/Rebirth): bu turda seferlerden kazanılan REBIRTH_BASE dolara varınca ilk rebirth açılır (olağan oyunla
-- ~60 dakika; tests/run.luau ekonomi modeliyle 45–75 dakika aralığını denetler); her sonraki eşik REBIRTH_GROWTH katı.
-- Her rebirth sefer gelirine kalıcı REBIRTH_BONUS ekler (1 rebirth ×1,5; 2 rebirth ×2).
Config.REBIRTH_BASE = 400000
Config.REBIRTH_GROWTH = 3
Config.REBIRTH_BONUS = 0.5
-- Durak yükseltmeleri (Util/StopUpgrade, Systems/StopUpgrades): üç seviye. Yükselten oyuncu için durakta ayrı bir yolcu
-- akışı doğar: saniyede PASSENGER_RATE × ağırlık × bonus, en çok PASSENGER_CAP × bonus birikir; yalnız o oyuncunun
-- araçları alır, ortak havuza dokunmaz. Bedel = cost × ağırlık (en az STOP_UPGRADE_MIN_WEIGHT), $50'ye yuvarlanır;
-- ek yolcu da ağırlıkla arttığından geri ödeme her durakta aynıdır. 500 stud'luk (4 km, bilet ~$19) hatta ek yolcu
-- taşınırsa geri ödeme: Bank ~6 dk, Sundurma ~9 dk, Bekleme salonu ~12 dk (tests/run.luau). Tur başına ilerleme:
-- rebirth'te sıfırlanır (StopUpgrade.reset).
Config.STOP_UPGRADES = table.freeze({
	{ name = "Bank", nameEn = "Bench", bonus = 0.25, cost = 2500 },
	{ name = "Sundurma", nameEn = "Shelter", bonus = 0.5, cost = 4000 },
	{ name = "Bekleme salonu", nameEn = "Waiting hall", bonus = 1.0, cost = 10000 },
} :: { StopLevel })
Config.STOP_UPGRADE_MIN_WEIGHT = 0.2
Config.STOP_UPGRADE_ROUND = 50
Config.STOP_BUSY_STEP = 20 -- durak kartındaki yoğunluk: dakikada bu kadar gelen yolcu bir nokta (1..5)

-- Gün döngüsü: bir tam gün (gerçek saniye)
Config.DAY_SECONDS = 600

-- Günlük ödül (Util/DailyReward): yedi günlük seri, 7. gün en büyüğü; bir gün kaçarsa seri 1. günden başlar.
-- Tutar = taban × (1 + gelir payı). Gelir payı, son oynanan günün sefer gelirinin DAILY_INCOME_STEP'te birine
-- eşittir, en çok DAILY_MAX_BONUS. Yeni oyuncu tabanı alır (1. gün ilk dolmuşun beşte biri); büyük filo en çok
-- tabanın 10 katını alır (7. gün $60.000): erken oyunda işe yarar, geç oyunda ekonomiyi bozmaz (tests/run.luau).
Config.DAILY_REWARDS = table.freeze({ 500, 750, 1000, 1500, 2000, 3000, 6000 })
Config.DAILY_INCOME_STEP = 20000
Config.DAILY_MAX_BONUS = 9

-- Hedefler (Util/Goals): sırayla ilerleyen on iki hedef. Ödüller erken hedeflerde küçük (ilk otobüs, ilk hat),
-- kazanç hedeflerinde hedefin onda biri kadar. Metinleri istemcide (Ui/Text ▸ Goals.names, kimliğe göre).
Config.GOALS = table.freeze({
	{ id = "bus1", stat = "buses", target = 1, reward = 500 },
	{ id = "line1", stat = "lines", target = 1, reward = 500 },
	{ id = "pax100", stat = "passengers", target = 100, reward = 1000 },
	{ id = "garage2", stat = "garage", target = 2, reward = 1500 },
	{ id = "lines3", stat = "lines", target = 3, reward = 2500 },
	{ id = "line3buses", stat = "lineBuses", target = 3, reward = 3000 },
	{ id = "earn10k", stat = "earned", target = 10000, reward = 2000 },
	{ id = "buses5", stat = "buses", target = 5, reward = 4000 },
	{ id = "pax1k", stat = "passengers", target = 1000, reward = 5000 },
	{ id = "earn100k", stat = "earned", target = 100000, reward = 15000 },
	{ id = "pax10k", stat = "passengers", target = 10000, reward = 30000 },
	{ id = "earn1m", stat = "earned", target = 1000000, reward = 100000 },
} :: { Goal })

-- Oyun geçişleri (Robux): "Bus Empire Tycoon" deneyiminde (universe 10783787394) Open Cloud ile oluşturuldu
-- (tools/roblox-cloud.sh pass). Başka bir deneyime taşınırsa geçişler orada yeniden oluşturulup id'ler güncellenir.
Config.GAME_PASSES = table.freeze({
	{
		key = "doubleIncome",
		id = 2116968813,
		name = "2x Gelir",
		nameEn = "2x Income",
		description = "Bütün hatlardan iki kat kazanç.",
		descriptionEn = "Double earnings from every line.",
		icon = "💰",
	},
	{
		key = "vipBus",
		id = 2116938748,
		name = "Altın VIP Otobüs",
		nameEn = "Gold VIP Bus",
		description = "Galeride Altın İki Katlı otobüsün kilidi açılır.",
		descriptionEn = "Unlocks the Golden Double-Decker in the gallery.",
		icon = "🚌",
	},
	{
		key = "bigGarage",
		id = 2117736780,
		name = "Büyük Garaj",
		nameEn = "Big Garage",
		description = "Garajına 5 park yeri daha.",
		descriptionEn = "5 more parking spots in your garage.",
		icon = "🏗️",
	},
} :: { GamePass })

function Config.busModel(id: string): BusModel?
	for _, model in Config.BUSES do
		if model.id == id then
			return model
		end
	end
	return nil
end

--- Dil: "en" İngilizce, diğer her şey Türkçe.
function Config.busName(model: BusModel, lang: string): string
	return if lang == "en" then model.nameEn else model.name
end

function Config.busDescription(model: BusModel, lang: string): string
	return if lang == "en" then model.descriptionEn else model.description
end

function Config.passName(pass: GamePass, lang: string): string
	return if lang == "en" then pass.nameEn else pass.name
end

function Config.passDescription(pass: GamePass, lang: string): string
	return if lang == "en" then pass.descriptionEn else pass.description
end

--- Garaj binasının adı (seviye 1..#GARAGE_LEVELS aralığına çekilir).
function Config.garageLevelName(level: number, lang: string): string
	local count = #Config.GARAGE_LEVELS
	local index = math.clamp(math.floor(if level == level then level else 1), 1, count)
	local entry = Config.GARAGE_LEVELS[index]
	return if lang == "en" then entry.nameEn else entry.name
end

function Config.gamePass(key: string): GamePass?
	for _, pass in Config.GAME_PASSES do
		if pass.key == key then
			return pass
		end
	end
	return nil
end

return Config
