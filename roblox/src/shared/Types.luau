--!strict
-- Sunucu ile istemci arasında gidip gelen veri türleri. İki taraf da bu dosyadan okur.

-- ---------------------------------------------------------------- kayıt (DataStore; yalnız sunucu)

-- İlk dakika rehberi (Util/TutorialFlow): "active" sürüyor, "done" bitti, "skipped" atlandı
export type TutorialStatus = "active" | "done" | "skipped"

export type SavedBus = {
	id: string, -- oyuncu içinde benzersiz ("b12")
	model: string, -- Config.BUSES[].id
	line: string?, -- atandığı hat (yoksa garajda)
}

export type SavedLine = {
	id: string, -- oyuncu içinde benzersiz ("h3")
	a: string, -- durak kimliği (City.STOPS[].id)
	b: string,
	level: number?, -- hat seviyesi (Util/LineLevel: 1 Hızlı, 2 Ekspres, 3 VIP Hat); nil/0 = Normal. v6'ya ek alan
}

-- Hedefin durumu (Util/Goals): kayıtta yalnız "done" (tamamlandı, ödül bekliyor) ve "claimed" (ödül alındı) yazılır
export type GoalStatus = "active" | "done" | "claimed"

-- Günlük ödül serisi (Util/DailyReward). Ömür boyu: rebirth'te korunur (seri bozulmasın, aynı gün iki kez alınmasın).
export type DailyState = {
	lastDay: number, -- son alınan günün UTC gün numarası (os.time() // 86400); 0 = hiç alınmadı
	streak: number, -- son alınan ödülün serideki günü (1..7); 0 = hiç
	claims: number, -- alınan günlük ödül sayısı
}

-- Sefer gelirinin gün sayacı (Util/DailyReward): günlük ödülün gelir payı buradan. Tur başına: rebirth'te sıfırlanabilir.
export type IncomeLog = {
	day: number, -- "today" sayacının UTC gün numarası
	today: number, -- o gün seferlerden kazanılan
	previous: number, -- ondan önceki oynanan günün kazancı
}

-- Ömür boyu sayaçlar: rebirth'te korunur (hedefler bunlara bakar). Toplam kazanç Profile.totalEarned'dadır.
export type LifetimeStats = {
	passengers: number, -- taşınan (inen) yolcu
}

-- Oyuncu ayarları (Util/Settings ile aynı biçim). Ömür boyu: rebirth'te korunur.
export type Settings = {
	music: boolean, -- arka plan müziği açık mı
	sfx: boolean, -- ses efektleri açık mı
	rush: boolean, -- "Yoğun saat" bildirimi açık mı (v6'ya ek; Systems/RushHour)
	auto: boolean, -- otomatik dağıtım açık mı (v6'ya ek; hatlar panelindeki "Otomatik", Systems/Dispatch)
}

-- "Sen yokken kazanç" durumu (Util/Offline ile aynı biçim). Ömür boyu: rebirth'te korunur.
export type OfflineState = {
	rate: number, -- son oynanan yerdeki dakikalık sefer geliri ($/dk; 2x bileti ve arkadaş bonusu hariç)
	seen: number, -- en son oyunda görüldüğü an (os.time); 0 = hiç
	pending: number, -- kasaya henüz girmemiş kazanç ($)
	claims: number, -- alınan "sen yokken" kazancı sayısı
}

-- Şehir seçimi (Util/Rebirth.Pick ile aynı): "none" şehrinde oynuyor
-- Günlük görevler (Util/Quests): görev başına hedef, ilerleme, ödül ve durum; gün başında kurulur
export type QuestStatus = "active" | "done" | "claimed"

export type SavedQuest = {
	id: string, -- Util/Quests.KINDS: "pax" | "earn" | "trips" | "line3" | "stopUp" | "lineOpen" | "lineUp"
	target: number,
	progress: number,
	reward: number, -- $
	status: QuestStatus,
}

export type QuestState = {
	day: number, -- görevlerin UTC gün numarası; 0 = hiç
	list: { SavedQuest }, -- en çok 3
	bonus: number, -- üçü de bitince ek ödül ($)
	bonusStatus: QuestStatus,
	owed: number, -- önceki günlerden kalan, alınmamış görev ödülleri ($; "Al" ile alınır)
}

-- Haftalık sıralama (Util/Weekly): bu haftanın sefer geliri ve geçen haftanın ilk 10 ödülü
export type WeeklyState = {
	week: number, -- sayacın haftası (UTC Pazartesi'nin gün numarası); 0 = hiç
	earned: number, -- o haftanın sefer geliri ($)
	check: number, -- ilk 10 ödülüne bakılacak geçmiş hafta; 0 = yok
	prior: number, -- check'ten önceki, henüz bakılmamış hafta (önce bu çözülür); 0 = yok
	rewarded: number, -- ödülüne bakılmış son hafta (aynı hafta iki kez ödüllenmez)
}

export type CityPick = "none" | "start" | "region" | "travel"

-- "Terminalim" (Util/Terminal, Shared/TerminalCatalog): oyuncunun terminalinin görünümü
export type TerminalState = {
	color: number, -- 0 = otomatik (garajın sırasına göre renk), 1..#TerminalCatalog.COLORS
	style: number, -- cephe stili 1..#TerminalCatalog.STYLES
	decor: { string }, -- alınmış süs anahtarları (tekrarsız, katalog sırasıyla, en çok #TerminalCatalog.DECOR)
}

export type Profile = {
	version: number,
	money: number,
	totalEarned: number,
	garageLevel: number,
	nextId: number, -- araç ve hat kimlikleri için sayaç
	buses: { SavedBus },
	lines: { SavedLine },
	tutorial: TutorialStatus, -- ömür boyu (ileride rebirth'te de korunur); v2'de eklendi
	-- v3: günlük ödül ve hedefler
	daily: DailyState, -- ömür boyu
	income: IncomeLog, -- tur başına
	stats: LifetimeStats, -- ömür boyu
	goals: { [string]: GoalStatus }, -- ömür boyu: hedef kimliği → "done" | "claimed" (sürenler yazılmaz)
	settings: Settings, -- v4: ses ayarları; ömür boyu
	-- v5: durak yükseltmeleri (Util/StopUpgrade): durak kimliği → seviye (1..3). Tur başına (rebirth'te sıfırlanır).
	stopLevels: { [string]: number },
	-- v6: çok şehir ve rebirth (Cities, Util/Rebirth)
	cityId: string, -- oyuncunun şehri (Cities kimliği); sunucunun şehri başkaysa oyuncu oraya gönderilir
	rebirths: number, -- ömür boyu: yapılan rebirth (kalıcı gelir çarpanı 1 + 0,5 × rebirths)
	regions: { string }, -- ömür boyu: rebirth'lerle açılan bölgeler (Cities.REGIONS kimlikleri)
	runEarned: number, -- tur başına: bu turda seferlerden kazanılan (rebirth eşiği buna bakar)
	pick: CityPick, -- "start" yeni oyuncu başlangıç şehrini, "travel" rebirth sonrası sıradaki şehrini seçecek
	-- v6'ya EK alanlar (sürüm artmadı: canlı sürüm bilmediği alanları okumaz ve yüklemeyi reddetmez; geri dönülürse
	-- bu alanlar sonraki kayıtta düşer, oyuncu kilitlenmez; PlayerData başlığı)
	offline: OfflineState, -- sen yokken kazanç (Util/Offline); ömür boyu
	boostLeft: number, -- 2x gelir biletinin kalan süresi (sn; Util/Boost); ömür boyu
	receipts: { string }, -- işlenmiş satın alma numaraları (Util/Receipts; en çok RECEIPTS_KEPT); ömür boyu
	quests: QuestState, -- günlük görevler (Util/Quests); ömür boyu (rebirth'te korunur), gün başında yenilenir
	weekly: WeeklyState, -- haftalık sıralama sayacı (Util/Weekly); ömür boyu
	codes: { string }, -- kullanılmış kodlar (Util/Codes; en çok CODES_KEPT); ömür boyu
	notifyAsked: boolean, -- Roblox deneyim bildirimleri izni bir kez soruldu mu (Systems/Reminders); ömür boyu
	terminal: TerminalState, -- Terminalim: renk, stil ve alınmış süsler (Systems/Terminal); ömür boyu
}

-- ---------------------------------------------------------------- istemciye giden durum (State)

export type BusStatus = "garage" | "toLine" | "driving" | "loading" | "returning"

export type BusInfo = {
	id: string, -- oyuncu içindeki kimlik
	model: string,
	line: string?,
	status: BusStatus,
	passengers: number,
}

export type LineInfo = {
	id: string,
	a: string,
	b: string,
	length: number, -- stud (gidiş)
	buses: number, -- atanmış araç sayısı
	earned: number, -- bu oturumda kazandırdığı ($)
	othersA: number?, -- başka oyuncuların a durağından geçen hat sayısı ("Otobüsleri ayarla" ortak yolcuyu böler)
	othersB: number?, -- başka oyuncuların b durağından geçen hat sayısı
	level: number?, -- hat seviyesi (Util/LineLevel; 0 = Normal)
	upgradeCost: number?, -- bir sonraki seviyenin bedeli ($; en üstteyse nil)
}

-- Günlük ödül kartı (Util/DailyReward)
export type DailyInfo = {
	today: number, -- sunucunun UTC gün numarası (istemci kartı günde bir kez açar)
	day: number, -- serinin günü (1..7): bugün alınabilecek ya da bugün alınmış olan
	claimable: boolean,
	amounts: { number }, -- yedi günün ödülü ($, bugünkü gelir ölçüsüyle)
}

-- Hedef satırı (Util/Goals); hedefin tanımı (sayaç, hedef değer, ödül) Config.GOALS'ta
export type GoalInfo = {
	id: string,
	progress: number, -- sayacın değeri, hedefe kırpılmış
	status: GoalStatus,
}

-- Şehir yolculuğu (Systems/Travel): "idle" yolculuk yok, "going" ışınlanıyor, "failed" ışınlanamadı
export type TravelStatus = "idle" | "going" | "failed"

export type CityInfo = {
	server: string, -- bu sunucunun şehri (Cities kimliği)
	home: string, -- oyuncunun şehri (kayıtta)
	settled: boolean, -- oyuncu kendi şehrinde oynuyor (garajı, hatları burada)
	pick: CityPick, -- seçim kartı: "start" başlangıç şehri, "region" rebirth sonrası bölge, "travel" sıradaki durak
	choices: { string }, -- seçim kartı: şehirler ve dünya haritası (Cities kimlikleri) ya da bölgeler (pick "region")
	travel: TravelStatus,
	target: string, -- gidilen şehir ("" yolculuk yoksa)
	canStay: boolean, -- yolculuk olmadıysa "burada devam et" seçeneği (yeni tur: bu sunucunun şehrini benimser)
	seq: number, -- yolculuk durumunun sırası: her denemede artar (şehir kartı aynı içerikli yeni yanıtı da tanır)
}

export type RebirthInfo = {
	count: number, -- yapılan rebirth
	multiplier: number, -- kalıcı gelir çarpanı (1 + 0,5 × count)
	nextMultiplier: number, -- rebirth sonrası çarpan
	required: number, -- bu turun eşiği ($)
	earned: number, -- bu turda seferlerden kazanılan
	ready: boolean,
	nextRegion: string, -- rebirth'in kendiliğinden açacağı bölge (1. rebirth: Avrupa; sonra "")
	regions: { string }, -- açılmış bölgeler
	regionChoices: { string }, -- rebirth sonrası seçilebilecek kilitli bölgeler (boş ve nextRegion "": hepsi açık)
}

-- Roblox grubu bonusu (Systems/Group): id 0 = grup yok (Mağaza'daki kart gizli)
export type GroupInfo = {
	id: number, -- Config.GROUP_ID
	member: boolean, -- oyuncu grupta (sunucu sorar)
	bonus: number, -- üyelerin ek sefer geliri payı (0,05 = +%5)
}

-- "Sen yokken kazanç" kartı (Systems/Offline): pending > 0 iken kart açık
export type OfflineInfo = {
	pending: number, -- alınacak kazanç ($)
	away: number, -- kazancın sayıldığı ayrılık süresi (sn; en çok Config.OFFLINE.MAX_SECONDS)
}

export type QuestInfo = {
	id: string,
	progress: number,
	target: number,
	reward: number, -- $
	status: QuestStatus,
}

export type QuestsInfo = {
	day: number, -- UTC gün numarası
	list: { QuestInfo }, -- bugünün görevleri (en çok 3)
	bonus: number, -- üçü de bitince ek ödül ($)
	bonusStatus: QuestStatus,
	owed: number, -- dünden kalan, alınmamış görev ödülleri ($)
}

export type WeeklyRow = {
	name: string, -- Roblox görünen adı (istemci "<ad> Turizm" yazar); "" = bilinmiyor
	amount: number, -- bu haftanın sefer geliri ($)
	me: boolean, -- bu satır oyuncunun kendisi
}

export type WeeklyInfo = {
	week: number, -- UTC Pazartesi'nin gün numarası
	endsAt: number, -- haftanın bittiği an (os.time)
	top: { WeeklyRow }, -- ilk 10
	mine: number, -- oyuncunun bu haftaki sefer geliri
	rank: number, -- sırası; 0 = sırası yok (kazancı yok ya da ilk 100'ün dışında)
}

-- Terminalim paneli (Systems/Terminal): kayıttaki seçim ve garajın otomatik rengi
export type TerminalInfo = {
	color: number, -- 0 = otomatik
	style: number,
	decor: { string },
	auto: number, -- garajın otomatik rengi 0xRRGGBB (renk 0 iken terminal bu renkte; garaj yoksa 0)
}

export type PlayerState = {
	money: number,
	totalEarned: number,
	garageIndex: number, -- 1..#City.DEPOTS, 0 = henüz yok
	garageLevel: number,
	slots: number, -- park yeri (geçiş dahil)
	nextUpgradeCost: number?, -- nil: en üst seviye
	multiplier: number, -- sefer gelirinin toplam çarpanı (2x geçişi × rebirth × grup × arkadaş × 2x bileti)
	passes: { [string]: boolean }, -- Config.GAME_PASSES[].key → sahip mi
	buses: { BusInfo },
	lines: { LineInfo },
	tutorial: TutorialStatus, -- ilk dakika rehberinin durumu
	tutorialStep: number, -- rehber sürüyorsa sıradaki adım (1..4, gerçek durumdan), sürmüyorsa 0
	daily: DailyInfo, -- günlük ödül
	goals: { GoalInfo }, -- hedefler (Config.GOALS sırasıyla)
	settings: Settings, -- ses ayarları (istemci müziği ve efektleri buna göre açar/kapatır)
	city: CityInfo, -- şehir, seçim ve yolculuk
	rebirth: RebirthInfo, -- rebirth paneli
	stopLevels: { [string]: number }, -- kendi durak yükseltmelerin: durak kimliği → seviye (1..3)
	group: GroupInfo, -- grup bonusu (Mağaza'daki grup kartı)
	boostLeft: number, -- 2x gelir biletinin kalan süresi (sn; yalnız oyuncu kendi şehrinde oynarken azalır)
	friends: number, -- bu sunucuda sayılan Roblox arkadaşı (0..Config.FRIEND_MAX)
	friendBonus: number, -- arkadaş başına ek sefer geliri payı (0,1 = +%10)
	offline: OfflineInfo, -- sen yokken kazanç kartı
	quests: QuestsInfo, -- günlük görevler (Hedefler panelinin üstü)
	weekly: WeeklyInfo, -- haftalık sıralama ("Bu hafta" kartı)
	terminal: TerminalInfo, -- Terminalim (renk, stil, süsler)
}

-- ---------------------------------------------------------------- herkese giden araç hareketi (BusLeg)

-- Sunucu otobüsü soyut olarak yürütür; her yeni ayakta (yola çıkış, durakta bekleme) bütün istemcilere bir
-- BusLeg yollar. İstemci aracı bu veriden kendi çizer: konum = çizgi üzerinde (sunucuSaati - startTime) × speed.
export type BusLeg = {
	key: string, -- dünyada benzersiz araç anahtarı: "<UserId>:<busId>"
	owner: number, -- UserId
	model: string,
	kind: "drive" | "dwell", -- yolda mı, durakta mı
	points: { number }, -- düz XZ dizisi {x1, z1, x2, z2, ...} (şerit kaydırılmış, köşeler yuvarlanmış)
	startTime: number, -- workspace:GetServerTimeNow() cinsinden
	speed: number, -- stud/sn (dwell'de 0)
	duration: number, -- ayağın süresi (sn)
	passengers: number,
	capacity: number,
	line: string?, -- aracın çalıştığı hat (renk için); garajda/boşta nil
}

export type Earned = {
	key: string, -- BusLeg.key
	amount: number,
	x: number,
	z: number,
}

-- Hat önizlemesi: istemci iki durak seçince sunucudan ister (PreviewLine → LinePreview)
export type LinePreview = {
	a: string,
	b: string,
	ok: boolean, -- false: yol yok ya da durak geçersiz
	length: number, -- stud
	fee: number, -- ruhsat ($)
	fare: number, -- yolcu başına bilet ($)
	points: { number }, -- güzergâh, düz XZ dizisi (yol ortası)
}

-- Durak bilgi kartı: istemci bir durağa dokununca sorar (InspectStop → StopInfo), yalnız soran oyuncuya gider
export type StopInfo = {
	stop: string, -- durak kimliği
	waiting: number, -- durakta herkese ortak bekleyen
	extra: number, -- yükseltmeden biriken, yalnız bu oyuncunun araçlarını bekleyen
	level: number, -- bu oyuncunun durak yükseltmesi (0..3)
	nextCost: number?, -- sıradaki seviyenin bedeli ($); nil: en üst seviye
	perMinute: number, -- bu oyuncu için dakikada gelen yolcu (ortak + ek)
	bonusPerMinute: number, -- bunun yükseltmeden gelen kısmı
	nextBonusPerMinute: number, -- sıradaki seviyeyle dakikada eklenecek yolcu (en üstte 0)
	busy: number, -- yoğunluk noktası (1..5)
	served: boolean, -- oyuncunun bir hattı bu duraktan geçiyor mu (yükseltme ancak öyleyse alınır)
}

export type NotifyKind = "info" | "success" | "error"

return table.freeze({}) -- yalnız türler; Roblox modülü bir değer döndürmeli
