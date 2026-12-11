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
	PerMinute = "+{amount}/dk", -- son bir dakikanın geliri
	Unknown = "Bilinmiyor",
	GoToGarage = "Garaja git",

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
		noMoney = "Yetersiz bakiye",
		noPath = "Yol bulunamadı",
		yourGarage = "Garajın",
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
	PerMinute = "+{amount}/min",
	Unknown = "Unknown",
	GoToGarage = "Go to garage",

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
		noMoney = "Not enough money",
		noPath = "No route found",
		yourGarage = "Your garage",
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
