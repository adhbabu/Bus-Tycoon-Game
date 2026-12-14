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

-- Dünya haritası (şehirlerarası; server/World/WorldMap): siyasi atlas gibi sakin pastel. Bölgelere ait kara ülke ülke
-- yumuşak tonlarda (Style.world.tints; komşu iki ülke hep ayrı ton: Util/WorldPaint.tints), bölgelerin dışındaki kara gri
-- bej; deniz berrak orta mavi, kıyıda bir hücrelik açık sığlık bandı; ülke sınırı ince koyu, bölge kenarı kalın ve daha
-- koyu; otoyollar sıcak sarı-turuncu (yakında koyu kenarlı: Controllers/RoadCasing), ana yollar açık, feribotlar kesik mavi.
-- Renkler dünya sunucusunun ışığına göre seçildi (Style.worldLight, yukarı bakan yüze düşen ışık L ≈ 1,3; ACES ton
-- eşlemesi açık renkleri sıkıştırır): L 1,0–2,5 arasında hepsi ayrı okunur, hiçbir geniş yüzey beyaza yakın değil.
-- Kilitli bölgeler yalnız o oyuncunun ekranında soluk (Controllers/RegionShade: Style.dimRegion).
Style.world = table.freeze({
	sea = hex("#6F9CC8"),
	-- kıyı boyunca sığlık bandı, göller: denizden bir adım açık. Bandın dış kenarı hücre hücre basamaklı (kara kenarı
	-- üçgenlerle düzlenmiş), bu yüzden fark küçük tutuldu: kıyıyı kara kenarı çizer, bant yalnız hafif bir hale. L 2,5'te
	-- de açık ülke tonlarından ayrı kalır (ekranda L 1,3: #AED1E3, L 2,5: #D3E9F2; deniz #96C6DE / #C2E2F0).
	shallow = hex("#82ADD5"),
	-- ülke tonları (sırası Util/WorldPaint.tints'in verdiği numara): kum, şeftali, adaçayı, lavanta, gül, zeytin
	tints = table.freeze({
		hex("#E3C796"),
		hex("#EFB490"),
		hex("#B2CE95"),
		hex("#BFB3DA"),
		hex("#E5ABB6"),
		hex("#D0CF8E"),
	} :: { Color3 }),
	land = hex("#E3D9C6"), -- ülkesi bilinmeyen bölge karası (eski anahtar; ülkeler Style.world.tints ile)
	foreign = hex("#BDB6AA"), -- bölgelerin dışındaki kara (gri bej)
	border = hex("#7A7064"), -- ülke sınırı
	regionEdge = hex("#57504A"), -- bölgenin kenarı
	motorway = hex("#F59E3C"),
	motorwayCase = hex("#A3622A"), -- otoyolun koyu kenarı (yakın görünümde)
	major = hex("#F7F1E6"),
	majorCase = hex("#A89C8C"),
	ferry = hex("#3F78B4"),
	urban = hex("#E4DBCB"), -- şehrin nüfusla büyüyen lekesi, garaj sahası
	locked = hex("#D5D2CC"), -- kilitli bölge (lejant, durak simgesi; harita karası Style.dimRegion ile)
	lockedUrban = hex("#C9C5BE"),
	countryLabel = hex("#4E463E"), -- yere yatık ülke adı (Controllers/MapLabels; ışıktan etkilenmez)
	seaLabel = hex("#2D6A9F"), -- deniz adı (italik)
})
Style.COUNTRY_LABEL_TRANSPARENCY = 0.42 -- ülke adı soluk: haritanın üstünde değil "içinde" durur
Style.SEA_LABEL_TRANSPARENCY = 0.22

-- Arayüzde (ışıksız) haritanın renkleri: lejant ve küçük haritalar haritanın ekranda göründüğü rengi kullanır (yazılan
-- renk Style.worldLight ışığında ACES ton eşlemesinden geçince böyle görünür; tools/render_sim.py --device 1.3)
Style.worldUi = table.freeze({
	sea = hex("#96C6DE"),
	land = hex("#E7DEC1"),
	motorway = hex("#ECC743"),
	motorwayCase = hex("#CB8326"),
	major = hex("#ECEBE8"),
	majorCase = hex("#CEC6B8"),
	ferry = hex("#48A2D5"),
	locked = hex("#CDCAC9"),
})

local DIM_AMOUNT = 0.82 -- kilitli bölgede rengin griye çekilme oranı
local DIM_DARKEN = 0.84
local DIM_FLOOR = 0.2 -- gri hedefin tabanı: koyu renkler biraz açılır, açıklar kararır (sakin orta gri)
local DIM_COOL = 1.03 -- gri hedef çok az mavimsi: kilitli bölge yabancı karanın sıcak gri bejinden ayrılır

--- Kilitli bölgenin rengi (dünya haritası; "RegionTint" etiketli her parça, Controllers/RegionShade): rengin
--- doygunluğu gider, biraz kararır (serin, sakin gri); tonun küçük bir izi kalır (ülkeler yine ayırt edilir).
function Style.dimRegion(color: Color3): Color3
	local luma = color.R * 0.3 + color.G * 0.59 + color.B * 0.11
	local grey = DIM_FLOOR + luma * (1 - DIM_FLOOR) * 0.92
	local target = Color3.new(grey, grey, math.min(1, grey * DIM_COOL))
	local mixed = color:Lerp(target, DIM_AMOUNT)
	return Color3.new(
		math.min(1, mixed.R * DIM_DARKEN),
		math.min(1, mixed.G * DIM_DARKEN),
		math.min(1, mixed.B * DIM_DARKEN)
	)
end

-- Kilitli bölgede yollar, feribotlar (ve yakındaki koyu kenarları) karadan az soluklaşır: renk asıl renginden
-- Style.dimRegion'a yalnız bu kadar gider ("Dim" niteliği; Controllers/RegionShade). Ağ kilitli bölgede de okunur.
Style.ROAD_DIM = 0.55

-- Genel bakışta (kamera WORLD_ROAD_FAR'dan uzakta; geri dönüş WORLD_ROAD_NEAR'da) otoyollar açık ana yol rengine doğru
-- yumuşar: uzaktan sık otoyol ağı haritayı boğmasın (yalnız istemcide renk; parça eklenmez, en yakın görünüm aynı).
Style.WORLD_ROAD_FAR = 4400
Style.WORLD_ROAD_NEAR = 4000
-- 0,2: ağ telefonun ışığında (L 1,3) ve parlak ekranda (L 2,5) okunur kalır; 0,35'te L 2,5'te neredeyse kaybolur
Style.WORLD_ROAD_FAR_SOFTEN = 0.2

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

-- Dünya haritasının ışığı (yalnız dünya sunucusu; World/Atmosphere seçer). Neden ayrı: Style.light ile dünya
-- haritası telefonda bembeyaz göründü (v26, Paris ekran görüntüsü: 825 × 526 pikselin %99,2'si saf beyaz 255; garaj
-- sahası (231, 76, 60) → (255, 182, 157)). Cihaz ölçüsü: ekran sRGB = ACES(albedo_doğrusal × L) (Narkowicz:
-- x(2,51x + 0,03) / (x(2,43x + 0,59) + 0,14)); yukarı bakan yüzde L ≈ OutdoorAmbient_doğrusal + π · Brightness ·
-- sin(güneş yüksekliği). Style.light: 0,40 + π · 1,6 · 0,9 ≈ 4,9 → krem kara 252–255, kırmızı saha (252, 187, 156):
-- görüntüyle örtüşür (tools/render_sim.py --device 4.9). Şehirde binalar ve gölgeler bu parlaklığı kaldırır; düz,
-- açık renkli harita kaldırmaz. Hedef L ≈ 1,3 (yazılan renkler aşağı yukarı yazıldığı gibi; L 1,0–2,5 arasında palet
-- okunur): OutdoorAmbient (185, 185, 188) → doğrusal 0,49; Brightness 0,28 → π · 0,28 · 0,9 ≈ 0,79; L ≈ 1,28.
-- Pozlama yerine ortamın payı artırıldı: gölgedeki yüz L ≈ 0,49 (aydınlığın %38'i; şehirde %8) — gölgeler yumuşak.
-- Saat ve enlem şehirle aynı (DayNight saati tutar): güneşin yüksekliği, yani ölçü değişmez.
Style.worldLight = table.freeze({
	ambient = Color3.fromRGB(140, 140, 144),
	outdoorAmbient = Color3.fromRGB(185, 185, 188),
	brightness = 0.28,
	shadowSoftness = 0.9,
	clockTime = 13.5,
})

return table.freeze(Style)
