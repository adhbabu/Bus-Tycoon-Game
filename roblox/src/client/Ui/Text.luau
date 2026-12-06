--!strict
-- Arayüz metinleri (Türkçe). Sunucunun bildirim metinleri shared/Strings.luau içinde.
-- {ad} yer tutucuları Text.fill ile doldurulur.

local Text = {}

Text.Loading = "Yükleniyor…"
Text.Close = "✕"
Text.Confirm = "Emin misin?"
Text.NotYourGarage = "Bu garaj başka bir şirketin."
Text.NoGarageYet = "Garajın henüz hazır değil."
Text.Company = "{name} Turizm"
Text.CompanyGarage = "{name} Turizm · Garaj {garage}"
Text.DoubleIncome = "2x gelir"
Text.Unknown = "Bilinmiyor"

Text.Bar = table.freeze({
	gallery = "Galeri",
	lines = "Hatlar",
	fleet = "Filo",
	garage = "Garaj",
	passes = "Mağaza",
	qa = "QA",
})

Text.Icons = table.freeze({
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

Text.Hints = table.freeze({
	buyFirst = "İpucu: Galeri'den ilk dolmuşunu al!",
	openLine = "İpucu: Hatlar ▸ Yeni hat ile iki durağı birbirine bağla.",
	assignBus = "İpucu: Hatlar ▸ Araç ekle ile otobüsünü hatta çıkar.",
})

Text.Gallery = table.freeze({
	title = "Otobüs Galerisi",
	capacity = "{n} yolcu",
	speed = "Hız {n}",
	buy = "Satın al",
	noMoney = "Yetersiz bakiye",
	garageFull = "Garaj dolu",
	inStore = "Mağazada",
	needPass = "Geçiş gerekli",
	owned = "Filonda: {n}",
})

Text.Lines = table.freeze({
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
})

Text.Fleet = table.freeze({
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
})

-- Araç durumları (Types.BusStatus → metin)
Text.BusStatus = table.freeze({
	garage = "Garajda",
	toLine = "Hatta gidiyor",
	driving = "Yolda",
	loading = "Durakta",
	returning = "Garaja dönüyor",
} :: { [string]: string })

Text.Garage = table.freeze({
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
})

Text.Passes = table.freeze({
	title = "Mağaza",
	owned = "Sahipsin ✓",
	soon = "Yakında",
	buy = "Satın al",
	price = "{price} Robux",
})

Text.Stops = table.freeze({
	waiting = "{n} yolcu bekliyor",
	empty = "Yolcu bekleniyor",
})

Text.Qa = table.freeze({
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
})

--- "{ad}" yer tutucularını doldurur.
function Text.fill(template: string, values: { [string]: string | number }): string
	return (
		string.gsub(template, "{(%w+)}", function(key: string): string
			local value = values[key]
			return if value ~= nil then tostring(value) else "{" .. key .. "}"
		end)
	)
end

return Text
