--!strict
-- Görsel dil: "neon gece şehri". Koyu lacivert kara ve gökyüzü, koyu ve hafif camgöbeği parıltılı deniz, koyu yeşil
-- parklar, koyu mor-lacivert asfalt yollar; yapılar koyu doygun renklerde, her birinin kendi neon rengi (sıcak sarı,
-- pembe, camgöbeği, menekşe) çatı kenarında ve pencere şeritlerinde yanar. Sahnenin en parlak, en okunur şeyleri
-- oyuncunun hatları (kalın neon şeritler) ve otobüsleridir. Dünya kurucusu, istemci çizimleri ve arayüz bütün renkleri
-- buradan okur (tek palet). Neon (Enum.Material.Neon) yalnız küçük parlayan ayrıntılarda kullanılır: ışık parlaması
-- (BloomEffect) yalnız onları tutar.

local function hex(value: string): Color3
	return Color3.fromHex(value)
end

local Style = {}

-- Harita zemini (gece)
Style.map = table.freeze({
	land = hex("#141B33"), -- kara (koyu lacivert)
	landEdge = hex("#1A2240"), -- kıyı şeridi
	green = hex("#123D2F"), -- park, orman (koyu yeşil)
	sand = hex("#3A3552"), -- kumsal
	water = hex("#12345C"), -- deniz (camgöbeği parıltılı)
	waterDeep = hex("#0B1E3A"), -- uzak deniz (ufuk levhaları)
	road = hex("#353D70"), -- ana yol (soğuk mor asfalt)
	roadSecondary = hex("#2B3258"),
	roadMinor = hex("#262C4E"),
	roadEdge = hex("#5A64A8"), -- köprü korkuluğu, yol kenarı
	building = hex("#2A2D55"), -- sıradan yapı (kenar halkasının blokları)
	buildingTop = hex("#34386A"), -- yapı çatısı
	buildingTall = hex("#262A4D"), -- yüksek yapı
	landmark = hex("#E8E4F5"), -- simge yapı gövdesi (ışıklandırılmış taş)
	landmarkAccent = hex("#FFC94D"), -- simge yapı ayrıntısı (altın neon)
	tree = hex("#1E5A3C"),
	treeDark = hex("#164530"),
	depot = hex("#2A2E4A"), -- garaj zemini
	depotLine = hex("#8C95C8"), -- garaj park çizgileri
	ink = hex("#3B3A40"), -- koyu yazı (açık zeminli etiketlerde)
	stop = hex("#FFFFFF"),
	glow = hex("#A9B6EC"), -- haritada açık işaret: hatsız durak halkası, önizleme şeridi, imleç
	stopCore = hex("#1B2246"), -- durak simgesinin iç dairesi (halka neon parlar)
	-- Kenar halkası (harita dışı, yalnız istemcide): uzaklaştıkça kara, yeşil ve deniz bu gece pusu tonlarına yaklaşır.
	-- Fark küçüktür (bant başına bir iki renk basamağı): ufka doğru hafif bir mor pus, çizgi gibi görünen basamak yok.
	haze = hex("#1B2240"),
	hazeGreen = hex("#163A34"),
	hazeWater = hex("#10294A"),
})

-- Neon ayrıntı renkleri: yapıların çatı kenarı ve pencere şeritleri bu kümeden tohumla seçilir (ağırlıklı: sıcak sarı
-- en sık). Simge yapıların altın süsleri, durak tabelaları ve park lambaları da buradan.
Style.neon = table.freeze({
	warm = hex("#FFC857"), -- sıcak sarı pencere
	pink = hex("#FF5EC8"),
	cyan = hex("#3EE6FF"),
	violet = hex("#9D7BFF"),
	gold = hex("#FFC94D"), -- simge yapı süsü, durak tabelası
	lamp = hex("#FFD98A"), -- park lambası, garaj lambası
	red = hex("#FF3B4E"), -- otobüs arka lambası
	white = hex("#F4F8FF"), -- otobüs farı
})
-- Yapı neonlarının çekiliş listesi (aynı renk birden çok kez: ağırlık)
Style.NEON_BUILDING = table.freeze({
	Style.neon.warm,
	Style.neon.warm,
	Style.neon.warm,
	Style.neon.cyan,
	Style.neon.cyan,
	Style.neon.pink,
	Style.neon.pink,
	Style.neon.violet,
} :: { Color3 })

-- Hat renkleri (sırayla verilir; hepsi koyu gece zemininde parlak neon ve birbirinden kolay ayrılır)
Style.lines = table.freeze({
	hex("#FF4D6D"), -- neon mercan kırmızı
	hex("#3DA5FF"), -- elektrik mavisi
	hex("#FFD23F"), -- neon sarı
	hex("#2EE88A"), -- neon yeşil
	hex("#B57BFF"), -- neon menekşe
	hex("#FF8C2E"), -- neon turuncu
	hex("#1FE0D0"), -- camgöbeği
	hex("#FF4FC3"), -- neon pembe
	hex("#DDE7FF"), -- buz beyazı
	hex("#E0A66B"), -- kehribar
	hex("#B8F03A"), -- fıstık
	hex("#7C8BFF"), -- çivit
} :: { Color3 }) -- Config.MAX_LINES (12) kadar: bir oyuncunun hatları hep ayrı renkte

--- n. hattın rengi (1'den başlar; liste biterse başa döner).
function Style.lineColor(index: number): Color3
	local count = #Style.lines
	return Style.lines[((math.max(math.floor(index), 1) - 1) % count) + 1]
end

local MUTE_SATURATION = 0.45 -- rengin doygunluğundan kalan pay
local MUTE_SINK = 0.45 -- gece zeminine (Style.map.land) doğru karıştırma oranı

--- Soluk renk: rengin tonu korunur ama doygunluğu düşer ve gece zeminine doğru kararır (başka oyuncuların hatları:
--- görünür ama kendi parlak neon hatlarının yanında açıkça ikincil kalır; kilitli bölgeler de bu dille koyulaşır).
function Style.mute(color: Color3): Color3
	local grey = color.R * 0.3 + color.G * 0.59 + color.B * 0.11
	local ground = Style.map.land
	local function channel(value: number, floor: number): number
		local flat = grey + (value - grey) * MUTE_SATURATION
		return math.clamp(flat + (floor - flat) * MUTE_SINK, 0, 1)
	end
	return Color3.new(channel(color.R, ground.R), channel(color.G, ground.G), channel(color.B, ground.B))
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
-- Başka oyuncuların hatları: kendi hatlarının bu kesri kadar ince, rengi Style.mute ile soluk (hep altta çizilir)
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
-- bütün şehir (≈ 5 040 stud genişlik) ekrana sığar. Varsayılan eğim 66°: yapıların yan yüzleri (neon pencere
-- şeritleri) de biraz görünür, alçak yapılar hatları örtmez.
Style.CAMERA_FOV = 24 -- dikey görüş açısı (derece)
Style.CAMERA_PITCH = 66 -- yataydan derece
Style.CAMERA_PITCH_MIN = 50
Style.CAMERA_PITCH_MAX = 89
Style.CAMERA_DISTANCE_MIN = 120
Style.CAMERA_DISTANCE_MAX = 6800
Style.CAMERA_DISTANCE_DEFAULT = 900
Style.CAMERA_DISTANCE_HOME = 650 -- oyuncunun garajına bakarken

-- Dünya haritası (şehirlerarası; server/World/WorldMap): aynı neon gece dili, kıta ölçeğinde. Kıyı çizgisi çizilmez:
-- deniz en koyu, her kara ondan açıkça açık (kilitli/yabancı kara denize karşı ≥ 1,2:1, açık bölge ≈ 1,45:1). Sınırlar ve
-- bölge kenarları parlamaz (düz malzeme, hat renklerinde olmayan sönük tonlar): haritada yalnız oyuncunun hatları
-- parlar. Otoyollar mor asfalt, şehir lekeleri kehribar ışık. Kilitli bölgeler yalnız o oyuncunun ekranında gri-mor
-- ve sönük (Controllers/RegionShade: kara ve leke koyulaşır, leke parlamaz).
Style.world = table.freeze({
	land = hex("#222B55"),
	foreign = hex("#1B203A"), -- bölgelerin dışındaki kara
	sea = hex("#050C1C"),
	border = hex("#3C3F7A"), -- ülke sınırı (düz, parlamaz)
	regionEdge = hex("#4C6A9A"), -- bölgenin kenarı (düz, parlamaz)
	accent = hex("#3EE6FF"), -- arayüz vurgusu: garaj tabelası yazısı, kilitli bölge hapının kenarı
	motorway = hex("#5560B0"),
	major = hex("#3A4380"),
	ferry = hex("#2C6FA8"),
	urban = hex("#A8722F"), -- şehrin nüfusla büyüyen lekesi (kehribar şehir ışığı, neon)
	locked = hex("#1D2140"), -- kilitli bölgenin karası (istemci; gri-mor)
	lockedUrban = hex("#2A2A3E"), -- kilitli bölgenin şehir lekesi (sönük)
})
-- Dünya haritasında kamera: bir bölge (4 000–8 300 stud) en uzakta ekrana sığar
Style.WORLD_CAMERA_DISTANCE_MIN = 320
Style.WORLD_CAMERA_DISTANCE_MAX = 11000
Style.WORLD_CAMERA_DISTANCE_DEFAULT = 3600
Style.WORLD_CAMERA_DISTANCE_HOME = 2200

-- Işık: hep gece. Ortam ışığı koyu mavi ama harita okunur kalır (kara siyah değil lacivert görünür); ay ışığı soluk.
-- Parlama (BloomEffect) eşiği yüksek: yalnız neon parçalar parlar. Renk düzeltmesi doygunluğu ve karşıtlığı artırır,
-- hafif soğuk ton verir. Pus açık mor; istemci yoğunluğu kamera uzaklığıyla ters orantılı tutar (yoğunluk × uzaklık =
-- hazeDepth): pus her yakınlıkta aynı kalır, varsayılan görünümler sisli görünmez.
Style.light = table.freeze({
	ambient = Color3.fromRGB(64, 70, 112),
	outdoorAmbient = Color3.fromRGB(104, 112, 170),
	brightness = 1.2,
	shadowSoftness = 0.6,
	clockTime = 21.5,
	latitude = 30,
	exposure = 0.2,
	bloomIntensity = 1,
	bloomSize = 24,
	bloomThreshold = 0.9,
	saturation = 0.25,
	contrast = 0.12, -- koyu tonlar ezilmesin diye düzeltmenin parlaklığı da biraz artar (Atmosphere)
	tint = Color3.fromRGB(232, 236, 255),
	hazeColor = Color3.fromRGB(110, 92, 170),
	hazeDecay = Color3.fromRGB(43, 35, 80),
	hazeDepth = 24, -- yoğunluk × kamera uzaklığı (120 stud'da 0,2; 900'de 0,027; dünya 3600'de 0,0067)
	hazeMin = 0.002,
	hazeMax = 0.2,
	hazeStart = 0.027, -- sunucunun kurduğu ilk yoğunluk (şehrin varsayılan görünümü, 900 stud)
	hazeHaze = 1.2,
	stars = 3000,
})

-- QA "gündüz" görünümü (yönetici paneli): aynı neon palet, daha aydınlık bir alacakaranlık. Yalnız bu istemcide.
Style.lightDay = table.freeze({
	ambient = Color3.fromRGB(120, 124, 160),
	outdoorAmbient = Color3.fromRGB(150, 156, 196),
	brightness = 2,
	clockTime = 17.6,
	bloomIntensity = 0.6,
})

return table.freeze(Style)
