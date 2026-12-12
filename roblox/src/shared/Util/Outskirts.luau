--!strict
-- Kenar halkası: oynanan haritanın sınırının ötesinde şehir sürüyormuş gibi görünen sade, süs bir çevre.
-- Saf modül (Roblox API'si yok, hiçbir şey require etmez): CI'da düz Luau ile test edilir.
--
-- Sunucu (Systems/World) haritanın kenar profilini çıkarır (Outskirts.profile): dört kenarda kara / yeşil / deniz
-- koşuları (en dıştaki üç hücrenin çoğunluğu, 4 studluk çözünürlük), kenar boyunca 64 studluk dilimlerde yapı
-- yoğunluğu (0..3) ve sınıra değen yollar (sınıf, sınıra giriş açısı). Profil kısa bir dizgeye çevrilip (encode)
-- şehir klasörünün "Outskirts" niteliğine yazılır. İstemci (Controllers/Backdrop) dizgeyi çözer (decode) ve
-- Outskirts.layout ile parça listesine çevirir; parçaları yalnız kendi ekranında kurar.
--
-- Halka, harita dikdörtgeninin çevresinde iç içe bantlardır (uzaklık sınırdan Chebyshev ölçüsüyle). Her bantta
-- kenarın koşuları dışa doğru sürer; koşu sınırları bant bant tohumlu bir rastgele yürüyüşle kayar (kıyı çizgisi
-- dışarıda kıvrılır, düz bir çizgi olarak sürmez). Renkler uzaklıkla soluk bir pusa yaklaşır (fade 0..1; bant başına
-- en çok birkaç renk basamağı: bant sınırı görünmez). Sınıra değen yollar dışarıda kısa, giderek incelen ve zemine
-- karışan şeritlerle sürer; yolların iki yanına ve kenarın yapılı dilimlerine seyrek alçak bloklar konur, sayıları
-- uzaklıkla azalır. Bütün zarlar tohumludur: her istemcide aynı çevre kurulur.

local Outskirts = {}

Outskirts.ATTRIBUTE = "Outskirts" -- şehir klasörünün niteliği
Outskirts.VERSION = "1"
Outskirts.BLOCK_TONES = 7 -- seyrek blokların renk çeşidi sayısı (istemcinin Backdrop listesi bu kadar)

-- Kenarlar: 1 kuzey (z = minZ, dışarısı −Z), 2 güney (z = maxZ, +Z), 3 batı (x = minX, −X), 4 doğu (x = maxX, +X).
-- Kenar boyu konum ("along"): kuzey/güneyde x − minX, batı/doğuda z − minZ.
Outskirts.NORTH, Outskirts.SOUTH, Outskirts.WEST, Outskirts.EAST = 1, 2, 3, 4

-- Zemin sınıfları
Outskirts.WATER, Outskirts.LAND, Outskirts.GREEN = 0, 1, 2

export type Grid = { cols: number, rows: number, cell: number, minX: number, minZ: number }
export type Bounds = { minX: number, minZ: number, maxX: number, maxZ: number }
export type Graph = {
	nodeCount: number,
	x: { number },
	z: { number },
	edgeCount: number,
	a: { number },
	b: { number },
	flags: { number },
}
export type Run = { class: number, length: number } -- length: stud
export type Crossing = {
	side: number,
	at: number, -- yolun sınırdaki düğümünün kenar boyu konumu (stud)
	inset: number, -- düğümün sınırdan içerideki uzaklığı (stud, 0..CROSS_DEPTH)
	angle: number, -- dışa yönün kenar normalinden sapması (radyan, + kenar boyunca artan yöne)
	kind: number, -- yol sınıfı: 0 ana, 1 ara, 2 mahalle
}
export type Side = { runs: { Run }, density: { number } } -- density: kenar boyunca `step` studluk dilimler, 0..3
export type Profile = { step: number, sides: { Side }, roads: { Crossing } }
-- Kurulacak parça: kutu (merkez, boyut, dikey eksende dönüş). kind: "Land" | "Green" | "Sea" | "Road" | "Block".
-- fade: pusa yaklaşma (0..1); yol ve blokta blend: altındaki zemin rengine karışma (0..1), ground: o zeminin sınıfı;
-- tone: yolda yol sınıfı (0..2), blokta renk çeşidi (0..BLOCK_TONES − 1; istemci rengi kendi listesinden seçer).
export type Piece = {
	kind: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	yaw: number,
	fade: number,
	blend: number,
	ground: number,
	tone: number,
}
export type Layout = { pieces: { Piece }, ground: number, roads: number, blocks: number }

type Span = { class: number, from: number, to: number }
type Segment = { ax: number, az: number, bx: number, bz: number, half: number }
type Stub = {
	x: number,
	z: number,
	dirX: number,
	dirZ: number,
	width: number,
	length: number,
	travelled: number,
}

-- ---------------------------------------------------------------- profil (sunucu)
local WATER_CLASS = 6 -- CityStore arazi sınıfı: su
local PARK_CLASS, FOREST_CLASS = 3, 4
local EDGE_DEPTH = 3 -- kenar koşusu: en dıştaki bu kadar hücrenin çoğunluğu
local MIN_RUN = 24 -- bundan kısa koşu (stud) komşusuna katılır
local STEP = 64 -- yoğunluk diliminin boyu (stud)
local DENSITY_DEPTH = 64 -- yoğunluk dilimi kenardan bu kadar içeri bakar (stud)
local CROSS_DEPTH = 8 -- düğüm sınırdan en çok bu kadar içerideyse yol sınıra değmiş sayılır
local CROSS_OUTWARD = 0.5 -- yolun dışa bileşeni en az bu (normalden en çok 60°)
local CROSS_GAP = 20 -- aynı kenarda bundan yakın iki yoldan büyüğü kalır
local MAX_ROADS = 240

Outskirts.STEP = STEP

local function sideLength(grid: Grid, side: number): number
	return if side <= 2 then grid.cols else grid.rows
end

-- Kenarın `along`. hücresinden `depth` hücre içerideki hücrenin numarası (satır * sütun + sütun)
local function cellIndex(grid: Grid, side: number, along: number, depth: number): number
	local column, row = 0, 0
	if side == 1 then
		column, row = along, depth
	elseif side == 2 then
		column, row = along, grid.rows - 1 - depth
	elseif side == 3 then
		column, row = depth, along
	else
		column, row = grid.cols - 1 - depth, along
	end
	return row * grid.cols + column
end

local function edgeRuns(land: buffer, grid: Grid, side: number): { Run }
	local count = sideLength(grid, side)
	local raw: { Run } = {}
	for along = 0, count - 1 do
		local water, green = 0, 0
		for depth = 0, EDGE_DEPTH - 1 do
			local class = buffer.readu8(land, cellIndex(grid, side, along, depth))
			if class == WATER_CLASS then
				water += 1
			elseif class == PARK_CLASS or class == FOREST_CLASS then
				green += 1
			end
		end
		local class = if water * 2 > EDGE_DEPTH
			then Outskirts.WATER
			elseif green * 2 > EDGE_DEPTH - water then Outskirts.GREEN
			else Outskirts.LAND
		local last = raw[#raw]
		if last and last.class == class then
			last.length += grid.cell
		else
			table.insert(raw, { class = class, length = grid.cell })
		end
	end
	-- kısa koşular komşusuna katılır (kıyıdaki tek hücrelik pürüzler halkada uzun bir çizgi olarak sürmesin)
	local runs: { Run } = {}
	for _, run in raw do
		local last = runs[#runs]
		if last and (last.class == run.class or run.length < MIN_RUN) then
			last.length += run.length
		else
			table.insert(runs, { class = run.class, length = run.length })
		end
	end
	if #runs >= 2 and runs[1].length < MIN_RUN then
		runs[2].length += runs[1].length
		table.remove(runs, 1)
	end
	return runs
end

-- Dilimin boyu hücre: STEP'e en yakın tam hücre sayısı
local function densitySpan(grid: Grid): number
	return math.max(1, math.floor(STEP / grid.cell + 0.5))
end

local function edgeDensity(land: buffer, buildings: buffer, grid: Grid, side: number): { number }
	local count = sideLength(grid, side)
	local span = densitySpan(grid)
	local deep = math.min(math.max(1, math.floor(DENSITY_DEPTH / grid.cell)), grid.rows, grid.cols)
	local out: { number } = {}
	for first = 0, count - 1, span do
		local total, landCells, sum = 0, 0, 0
		for along = first, math.min(first + span, count) - 1 do
			for depth = 0, deep - 1 do
				local index = cellIndex(grid, side, along, depth)
				total += 1
				if buffer.readu8(land, index) ~= WATER_CLASS then
					landCells += 1
					sum += buffer.readu8(buildings, index) % 4
				end
			end
		end
		local level = 0
		if landCells * 4 >= total and landCells > 0 then
			level = math.clamp(math.floor(sum / landCells * 2 + 0.5), 0, 3)
		end
		table.insert(out, level)
	end
	return out
end

local function edgeRoads(graph: Graph, grid: Grid): { Crossing }
	local minX, minZ = grid.minX, grid.minZ
	local maxX, maxZ = minX + grid.cols * grid.cell, minZ + grid.rows * grid.cell
	local found: { Crossing } = {}
	for edge = 1, graph.edgeCount do
		local flags = graph.flags[edge]
		if flags >= 4 then
			continue -- köprü
		end
		local ends = { graph.a[edge], graph.b[edge] }
		for k = 1, 2 do
			local p, q = ends[k], ends[3 - k]
			local px, pz = graph.x[p], graph.z[p]
			local dx, dz = px - graph.x[q], pz - graph.z[q]
			local length = math.sqrt(dx * dx + dz * dz)
			if length < 2 then
				continue
			end
			dx, dz = dx / length, dz / length
			for side = 1, 4 do
				local inset, outward, tangent, at = 0, 0, 0, 0
				if side == 1 then
					inset, outward, tangent, at = pz - minZ, -dz, dx, px - minX
				elseif side == 2 then
					inset, outward, tangent, at = maxZ - pz, dz, dx, px - minX
				elseif side == 3 then
					inset, outward, tangent, at = px - minX, -dx, dz, pz - minZ
				else
					inset, outward, tangent, at = maxX - px, dx, dz, pz - minZ
				end
				if inset >= 0 and inset <= CROSS_DEPTH and outward >= CROSS_OUTWARD then
					table.insert(found, {
						side = side,
						at = at,
						inset = inset,
						angle = math.atan2(tangent, outward),
						kind = flags % 4,
					})
				end
			end
		end
	end
	table.sort(found, function(first: Crossing, second: Crossing): boolean
		if first.side ~= second.side then
			return first.side < second.side
		end
		return first.at < second.at
	end)
	local kept: { Crossing } = {}
	for _, crossing in found do
		local last = kept[#kept]
		if last and last.side == crossing.side and crossing.at - last.at < CROSS_GAP then
			if crossing.kind < last.kind then
				kept[#kept] = crossing
			end
		elseif #kept < MAX_ROADS then
			table.insert(kept, crossing)
		end
	end
	return kept
end

--- Haritanın kenar profili. land: arazi sınıfları, buildings: bina ızgarası (CityStore), graph: yol ağı.
function Outskirts.profile(land: buffer, buildings: buffer, graph: Graph, grid: Grid): Profile
	local sides: { Side } = {}
	for side = 1, 4 do
		sides[side] = { runs = edgeRuns(land, grid, side), density = edgeDensity(land, buildings, grid, side) }
	end
	return { step = densitySpan(grid) * grid.cell, sides = sides, roads = edgeRoads(graph, grid) }
end

-- ---------------------------------------------------------------- dizge
local function fixed(value: number, decimals: number): string
	local text = string.format(`%.{decimals}f`, value)
	if string.find(text, ".", 1, true) then
		text = string.gsub(string.gsub(text, "0+$", ""), "%.$", "")
	end
	return if text == "-0" then "0" else text
end

--- Profili niteliğe yazılacak dizgeye çevirir: "1|dilim|koşular|yoğunluk|…(dört kenar)…|yollar".
--- Koşu "sınıf:boy", yol "kenar,konum,içerilik,açı,sınıf"; bir dizge ~2 KB.
function Outskirts.encode(profile: Profile): string
	local fields: { string } = { Outskirts.VERSION, fixed(profile.step, 1) }
	for side = 1, 4 do
		local data = profile.sides[side]
		local runs: { string } = {}
		for _, run in data.runs do
			table.insert(runs, `{run.class}:{fixed(run.length, 1)}`)
		end
		table.insert(fields, table.concat(runs, ","))
		local digits: { string } = {}
		for _, level in data.density do
			table.insert(digits, tostring(math.clamp(math.floor(level), 0, 3)))
		end
		table.insert(fields, table.concat(digits))
	end
	local roads: { string } = {}
	for _, road in profile.roads do
		table.insert(roads, `{road.side},{fixed(road.at, 1)},{fixed(road.inset, 1)},{fixed(road.angle, 2)},{road.kind}`)
	end
	table.insert(fields, table.concat(roads, ";"))
	return table.concat(fields, "|")
end

local function finite(value: number?): boolean
	return value ~= nil and value == value and value ~= math.huge and value ~= -math.huge
end

--- Dizgeyi profile çevirir; biçim bozuksa ya da harita sınırlarıyla uyuşmuyorsa nil.
function Outskirts.decode(text: string, bounds: Bounds): Profile?
	if #text > 200000 then
		return nil
	end
	local fields = string.split(text, "|")
	if #fields ~= 11 or fields[1] ~= Outskirts.VERSION then
		return nil
	end
	local step = tonumber(fields[2])
	if not step or not finite(step) or step < 8 or step > 1024 then
		return nil
	end
	local sides: { Side } = {}
	for side = 1, 4 do
		local span = if side <= 2 then bounds.maxX - bounds.minX else bounds.maxZ - bounds.minZ
		local runs: { Run } = {}
		local total = 0
		for _, item in string.split(fields[side * 2 + 1], ",") do
			local class, length = string.match(item, "^(%d):([%d%.]+)$")
			local classValue, lengthValue = tonumber(class), tonumber(length)
			if not classValue or not finite(lengthValue) or classValue > 2 then
				return nil
			end
			local value = lengthValue :: number
			if value <= 0 then
				return nil
			end
			total += value
			table.insert(runs, { class = classValue, length = value })
		end
		if #runs == 0 or math.abs(total - span) > 1 then
			return nil
		end
		local density: { number } = {}
		local digits = fields[side * 2 + 2]
		for i = 1, #digits do
			local level = tonumber(string.sub(digits, i, i))
			if not level or level > 3 then
				return nil
			end
			table.insert(density, level)
		end
		if #density ~= math.ceil(span / step - 1e-6) then
			return nil
		end
		sides[side] = { runs = runs, density = density }
	end
	local roads: { Crossing } = {}
	if fields[11] ~= "" then
		for _, item in string.split(fields[11], ";") do
			local parts = string.split(item, ",")
			if #parts ~= 5 or #roads >= MAX_ROADS then
				return nil
			end
			local side, at, inset, angle, kind =
				tonumber(parts[1]), tonumber(parts[2]), tonumber(parts[3]), tonumber(parts[4]), tonumber(parts[5])
			if not (side and at and inset and angle and kind) then
				return nil
			end
			if not (finite(at) and finite(inset) and finite(angle)) then
				return nil
			end
			local span = if side <= 2 then bounds.maxX - bounds.minX else bounds.maxZ - bounds.minZ
			if
				side < 1
				or side > 4
				or side % 1 ~= 0
				or kind < 0
				or kind > 2
				or kind % 1 ~= 0
				or at < 0
				or at > span
				or inset < 0
				or inset > CROSS_DEPTH
				or math.abs(angle) > 1.6
			then
				return nil
			end
			table.insert(roads, { side = side, at = at, inset = inset, angle = angle, kind = kind })
		end
	end
	return { step = step, sides = sides, roads = roads }
end

-- ---------------------------------------------------------------- yerleşim (istemci)
-- Bantların sınırı (sınırdan stud). Son iki bant ufka kadar uzanan geniş pus halkasıdır (parça kenarı ≤ 2048).
local BANDS = { 0, 64, 160, 288, 448, 640, 864, 1120, 1408, 1728, 2080, 2464, 4304, 6144 }
Outskirts.BANDS = BANDS
Outskirts.REACH = BANDS[#BANDS]
local FADE_START = 160 -- bu uzaklığa kadar renkler haritadakiyle aynı
local FADE_END = 2464 -- bundan ötesi tam pus rengi
local WOBBLE = 0.6 -- koşu sınırı her bantta en çok bant kalınlığının bu katı kadar kayar …
local WOBBLE_MAX = 240 -- … ama en çok bu kadar studluk adımla (geniş pus bantlarında kıyı basamaklanmasın)
local SIMPLIFY = 0.5 -- eni sınıra uzaklığın bu katından dar kalan kara/yeşil koşusu daralıp biter …
local SIMPLIFY_WATER = 0.2 -- … deniz koşusu ise ancak bu katından darsa (deniz ufka uzanır)
local SHRINK = 0.55 -- biten koşu her bantta bu kata daralır
local MAX_PART = 2048 -- Roblox'ta bir parçanın en büyük kenarı

local GROUND_TOP = 0 -- kara ve yeşil: haritanın karasıyla aynı yükseklik
local GROUND_THICKNESS = 0.4
local SEA_TOP = -0.5 -- sunucunun denizinin (üstü −0.6) biraz üstünde
local SEA_THICKNESS = 0.08

local ROAD_WIDTHS = { 6, 4.5, 3.2 } -- yol sınıfı + 1 → haritadaki yolun eni
local ROAD_TOPS = { 0.3, 0.24, 0.18 } -- haritadaki yolun üstü (City.ROAD_Y − sınıf × 0,06)
local ROAD_SINK = 0.008 -- her parça öncekinden bu kadar alçak (üst üste binen uçlar titreşmez)
local ROAD_THICKNESS = 0.5
local ROAD_SEGMENTS = { 6, 4, 2 } -- yol sınıfı + 1 → dışarıdaki parça sayısı
local SEGMENT_FIRST = 80 -- ilk parçanın boyu; sonrakiler SEGMENT_GROW kadar uzar
local SEGMENT_GROW = 45
local ROAD_TAPER = 0.45 -- son parçada en bu kadar daralır
local ROAD_BLEND = 0.9 -- son parça zemin rengine bu kadar karışır
local ROAD_TURN = 0.5 -- parça başına en çok ± bunun yarısı radyan döner
local ROAD_RELAX = 0.7 -- sapma her parçada bu kata iner (yollar dışa doğru açılır, kenara koşut sürmez)

local MAX_BLOCKS = 700
local ROADSIDE_MAX = 300
local ROADSIDE_SLOT = 28 -- yol boyunca blok yerleri arası
local ROADSIDE_CHANCE = 0.3 -- yolun başında bir yerin dolu olma olasılığı
local ROADSIDE_DECAY = 450 -- olasılık bu uzaklıkta e'ye bölünür
local ROADSIDE_REACH = 760 -- yol boyunca bundan öteye blok konmaz
local AREA_RATE = 1 / 1600 -- en yoğun dilimde stud² başına blok (sınırın hemen dışında)
local AREA_DECAY = 300
local AREA_REACH = 900
local BLOCK_SINK = 0.3
local BLOCK_GAP = 2 -- blok ile yol kenarı arası en az
local OCCUPY = 12 -- blokların çakışma ızgarasının gözü (stud)
local ROAD_CELL = 32 -- yol parçalarının arama ızgarasının gözü (stud)

-- Tohumlu zar: tamsayı girdilerden [0, 1) (MINSTD; ara çarpımlar 2^53'ün altında kalır)
local MODULUS = 2147483647
local function dice(a: number, b: number, c: number): number
	local h = (math.floor(a) * 73856093 + math.floor(b) * 19349663 + math.floor(c) * 83492791 + 1234567) % MODULUS
	if h == 0 then
		h = 1
	end
	for _ = 1, 3 do
		h = (h * 48271) % MODULUS
	end
	return h / MODULUS
end

local function smooth(value: number): number
	local t = math.clamp(value, 0, 1)
	return t * t * (3 - 2 * t)
end

--- Sınırdan `distance` stud uzaktaki pus payı (0..1).
function Outskirts.fade(distance: number): number
	return smooth((distance - FADE_START) / (FADE_END - FADE_START))
end

-- Bir kenarın bir bandındaki koşular (kenar boyu konumla, [low, high] aralığında). `factor` kenarın koşularının
-- banttan banda taşınan en payıdır: uzakta dar kalan koşu ortasına doğru daralıp biter ve yeri komşularına kalır
-- (uzak bantlarda yalnız geniş biçimler sürer; ince şeritler ufka kadar çizgi çizgi uzanmaz, dil gibi incelir).
local function bandRuns(
	side: Side,
	drift: { { number } },
	factor: { number },
	band: number,
	low: number,
	high: number
): { Span }
	local runs = side.runs
	local count = #runs
	local from: { number }, to: { number } = {}, {}
	local cursor, at = low, 0
	for i = 1, count do
		local edge = high
		if i < count then
			at += runs[i].length
			edge = math.clamp(at + drift[i][band], cursor, high)
		end
		from[i], to[i] = cursor, edge
		cursor = edge
	end

	local near = BANDS[band]
	local alive: { number } = {}
	local widest = 1
	for i = 1, count do
		local width = to[i] - from[i]
		local share = if runs[i].class == Outskirts.WATER then SIMPLIFY_WATER else SIMPLIFY
		local f = factor[i] or 1
		if band > 1 then
			if f < 1 then
				f *= SHRINK
			elseif width < share * near then
				f = SHRINK
			end
			if f > 0 and width * f < MIN_RUN then
				f = 0
			end
		end
		factor[i] = f
		if f > 0 then
			table.insert(alive, i)
		end
		if width > to[widest] - from[widest] then
			widest = i
		end
	end
	if #alive == 0 then
		alive[1] = widest
	end

	local function shrinking(i: number): boolean
		return factor[i] > 0 and factor[i] < 1
	end
	local function core(i: number): (number, number)
		if not shrinking(i) then
			return from[i], to[i]
		end
		local middle, half = (from[i] + to[i]) / 2, (to[i] - from[i]) * factor[i] / 2
		return middle - half, middle + half
	end

	-- yaşayan koşular sırayla; aralarındaki boşluk (biten koşular, daralanın açtığı yer) daralmayana, ikisi de
	-- aynı durumdaysa ortadan bölünür
	local out: { Span } = {}
	local cut = low
	for k, i in alive do
		local nextCut = high
		local j = alive[k + 1]
		if j then
			local _, coreEnd = core(i)
			local coreStart = core(j)
			local leftShrinks, rightShrinks = shrinking(i), shrinking(j)
			nextCut = if leftShrinks and not rightShrinks
				then coreEnd
				elseif rightShrinks and not leftShrinks then coreStart
				else (coreEnd + coreStart) / 2
		end
		if nextCut > cut then
			local last = out[#out]
			if last and last.class == runs[i].class then
				last.to = nextCut
			else
				table.insert(out, { class = runs[i].class, from = cut, to = nextCut })
			end
			cut = nextCut
		end
	end
	return out
end

local function classIn(spans: { Span }, along: number): number
	for _, span in spans do
		if along < span.to then
			return span.class
		end
	end
	local last = spans[#spans]
	return if last then last.class else Outskirts.WATER
end

--- Profilden kurulacak parçalar. Parçaların hepsi harita dikdörtgeninin dışındadır (yol şeritlerinin ilk parçası,
--- haritadaki yolun ucuyla birleşsin diye sınırdaki düğümden başlar: en çok CROSS_DEPTH içeri taşar).
function Outskirts.layout(profile: Profile, bounds: Bounds): Layout
	local minX, minZ, maxX, maxZ = bounds.minX, bounds.minZ, bounds.maxX, bounds.maxZ
	local pieces: { Piece } = {}
	local bandCount = #BANDS - 1

	-- koşu sınırlarının bant bant kayması (ilk bantta 0: kıyı haritanın kenarında tam buluşur)
	local drifts: { { { number } } } = {}
	for side = 1, 4 do
		local runs = profile.sides[side].runs
		local list: { { number } } = {}
		for i = 1, #runs - 1 do
			local walk: { number } = { 0 }
			local offset = 0
			for band = 2, bandCount do
				local step = (BANDS[band + 1] - BANDS[band - 1]) / 2
				offset += (dice(side * 1000 + i, band, 11) * 2 - 1) * WOBBLE * math.min(step, WOBBLE_MAX)
				walk[band] = offset
			end
			list[i] = walk
		end
		drifts[side] = list
	end

	-- her kenarın her bandındaki koşular; kuzey/güney şeritleri köşeleri de kaplar
	local spans: { { { Span } } } = {}
	for side = 1, 4 do
		local length = if side <= 2 then maxX - minX else maxZ - minZ
		local list: { { Span } } = {}
		local factor: { number } = {}
		for band = 1, bandCount do
			local reach = if side <= 2 then BANDS[band + 1] else BANDS[band]
			list[band] = bandRuns(profile.sides[side], drifts[side], factor, band, -reach, length + reach)
		end
		spans[side] = list
	end

	-- Bir dünya noktasının harita dışındaki konumu: kenar, bant, kenar boyu konum, uzaklık (içerideyse kenar 0)
	local function locate(x: number, z: number): (number, number, number, number)
		local outX = math.max(minX - x, x - maxX, 0)
		local outZ = math.max(minZ - z, z - maxZ, 0)
		local distance = math.max(outX, outZ)
		if distance <= 0 then
			return 0, 0, 0, 0
		end
		local band = bandCount
		for k = 1, bandCount do
			if distance < BANDS[k + 1] then
				band = k
				break
			end
		end
		if outZ >= BANDS[band] and outZ > 0 then
			return if z < minZ then 1 else 2, band, x - minX, distance
		end
		return if x < minX then 3 else 4, band, z - minZ, distance
	end

	local function classAt(x: number, z: number): number
		local side, band, along = locate(x, z)
		if side == 0 then
			return -1
		end
		return classIn(spans[side][band], along)
	end

	-- ---------------------------------------------------------------- zemin bantları
	local groundCount = 0
	for side = 1, 4 do
		for band = 1, bandCount do
			local near, far = BANDS[band], BANDS[band + 1]
			local fade = Outskirts.fade((near + far) / 2)
			for _, span in spans[side][band] do
				local kind = if span.class == Outskirts.WATER
					then "Sea"
					elseif span.class == Outskirts.GREEN then "Green"
					else "Land"
				local top = if kind == "Sea" then SEA_TOP else GROUND_TOP
				local thickness = if kind == "Sea" then SEA_THICKNESS else GROUND_THICKNESS
				local pieceCount = math.ceil((span.to - span.from) / MAX_PART - 1e-9)
				local size = (span.to - span.from) / pieceCount
				for k = 0, pieceCount - 1 do
					local alongMid = span.from + (k + 0.5) * size
					local outMid = (near + far) / 2
					local x, z, sx, sz = 0, 0, 0, 0
					if side == 1 then
						x, z, sx, sz = minX + alongMid, minZ - outMid, size, far - near
					elseif side == 2 then
						x, z, sx, sz = minX + alongMid, maxZ + outMid, size, far - near
					elseif side == 3 then
						x, z, sx, sz = minX - outMid, minZ + alongMid, far - near, size
					else
						x, z, sx, sz = maxX + outMid, minZ + alongMid, far - near, size
					end
					table.insert(pieces, {
						kind = kind,
						x = x,
						y = top - thickness / 2,
						z = z,
						sx = sx,
						sy = thickness,
						sz = sz,
						yaw = 0,
						fade = fade,
						blend = 0,
						ground = span.class,
						tone = 0,
					})
					groundCount += 1
				end
			end
		end
	end

	-- ---------------------------------------------------------------- yol şeritleri
	local segmentGrid: { [number]: { Segment } } = {}
	local function gridKey(column: number, row: number): number
		return (column + 4096) * 8192 + (row + 4096)
	end
	local function index(segment: Segment)
		local reach = segment.half + 16
		local c0 = math.floor((math.min(segment.ax, segment.bx) - reach) / ROAD_CELL)
		local c1 = math.floor((math.max(segment.ax, segment.bx) + reach) / ROAD_CELL)
		local r0 = math.floor((math.min(segment.az, segment.bz) - reach) / ROAD_CELL)
		local r1 = math.floor((math.max(segment.az, segment.bz) + reach) / ROAD_CELL)
		for column = c0, c1 do
			for row = r0, r1 do
				local key = gridKey(column, row)
				local bucket = segmentGrid[key]
				if not bucket then
					bucket = {}
					segmentGrid[key] = bucket
				end
				table.insert(bucket, segment)
			end
		end
	end
	-- (x, z) noktası bir yol şeridinin kenarına `clearance` studdan yakın mı (clearance ≤ 16)
	local function nearRoad(x: number, z: number, clearance: number): boolean
		local bucket = segmentGrid[gridKey(math.floor(x / ROAD_CELL), math.floor(z / ROAD_CELL))]
		if not bucket then
			return false
		end
		for _, segment in bucket do
			local dx, dz = segment.bx - segment.ax, segment.bz - segment.az
			local lengthSq = dx * dx + dz * dz
			local t = 0
			if lengthSq > 0 then
				t = math.clamp(((x - segment.ax) * dx + (z - segment.az) * dz) / lengthSq, 0, 1)
			end
			local px, pz = segment.ax + dx * t - x, segment.az + dz * t - z
			local limit = segment.half + clearance
			if px * px + pz * pz < limit * limit then
				return true
			end
		end
		return false
	end

	local roadsides: { Stub } = {}
	local roadCount = 0
	for roadIndex, road in profile.roads do
		local side = road.side
		local normalX, normalZ, tangentX, tangentZ, startX, startZ = 0, 0, 0, 0, 0, 0
		if side == 1 then
			normalX, normalZ, tangentX, tangentZ = 0, -1, 1, 0
			startX, startZ = minX + road.at, minZ + road.inset
		elseif side == 2 then
			normalX, normalZ, tangentX, tangentZ = 0, 1, 1, 0
			startX, startZ = minX + road.at, maxZ - road.inset
		elseif side == 3 then
			normalX, normalZ, tangentX, tangentZ = -1, 0, 0, 1
			startX, startZ = minX + road.inset, minZ + road.at
		else
			normalX, normalZ, tangentX, tangentZ = 1, 0, 0, 1
			startX, startZ = maxX - road.inset, minZ + road.at
		end
		-- sınırın hemen dışı suysa (kıyıya inen yol) şerit kurulmaz
		local probe = road.inset + 6
		if classAt(startX + normalX * probe, startZ + normalZ * probe) == Outskirts.WATER then
			continue
		end
		local kind = math.clamp(road.kind, 0, 2)
		local count = ROAD_SEGMENTS[kind + 1]
		local width = ROAD_WIDTHS[kind + 1]
		local heading = math.clamp(road.angle, -1, 1)
		local x, z = startX, startZ
		local travelled = 0
		for j = 1, count do
			if j > 1 then
				heading = heading * ROAD_RELAX + (dice(roadIndex, j, 23) - 0.5) * ROAD_TURN
			end
			local dirX = normalX * math.cos(heading) + tangentX * math.sin(heading)
			local dirZ = normalZ * math.cos(heading) + tangentZ * math.sin(heading)
			local length = SEGMENT_FIRST + SEGMENT_GROW * (j - 1)
			local endX, endZ = x + dirX * length, z + dirZ * length
			if classAt(endX, endZ) == Outskirts.WATER or classAt((x + endX) / 2, (z + endZ) / 2) == Outskirts.WATER then
				break
			end
			local segmentWidth = width * (1 - ROAD_TAPER * (j - 1) / math.max(count - 1, 1))
			local overlap = if j > 1 then segmentWidth / 2 else 0 -- birleşimde öncekinin altına girer: boşluk kalmaz
			local midX = x + dirX * (length - overlap) / 2
			local midZ = z + dirZ * (length - overlap) / 2
			local _, _, _, distance = locate(midX, midZ)
			local ground = classAt(midX, midZ)
			table.insert(pieces, {
				kind = "Road",
				x = midX,
				y = ROAD_TOPS[kind + 1] - ROAD_SINK * j - ROAD_THICKNESS / 2,
				z = midZ,
				sx = segmentWidth,
				sy = ROAD_THICKNESS,
				sz = length + overlap,
				yaw = math.atan2(dirX, dirZ),
				fade = Outskirts.fade(distance),
				blend = (((j - 0.5) / count) ^ 1.2) * ROAD_BLEND,
				ground = if ground == Outskirts.GREEN then Outskirts.GREEN else Outskirts.LAND,
				tone = kind,
			})
			roadCount += 1
			index({ ax = x, az = z, bx = endX, bz = endZ, half = segmentWidth / 2 })
			if kind <= 1 then
				table.insert(roadsides, {
					x = x,
					z = z,
					dirX = dirX,
					dirZ = dirZ,
					width = segmentWidth,
					length = length,
					travelled = travelled,
				})
			end
			travelled += length
			x, z = endX, endZ
		end
	end

	-- ---------------------------------------------------------------- bloklar
	local occupied: { [number]: boolean } = {}
	local blockCount = 0
	local function outside(x: number, z: number, margin: number): boolean
		return x < minX - margin or x > maxX + margin or z < minZ - margin or z > maxZ + margin
	end
	-- Bloğu dener: bütünüyle harita dışında, karada, yola ve başka bloğa değmiyorsa ekler. halfX/halfZ: yerel
	-- eksenlerde yarı kenar; clearance: yol kenarından en az uzaklık (ortadan); seedA/seedB: zar tohumu.
	local function block(
		x: number,
		z: number,
		halfX: number,
		halfZ: number,
		yaw: number,
		clearance: number,
		seedA: number,
		seedB: number
	): boolean
		if blockCount >= MAX_BLOCKS then
			return false
		end
		local radius = math.max(halfX, halfZ)
		if not outside(x, z, radius * 1.42 + 1) or classAt(x, z) ~= Outskirts.LAND then
			return false
		end
		if nearRoad(x, z, clearance) then
			return false
		end
		local c0, c1 = math.floor((x - radius) / OCCUPY), math.floor((x + radius) / OCCUPY)
		local r0, r1 = math.floor((z - radius) / OCCUPY), math.floor((z + radius) / OCCUPY)
		for column = c0, c1 do
			for row = r0, r1 do
				if occupied[gridKey(column, row)] then
					return false
				end
			end
		end
		for column = c0, c1 do
			for row = r0, r1 do
				occupied[gridKey(column, row)] = true
			end
		end
		local _, _, _, distance = locate(x, z)
		local height = (1.4 + 2.6 * dice(seedA, seedB, 31)) * (1 - 0.55 * math.min(1, distance / 800))
		table.insert(pieces, {
			kind = "Block",
			x = x,
			y = height / 2 - BLOCK_SINK,
			z = z,
			sx = halfX * 2,
			sy = height,
			sz = halfZ * 2,
			yaw = yaw,
			fade = Outskirts.fade(distance),
			blend = math.clamp(distance / 1000, 0, 0.8),
			ground = Outskirts.LAND,
			tone = math.floor(dice(seedA, seedB, 37) * Outskirts.BLOCK_TONES) % Outskirts.BLOCK_TONES,
		})
		blockCount += 1
		return true
	end

	-- Kenarın yapılı dilimlerinin önünde: sınırdan uzaklaştıkça seyrelir (köşelerde uçtaki dilimin yarısı)
	local step = profile.step
	for side = 1, 4 do
		local density = profile.sides[side].density
		local length = if side <= 2 then maxX - minX else maxZ - minZ
		for band = 1, bandCount do
			local near, far = BANDS[band], BANDS[band + 1]
			if near >= AREA_REACH then
				break
			end
			local reach = if side <= 2 then far else near
			local mid = (near + far) / 2
			for chunk = math.floor(-reach / step), math.ceil((length + reach) / step) - 1 do
				local sample = density[math.clamp(chunk + 1, 1, #density)]
				local level = if chunk < 0 or chunk >= #density then sample * 0.5 else sample
				if level <= 0 then
					continue
				end
				local expected = level / 3 * AREA_RATE * step * (far - near) * math.exp(-mid / AREA_DECAY)
				local seedA = side * 4096 + chunk + 2048
				local count = math.floor(expected + dice(seedA, band, 53))
				for k = 1, count do
					local seedB = band * 64 + k
					local along = (chunk + dice(seedA, seedB, 59)) * step
					local out = near + (far - near) * dice(seedA, seedB, 61)
					local x, z = 0, 0
					if side == 1 then
						x, z = minX + along, minZ - out
					elseif side == 2 then
						x, z = minX + along, maxZ + out
					elseif side == 3 then
						x, z = minX - out, minZ + along
					else
						x, z = maxX + out, minZ + along
					end
					local halfX = 2.5 + 4 * dice(seedA, seedB, 67)
					local halfZ = 2.5 + 4 * dice(seedA, seedB, 71)
					local yaw = (dice(seedA, seedB, 73) - 0.5) * 0.5
					block(x, z, halfX, halfZ, yaw, math.max(halfX, halfZ) * 1.42 + BLOCK_GAP, seedA, seedB)
				end
			end
		end
	end

	-- Ana ve ara yolların iki yanında, yola hizalı: yol boyunca seyrelir
	local roadside = 0
	for stubIndex, stub in roadsides do
		local slots = math.floor(stub.length / ROADSIDE_SLOT)
		for slot = 0, slots - 1 do
			local along = (slot + 0.5) * ROADSIDE_SLOT
			local travelled = stub.travelled + along
			if travelled > ROADSIDE_REACH or roadside >= ROADSIDE_MAX then
				break
			end
			local chance = ROADSIDE_CHANCE * math.exp(-travelled / ROADSIDE_DECAY)
			for flank = -1, 1, 2 do
				local seedB = slot * 2 + (flank + 1) / 2
				if dice(stubIndex, seedB, 41) < chance then
					local halfAlong = 2.5 + 3.5 * dice(stubIndex, seedB, 43)
					local halfAcross = 2.5 + 2.5 * dice(stubIndex, seedB, 47)
					local offset = stub.width / 2 + BLOCK_GAP + 1 + halfAcross
					local x = stub.x + stub.dirX * along + stub.dirZ * offset * flank
					local z = stub.z + stub.dirZ * along - stub.dirX * offset * flank
					local yaw = math.atan2(stub.dirX, stub.dirZ)
					-- kendi yolu: blok yol kenarından BLOCK_GAP + 1 uzakta; başka yollara da en az bu kadar
					if block(x, z, halfAcross, halfAlong, yaw, halfAcross + BLOCK_GAP, stubIndex + 9000, seedB) then
						roadside += 1
					end
				end
			end
		end
	end

	return { pieces = pieces, ground = groundCount, roads = roadCount, blocks = blockCount }
end

return Outskirts
