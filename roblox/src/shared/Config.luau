--!strict
-- Oyun dengesi: fiyatlar, araçlar, garaj seviyeleri, oyun geçişleri. NOT: istemciye de kopyalanır (herkes
-- okuyabilir); sunucu istemciden gelen hiçbir değere güvenmez, fiyat ve kapasiteyi buradan kendisi okur.
-- Saf veri: Roblox API'si yok (CI testleri de okur).

export type BusModel = {
	id: string,
	name: string,
	description: string,
	price: number, -- TL
	capacity: number, -- yolcu
	speed: number, -- stud/sn
	length: number, -- görsel boy (stud)
	color: string, -- gövde rengi (#RRGGBB)
	pass: string?, -- yalnız bu oyun geçişiyle satın alınır
}

export type GamePass = {
	key: string,
	id: number, -- Roblox Creator Hub'daki oyun geçişi numarası; 0 = henüz oluşturulmadı ("Yakında")
	name: string,
	description: string,
	icon: string, -- arayüzdeki simge (emoji)
}

local Config = {}

Config.CURRENCY = "TL"
Config.START_MONEY = 5000
Config.AUTOSAVE_SECONDS = 60
Config.SELL_REFUND = 0.5 -- satılan aracın fiyatının geri dönen payı

-- Araçlar: fiyat sırasıyla (galeri bu sırayla gösterir)
Config.BUSES = table.freeze({
	{
		id = "dolmus",
		name = "Dolmuş",
		description = "Sarı dolmuş: ucuz, çevik, az yolcu.",
		price = 2500,
		capacity = 12,
		speed = 42,
		length = 12,
		color = "#F2C230",
	},
	{
		id = "midibus",
		name = "Midibüs",
		description = "Mahalle aralarının gözdesi.",
		price = 9000,
		capacity = 25,
		speed = 40,
		length = 15,
		color = "#4FA3D9",
	},
	{
		id = "sehir",
		name = "Şehir Otobüsü",
		description = "Kalabalık hatların emekçisi.",
		price = 30000,
		capacity = 50,
		speed = 38,
		length = 20,
		color = "#E0533D",
	},
	{
		id = "koruklu",
		name = "Körüklü Otobüs",
		description = "İki gövde, dev kapasite.",
		price = 90000,
		capacity = 90,
		speed = 36,
		length = 30,
		color = "#3FA66B",
	},
	{
		id = "elektrik",
		name = "Elektrikli Otobüs",
		description = "Sessiz, hızlı ve temiz.",
		price = 220000,
		capacity = 70,
		speed = 48,
		length = 20,
		color = "#7FD3C8",
	},
	{
		id = "vip_altin",
		name = "Altın İki Katlı",
		description = "VIP geçişine özel: en çok yolcu, göz alıcı altın gövde.",
		price = 50000,
		capacity = 110,
		speed = 44,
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
Config.LINE_FEE_PER_STUD = 1
Config.DWELL_SECONDS = 3 -- durakta bekleme (yolcu iniş-biniş)

-- Bilet: yolcu başına sabit + mesafe başına
Config.FARE_BASE = 4
Config.FARE_PER_STUD = 0.015

-- Duraktaki yolcular (tüm oyuncular aynı duraktan alır)
Config.PASSENGER_RATE = 1.5 -- saniyede gelen yolcu
Config.PASSENGER_CAP = 60 -- durakta en çok bekleyen
Config.WALK_UP_SHARE = 0.25 -- kalabalık olmasa da araç kapasitesinin bu kadarı mutlaka biner

-- Gün döngüsü: bir tam gün (gerçek saniye)
Config.DAY_SECONDS = 600

-- Oyun geçişleri (Robux). id'ler Creator Hub'da oluşturulunca buraya yazılır (roblox/README.md).
Config.GAME_PASSES = table.freeze({
	{
		key = "doubleIncome",
		id = 0,
		name = "2x Gelir",
		description = "Bütün hatlardan iki kat kazanç.",
		icon = "💰",
	},
	{
		key = "vipBus",
		id = 0,
		name = "Altın VIP Otobüs",
		description = "Galeride Altın İki Katlı otobüsün kilidi açılır.",
		icon = "🚌",
	},
	{
		key = "bigGarage",
		id = 0,
		name = "Büyük Garaj",
		description = "Garajına 5 park yeri daha.",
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

function Config.gamePass(key: string): GamePass?
	for _, pass in Config.GAME_PASSES do
		if pass.key == key then
			return pass
		end
	end
	return nil
end

return Config
