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
	price: number, -- TL
	capacity: number, -- yolcu
	speed: number, -- stud/sn (harita ölçeği: 1 stud = 8 m)
	length: number, -- görsel boy (stud)
	color: string, -- gövde rengi (#RRGGBB)
	pass: string?, -- yalnız bu oyun geçişiyle satın alınır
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

Config.CURRENCY = "TL"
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

-- Garaj seviyeleri: park yeri sayısı ve o seviyeye çıkma bedeli (1. seviye bedelsiz)
Config.GARAGE_LEVELS = table.freeze({
	{ slots = 3, cost = 0 },
	{ slots = 5, cost = 4000 },
	{ slots = 8, cost = 15000 },
	{ slots = 12, cost = 50000 },
	{ slots = 16, cost = 150000 },
	{ slots = 20, cost = 400000 },
})
Config.BIG_GARAGE_BONUS = 5 -- "Büyük Garaj" geçişinin eklediği park yeri

-- Hatlar
Config.MAX_LINES = 12
Config.LINE_BASE_FEE = 300 -- ruhsat: sabit + uzunluk başına
Config.LINE_FEE_PER_STUD = 0.5
Config.DWELL_SECONDS = 3 -- durakta bekleme (yolcu iniş-biniş)

-- Bilet: yolcu başına sabit + mesafe başına
Config.FARE_BASE = 4
Config.FARE_PER_STUD = 0.03

-- Duraktaki yolcular (tüm oyuncular aynı duraktan alır)
Config.PASSENGER_RATE = 1.5 -- saniyede gelen yolcu (durağın ağırlığıyla çarpılır)
Config.PASSENGER_CAP = 60 -- durakta en çok bekleyen
Config.WALK_UP_SHARE = 0.25 -- kalabalık olmasa da araç kapasitesinin bu kadarı mutlaka biner

-- Gün döngüsü: bir tam gün (gerçek saniye)
Config.DAY_SECONDS = 600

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

function Config.gamePass(key: string): GamePass?
	for _, pass in Config.GAME_PASSES do
		if pass.key == key then
			return pass
		end
	end
	return nil
end

return Config
