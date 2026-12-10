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

local ICONS = table.freeze({
	money = "💰",
	gallery = "🚌",
	lines = "🗺️",
	fleet = "🚍",
	garage = "🅿️",
	passes = "🛒",
	qa = "🧪",
	info = "ℹ️",
	success = "✅",
	error = "⚠️",
	people = "👥",
})

local TR = {
	lang = "tr" :: Strings.Lang,
	fill = fill,
	Icons = ICONS,

	GameName = "Otobüs İmparatoru",
	Loading = "Yükleniyor…",
	Close = "✕",
	Confirm = "Emin misin?",
	NotYourGarage = "Bu garaj başka bir şirketin.",
	NoGarageYet = "Garajın henüz hazır değil.",
	Company = "{name} Turizm",
	CompanyGarage = "{name} Turizm · Garaj {garage}",
	DoubleIncome = "2x gelir",
	Unknown = "Bilinmiyor",

	Prompts = table.freeze({
		gallery = "Galeriyi aç",
		galleryObject = "Otobüs Galerisi",
		garage = "Garajım",
	}),

	Bar = table.freeze({
		gallery = "Galeri",
		lines = "Hatlar",
		fleet = "Filo",
		garage = "Garaj",
		passes = "Mağaza",
		qa = "QA",
	}),

	Hints = table.freeze({
		buyFirst = "İpucu: Galeri'den ilk dolmuşunu al!",
		openLine = "İpucu: Hatlar ▸ Yeni hat ile iki durağı birbirine bağla.",
		assignBus = "İpucu: Hatlar ▸ Araç ekle ile otobüsünü hatta çıkar.",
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
	}),

	Lines = table.freeze({
		title = "Hatlarım",
		newTitle = "Yeni hat",
		newLine = "+ Yeni hat",
		empty = "Henüz hattın yok. İki durağı bağlayıp ilk hattını aç!",
		route = "{a} ⇄ {b}",
		details = "{length} m · Bilet ≈ {fare}",
		stats = "{buses} araç · Bu oturum: {earned}",
		addBus = "Araç ekle",
		buyBus = "Araç al",
		close = "Kapat",
		count = "{n}/{max} hat",
		pickA = "1. Kalkış durağına dokun",
		pickB = "2. Varış durağına dokun",
		ready = "Hazır! Hattı açabilirsin.",
		from = "Kalkış",
		to = "Varış",
		none = "—",
		length = "Uzunluk ≈ {n} m",
		fee = "Ruhsat: {fee}",
		fare = "Bilet ≈ {fare} / yolcu",
		income = "Dolmuşla sefer ≈ {income}",
		open = "Hattı aç",
		back = "‹ Geri",
		exists = "Bu hat zaten var",
		tooMany = "En çok {max} hat",
		noMoney = "Yetersiz bakiye",
		noPath = "Yol bulunamadı",
		yourGarage = "Garajın",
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
		level = "Seviye {level}",
		slots = "Park yeri: {used}/{total}",
		upgrade = "Garajı büyüt · {cost}",
		nextLevel = "Sonraki seviye: {slots} park yeri",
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
	}),

	Stops = table.freeze({
		waiting = "{n} yolcu bekliyor",
		empty = "Yolcu bekleniyor",
	}),

	Qa = table.freeze({
		title = "QA (yalnız Studio)",
		money = "+{n}",
		levelMax = "Garaj en üst",
		levelMin = "Garaj 1. seviye",
		pass = "Geçiş aç/kapa: {name}",
		night = "Gece görünümü",
		day = "Gündüz görünümü",
		auto = "Saat: otomatik",
		reset = "Kaydı sıfırla",
		resetConfirm = "Sıfırla? Tekrar dokun",
		note = "Bu komutlar yalnız Studio'da çalışır (sunucu denetler).",
	}),
}

export type Texts = typeof(TR)

local EN: Texts = {
	lang = "en" :: Strings.Lang,
	fill = fill,
	Icons = ICONS,

	GameName = "Bus Empire Tycoon",
	Loading = "Loading…",
	Close = "✕",
	Confirm = "Are you sure?",
	NotYourGarage = "This garage belongs to another company.",
	NoGarageYet = "Your garage isn't ready yet.",
	Company = "{name} Tours",
	CompanyGarage = "{name} Tours · Garage {garage}",
	DoubleIncome = "2x income",
	Unknown = "Unknown",

	Prompts = table.freeze({
		gallery = "Open gallery",
		galleryObject = "Bus Gallery",
		garage = "My garage",
	}),

	Bar = table.freeze({
		gallery = "Gallery",
		lines = "Lines",
		fleet = "Fleet",
		garage = "Garage",
		passes = "Store",
		qa = "QA",
	}),

	Hints = table.freeze({
		buyFirst = "Tip: buy your first minibus in the Gallery!",
		openLine = "Tip: Lines ▸ New line connects two stops.",
		assignBus = "Tip: Lines ▸ Add bus sends your bus out on the line.",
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
	}),

	Lines = table.freeze({
		title = "My Lines",
		newTitle = "New line",
		newLine = "+ New line",
		empty = "No lines yet. Connect two stops to open your first line!",
		route = "{a} ⇄ {b}",
		details = "{length} m · Fare ≈ {fare}",
		stats = "{buses} buses · This session: {earned}",
		addBus = "Add bus",
		buyBus = "Buy bus",
		close = "Close",
		count = "{n}/{max} lines",
		pickA = "1. Tap the departure stop",
		pickB = "2. Tap the arrival stop",
		ready = "Ready! You can open the line.",
		from = "From",
		to = "To",
		none = "—",
		length = "Length ≈ {n} m",
		fee = "Licence: {fee}",
		fare = "Fare ≈ {fare} / passenger",
		income = "Trip with a minibus ≈ {income}",
		open = "Open line",
		back = "‹ Back",
		exists = "This line already exists",
		tooMany = "At most {max} lines",
		noMoney = "Not enough money",
		noPath = "No route found",
		yourGarage = "Your garage",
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
		level = "Level {level}",
		slots = "Parking: {used}/{total}",
		upgrade = "Upgrade garage · {cost}",
		nextLevel = "Next level: {slots} parking spots",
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
	}),

	Stops = table.freeze({
		waiting = "{n} waiting",
		empty = "Waiting for passengers",
	}),

	Qa = table.freeze({
		title = "QA (Studio only)",
		money = "+{n}",
		levelMax = "Garage max",
		levelMin = "Garage level 1",
		pass = "Toggle pass: {name}",
		night = "Night view",
		day = "Day view",
		auto = "Clock: automatic",
		reset = "Reset save",
		resetConfirm = "Reset? Tap again",
		note = "These commands only work in Studio (the server checks).",
	}),
}

local player = Players.LocalPlayer
local lang: Strings.Lang = Strings.langOf(if player then player.LocaleId else nil) :: Strings.Lang
Format.setDefault(lang) -- para ve sayı biçimleri de oyuncunun dilinde

local Text: Texts = if lang == "tr" then TR else EN

return Text
