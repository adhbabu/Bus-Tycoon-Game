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

-- Şehirlerarası otobüsler: yalnız dünya haritasında (Cities.WORLD) satılır ve çalışır; şehirlerde Config.BUSES. Hızlıdır:
-- olağan hat (450–2 200 stud: Paris–Brüksel 590, Paris–Londra 890, Paris–Berlin 2 190) bir seferde ~15–75 sn.
Config.COACHES = table.freeze({
	{
		id = "coach_regional",
		name = "Bölgesel Otobüs",
		nameEn = "Regional Coach",
		description = "Yakın şehirler arasında ekonomik sefer.",
		descriptionEn = "Thrifty trips between nearby cities.",
		price = 3500,
		capacity = 18,
		speed = 30,
		length = 16,
		color = "#2F7FC1",
	},
	{
		id = "coach_intercity",
		name = "Şehirlerarası Otobüs",
		nameEn = "Intercity Coach",
		description = "Uzun yolun konforlu emekçisi.",
		descriptionEn = "The comfortable workhorse of long roads.",
		price = 30000,
		capacity = 46,
		speed = 36,
		length = 22,
		color = "#D0533F",
	},
	{
		id = "coach_double",
		name = "İki Katlı Otobüs",
		nameEn = "Double-Deck Coach",
		description = "İki katta en çok yolcu, en yüksek hız.",
		descriptionEn = "Two decks, the most seats and the top speed.",
		price = 140000,
		capacity = 78,
		speed = 42,
		length = 24,
		color = "#3E9C6E",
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

-- Dünya haritası (şehirlerarası): şehirler durak, hatlar otoyollarda. Rebirth çarpanının ÜSTÜNE bir basamak: aynı oyun
-- süresinde kazanç şehirdekinin ~1,5–3 katı (tests/run.luau ekonomi modeli: 10. dk ~1,3–1,6×, 20. dk ~1,8×,
-- 30–60. dk ~2–2,6×; ikinci rebirth eşiği ×1,5 çarpanla ~60–66 dk). Bilet mesafeyle, durağa gelen yolcu şehrin nüfus
-- ağırlığıyla (0,1…1) artar. Config.forMap("world") bu değerleri şehir kurallarının yerine koyar.
Config.WORLD = table.freeze({
	FARE_BASE = 6,
	FARE_PER_STUD = 0.032, -- Paris–Berlin (2 190 stud) bileti ~$76, Paris–Londra ~$34
	LINE_BASE_FEE = 500,
	LINE_FEE_PER_STUD = 0.4,
	PASSENGER_RATE = 2, -- saniyede gelen yolcu × şehrin ağırlığı
	PASSENGER_CAP = 80,
	DWELL_SECONDS = 4,
	STOP_UPGRADE_COST = 3, -- durak yükseltmesi bedelinin şehirdekine katı (yolcu akışı da daha büyük)
})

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

-- Oyuncu getiren oyuncu (Util/Growth, Systems/Referrals, Systems/Group, Systems/Badges)
-- "Arkadaşını davet et": sol üstteki küçük hap Roblox'un kendi davet penceresini açar. Davetle gelen YENİ oyuncu
-- (ilk kez kayıt açan; ışınlanmayla gelen sayılmaz) INVITE_WELCOME alır; davet eden INVITE_REWARD × (1 + günlük
-- ödülle aynı gelir payı: son oynanan günün sefer geliri / DAILY_INCOME_STEP, en çok DAILY_MAX_BONUS) alır: yeni
-- oyuncuya bir dolmuş ($2.500), büyük filoya en çok $25.000 (7. gün günlük ödülünden, $60.000, küçük). Bir davet
-- eden günde en çok INVITE_DAILY_CAP arkadaş için ödül alır; çevrimdışıysa ödül sırada bekler (en çok
-- INVITE_QUEUE_MAX), girişte ya da INVITE_POLL_SECONDS'ta bir alınır. Her yeni oyuncu ömründe tek bir davet edene
-- sayılır. INVITE_ENABLED false: düğme kurulmaz, ödül verilmez.
Config.INVITE_ENABLED = true
Config.INVITE_WELCOME = 1000
Config.INVITE_REWARD = 2500
Config.INVITE_DAILY_CAP = 5
Config.INVITE_QUEUE_MAX = 30
Config.INVITE_POLL_SECONDS = 120

-- Roblox grubu: üyelere kalıcı +GROUP_BONUS sefer geliri (2x geçişi ve rebirth çarpanıyla çarpılır). 0 = grup yok:
-- Mağaza'daki grup kartı ve bonus tamamen kapalı. Grup kurulunca numarası buraya yazılır.
Config.GROUP_ID = 0
Config.GROUP_BONUS = 0.05
Config.GROUP_RECHECK_SECONDS = 10 -- "Katıl"dan sonra üyelik yeniden sorulurken oyuncu başına en kısa ara

-- Rozetler (Roblox Badges): oyunun Roblox'taki rozet numaraları; 0 = o rozet kapalı (hiç verilmez). Simgeler ve
-- TR/EN ad ve açıklamalar store/badges/ altında (tools/make_badges.py).
Config.BADGES = table.freeze({
	welcome = 151591723141631, -- oyuna ilk giriş
	firstLine = 4316156924907656, -- ilk hat
	millionaire = 499896573996005, -- toplam kazanç $1.000.000
	firstRebirth = 3007757497257409, -- ilk rebirth
	worldTraveler = 1273302990661191, -- Dünya Haritası'nda ilk kez oynamak
} :: { [string]: number })
Config.MILLIONAIRE = 1000000 -- "Milyoner" rozetinin toplam kazanç eşiği ($)

-- "Arkadaşla oyna" (Util/Growth, Systems/Friends): aynı sunucudaki her Roblox arkadaşı sefer gelirine +FRIEND_BONUS
-- katar, en çok FRIEND_MAX arkadaş sayılır (+%20). Öteki çarpanlarla (2x geçişi, rebirth, grup, 2x bilet) çarpılır.
Config.FRIEND_BONUS = 0.1
Config.FRIEND_MAX = 2

-- "Sen yokken kazanç" (Util/Offline, Systems/Offline): oyuncu yokken otobüsleri, oyundayken ölçülen sefer gelirinin
-- SHARE kadarını kazanır. Ölçü: dakikalık sefer geliri (2x bileti ve arkadaş bonusu hariç: oyuncu yokken ikisi de
-- yok) üstel ortalamayla (her dakika SMOOTHING ağırlık; ~6 dakikalık hafıza) ve sahip olunan otobüslerin kuramsal
-- en çok kazancıyla sınırlı (kısa sıçrama ortalamayı şişirmez). Yerleşince ilk WARMUP_SECONDS ölçülmez (otobüsler
-- garajdan çıkıyor). MIN_SECONDS'tan kısa ayrılık bir şey getirmez; en çok MAX_SECONDS sayılır. Para kasaya "Al" ile
-- ya da AUTO_CLAIM_SECONDS sonra (ya da çıkışta) kendiliğinden girer, hiç kaybolmaz. Bu tur kazancına (rebirth eşiği)
-- ve toplam kazanca yazılmaz.
Config.OFFLINE = table.freeze({
	SHARE = 1 / 3,
	MIN_SECONDS = 5 * 60,
	MAX_SECONDS = 8 * 3600,
	SAMPLE_SECONDS = 60,
	SMOOTHING = 0.15,
	WARMUP_SECONDS = 120,
	AUTO_CLAIM_SECONDS = 90,
})

-- "Süreli 2x Gelir Bileti" (Util/Boost, Systems/Boost, Systems/Products): üç geliştirici ürünü (15 / 49 / 149 Robux;
-- fiyat Creator Hub'da, oyun GetProductInfo'dan okur). Numara 0 = o bilet kapalı (Mağaza'da "Yakında", satın alınamaz).
-- Süre yalnız oyuncu kendi şehrinde oynarken azalır, eklenerek birikir (BOOST_CAP_MINUTES'e dek satın alınabilir),
-- girişte ve yolculukta korunur. Sefer gelirini BOOST_MULTIPLIER katına çıkarır (öteki çarpanlarla çarpılır).
Config.DEV_PRODUCTS = table.freeze({
	boost15 = 3745619402, -- 2x Gelir - 15 dk
	boost60 = 3745619409, -- 2x Gelir - 1 saat
	boost240 = 3745619412, -- 2x Gelir - 4 saat
} :: { [string]: number })
Config.BOOSTS = table.freeze({
	{ key = "boost15", minutes = 15 },
	{ key = "boost60", minutes = 60 },
	{ key = "boost240", minutes = 240 },
} :: { { key: string, minutes: number } })
Config.BOOST_MULTIPLIER = 2
Config.BOOST_CAP_MINUTES = 24 * 60
Config.RECEIPTS_KEPT = 50 -- kayıtta tutulan son satın alma numarası (ProcessReceipt bir alımı iki kez vermesin)

-- Hat seviyesi (Util/LineLevel): her hat Normal → Hızlı → Ekspres → VIP Hat. Bonus o hattın biletine eklenir
-- (+%25 / +%60 / +%100, toplam). Seviyeye çıkma bedeli = cost × hattın bileti (uzun hat pahalı), LINE_LEVEL_ROUND'a
-- yukarı yuvarlı: 500 stud'luk hatta (bilet $19) $11.400 / $28.500 / $66.500. İlk rebirth süresi seviyelerle de
-- 45–75 dakika kalır (tests/run.luau ekonomi modeli). Seviye hatla birlikte kaydedilir; hat kapanınca ve rebirth'te
-- (hatlar sıfırlanır) gider.
Config.LINE_LEVELS = table.freeze({
	{ name = "Hızlı", nameEn = "Fast", bonus = 0.25, cost = 600 },
	{ name = "Ekspres", nameEn = "Express", bonus = 0.6, cost = 1500 },
	{ name = "VIP Hat", nameEn = "VIP Line", bonus = 1.0, cost = 3500 },
} :: { { name: string, nameEn: string, bonus: number, cost: number } })
Config.LINE_LEVEL_ROUND = 50

-- "Günlük görevler" (Util/Quests, Systems/Quests): her UTC gününde kullanıcı numarası ve günden belirlenen üç görev:
-- ikisi oynadıkça dolar (yolcu taşı, seferlerden kazan, sefer tamamla), biri bir iştir (bir hatta 3 otobüs, durak
-- yükselt, hat aç, hat seviyesi; araç alıp satmak hiçbir görevi ilerletmez). Hedefler gün başında kurulur: yolcu
-- otobüs başına PAX_PER_BUS, sefer otobüs başına TRIPS_PER_BUS, kazanç ölçülen dakikalık gelirin (Config.OFFLINE
-- ölçüsü) EARN_MINUTES katı; hepsi sınırlı ve okunaklı yuvarlı. Ödül görev başına REWARD, üçü de bitince ek BONUS; ikisi
-- de günlük ödülle aynı gelir payıyla büyür (× en çok 1 + MAX_BONUS: $10.000 ve $15.000). Ödüller seferden kazanılmış
-- sayılmaz (rebirth eşiği, toplam kazanç, haftalık sıralama). Alınmamış ödül gün dönünce kendiliğinden kasaya geçer.
-- Hat seviyesi görevi en az LEVEL_MIN_BUSES otobüslü oyuncuya çıkar (ilk dakikalarda bedeli ağır).
Config.QUESTS = table.freeze({
	REWARD = 1000,
	BONUS = 1500,
	MAX_BONUS = 9,
	PAX_PER_BUS = 100,
	PAX_MIN = 50,
	PAX_MAX = 5000,
	TRIPS_PER_BUS = 15,
	TRIPS_MIN = 10,
	TRIPS_MAX = 600,
	EARN_MINUTES = 15,
	EARN_MIN = 2000,
	EARN_MAX = 1e9,
	LINE_BUSES = 3,
	LEVEL_MIN_BUSES = 3,
})

-- "Haftalık sıralama" (Util/Weekly, Systems/Weekly): ISO haftası (UTC Pazartesi) başına bir OrderedDataStore
-- (STORE_PREFIX + Pazartesi'nin tarihi, ör. "OtobusImparatoru_week_20261214"), anahtar oyuncu numarası, değer o haftanın
-- sefer geliri. Her oyuncunun değeri en çok WRITE_SECONDS'ta bir ve çıkışta yazılır (yazma bütçesine bakılır); her
-- sunucu ilk RANKED'i READ_SECONDS'ta bir okur, ilk TOP'u gösterir. Hafta bitince ilk 10'a girenler sonraki girişte
-- (son yazılar için GRACE_SECONDS bekleyerek) bir kez REWARDS[sıra] × (1 + günlük ödülle aynı gelir payı) alır.
Config.WEEKLY = table.freeze({
	STORE_PREFIX = "OtobusImparatoru_week_",
	TOP = 10,
	RANKED = 100,
	WRITE_SECONDS = 300,
	READ_SECONDS = 180,
	GRACE_SECONDS = 600,
	REWARDS = table.freeze({ 25000, 15000, 10000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }),
	MAX_BONUS = 9,
})

-- Kod kutusu (Util/Codes, Systems/Codes): ses menüsündeki "Kod gir". Anahtar kodun kendisi (büyük harf; oyuncu küçük
-- harfle de yazabilir), değer: money ($, seferden kazanılmış sayılmaz), boostMinutes (ücretsiz 2x gelir bileti, en çok
-- BOOST_CAP_MINUTES'e dek), expires (os.time; nil = süresiz). Her kod hesap başına bir kez. NOT: Config istemciye de
-- kopyalanır; burada yazan kod meraklı bir oyuncuya görünebilir (yalnız herkese duyurulacak kodlar yazılmalı).
Config.CODES = table.freeze({
	OTOBUS = { money = 1500 },
	IMPARATOR = { boostMinutes = 5 },
} :: { [string]: { money: number?, boostMinutes: number?, expires: number? } })
Config.CODES_KEPT = 100 -- kayıtta tutulan kullanılmış kod (doluysa en eskisi düşer)

-- "Yoğun saat" (Util/Rush, Systems/RushHour): sunucu çapında kısa olay. Ortalama INTERVAL saniyede bir (± JITTER),
-- üstünden en az bir hat geçen bir durakta (kalabalık ve çok hatlı duraklar daha olası) DURATION saniye boyunca yolcu
-- gelişi FACTOR katı. Durağın bekleyen sınırı (PASSENGER_CAP) yine geçerli. Uygun durak yoksa RETRY saniye sonra yeniden
-- bakılır. Oyuncu ekranında kısa bir bildirim ("Göster" kamerayı durağa götürür) ve durakta ince, nabız gibi atan bir
-- halka; bildirim ses menüsündeki "Yoğun saat" anahtarıyla susturulur.
Config.RUSH = table.freeze({
	INTERVAL = 12 * 60,
	JITTER = 2 * 60,
	DURATION = 3 * 60,
	FACTOR = 2,
	RETRY = 60,
})

-- "Otomatik" dağıtım (FleetPlanner.dispatch, Systems/Dispatch): hatlar panelindeki anahtar (varsayılan kapalı, ayarlarda
-- kayıtlı). Açıkken INTERVAL saniyede bir (açılınca ilk kez FIRST_DELAY sonra) garajdaki boş otobüsler ve talebin
-- EXCESS katından fazlasını taşıyan hatlardaki otobüsler en çok eksiği olan hatlara geçer; bir turda en çok MAX_MOVES
-- otobüs. Hiç para harcamaz, otobüs almaz ya da satmaz; oyuncunun son HOLD_SECONDS içinde elle taşıdığı (aldığı, hatta
-- verdiği, "Otobüsleri ayarla"yla değiştirdiği) otobüse dokunmaz.
Config.AUTO_DISPATCH = table.freeze({
	INTERVAL = 180,
	FIRST_DELAY = 15,
	HOLD_SECONDS = 60,
	EXCESS = 1.25,
	MAX_MOVES = 3,
})

-- Roblox deneyim bildirimleri (Util/Reminder, Systems/Reminders). templateId "" iken HER ŞEY KAPALI: izin sorulmaz,
-- MemoryStore'a yazılmaz, istek gitmez. Açmak için sahibin Creator Hub'da bir bildirim metni (templateId) ve Open Cloud
-- anahtarını gizli değer (secretName) olarak tanımlaması gerekir (README ▸ "Deneyim bildirimleri"). Açıkken: oyuncunun
-- ilk "sen yokken" alımından sonra bir kez izin sorulur; çıkışta "sen yokken" kazancının dolacağı an (OFFLINE.MAX_SECONDS
-- sonra) MemoryStore sıralı haritasına (mapName) yazılır; her sunucu pollSeconds'ta bir vadesi gelenleri alır ve Open
-- Cloud ile gönderir. Oyuncu başına UTC gününde en çok bir bildirim; geri dönen oyuncunun kaydı silinir.
Config.NOTIFY = table.freeze({
	templateId = "",
	secretName = "notify_api_key",
	mapName = "OtobusImparatoru_notify",
	pollSeconds = 60,
	batch = 20, -- bir bakışta en çok bu kadar vadesi gelen
	retries = 3, -- geçici hatada (429, 5xx) en çok deneme
	retrySeconds = 600, -- geçici hatadan sonra yeniden deneme arası
	claimSeconds = 120, -- bir sunucunun aldığı kaydı ötekilerin beklediği süre
	category = "offline_full", -- Open Cloud analytics_data.category
})

function Config.busModel(id: string): BusModel?
	for _, model in Config.BUSES do
		if model.id == id then
			return model
		end
	end
	for _, model in Config.COACHES do
		if model.id == id then
			return model
		end
	end
	return nil
end

--- Haritanın araçları: dünya haritasında şehirlerarası otobüsler, şehirde şehir otobüsleri.
function Config.models(kind: string): { BusModel }
	return if kind == "world" then Config.COACHES else Config.BUSES
end

--- Bu araç bu haritada satılır ve çalışır mı?
function Config.fitsMap(model: BusModel, kind: string): boolean
	return table.find(Config.models(kind), model) ~= nil
end

--- Haritada geçişsiz alınabilen en ucuz aracın fiyatı (şehirde dolmuş $2.500, dünyada bölgesel otobüs $3.500). Aracı
--- olmayan oyuncu hat ruhsatından sonra en az bu kadar parayla kalmalı (Lines, LinePicker; Economy.strandsFleet).
function Config.starterPrice(kind: string): number
	local cheapest = math.huge
	for _, model in Config.models(kind) do
		if model.pass == nil and model.price < cheapest then
			cheapest = model.price
		end
	end
	return if cheapest == math.huge then 0 else cheapest
end

--- Haritanın oyun kuralları: şehirde Config'in kendisi; dünya haritasında araç listesi (BUSES = COACHES), bilet, ruhsat,
--- yolcu gelişi, durakta bekleme ve durak yükseltmesi bedelleri Config.WORLD'den. Sistemler ekonomiyi bununla okur
--- (Shared/Rules: etkin haritanın kuralları).
function Config.forMap(kind: string): any
	if kind ~= "world" then
		return Config
	end
	local rules: any = table.clone(Config)
	local world = Config.WORLD
	rules.BUSES = Config.COACHES
	rules.FARE_BASE = world.FARE_BASE
	rules.FARE_PER_STUD = world.FARE_PER_STUD
	rules.LINE_BASE_FEE = world.LINE_BASE_FEE
	rules.LINE_FEE_PER_STUD = world.LINE_FEE_PER_STUD
	rules.PASSENGER_RATE = world.PASSENGER_RATE
	rules.PASSENGER_CAP = world.PASSENGER_CAP
	rules.DWELL_SECONDS = world.DWELL_SECONDS
	local upgrades: { StopLevel } = {}
	for _, level in Config.STOP_UPGRADES do
		table.insert(upgrades, {
			name = level.name,
			nameEn = level.nameEn,
			bonus = level.bonus,
			cost = level.cost * world.STOP_UPGRADE_COST,
		})
	end
	rules.STOP_UPGRADES = table.freeze(upgrades)
	return table.freeze(rules)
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
