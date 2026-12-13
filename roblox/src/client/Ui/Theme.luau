--!strict
-- Arayüz teması: renkler, yazı tipleri, animasyon sabitleri. Bütün paneller buradan okur (tek görünüm dili).
-- Sade ve açık: beyaz kartlar, 1 piksellik soluk çizgiler, düz renkler; gölge, kalın çerçeve ve renk geçişi yok.
-- Canlı renk yalnız hatlarda (Style.lines) ve küçük vurgularda kalır; birincil düğme düz mürekkep rengindedir.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Style = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Style"))

local function hex(value: string): Color3
	return Color3.fromHex(value)
end

local INK = Style.map.ink -- koyu mürekkep: yazı, birincil düğme
local HAIRLINE = hex("#E2DED6") -- ince çizgi (kart, düğme, ayırıcı)

local Theme = {}

-- Eski anahtarlar korunur (başka dosyalar okur); değerleri yeni görünüme göre
Theme.Colors = table.freeze({
	cream = hex("#FFFFFF"), -- kart ve panel zemini
	creamDark = hex("#F1EEE8"), -- iç kutular, satırlar, önizleme zemini
	paper = hex("#FAF9F6"), -- satır kartları, açık vurgu
	page = hex("#F6F4F0"), -- sayfa zemini
	ink = HAIRLINE, -- çerçeve rengi (artık ince ve soluk)
	stroke = HAIRLINE, -- ince çizgi
	strokeStrong = hex("#CFCAC1"), -- üstüne gelinen düğmenin çizgisi
	text = INK, -- ana yazı
	textSoft = hex("#8A8790"), -- ikincil yazı
	primary = INK, -- birincil düğme (düz mürekkep, beyaz yazı)
	gold = INK, -- eski adı: birincil düğme ve vurgu
	goldDark = hex("#2A292E"),
	accent = Style.lines[1], -- vurgu (mercan)
	money = Style.lines[4], -- para (yeşil)
	moneyLight = hex("#E3F3EB"),
	danger = hex("#D9434F"), -- kırmızı (hata, silme onayı)
	dangerLight = hex("#FBE4E5"),
	info = Style.lines[2],
	disabled = hex("#E7E4DE"),
	disabledText = hex("#B3AFB8"),
	white = hex("#FFFFFF"),
	shadow = INK, -- panel açıkken haritanın üstündeki hafif örtü
	mapGround = Style.map.land,
	mapRoad = Style.map.road,
	mapSea = Style.map.water,
	mapSand = Style.map.sand,
	mapGarage = Style.map.depot,
	mapStop = Style.map.stop,
	mapRoute = Style.lines[1],
})

-- Builder Sans ailesi, hafif ağırlıklarla: başlık kalın, vurgu orta, gövde düz
Theme.Fonts = table.freeze({
	title = Enum.Font.BuilderSansBold,
	bold = Enum.Font.BuilderSansMedium,
	body = Enum.Font.BuilderSans,
})

Theme.STROKE = 1 -- çizgi kalınlığı (piksel)
Theme.RADIUS = UDim.new(0, 10)
Theme.RADIUS_SMALL = UDim.new(0, 8)

-- Animasyon sözlüğü: bütün arayüz aynı sakin ritimde hareket etsin (kısa, yumuşak; zıplama yok)
Theme.Tween = table.freeze({
	fast = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	open = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	close = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
	fade = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	count = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	slide = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	popOut = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	popBack = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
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
