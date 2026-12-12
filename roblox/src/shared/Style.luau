--!strict
-- Görsel dil: sade "toplu taşıma haritası" görünümü. Düz, dokusuz renkler; krem kara, açık mavi su, beyaz yollar,
-- alçak ve soluk yapılar; sahnenin asıl renkleri hatlar (kalın, canlı şeritler) ve otobüslerdir. Dünya kurucusu,
-- istemci çizimleri ve arayüz bütün renkleri buradan okur (tek palet).

local function hex(value: string): Color3
	return Color3.fromHex(value)
end

local Style = {}

-- Harita zemini
Style.map = table.freeze({
	land = hex("#F1ECE2"), -- kara (krem)
	landEdge = hex("#E4DCCD"), -- kıyı şeridi
	green = hex("#DCE8CF"), -- park, orman
	sand = hex("#F2E8D2"), -- kumsal
	water = hex("#BCD6E6"), -- deniz
	waterDeep = hex("#B3CFE1"), -- uzak deniz (ufuk levhaları)
	road = hex("#FFFFFF"), -- ana yol
	roadSecondary = hex("#FCFAF6"),
	roadMinor = hex("#F8F5EF"),
	roadEdge = hex("#DED6C8"), -- köprü korkuluğu, yol kenarı
	building = hex("#E6E0D5"), -- sıradan yapı
	buildingTop = hex("#EEE9E0"), -- yapı çatısı
	buildingTall = hex("#DCD5C8"), -- yüksek yapı
	landmark = hex("#FFFFFF"), -- simge yapı gövdesi
	landmarkAccent = hex("#C9D3DD"), -- simge yapı ayrıntısı (kubbe, çatı)
	tree = hex("#BFD9A8"),
	treeDark = hex("#A9CB90"),
	depot = hex("#F7F4EE"), -- garaj zemini
	depotLine = hex("#D9D2C4"), -- garaj park çizgileri
	ink = hex("#3B3A40"), -- durak halkası, yazı
	stop = hex("#FFFFFF"),
	-- Kenar halkası (harita dışı, yalnız istemcide): uzaklaştıkça kara, yeşil ve deniz bu soluk tonlara yaklaşır.
	-- Fark küçüktür (bant başına bir iki renk basamağı): ufka doğru hafif bir pus, çizgi gibi görünen basamak yok.
	haze = hex("#EEECE6"),
	hazeGreen = hex("#E3EAD9"),
	hazeWater = hex("#C8DCE9"),
})

-- Hat renkleri (sırayla verilir; hepsi canlı, krem zeminde ve birbirinden kolay ayrılır: gri ya da kahve yok).
-- İlk ikisi ve yeşil arayüzde de kullanılır (vurgu, bilgi, para), onlar değişmez.
Style.lines = table.freeze({
	hex("#E8505B"), -- mercan kırmızı
	hex("#2D7DD2"), -- gök mavi
	hex("#F2A60D"), -- altın sarı
	hex("#22A06B"), -- yaprak yeşil
	hex("#9A5AE6"), -- menekşe
	hex("#F5721F"), -- turuncu
	hex("#0AA6A6"), -- deniz yeşili
	hex("#E03A8C"), -- pembe
	hex("#1AA6EA"), -- açık mavi
	hex("#C42FB0"), -- eflatun
	hex("#7DBA1E"), -- fıstık
	hex("#2E3DB8"), -- çivit
} :: { Color3 }) -- Config.MAX_LINES (12) kadar: bir oyuncunun hatları hep ayrı renkte

-- Sıradan yapıların hafif rengi: kurucunun rengi kâğıt tonuna (Style.map.building) bu kadar çekilir; duvarlar soluk
-- pastel, çatılar yumuşak kiremit / deniz yeşili kalır. Sunucunun maket boyası (World) ve istemcinin kenar halkasındaki
-- seyrek bloklar (Backdrop) aynı ölçüyü kullanır: harita sınırında renk dikişi olmaz.
Style.BUILDING_PAPER = 0.6

function Style.buildingTint(color: Color3): Color3
	return color:Lerp(Style.map.building, Style.BUILDING_PAPER)
end

--- n. hattın rengi (1'den başlar; liste biterse başa döner).
function Style.lineColor(index: number): Color3
	local count = #Style.lines
	return Style.lines[((math.max(math.floor(index), 1) - 1) % count) + 1]
end

local MUTE_SATURATION = 0.45 -- rengin doygunluğundan kalan pay
local MUTE_LIFT = 0.5 -- beyaza doğru karıştırma oranı

--- Maket rengi: rengin tonu korunur ama soluklaşır ve açılır (yapılar, simgeler, ağaçlar kâğıt maket gibi
--- görünür; sahnede canlı renk yalnız hatlarda ve otobüslerde kalır).
function Style.mute(color: Color3): Color3
	local grey = color.R * 0.3 + color.G * 0.59 + color.B * 0.11
	local function channel(value: number): number
		local flat = grey + (value - grey) * MUTE_SATURATION
		return math.clamp(flat + (1 - flat) * MUTE_LIFT, 0, 1)
	end
	return Color3.new(channel(color.R), channel(color.G), channel(color.B))
end

local LINE_MUTE_SATURATION = 0.8 -- başka oyuncunun şeridi: rengin çoğu kalır
local LINE_MUTE_LIFT = 0.3

--- Başka oyuncunun hat rengi: Style.mute'tan hafif; tonu ve doygunluğun çoğu kalır (renkli görünür, gri değil),
--- biraz açılır. Kendi hatlarından daha soluk ve ince çizilir (LineRenderer.setOther).
function Style.muteLine(color: Color3): Color3
	local grey = color.R * 0.3 + color.G * 0.59 + color.B * 0.11
	local function channel(value: number): number
		local flat = grey + (value - grey) * LINE_MUTE_SATURATION
		return math.clamp(flat + (1 - flat) * LINE_MUTE_LIFT, 0, 1)
	end
	return Color3.new(channel(color.R), channel(color.G), channel(color.B))
end

--- Hattın renk sırası (1..#Style.lines), kimliğine göre (ör. "h3" → 3): kimlikteki sayı, sayısız kimlikte
--- harflerden bir tohum. Sunucu başka oyunculara hattın rengini bu sırayla yollar (LineMap).
function Style.lineColorIndex(lineId: string): number
	local count = #Style.lines
	local digits = string.match(lineId, "%d+")
	local parsed = if digits then tonumber(digits) else nil
	if parsed and parsed < 2 ^ 53 then -- çok uzun sayı (sonsuz) harf tohumuna düşer
		return ((math.max(math.floor(parsed), 1) - 1) % count) + 1
	end
	local seed = 0
	for i = 1, #lineId do
		seed += string.byte(lineId, i) * i
	end
	return (seed % count) + 1
end

--- Hattın rengi, kimliğine göre (ör. "h3" → 3. renk): harita şeridi, otobüs ve arayüz aynı rengi gösterir.
function Style.lineColorFor(lineId: string): Color3
	return Style.lines[Style.lineColorIndex(lineId)]
end

-- Hat şeritleri: kalınlık kamera uzaklığıyla orantılı (ekranda hep aynı kalınlıkta görünür, ~7 piksel)
Style.LINE_WIDTH_MIN = 1.4 -- en yakın görünümde şerit eni (stud)
Style.LINE_WIDTH_PER_STUD = 0.0034 -- kamera uzaklığının bu kesri kadar en
Style.LINE_WIDTH_MAX = 24
Style.LINE_LIFT = 0.12 -- yol yüzeyinin bu kadar üstünde
Style.LINE_OWN_SCALE = 1.25 -- kendi hatları bu kat kalın (haritada en belirgin şey)
-- Başka oyuncuların hatları: temel enin bu kesri kadar (kendi hatlarının %44'ü), rengi Style.muteLine ile soluk
-- (hep altta çizilir)
Style.LINE_OTHER_SCALE = 0.55
Style.STOP_SIZE_PER_STUD = 0.0085 -- durak simgesinin çapı = kamera uzaklığı × bu (şeridin ~2,5 katı)
Style.STOP_SIZE_MIN = 3.4
Style.STOP_SIZE_MAX = 58
-- Dünya haritasında duraklar şehirlerdir: kamera 320–11 000 stud, simge en uzakta da ekranda aynı boyda kalır
Style.WORLD_STOP_SIZE_MIN = 6
Style.WORLD_STOP_SIZE_MAX = 110

--- Durak simgesinin çapı (stud) kamera uzaklığına göre; StopVisuals ve MapPicker aynı ölçüyü kullanır.
function Style.stopSize(distance: number, world: boolean): number
	if world then
		return math.clamp(distance * Style.STOP_SIZE_PER_STUD, Style.WORLD_STOP_SIZE_MIN, Style.WORLD_STOP_SIZE_MAX)
	end
	return math.clamp(distance * Style.STOP_SIZE_PER_STUD, Style.STOP_SIZE_MIN, Style.STOP_SIZE_MAX)
end

-- Kamera: tepeden, dik açılı, dar görüş açısı (harita gibi düz görünür). Uzaklıklar bu açıya göre: en uzakta
-- bütün şehir (≈ 5 040 stud genişlik) ekrana sığar.
Style.CAMERA_FOV = 24 -- dikey görüş açısı (derece)
Style.CAMERA_PITCH = 72 -- yataydan derece
Style.CAMERA_PITCH_MIN = 50
Style.CAMERA_PITCH_MAX = 89
Style.CAMERA_DISTANCE_MIN = 120
Style.CAMERA_DISTANCE_MAX = 6800
Style.CAMERA_DISTANCE_DEFAULT = 900
Style.CAMERA_DISTANCE_HOME = 650 -- oyuncunun garajına bakarken

-- Dünya haritası (şehirlerarası; server/World/WorldMap): aynı sade harita dili, kıta ölçeğinde. Bölgelere ait kara krem,
-- bölgelerin dışındaki kara biraz daha gri; otoyollar beyaz şerit, ana yollar ince, feribotlar denizde koyu mavi.
-- Kilitli bölgeler yalnız o oyuncunun ekranında soluk (Controllers/RegionShade).
Style.world = table.freeze({
	land = hex("#F1ECE2"),
	foreign = hex("#E2DDD3"),
	sea = hex("#BCD6E6"),
	border = hex("#BDB4A6"), -- ülke sınırı
	regionEdge = hex("#8F8779"), -- bölgenin kenarı
	motorway = hex("#FFFFFF"),
	major = hex("#FBF7EF"),
	ferry = hex("#8DB5CF"),
	urban = hex("#E4DBCB"), -- şehrin nüfusla büyüyen lekesi
	locked = hex("#D5D2CC"), -- kilitli bölgenin karası (istemci)
	lockedUrban = hex("#C9C5BE"),
})
-- Dünya haritasında kamera: bir bölge (4 000–8 300 stud) en uzakta ekrana sığar
Style.WORLD_CAMERA_DISTANCE_MIN = 320
Style.WORLD_CAMERA_DISTANCE_MAX = 11000
Style.WORLD_CAMERA_DISTANCE_DEFAULT = 3600
Style.WORLD_CAMERA_DISTANCE_HOME = 2200

-- Işık: gölgeler yumuşak ve soluk, renkler olduğu gibi görünür
Style.light = table.freeze({
	ambient = Color3.fromRGB(150, 150, 152),
	outdoorAmbient = Color3.fromRGB(170, 170, 172),
	brightness = 1.6,
	shadowSoftness = 0.9,
	clockTime = 13.5,
})

return table.freeze(Style)
