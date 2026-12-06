--!strict
-- Arayüz teması: renkler, yazı tipleri, animasyon sabitleri. Bütün paneller buradan okur (tek görünüm dili).

local Theme = {}

Theme.Colors = table.freeze({
	cream = Color3.fromHex("FFF6E6"), -- kart zemini
	creamDark = Color3.fromHex("F3E4C8"), -- iç kutular, satırlar
	paper = Color3.fromHex("FFFBF3"), -- açık vurgu
	ink = Color3.fromHex("3A2A1E"), -- çerçeve
	text = Color3.fromHex("4A2F1B"), -- ana yazı
	textSoft = Color3.fromHex("8A6A4F"), -- ikincil yazı
	gold = Color3.fromHex("F4B63E"), -- birincil düğme
	goldDark = Color3.fromHex("D99A22"),
	money = Color3.fromHex("3F8F4A"), -- para (yeşil)
	moneyLight = Color3.fromHex("E3F2DC"),
	danger = Color3.fromHex("C8553D"),
	dangerLight = Color3.fromHex("F7DCD3"),
	info = Color3.fromHex("4F7FB0"),
	disabled = Color3.fromHex("D9CCB6"),
	disabledText = Color3.fromHex("9C8B76"),
	white = Color3.fromHex("FFFFFF"),
	shadow = Color3.fromHex("000000"),
	mapGround = Color3.fromHex("CFE3B4"),
	mapRoad = Color3.fromHex("9C8F80"),
	mapSea = Color3.fromHex("8FC9E8"),
	mapSand = Color3.fromHex("F1DFAE"),
	mapGarage = Color3.fromHex("B9A88F"),
	mapStop = Color3.fromHex("FFFFFF"),
	mapRoute = Color3.fromHex("E0533D"),
})

Theme.Fonts = table.freeze({
	title = Enum.Font.BuilderSansExtraBold,
	bold = Enum.Font.BuilderSansBold,
	body = Enum.Font.BuilderSans,
})

Theme.STROKE = 2 -- çerçeve kalınlığı (piksel)
Theme.RADIUS = UDim.new(0, 14)
Theme.RADIUS_SMALL = UDim.new(0, 10)

-- Animasyon sözlüğü: bütün arayüz aynı ritimde hareket etsin
Theme.Tween = table.freeze({
	fast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	open = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	close = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.In),
	fade = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	count = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	slide = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	popOut = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	popBack = TweenInfo.new(0.15, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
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
