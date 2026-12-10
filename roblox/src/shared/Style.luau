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
})

-- Hat renkleri (sırayla verilir; hepsi krem zeminde ve birbirinden kolay ayrılır)
Style.lines = table.freeze({
	hex("#E8505B"), -- mercan kırmızı
	hex("#2D7DD2"), -- gök mavi
	hex("#F5B323"), -- altın sarı
	hex("#22A06B"), -- yaprak yeşil
	hex("#8E5CD9"), -- menekşe
	hex("#F07D2E"), -- turuncu
	hex("#14A3A3"), -- deniz yeşili
	hex("#D9468F"), -- pembe
	hex("#6B7A8F"), -- arduvaz
	hex("#9C6B3F"), -- kahve
} :: { Color3 })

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

-- Hat şeritleri: kalınlık kameraya göre ayarlanır (uzakta da okunur)
Style.LINE_WIDTH_MIN = 1.4 -- yakın görünümde şerit eni (stud)
Style.LINE_WIDTH_PER_STUD = 0.012 -- kamera uzaklığının bu kesri kadar en (uzaklaşınca kalınlaşır)
Style.LINE_WIDTH_MAX = 14
Style.LINE_LIFT = 0.12 -- yol yüzeyinin bu kadar üstünde
Style.STOP_RADIUS = 1.6 -- durak dairesinin yarıçapı (yakın görünüm)

-- Kamera: tepeden, neredeyse dik açılı, dar görüş açısı (harita gibi düz görünür)
Style.CAMERA_FOV = 24
Style.CAMERA_PITCH = 72 -- yataydan derece
Style.CAMERA_PITCH_MIN = 50
Style.CAMERA_PITCH_MAX = 89

-- Işık: gölgeler yumuşak ve soluk, renkler olduğu gibi görünür
Style.light = table.freeze({
	ambient = Color3.fromRGB(150, 150, 152),
	outdoorAmbient = Color3.fromRGB(170, 170, 172),
	brightness = 1.6,
	shadowSoftness = 0.9,
	clockTime = 13.5,
})

return table.freeze(Style)
