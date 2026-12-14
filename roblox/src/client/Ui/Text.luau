--!strict
-- Arayüz metinleri, iki dilde: oyuncunun Roblox dili Türkçeyse Türkçe, değilse İngilizce (Player.LocaleId).
-- Sunucunun bildirim metinleri shared/Strings.luau içinde (aynı kural). {ad} yer tutucuları Text.fill ile doldurulur.
-- İki tablo aynı biçimde olmalı: EN, TR'nin türüyle denetlenir (eksik anahtar tür hatası verir).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Strings = require(Shared:WaitForChild("Strings"))

--- "{ad}" yer tutucularını doldurur.
local function fill(template: string, values: { [string]: string | number }): string
	return (
		string.gsub(template, "{(%w+)}", function(key: string): string
			local value = values[key]
			return if value ~= nil then tostring(value) else "{" .. key .. "}"
		end)
	)
end

-- Tek ondalıklı sayı: 12.44 → "12,4" (Türkçe) / "12.4" (İngilizce)
local function oneDecimal(value: number, comma: boolean): string
	local text = string.format("%.1f", value)
	if comma then
		local swapped = string.gsub(text, "%.", ",")
		return swapped
	end
	return text
end

local ICONS = table.freeze({
	money = "💰",
	gallery = "🚌",
	lines = "🗺️",
	fleet = "🚍",
	garage = "🅿️",
	passes = "🛒",
	goals = "🏆",
	rebirth = "🔁",
	qa = "🧪",
	info = "ℹ️",
	success = "✅",
	error = "⚠️",
	people = "👥",
	home = "🏠",
	zoomIn = "+",
	zoomOut = "−",
	show = "📍",
	parking = "P", -- garaj simgesindeki park levhası harfi
})

local TR = {
	lang = "tr" :: Strings.Lang,
	fill = fill,
	decimal = function(value: number): string
		return oneDecimal(value, true)
	end,
	Icons = ICONS,

	GameName = "Otobüs İmparatoru",
	Loading = "Yükleniyor…",
	Close = "✕",
	Confirm = "Emin misin?",
	Company = "{name} Turizm",
	CompanyGarage = "{name} Turizm · Garaj {garage}",
	DoubleIncome = "2x gelir",
	GroupBonus = "grup +%{p}", -- şirket hapında: grup üyesinin bonusu
	FriendBonus = "arkadaş +%{p}", -- şirket hapında: sunucudaki arkadaş bonusu
	BoostPill = "2x {time}", -- para hapında: süreli 2x gelir biletinin kalanı
	PerMinute = "+{amount}/dk", -- son bir dakikanın geliri
	Unknown = "Bilinmiyor",
	GoToGarage = "Garaja git",

	Bar = table.freeze({
		gallery = "Galeri",
		lines = "Hatlar",
		fleet = "Filo",
		garage = "Garaj",
		goals = "Hedefler",
		passes = "Mağaza",
		rebirth = "Rebirth",
		qa = "Yönetici",
	}),

	Hints = table.freeze({
		buyFirst = "İpucu: Galeri'den ilk dolmuşunu al!",
		buyFirstWorld = "İpucu: Galeri'den ilk otobüsünü al!",
		openLine = "İpucu: Hatlar ▸ Yeni hat: haritada iki durağa dokun.",
		assignBus = "İpucu: Hatlar ▸ Araç ekle ile otobüsünü hatta çıkar.",
	}),

	-- İlk dakika rehberi (Ui/TutorialCard): adım kartı ve bitiş bildirimi. steps sırası TutorialFlow adımlarıyla aynı.
	Tutorial = table.freeze({
		step = "Adım {n}/{total}",
		skip = "Atla",
		steps = table.freeze({
			"Galeri'den ilk otobüsünü al.",
			"Hatlar ▸ Yeni hat: haritada iki durağa dokun.",
			"Hatlar ▸ Araç ekle: otobüsünü hatta çıkar.",
			"Otobüsün durağa varınca ilk bilet parası kasana girer.",
		}),
		done = "Tebrikler, ilk seferin tamam! Başlangıç ödülü: +{amount}",
	}),

	-- Günlük ödül (Ui/Rewards kartı ve Hedefler panelinin üstü): yedi günlük seri
	Daily = table.freeze({
		title = "Günlük ödül",
		subtitle = "Her gün uğra, serin büyüsün: 7. gün en büyük ödül!",
		streak = "Seri: {day}/7",
		day = "{n}. gün",
		claim = "Ödülü al · +{amount}",
		claimed = "Alındı ✓ · Yarın {n}. gün",
	}),

	-- Hedefler paneli (Ui/GoalsPanel); adlar Config.GOALS kimliklerine göre
	-- "Sen yokken kazanç" kartı (Ui/OfflineCard)
	Offline = table.freeze({
		title = "Sen yokken otobüslerin {amount} kazandı",
		subtitle = "{away} boyunca, normal kazancının üçte biri. Almazsan birazdan kendiliğinden kasana geçer.",
		claim = "Al",
		hours = "{h} sa {m} dk",
		hoursOnly = "{h} sa",
		minutes = "{m} dk",
	}),

	-- Günlük görevler (Hedefler panelinin üstü; Util/Quests): adlar görev kimliğine göre, {n} hedef sayısı
	Quests = table.freeze({
		title = "Günlük görevler",
		renews = "Yenilenme: {time}",
		names = table.freeze({
			pax = "{n} yolcu taşı",
			earn = "Seferlerden {amount} kazan",
			trips = "{n} sefer tamamla",
			line3 = "Bir hatta {n} otobüs çalıştır",
			stopUp = "Bir durağı yükselt",
			lineOpen = "Yeni bir hat aç",
			lineUp = "Bir hattın seviyesini yükselt",
		}),
		bonus = "Üçü de bitince bonus",
		claim = "Al · +{amount}",
		reward = "+{amount}",
		claimed = "Alındı ✓",
		completed = "Görev tamam: {name}. Ödülünü Hedefler'den al!",
		loading = "Görevler hazırlanıyor…",
		owed = "Dünden kalan görev ödülü",
		hours = "{h} sa {m} dk",
	}),

	-- Haftalık sıralama (Hedefler panelindeki "Bu hafta" kartı; Util/Weekly)
	Weekly = table.freeze({
		title = "Bu hafta",
		ends = "Bitiyor: {time}",
		days = "{d} g {h} sa",
		mine = "Senin sıran: {rank} · {amount}",
		none = "Bu hafta henüz sefer gelirin yok",
		over = "100+",
		unknown = "Bir şirket",
		empty = "Bu hafta henüz kimse yok. İlk seferinle listeye gir!",
		note = "Hafta sonunda ilk 10'a giren şirket ödül alır.",
	}),

	Goals = table.freeze({
		title = "Hedefler",
		section = "Tamamlanan: {done}/{total}",
		show = "Göster",
		hide = "Gizle",
		progress = "{value}/{target}",
		claim = "Al · +{amount}",
		reward = "+{amount}",
		claimed = "Alındı ✓",
		completed = "Hedef tamam: {name}. Ödülünü Hedefler'den al!",
		names = table.freeze({
			bus1 = "İlk otobüsünü al",
			line1 = "İlk hattını aç",
			pax100 = "100 yolcu taşı",
			garage2 = "Garajını büyüt",
			lines3 = "3 hat aç",
			line3buses = "Bir hatta 3 otobüs çalıştır",
			earn10k = "Toplam $10.000 kazan",
			buses5 = "Filonda 5 otobüs olsun",
			pax1k = "1.000 yolcu taşı",
			earn100k = "Toplam $100.000 kazan",
			pax10k = "10.000 yolcu taşı",
			earn1m = "Toplam $1 milyon kazan",
		} :: { [string]: string }),
	}),

	Gallery = table.freeze({
		title = "Otobüs Galerisi",
		capacity = "{n} yolcu",
		speed = "Hız {n}",
		buy = "Satın al",
		noMoney = "Yetersiz bakiye",
		garageFull = "Garaj dolu",
		inStore = "Mağazada",
		needPass = "Geçiş gerekli",
		owned = "Filonda: {n}",
		vip = "VIP", -- geçişle açılan aracın etiketi
	}),

	Lines = table.freeze({
		title = "Hatlarım",
		newLine = "+ Yeni hat",
		empty = "Henüz hattın yok. Haritada iki durağa dokunup ilk hattını aç!",
		route = "{a} ⇄ {b}",
		details = "{km} km · Bilet ≈ {fare}",
		stats = "{buses} araç · Bu oturum: {earned}",
		show = "Göster",
		addBus = "Araç ekle",
		buyBus = "Araç al",
		close = "Kapat",
		count = "{n}/{max} hat",
		pickA = "1. Kalkış durağına dokun",
		pickB = "2. Varış durağına dokun",
		open = "Hattı aç",
		exists = "Bu hat zaten var",
		tooMany = "En çok {max} hat",
		locked = "{city} kilitli: rebirth ile açılır",
		noMoney = "Yetersiz bakiye",
		busFirst = "Önce otobüs al: ruhsattan sonra otobüse para kalmaz",
		noPath = "Yol bulunamadı",
		yourGarage = "Garajın",
		-- "Otobüsleri ayarla" (Controllers/AutoFleet): hattın otobüsleri yolcu talebine göre
		busOne = "{n} otobüs",
		busMany = "{n} otobüs",
		autoButton = "Otobüsleri ayarla",
		autoConfirm = "Onayla",
		autoSuggest = "Önerilen: {buses} ({change})",
		autoAdd = "+{n}, {cost}",
		autoAddFree = "+{n} garajdan",
		autoRemove = "{n} garaja",
		autoEnough = "Yeterli: {buses} ✓",
		autoNeed = "Gereken: {buses} · {reason}",
		autoReasonMoney = "para yetmiyor",
		autoReasonSlots = "garaj dolu",
		autoReasonMax = "hatta en çok {max}",
		autoPlanGarage = "{n} garajdan",
		autoPlanBuy = "{n} × {model}",
		autoPlanRelease = "{n} garaja döner",
		autoPlanCost = "toplam {cost}",
		autoPrompt = "Yeni hattın için önerilen: {buses} ({change})",
		autoPromptButton = "Ayarla",
		-- "Hepsini ayarla" ve "Otomatik" (panelin üstü): bütün hatların planı bir arada; otomatik dağıtım anahtarı
		allButton = "Hepsini ayarla",
		allConfirm = "Onayla · {cost}",
		allConfirmFree = "Onayla",
		allLineOne = "{n} hat",
		allLineMany = "{n} hat",
		allPlan = "Hepsini ayarla: {lines} · {change}. Onaylamak için yeniden dokun.",
		allNothing = "Bütün hatların otobüsleri zaten ayarlı ✓",
		autoSwitch = "Otomatik",
		autoOnHint = "Otomatik açık: birkaç dakikada bir boştaki otobüsler kalabalık hatlara geçer. Para harcanmaz.",
		-- hat seviyesi (Util/LineLevel): satırdaki küçük düğme; ilk dokunuş bedeli gösterir, ikincisi yükseltir
		levelChip = "{level} ↑",
		levelConfirm = "{cost} ↑",
		levelMax = "{level} ✓",
		levelHint = "{next}: bilet +%{p} · tekrar dokun",
		levelDetails = "{km} km · Bilet ≈ {fare} · {level}",
	}),

	-- Haritada yeni hat seçimi (Ui/LinePicker)
	Picker = table.freeze({
		cancel = "İptal",
		hintA = "Haritadaki duraklardan birini seç.",
		hintB = "Kalkış: {a} · vazgeçmek için aynı durağa yeniden dokun",
		computing = "Güzergâh hesaplanıyor…",
		distance = "{km} km",
		fee = "Ruhsat {fee}",
		fare = "Bilet ≈ {fare}/yolcu",
		income = "{bus} seferi ≈ {income}",
		noPathHint = "Bu iki durak arasında yol yok. Başka bir durak seç.",
	}),

	Fleet = table.freeze({
		title = "Filom",
		empty = "Filon boş. Galeri'den ilk aracını al!",
		toGallery = "Galeri'ye git",
		name = "{name} #{id}",
		passengers = "{n}/{max} yolcu",
		noLine = "Hat yok",
		lineButton = "Hat: {line}",
		pendingButton = "→ {line}",
		garage = "Garaj",
		sell = "Sat",
		sellConfirm = "Sat +{amount}?",
		count = "{n}/{max} araç",
	}),

	-- Araç durumları (Types.BusStatus → metin)
	BusStatus = table.freeze({
		garage = "Garajda",
		toLine = "Hatta gidiyor",
		driving = "Yolda",
		loading = "Durakta",
		returning = "Garaja dönüyor",
	} :: { [string]: string }),

	Garage = table.freeze({
		title = "Garajım",
		header = "Garaj {index}",
		level = "Seviye {level} · {name}",
		slots = "Park yeri: {used}/{total}",
		upgrade = "Garajı büyüt · {cost}",
		nextLevel = "Sonraki: {name} · {slots} park yeri",
		grew = "{name} açıldı!",
		maxed = "En üst seviye ✓",
		noMoney = "Yetersiz bakiye",
		fleet = "Filoyu gör",
		gallery = "Galeri",
		bigGarageHint = "Büyük Garaj geçişiyle +{n} park yeri",
		store = "Mağaza",
		noGarage = "Garaj bekleniyor…",
	}),

	Passes = table.freeze({
		title = "Mağaza",
		owned = "Sahipsin ✓",
		soon = "Yakında",
		buy = "Satın al",
		price = "{price} Robux",
		boostTitle = "Süreli 2x Gelir Bileti",
		boostBody = "Oyunda geçen sürede sefer gelirin 2 katı. Süreler birikir.",
		boostLeft = "Kalan: {time}",
		boostOption = "{duration}\n{price}",
		boostMinutes = "{minutes} dk",
		boostHours = "{hours} sa",
		boostFull = "Dolu",
	}),

	-- "Arkadaşını davet et" hapı (sol üst) ve Mağaza'daki grup kartı
	Invite = table.freeze({
		button = "Arkadaşını davet et",
		unavailable = "Şu an davet gönderilemiyor.",
	}),
	Group = table.freeze({
		title = "Grubumuza katıl",
		description = "Grup üyelerine kalıcı +%{p} sefer geliri.",
		bonus = "+%{p} gelir",
		join = "Katıl",
		member = "Üyesin ✓",
	}),

	-- Durak tabelası ve haritada bir durağa dokununca açılan bilgi kartı (Ui/StopCard)
	Stops = table.freeze({
		waiting = "{n} yolcu bekliyor",
		empty = "Yolcu bekleniyor",
		waitingExtra = "{n} yolcu bekliyor · {extra} senin için",
		busy = table.freeze({ "Sakin", "Hareketli", "Canlı", "Kalabalık", "Çok kalabalık" }),
		perMinute = "{n} yolcu/dk",
		yourLines = "Hatların",
		noLines = "Hattın bu duraktan geçmiyor",
		moreLines = "+{n}",
		levelNone = "Durak: yükseltme yok",
		level = "Durak: {name} ({level}/{max})",
		gainNext = "Sıradaki: en çok +{n} yolcu/dk, yalnız sana",
		gainMax = "Otobüslerine en çok +{n} yolcu/dk",
		upgrade = "{name} kur · {cost}",
		needLine = "Önce buradan bir hat geçir",
		cityInfo = "{pop} nüfus · {region}", -- dünya haritasında şehrin kartı
		lockedRegion = "🔒 Kilitli bölge: rebirth ile açılır",
		max = "En üst seviye ✓",
		loading = "…",
	}),

	-- Harita düğmelerindeki hoparlör ve açılan küçük ses menüsü (Ui/SoundMenu); seçim kayda yazılır
	Sound = table.freeze({
		title = "Ses",
		music = "Müzik",
		sfx = "Efektler",
		rush = "Yoğun saat",
		on = "Açık",
		off = "Kapalı",
	}),

	-- "Yoğun saat" bildirimi (Controllers/RushHour; sunucu Systems/RushHour)
	Rush = table.freeze({
		toast = "Yoğun saat: {stop}!",
		show = "Göster",
	}),

	-- Ses menüsündeki kod kutusu (Ui/SoundMenu; sunucu Systems/Codes)
	Code = table.freeze({
		row = "Kod gir",
		placeholder = "KOD",
		submit = "Kullan",
		money = "Kod kullanıldı: +{amount}",
		boost = "Kod kullanıldı: +{minutes} dk 2x bilet",
		used = "Bu kodu zaten kullandın.",
		expired = "Bu kodun süresi doldu.",
		unknown = "Böyle bir kod yok.",
		full = "2x biletin dolu; biraz sonra yeniden dene.",
	}),

	-- Şehir seçimi ve yolculuk (Ui/CityScreen): başlangıç şehri, rebirth sonrası sıradaki şehir, ışınlanma ekranı
	City = table.freeze({
		startTitle = "Başlangıç şehrini seç",
		startSubtitle = "Otobüs şirketini hangi şehirde kuracaksın?",
		nextTitle = "Sıradaki şehrini seç",
		nextSubtitle = "Rebirth tamam! Yeni turuna nerede başlayacaksın: bir şehir ya da Dünya Haritası?",
		regionTitle = "Yeni bölgeni seç",
		regionSubtitle = "Rebirth tamam! Dünya Haritası'nda açacağın bölgeyi seç. Seçim kalıcıdır.",
		regionOpen = "✓ Açık · {n} şehir",
		regionLocked = "🔒 Kilitli · {n} şehir",
		regionPicked = "Seçildi · {n} şehir",
		regionConfirm = "{region} bölgesini aç",
		regionIdle = "Bir bölgeye dokun",
		groupTurkey = "Türkiye",
		groupWorld = "Dünya",
		groupEurope = "Avrupa",
		groupIntercity = "Şehirlerarası",
		worldChoice = "🌍 Dünya Haritası · {n} bölge",
		cityChoice = "{city}",
		cityHere = "{city} · buradasın",
		choice = "{city} · {country}",
		here = "{city} · {country} (buradasın)",
		going = "Şehrine gidiliyor…",
		goingWorld = "Dünya Haritası'na gidiliyor…",
		goingTo = "{city} yolundasın. Birkaç saniye sürebilir.",
		failed = "{city} şehrine gidilemedi",
		failedWorld = "Dünya Haritası'na gidilemedi",
		failedHint = "Sunucuya ulaşılamadı. Yeniden deneyebilirsin.",
		retry = "Tekrar dene",
		stay = "Burada devam et ({city})",
		pill = "{city}",
		pillMultiplier = "{city} · ×{m}",
	}),

	-- Dünya haritası: yol lejantı (Hud) ve kilitli bölgelerin işareti (Controllers/RegionShade)
	World = table.freeze({
		motorway = "Otoyol",
		major = "Ana yol",
		ferry = "Feribot",
		locked = "Kilitli",
		lockTitle = "🔒 {region}",
		lockHint = "Rebirth ile açılır",
	}),

	-- Rebirth paneli (Ui/RebirthPanel)
	Rebirth = table.freeze({
		title = "Rebirth",
		multiplier = "Gelir çarpanı ×{now} → ×{next}",
		count = "Yapılan rebirth: {n}",
		progress = "Bu turun kazancı: {earned} / {need}",
		ready = "Hazırsın! Rebirth yapabilirsin.",
		left = "Eşiğe {left} kaldı.",
		mapTitle = "Dünya Haritası",
		unlock = "{region} haritası açılır",
		unlockHint = "Şehirler durak olur, otobüsler otoyolda şehirden şehre gider.",
		unlockPick = "Yeni bölge seç",
		unlockPickHint = "Rebirth'ten sonra birini sen seçersin: {regions}.",
		unlockNone = "Bütün bölgeler açık: yeni bölgeler yakında!",
		resetsTitle = "Sıfırlananlar",
		resets = "Para başlangıca döner; otobüsler, hatlar, garaj seviyesi ve durak yükseltmeleri sıfırlanır.",
		keepsTitle = "Kalanlar",
		keeps = "Robux geçişleri, ses ayarları, günlük seri, hedefler ve alınmış ödüller, toplam kazanç ve kalıcı çarpan.",
		button = "Rebirth yap",
		confirm = "Emin misin? Tekrar dokun",
		locked = "Eşiğe ulaşınca açılır",
	}),

	Qa = table.freeze({
		title = "Yönetici paneli",
		money = "+{n}",
		fill = "Kasayı doldur",
		levelMax = "Garaj en üst",
		levelMin = "Garaj 1. seviye",
		pass = "Geçiş aç/kapa: {name}",
		allPasses = "Bütün geçişler açık",
		night = "Gece görünümü",
		day = "Gündüz görünümü",
		auto = "Saat: otomatik",
		nextDay = "Günlük ödül: ertesi gün",
		rebirthReady = "Rebirth eşiğine getir",
		rebirthNow = "Hemen rebirth",
		unlockAll = "Bütün bölgeleri aç",
		goWorld = "Dünya Haritası'na git",
		goCity = "Şehre git…",
		goCityItem = "→ {city}",
		reset = "Kaydı sıfırla",
		resetConfirm = "Sıfırla? Tekrar dokun",
		away = "2 sa yokmuş gibi",
		boost = "+15 dk 2x bilet",
		boostOff = "2x bileti bitir",
		friends = "Arkadaş bonusu: sıradaki",
		quests = "Görevleri baştan kur",
		questsDone = "Görevleri tamamla",
		board = "Sıralamayı yaz ve yenile",
		weekReward = "Haftalık 1.lik ödülü",
		codes = "Kodları unut",
		rushNow = "Yoğun saati başlat",
		dispatchNow = "Otomatik dağıtımı çalıştır",
		notifyTest = "Bildirim denemesi",
		note = "Yalnız oyunun sahibi (ve Studio) kullanabilir; her komutu sunucu denetler.",
	}),
}

export type Texts = typeof(TR)

local EN: Texts = {
	lang = "en" :: Strings.Lang,
	fill = fill,
	decimal = function(value: number): string
		return oneDecimal(value, false)
	end,
	Icons = ICONS,

	GameName = "Bus Empire Tycoon",
	Loading = "Loading…",
	Close = "✕",
	Confirm = "Are you sure?",
	Company = "{name} Tours",
	CompanyGarage = "{name} Tours · Garage {garage}",
	DoubleIncome = "2x income",
	GroupBonus = "group +{p}%",
	FriendBonus = "friends +{p}%",
	BoostPill = "2x {time}",
	PerMinute = "+{amount}/min",
	Unknown = "Unknown",
	GoToGarage = "Go to garage",

	Bar = table.freeze({
		gallery = "Gallery",
		lines = "Lines",
		fleet = "Fleet",
		garage = "Garage",
		goals = "Goals",
		passes = "Store",
		rebirth = "Rebirth",
		qa = "Admin",
	}),

	Hints = table.freeze({
		buyFirst = "Tip: buy your first minibus in the Gallery!",
		buyFirstWorld = "Tip: buy your first coach in the Gallery!",
		openLine = "Tip: Lines ▸ New line: tap two stops on the map.",
		assignBus = "Tip: Lines ▸ Add bus sends your bus out on the line.",
	}),

	Tutorial = table.freeze({
		step = "Step {n}/{total}",
		skip = "Skip",
		steps = table.freeze({
			"Buy your first bus in the Gallery.",
			"Lines ▸ New line: tap two stops on the map.",
			"Lines ▸ Add bus: send your bus out on the line.",
			"Your first fare comes in when the bus reaches a stop.",
		}),
		done = "Well done, your first trip paid off! Starter bonus: +{amount}",
	}),

	Daily = table.freeze({
		title = "Daily reward",
		subtitle = "Drop by every day to grow your streak: day 7 is the biggest!",
		streak = "Streak: {day}/7",
		day = "Day {n}",
		claim = "Claim · +{amount}",
		claimed = "Claimed ✓ · Tomorrow: day {n}",
	}),

	Offline = table.freeze({
		title = "Your buses earned {amount} while you were away",
		subtitle = "Over {away}, a third of your usual income. If you don't collect it, it goes to your cash soon anyway.",
		claim = "Collect",
		hours = "{h} h {m} min",
		hoursOnly = "{h} h",
		minutes = "{m} min",
	}),

	Quests = table.freeze({
		title = "Daily quests",
		renews = "New in {time}",
		names = table.freeze({
			pax = "Carry {n} passengers",
			earn = "Earn {amount} from trips",
			trips = "Complete {n} trips",
			line3 = "Run {n} buses on one line",
			stopUp = "Upgrade a stop",
			lineOpen = "Open a new line",
			lineUp = "Level up a line",
		}),
		bonus = "Bonus for all three",
		claim = "Claim · +{amount}",
		reward = "+{amount}",
		claimed = "Claimed ✓",
		completed = "Quest done: {name}. Claim your reward in Goals!",
		loading = "Preparing quests…",
		owed = "Quest rewards left from yesterday",
		hours = "{h} h {m} min",
	}),

	Weekly = table.freeze({
		title = "This week",
		ends = "Ends in {time}",
		days = "{d} d {h} h",
		mine = "Your rank: {rank} · {amount}",
		none = "No trip income yet this week",
		over = "100+",
		unknown = "A company",
		empty = "Nobody here yet this week. Your first trip puts you on the list!",
		note = "The top 10 companies get a reward when the week ends.",
	}),

	Goals = table.freeze({
		title = "Goals",
		section = "Completed: {done}/{total}",
		show = "Show",
		hide = "Hide",
		progress = "{value}/{target}",
		claim = "Claim · +{amount}",
		reward = "+{amount}",
		claimed = "Claimed ✓",
		completed = "Goal complete: {name}. Claim your reward in Goals!",
		names = table.freeze({
			bus1 = "Buy your first bus",
			line1 = "Open your first line",
			pax100 = "Carry 100 passengers",
			garage2 = "Upgrade your garage",
			lines3 = "Run 3 lines",
			line3buses = "Run 3 buses on one line",
			earn10k = "Earn $10,000 in total",
			buses5 = "Own 5 buses",
			pax1k = "Carry 1,000 passengers",
			earn100k = "Earn $100,000 in total",
			pax10k = "Carry 10,000 passengers",
			earn1m = "Earn $1 million in total",
		} :: { [string]: string }),
	}),

	Gallery = table.freeze({
		title = "Bus Gallery",
		capacity = "{n} passengers",
		speed = "Speed {n}",
		buy = "Buy",
		noMoney = "Not enough money",
		garageFull = "Garage full",
		inStore = "In store",
		needPass = "Pass required",
		owned = "In fleet: {n}",
		vip = "VIP",
	}),

	Lines = table.freeze({
		title = "My Lines",
		newLine = "+ New line",
		empty = "No lines yet. Tap two stops on the map to open your first line!",
		route = "{a} ⇄ {b}",
		details = "{km} km · Fare ≈ {fare}",
		stats = "{buses} buses · This session: {earned}",
		show = "Show",
		addBus = "Add bus",
		buyBus = "Buy bus",
		close = "Close",
		count = "{n}/{max} lines",
		pickA = "1. Tap the departure stop",
		pickB = "2. Tap the arrival stop",
		open = "Open line",
		exists = "This line already exists",
		tooMany = "At most {max} lines",
		locked = "{city} is locked: unlock with rebirth",
		noMoney = "Not enough money",
		busFirst = "Buy a bus first: no cash left for one after the licence",
		noPath = "No route found",
		yourGarage = "Your garage",
		busOne = "{n} bus",
		busMany = "{n} buses",
		autoButton = "Auto buses",
		autoConfirm = "Confirm",
		autoSuggest = "Suggested: {buses} ({change})",
		autoAdd = "+{n}, {cost}",
		autoAddFree = "+{n} from garage",
		autoRemove = "{n} to garage",
		autoEnough = "Enough: {buses} ✓",
		autoNeed = "Needs {buses} · {reason}",
		autoReasonMoney = "not enough money",
		autoReasonSlots = "garage full",
		autoReasonMax = "max {max} per line",
		autoPlanGarage = "{n} from garage",
		autoPlanBuy = "{n} × {model}",
		autoPlanRelease = "{n} back to garage",
		autoPlanCost = "total {cost}",
		autoPrompt = "Suggested for your new line: {buses} ({change})",
		autoPromptButton = "Set up",
		allButton = "Adjust all",
		allConfirm = "Confirm · {cost}",
		allConfirmFree = "Confirm",
		allLineOne = "{n} line",
		allLineMany = "{n} lines",
		allPlan = "Adjust all: {lines} · {change}. Tap again to confirm.",
		allNothing = "All lines already have the right buses ✓",
		autoSwitch = "Auto",
		autoOnHint = "Auto is on: every few minutes idle buses move to busy lines. No money is spent.",
		levelChip = "{level} ↑",
		levelConfirm = "{cost} ↑",
		levelMax = "{level} ✓",
		levelHint = "{next}: fares +{p}% · tap again",
		levelDetails = "{km} km · Fare ≈ {fare} · {level}",
	}),

	Picker = table.freeze({
		cancel = "Cancel",
		hintA = "Pick any stop on the map.",
		hintB = "From: {a} · tap the same stop again to deselect",
		computing = "Finding the route…",
		distance = "{km} km",
		fee = "Licence {fee}",
		fare = "Fare ≈ {fare}/passenger",
		income = "{bus} trip ≈ {income}",
		noPathHint = "No road connects these two stops. Pick another stop.",
	}),

	Fleet = table.freeze({
		title = "My Fleet",
		empty = "Your fleet is empty. Buy your first bus in the Gallery!",
		toGallery = "Go to Gallery",
		name = "{name} #{id}",
		passengers = "{n}/{max} passengers",
		noLine = "No line",
		lineButton = "Line: {line}",
		pendingButton = "→ {line}",
		garage = "Garage",
		sell = "Sell",
		sellConfirm = "Sell +{amount}?",
		count = "{n}/{max} buses",
	}),

	BusStatus = table.freeze({
		garage = "In garage",
		toLine = "Heading to line",
		driving = "On the road",
		loading = "At a stop",
		returning = "Returning to garage",
	} :: { [string]: string }),

	Garage = table.freeze({
		title = "My Garage",
		header = "Garage {index}",
		level = "Level {level} · {name}",
		slots = "Parking: {used}/{total}",
		upgrade = "Upgrade garage · {cost}",
		nextLevel = "Next: {name} · {slots} parking spots",
		grew = "{name} opened!",
		maxed = "Top level ✓",
		noMoney = "Not enough money",
		fleet = "View fleet",
		gallery = "Gallery",
		bigGarageHint = "+{n} parking spots with the Big Garage pass",
		store = "Store",
		noGarage = "Waiting for garage…",
	}),

	Passes = table.freeze({
		title = "Store",
		owned = "Owned ✓",
		soon = "Coming soon",
		buy = "Buy",
		price = "{price} Robux",
		boostTitle = "Timed 2x Income Ticket",
		boostBody = "2x trip income while you play. Times add up.",
		boostLeft = "Left: {time}",
		boostOption = "{duration}\n{price}",
		boostMinutes = "{minutes} min",
		boostHours = "{hours} h",
		boostFull = "Full",
	}),

	Invite = table.freeze({
		button = "Invite friends",
		unavailable = "Invites aren't available right now.",
	}),
	Group = table.freeze({
		title = "Join our group",
		description = "Group members get a permanent +{p}% trip income.",
		bonus = "+{p}% income",
		join = "Join",
		member = "Member ✓",
	}),

	Stops = table.freeze({
		waiting = "{n} waiting",
		empty = "Waiting for passengers",
		waitingExtra = "{n} waiting · {extra} just for you",
		busy = table.freeze({ "Quiet", "Steady", "Lively", "Busy", "Packed" }),
		perMinute = "{n} passengers/min",
		yourLines = "Your lines",
		noLines = "None of your lines stop here",
		moreLines = "+{n}",
		levelNone = "Stop: no upgrade",
		level = "Stop: {name} ({level}/{max})",
		gainNext = "Next: up to +{n} passengers/min, only for you",
		gainMax = "Up to +{n} passengers/min for your buses",
		upgrade = "Build {name} · {cost}",
		needLine = "Run a line through here first",
		cityInfo = "Pop. {pop} · {region}",
		lockedRegion = "🔒 Locked region: unlock with rebirth",
		max = "Top level ✓",
		loading = "…",
	}),

	Sound = table.freeze({
		title = "Sound",
		music = "Music",
		sfx = "Effects",
		rush = "Rush hour",
		on = "On",
		off = "Off",
	}),

	Rush = table.freeze({
		toast = "Rush hour: {stop}!",
		show = "Show",
	}),

	Code = table.freeze({
		row = "Enter code",
		placeholder = "CODE",
		submit = "Redeem",
		money = "Code redeemed: +{amount}",
		boost = "Code redeemed: +{minutes} min 2x ticket",
		used = "You already used this code.",
		expired = "This code has expired.",
		unknown = "That code doesn't exist.",
		full = "Your 2x ticket is full; try again a bit later.",
	}),

	-- City choice and travel (Ui/CityScreen)
	City = table.freeze({
		startTitle = "Choose your starting city",
		startSubtitle = "Where will you found your bus company?",
		nextTitle = "Choose your next city",
		nextSubtitle = "Rebirth done! Where will your new run begin: a city or the World Map?",
		regionTitle = "Choose your new region",
		regionSubtitle = "Rebirth done! Pick the region to unlock on the World Map. The choice is permanent.",
		regionOpen = "✓ Open · {n} cities",
		regionLocked = "🔒 Locked · {n} cities",
		regionPicked = "Selected · {n} cities",
		regionConfirm = "Unlock {region}",
		regionIdle = "Tap a region",
		groupTurkey = "Türkiye",
		groupWorld = "World",
		groupEurope = "Europe",
		groupIntercity = "Intercity",
		worldChoice = "🌍 World Map · regions: {n}",
		cityChoice = "{city}",
		cityHere = "{city} · you're here",
		choice = "{city} · {country}",
		here = "{city} · {country} (you are here)",
		going = "Heading to your city…",
		goingWorld = "Heading to the World Map…",
		goingTo = "On the way to {city}. This can take a few seconds.",
		failed = "Couldn't reach {city}",
		failedWorld = "Couldn't reach the World Map",
		failedHint = "The server couldn't be reached. You can try again.",
		retry = "Try again",
		stay = "Keep playing here ({city})",
		pill = "{city}",
		pillMultiplier = "{city} · ×{m}",
	}),

	World = table.freeze({
		motorway = "Motorway",
		major = "Main road",
		ferry = "Ferry",
		locked = "Locked",
		lockTitle = "🔒 {region}",
		lockHint = "Unlock with rebirth",
	}),

	-- Rebirth panel (Ui/RebirthPanel)
	Rebirth = table.freeze({
		title = "Rebirth",
		multiplier = "Income multiplier ×{now} → ×{next}",
		count = "Rebirths done: {n}",
		progress = "Earned this run: {earned} / {need}",
		ready = "You're ready! You can rebirth now.",
		left = "{left} to go.",
		mapTitle = "World Map",
		unlock = "{region} map unlocks",
		unlockHint = "Cities become your stops; coaches run on highways between them.",
		unlockPick = "Pick a new region",
		unlockPickHint = "After the rebirth you choose one: {regions}.",
		unlockNone = "Every region is open: new regions are coming soon!",
		resetsTitle = "What resets",
		resets = "Money goes back to the start; buses, lines, garage level and stop upgrades reset.",
		keepsTitle = "What stays",
		keeps = "Robux passes, sound settings, daily streak, goals and claimed rewards, total earnings and your permanent multiplier.",
		button = "Rebirth",
		confirm = "Sure? Tap again",
		locked = "Unlocks at the goal",
	}),

	Qa = table.freeze({
		title = "Admin panel",
		money = "+{n}",
		fill = "Fill to max",
		levelMax = "Garage max",
		levelMin = "Garage level 1",
		pass = "Toggle pass: {name}",
		allPasses = "All passes on",
		night = "Night view",
		day = "Day view",
		auto = "Clock: automatic",
		nextDay = "Daily reward: next day",
		rebirthReady = "Reach rebirth goal",
		rebirthNow = "Rebirth now",
		unlockAll = "Unlock all regions",
		goWorld = "Go to World Map",
		goCity = "Go to city…",
		goCityItem = "→ {city}",
		reset = "Reset save",
		resetConfirm = "Reset? Tap again",
		away = "Pretend 2 h away",
		boost = "+15 min 2x ticket",
		boostOff = "End 2x ticket",
		friends = "Friend bonus: next",
		quests = "Reset today's quests",
		questsDone = "Complete quests",
		board = "Write and refresh leaderboard",
		weekReward = "Weekly #1 reward",
		codes = "Forget used codes",
		rushNow = "Start rush hour",
		dispatchNow = "Run auto dispatch",
		notifyTest = "Test notification",
		note = "Only the game owner (and Studio) can use these; the server checks every command.",
	}),
}

local player = Players.LocalPlayer
local lang: Strings.Lang = Strings.langOf(if player then player.LocaleId else nil) :: Strings.Lang
Format.setDefault(lang) -- para ve sayı biçimleri de oyuncunun dilinde

local Text: Texts = if lang == "tr" then TR else EN

return Text
