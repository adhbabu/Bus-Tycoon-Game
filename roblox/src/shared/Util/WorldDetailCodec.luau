--!strict
-- Dünya haritasının doğa ayrıntısı (nehirler, göller, ormanlar, yükselti renk kuşakları, kar) verisinin çözücüsü,
-- renkleri ve göl üçgenlerinin geometrisi. Saf: Roblox API'si yok, CI'da düz Luau ile test edilir.
-- Veri server/RegionData/<Bölge>/Detail1, Detail2, … (base64 parçaları; CityCodec.decode ile buffer'a çözülür);
-- üreticisi ve biçimin tam tarifi roblox/tools/build_world_detail.py. Çizimi server/World/WorldDetail kurar.
--
-- Biçim (küçük sonlu): "WDT1", u8 sürüm, u8 hücre (16), i32 minX, i32 minZ, u16 sütun, u16 satır, u32 toplam bayt
--   kümeler : u16 K, K × (u8 sınıf, u16 sütun, u16 satır, u8 en, u8 boy)       kaba hücre biriminde dikdörtgen
--   göller  : u16 T, T × 3 × (u16 qx, u16 qz)                                  üçgen, çeyrek stud (x = minX + qx/4)
--   nehirler: u16 R, R × (u16 k, k × (u16 qx, u16 qz, u8 en·20))               kırık çizgi, noktada en (stud)
--
-- Katmanlar ve üst yükseklikleri (dünya haritasının ortak sözleşmesi; hepsi 0,1 kalınlığında yassı levha):
--   Forest 0,03 · Relief 0,05 · Snow 0,06 · Lakes 0,08 · Rivers 0,09

export type Rect = { class: number, column: number, row: number, width: number, height: number }
export type River = { xs: { number }, zs: { number }, widths: { number } }
export type Detail = {
	cell: number,
	minX: number,
	minZ: number,
	cols: number,
	rows: number,
	rects: { Rect },
	triangles: { { number } }, -- x1, z1, x2, z2, x3, z3 (stud)
	rivers: { River },
}
export type RGB = { number } -- r, g, b (0..1)
export type Palette = { classes: { [number]: RGB }, lake: RGB, river: RGB }
-- Kama parçası: merkez, boyut ve dönüşün sütunları (yerel X, Y, Z eksenleri dünya yönünde)
export type Wedge = {
	position: { number },
	size: { number },
	right: { number },
	up: { number },
	back: { number },
}

local WorldDetailCodec = {}

WorldDetailCodec.SIGNATURE = "WDT1"
WorldDetailCodec.VERSION = 1
WorldDetailCodec.HEADER = 22 -- bayt
WorldDetailCodec.CELL = 16 -- dünya haritasının kaba arazi ızgarası (RegionLoader.COARSE)
WorldDetailCodec.MAX_RECT = 120 -- kaba hücre: 120 × 16 = 1 920 stud < 2 048 (Roblox parça sınırı)
WorldDetailCodec.BUDGET = 12000 -- beş bölgenin toplam parça sınırı
WorldDetailCodec.THICK = 0.1 -- levha kalınlığı
WorldDetailCodec.LAYERS = table.freeze({ "Forest", "Relief", "Snow", "Lakes", "Rivers" })
WorldDetailCodec.TOPS =
	table.freeze({ Forest = 0.03, Relief = 0.05, Snow = 0.06, Lakes = 0.08, Rivers = 0.09 }) :: { [string]: number }
WorldDetailCodec.MAX_TOP = 0.1 -- ayrıntının hiçbir parçası bundan yükseğe çıkmaz (sınırlar, şehirler, yollar üstte)

-- Küme sınıfları
WorldDetailCodec.FOREST_BROAD = 1 -- yaprak döken orman
WorldDetailCodec.FOREST_CONIFER = 2 -- iğne yapraklı orman
WorldDetailCodec.RELIEF0 = 10 -- 10 + 3·(kuşak − 1) + gölge: çıplak yükselti kuşağı 1…5
WorldDetailCodec.WOODED0 = 30 -- 30 + 3·(kuşak − 1) + gölge: ormanlı yükselti kuşağı 1…3
WorldDetailCodec.SNOW = 50
WorldDetailCodec.BANDS = 5
WorldDetailCodec.WOODED_BANDS = 3
WorldDetailCodec.SHADE_DARK = 0 -- güneydoğuya bakan yamaç
WorldDetailCodec.SHADE_FLAT = 1
WorldDetailCodec.SHADE_LIGHT = 2 -- kuzeybatıya bakan yamaç (ışık kuzeybatıdan)

-- Renkler (build_world_detail.py'deki palette() ile aynı; değişirse ikisi birlikte). Ormanlar ve nehirler kara/deniz
-- renginden türer: Style.world değişince ayrıntı da uyar. Sakin, pastel "maket" dili: parlak ya da koyu renk yok;
-- tonlar cihazın parlak ışığında (ACES, ~1,3 pozlama) da seçilecek kadar doygun.
local FOREST_COLORS = { "#8DB878", "#6F9C80" } -- sınıf 1 yaprak döken, 2 iğne yapraklı
local FOREST_T = { 0.7, 0.72 } -- kara renginden bu renge doğru karışım payı
local BAND_COLORS = { "#DED6BA", "#D1C4A3", "#C4B391", "#B5A386", "#A89884" } -- 500 m'den doruklara
local LIGHT, LIGHT_T = "#FFFFFF", 0.34
local DARK, DARK_T = "#5C5046", 0.2
local SNOW_COLOR = "#EEF3F9"
local WOODED_MIX = { 0.25, 0.4, 0.55 } -- ormanlı yükseltide kuşak renginin payı (yükseldikçe yeşil solar)
local RIVER_TINT, RIVER_T = "#5C8DB8", 0.62

--- Sınıfın katmanı ("Forest", "Relief", "Snow"); bilinmeyen sınıfta nil.
function WorldDetailCodec.layer(class: number): string?
	local relief0, wooded0 = WorldDetailCodec.RELIEF0, WorldDetailCodec.WOODED0
	if class == WorldDetailCodec.FOREST_BROAD or class == WorldDetailCodec.FOREST_CONIFER then
		return "Forest"
	elseif class == WorldDetailCodec.SNOW then
		return "Snow"
	elseif class >= relief0 and class < relief0 + 3 * WorldDetailCodec.BANDS then
		return "Relief"
	elseif class >= wooded0 and class < wooded0 + 3 * WorldDetailCodec.WOODED_BANDS then
		return "Relief"
	end
	return nil
end

--- Veriyi çözer. Bozuk veride (imza, sürüm, boy, taşan dikdörtgen) hata verir.
function WorldDetailCodec.decode(data: buffer): Detail
	local size = buffer.len(data)
	assert(size >= WorldDetailCodec.HEADER, "doğa ayrıntısı: veri kısa")
	assert(buffer.readstring(data, 0, 4) == WorldDetailCodec.SIGNATURE, "doğa ayrıntısı: imza")
	assert(buffer.readu8(data, 4) == WorldDetailCodec.VERSION, "doğa ayrıntısı: sürüm")
	assert(buffer.readu32(data, 18) == size, "doğa ayrıntısı: boy")
	local cell = buffer.readu8(data, 5)
	local minX, minZ = buffer.readi32(data, 6), buffer.readi32(data, 10)
	local cols, rows = buffer.readu16(data, 14), buffer.readu16(data, 16)
	local at = WorldDetailCodec.HEADER

	local rectCount = buffer.readu16(data, at)
	at += 2
	local rects: { Rect } = table.create(rectCount)
	for i = 1, rectCount do
		local rect = {
			class = buffer.readu8(data, at),
			column = buffer.readu16(data, at + 1),
			row = buffer.readu16(data, at + 3),
			width = buffer.readu8(data, at + 5),
			height = buffer.readu8(data, at + 6),
		}
		local fits = rect.column + rect.width <= cols and rect.row + rect.height <= rows
		assert(rect.width >= 1 and rect.height >= 1 and fits, "doğa ayrıntısı: dikdörtgen taşıyor")
		rects[i] = rect
		at += 7
	end

	local triangleCount = buffer.readu16(data, at)
	at += 2
	local triangles: { { number } } = table.create(triangleCount)
	for i = 1, triangleCount do
		local triangle: { number } = table.create(6)
		for k = 0, 2 do
			triangle[2 * k + 1] = minX + buffer.readu16(data, at) / 4
			triangle[2 * k + 2] = minZ + buffer.readu16(data, at + 2) / 4
			at += 4
		end
		triangles[i] = triangle
	end

	local riverCount = buffer.readu16(data, at)
	at += 2
	local rivers: { River } = table.create(riverCount)
	for i = 1, riverCount do
		local count = buffer.readu16(data, at)
		at += 2
		local xs: { number }, zs: { number }, widths: { number } =
			table.create(count), table.create(count), table.create(count)
		for k = 1, count do
			xs[k] = minX + buffer.readu16(data, at) / 4
			zs[k] = minZ + buffer.readu16(data, at + 2) / 4
			widths[k] = buffer.readu8(data, at + 4) / 20
			at += 5
		end
		rivers[i] = { xs = xs, zs = zs, widths = widths }
	end
	assert(at == size, "doğa ayrıntısı: artık bayt")
	return {
		cell = cell,
		minX = minX,
		minZ = minZ,
		cols = cols,
		rows = rows,
		rects = rects,
		triangles = triangles,
		rivers = rivers,
	}
end

--- Katman başına parça sayısı ve toplam: bir küme bir parça, bir göl üçgeni iki kama, nehrin iki noktası arası
--- bir şerit.
function WorldDetailCodec.partCounts(detail: Detail): ({ [string]: number }, number)
	local counts: { [string]: number } = { Forest = 0, Relief = 0, Snow = 0, Lakes = 0, Rivers = 0 }
	for _, rect in detail.rects do
		local layer = WorldDetailCodec.layer(rect.class)
		if layer then
			counts[layer] += 1
		end
	end
	counts.Lakes = 2 * #detail.triangles
	for _, river in detail.rivers do
		counts.Rivers += math.max(0, #river.xs - 1)
	end
	local total = 0
	for _, count in counts do
		total += count
	end
	return counts, total
end

-- ---------------------------------------------------------------- renkler

--- "#RRGGBB" → {r, g, b} (0..1).
function WorldDetailCodec.rgb(text: string): RGB
	local hex = string.gsub(text, "#", "")
	return {
		(tonumber(string.sub(hex, 1, 2), 16) or 0) / 255,
		(tonumber(string.sub(hex, 3, 4), 16) or 0) / 255,
		(tonumber(string.sub(hex, 5, 6), 16) or 0) / 255,
	}
end

local function lerp(a: RGB, b: RGB, t: number): RGB
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

--- Bütün sınıfların, gölün ve nehrin rengi; kara ve deniz rengi Style.world'den ({r, g, b}).
function WorldDetailCodec.palette(land: RGB, sea: RGB): Palette
	local classes: { [number]: RGB } = {}
	for class = 1, #FOREST_COLORS do
		classes[class] = lerp(land, WorldDetailCodec.rgb(FOREST_COLORS[class]), FOREST_T[class])
	end
	local dark, light = WorldDetailCodec.rgb(DARK), WorldDetailCodec.rgb(LIGHT)
	local green = lerp(classes[WorldDetailCodec.FOREST_BROAD], classes[WorldDetailCodec.FOREST_CONIFER], 0.5)
	local function shades(base: number, flat: RGB)
		classes[base + WorldDetailCodec.SHADE_DARK] = lerp(flat, dark, DARK_T)
		classes[base + WorldDetailCodec.SHADE_FLAT] = flat
		classes[base + WorldDetailCodec.SHADE_LIGHT] = lerp(flat, light, LIGHT_T)
	end
	for band = 1, WorldDetailCodec.BANDS do
		local flat = WorldDetailCodec.rgb(BAND_COLORS[band])
		shades(WorldDetailCodec.RELIEF0 + 3 * (band - 1), flat)
		if band <= WorldDetailCodec.WOODED_BANDS then
			shades(WorldDetailCodec.WOODED0 + 3 * (band - 1), lerp(green, flat, WOODED_MIX[band]))
		end
	end
	classes[WorldDetailCodec.SNOW] = WorldDetailCodec.rgb(SNOW_COLOR)
	return {
		classes = classes,
		lake = { sea[1], sea[2], sea[3] }, -- göl denizle aynı: kaba ızgaranın göl delikleriyle birleşir
		river = lerp(sea, WorldDetailCodec.rgb(RIVER_TINT), RIVER_T),
	}
end

-- ---------------------------------------------------------------- göl üçgenleri

local function sub(a: { number }, b: { number }): { number }
	return { a[1] - b[1], a[2] - b[2], a[3] - b[3] }
end

local function dot(a: { number }, b: { number }): number
	return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end

local function cross(a: { number }, b: { number }): { number }
	return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

local function unit(a: { number }): { number }?
	local length = math.sqrt(dot(a, a))
	if length < 1e-9 then
		return nil
	end
	return { a[1] / length, a[2] / length, a[3] / length }
end

local function negate(a: { number }): { number }
	return { -a[1], -a[2], -a[3] }
end

--- Yatay düzlemdeki üçgeni iki kama parçasıyla örter (kama kalınlığı THICK, düzleme dik; merkezleri y'de).
--- En uzun kenar karşısındaki köşeden inen dik üçgeni ikiye böler. Dejenere üçgende boş liste.
function WorldDetailCodec.wedges(
	x1: number,
	z1: number,
	x2: number,
	z2: number,
	x3: number,
	z3: number,
	y: number
): { Wedge }
	local a, b, c = { x1, y, z1 }, { x2, y, z2 }, { x3, y, z3 }
	local ab, ac, bc = sub(b, a), sub(c, a), sub(c, b)
	local abd, acd, bcd = dot(ab, ab), dot(ac, ac), dot(bc, bc)
	-- bc en uzun kenar olsun (a karşı köşe)
	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end
	ab, ac, bc = sub(b, a), sub(c, a), sub(c, b)
	local right = unit(cross(ac, ab))
	if not right then
		return {}
	end
	local up = unit(cross(bc, right))
	local back = unit(bc)
	if not up or not back then
		return {}
	end
	local height = math.abs(dot(ab, up))
	local thick = WorldDetailCodec.THICK
	return {
		{
			position = { (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, (a[3] + b[3]) / 2 },
			size = { thick, height, math.abs(dot(ab, back)) },
			right = right,
			up = up,
			back = back,
		},
		{
			position = { (a[1] + c[1]) / 2, (a[2] + c[2]) / 2, (a[3] + c[3]) / 2 },
			size = { thick, height, math.abs(dot(ac, back)) },
			right = negate(right),
			up = up,
			back = negate(back),
		},
	}
end

return WorldDetailCodec
