--!strict
-- Arayüz teması: renkler, yazı tipleri, animasyon sabitleri. Bütün paneller buradan okur (tek görünüm dili).
-- Neon gece şehri: koyu lacivert, hafif saydam "cam" paneller; parlak, renkle anlam taşıyan vurgular:
--   yeşil = satın al / parası yetiyor, altın = para, camgöbeği/mavi = bilgi ve gezinme, kırmızı = kapat / tehlike,
--   mor = rebirth, gökkuşağı (dönen renk geçişi) = mağaza geçişleri.
-- Düğmeler kalın: 14 px köşe, 2–3 px koyu ya da parlayan kenar, üstten aydınlık renk geçişi, altta koyu "dudak"
-- (üç boyutlu görünüm), basınca 0.92'ye küçülüp yaylanarak geri gelir, fareyle üstüne gelince 1.05'e büyür.
-- Yazı tipi: Türkçe harfler (ğ ş ı İ ç ö ü) her yazıda doğru çıksın diye başlık ve düğme yazıları Builder Sans'ın kalın
-- kesimleri ve koyu yazı çizgisiyle; oyunbaz yuvarlak yazı tipi (Fonts.number) yalnız rakam, "$" ve ASCII kısa
-- yazılarda (Theme.numberFont ASCII dışı harf görürse Builder Sans'a döner).
-- Harita renkleri (map*) Style.map'ten okunur; onlar dünya görünümüne aittir, burada değiştirilmez.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Style = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Style"))

local function hex(value: string): Color3
	return Color3.fromHex(value)
end

local Theme = {}

-- Eski anahtarlar korunur (başka dosyalar okur); değerleri gece görünümüne göre: "cream" artık koyu panel zemini,
-- "text" açık yazı rengidir
Theme.Colors = table.freeze({
	cream = hex("#18214D"), -- kart ve panel zemini (koyu lacivert cam)
	creamDark = hex("#0E1536"), -- iç kutular, satırlar, önizleme zemini (daha koyu)
	paper = hex("#222D66"), -- satır kartları (zeminden bir ton açık)
	page = hex("#0A0F26"), -- sayfa zemini
	ink = hex("#3A4AA0"), -- eski ad: çerçeve rengi
	stroke = hex("#34448F"), -- kart kenarı
	strokeStrong = hex("#5C78E6"), -- üstüne gelinen öğenin kenarı, parlayan kenar
	glow = hex("#45DFFF"), -- camgöbeği parıltı (harita düğmeleri, odak)
	text = hex("#F5F7FF"), -- ana yazı (açık)
	textSoft = hex("#A9B3E0"), -- ikincil yazı
	inkDark = hex("#10142E"), -- parlak zeminde (altın, sarı) koyu yazı
	textStroke = hex("#070A1E"), -- yazı çizgisi (başlık, düğme)
	primary = hex("#22D36B"), -- birincil düğme: satın al / parası yetiyor (yeşil)
	primaryDark = hex("#0B7F3C"),
	buy = hex("#22D36B"),
	gold = hex("#FFC531"), -- altın (para hapı, ödül)
	goldDark = hex("#A86A00"),
	accent = hex("#FF3D9A"), -- neon pembe vurgu (rozet, rehber halkası)
	money = hex("#FFD54A"), -- para yazıları (altın)
	moneyLight = hex("#3A3013"), -- koyu altın zemin (alınan ödül kutusu)
	danger = hex("#FF4B5C"), -- kırmızı (kapat, hata, silme onayı)
	dangerLight = hex("#4A1A2B"),
	info = hex("#2ED8FF"), -- camgöbeği (bilgi, gezinme, ilerleme)
	navigate = hex("#3D8BFF"), -- mavi (gezinme düğmeleri)
	rebirth = hex("#A45CFF"), -- mor (rebirth)
	pass = hex("#FF3D9A"), -- mağaza geçişi (kenarı gökkuşağı)
	success = hex("#14C3B0"), -- sahip olunan / alınmış (turkuaz)
	disabled = hex("#2A3368"),
	disabledText = hex("#7480B8"),
	white = hex("#FFFFFF"),
	shadow = hex("#03051A"), -- panel açıkken haritanın üstündeki örtü
	mapGround = Style.map.land,
	mapRoad = Style.map.road,
	mapSea = Style.map.water,
	mapSand = Style.map.sand,
	mapGarage = Style.map.depot,
	mapStop = Style.map.stop,
	mapRoute = Style.lines[1],
})

-- Alt çubuk düğmelerinin ve panel başlıklarının rengi (panel kimliğine göre)
Theme.Accents = table.freeze({
	gallery = hex("#22D36B"), -- yeşil: satın al
	lines = hex("#2ED8FF"), -- camgöbeği
	fleet = hex("#3D8BFF"), -- mavi
	garage = hex("#FF8A2B"), -- turuncu
	goals = hex("#FFC531"), -- altın
	passes = hex("#FF3D9A"), -- pembe (kenarı gökkuşağı)
	rebirth = hex("#A45CFF"), -- mor
	qa = hex("#6B7BB8"), -- yönetici
} :: { [string]: Color3 })

-- Gökkuşağı (mağaza geçişleri; UIGradient döndürülerek canlandırılır)
Theme.RAINBOW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, hex("#FF4B5C")),
	ColorSequenceKeypoint.new(0.2, hex("#FFC531")),
	ColorSequenceKeypoint.new(0.4, hex("#22D36B")),
	ColorSequenceKeypoint.new(0.6, hex("#2ED8FF")),
	ColorSequenceKeypoint.new(0.8, hex("#A45CFF")),
	ColorSequenceKeypoint.new(1, hex("#FF4B5C")),
})

-- Builder Sans'ın kalın kesimleri (Türkçe harfler tam); oyunbaz yuvarlak yazı yalnız rakam ve "$" için
Theme.Fonts = table.freeze({
	title = Enum.Font.BuilderSansExtraBold,
	bold = Enum.Font.BuilderSansBold,
	body = Enum.Font.BuilderSansMedium,
	number = Enum.Font.FredokaOne,
})

--- Sayı ve kısa ASCII yazılar için yazı tipi: yalnız ASCII ise oyunbaz yuvarlak yazı, değilse (Türkçe harf, "…")
--- Builder Sans ExtraBold (o yazı tipinde ğ ş ı İ gibi harflerin çizimi güvenilir değil).
function Theme.numberFont(text: string): Enum.Font
	if string.find(text, "[\128-\255]") then
		return Theme.Fonts.title
	end
	return Theme.Fonts.number
end

Theme.STROKE = 2 -- kart kenarı (piksel)
Theme.STROKE_BOLD = 3 -- düğme kenarı
Theme.TEXT_STROKE = 1.5 -- başlık ve düğme yazısının koyu çizgisi
Theme.RADIUS = UDim.new(0, 14)
Theme.RADIUS_SMALL = UDim.new(0, 12)
Theme.GLASS = 0.06 -- üst düzey kartların saydamlığı (cam)
Theme.VEIL = 0.45 -- panel açıkken harita örtüsünün saydamlığı

-- Animasyon sözlüğü: kısa ve canlı; basma/bırakma ve "pıt"larda yaylanma (Back), rozetlerde esneme (Elastic)
Theme.Tween = table.freeze({
	fast = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	open = TweenInfo.new(0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	close = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
	fade = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	count = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	slide = TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	popOut = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	popBack = TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	hover = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	bounce = TweenInfo.new(0.55, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out),
})

--- "#RRGGBB" → Color3; bozuk değerde verilen yedek renk.
function Theme.hex(value: string?, fallback: Color3): Color3
	if typeof(value) ~= "string" then
		return fallback
	end
	local ok, color = pcall(Color3.fromHex, value)
	if ok and typeof(color) == "Color3" then
		return color
	end
	return fallback
end

return Theme
