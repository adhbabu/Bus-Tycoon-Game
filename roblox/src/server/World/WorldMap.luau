--!strict
-- Dünya haritasının çizimi (yalnız dünya sunucusu; Systems/World kurar, herkes aynı haritayı görür). Bütün bölgeler
-- gerçek yerlerinde, sakin pastel bir siyasi atlas gibi ve düşük parça sayısıyla (renkler Style.world, ışık
-- Style.worldLight):
--   Sea      : dünyanın sınırlarını (+ pay) örten deniz levhaları (en çok 2 000 stud), orta mavi
--   Coast    : kıyı boyunca açık mavi sığlık bandı ve göller (Util/WorldPaint.shallow), denizin üstünde; bandın dış
--              kenarındaki basamaklar dik üçgenlerle düz çizgiye tamamlanır ("ShallowEdge", WorldPaint.coastHull)
--   Land     : kaba arazi ızgarası (16 stud) açgözlü dikdörtgenlerle; bölgelere ait kara ülke ülke pastel tonlarda
--              (komşu iki ülke ayrı ton: WorldPaint.tints), öteki kara gri bej. Kıyının 16 stud'luk basamakları dik
--              üçgenlerle dışbükey köşelerinden geçen düz çizgiye tamamlanır ("Coast", WorldPaint.coastHull; kara ile
--              aynı renk ve yükseklik, komşu ülkelerin üçgenleri üst üste binmez); yalnız köşeden değen iki hücre
--              45° dönük küçük bir kareyle bağlanır (köşegen boğaz)
--   Borders  : ülke sınırları ince koyu çizgi; bölgenin kenarı (bölge kesimi ya da iki yakası farklı bölgede / yabancı
--              olan sınır) daha kalın ve daha koyu
--   Roads    : otoyol ağı (aynı sınıftaki kenarlar iki kollu düğümlerden geçerek birleşir, Douglas–Peucker ile
--              sadeleşir): otoyollar sıcak sarı-turuncu (ana hat geniş), ana yollar açık ve ince, feribotlar denizde
--              kesik koyu mavi. Yolların koyu kenarını yakın görünümde istemci çizer (Controllers/RoadCasing)
--   Bölgeye ait her parça (kara, kıyı üçgeni, sınır, yol, feribot, şehir lekesi) "RegionTint" etiketli, "Region"
--   (bölge) ve "BaseColor" (asıl renk) nitelikli: istemci kilitli bölgeyi soluklaştırır (Controllers/RegionShade).
--   Yollar ve feribotlar daha az soluklaşır ("Dim" niteliği, Style.ROAD_DIM): ağ kilitli bölgede de okunur.
--   Stops    : şehirler: nüfusla büyüyen yassı leke ve "BusStop" etiketli model (StopId, StopName, StopNameEn, Waiting,
--              Region nitelikleri). Simge ve yazıyı istemci çizer (Controllers/StopVisuals)
-- Katmanların üst yüzleri (stud): deniz −0,6, sığlık −0,3, feribot −0,15, kara 0, ülke sınırı 0,12, bölge kenarı
-- 0,13, şehir lekesi 0,16, ana yol 0,28, otoyol 0,3 (City.ROAD_Y). Ülke ve deniz adlarının yeri World/WorldLabels'ta.
-- Parça bütçesi: ~28 bin (şehrin 56 bin sınırının çok altında; tests/sim/world.luau denetler).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Style = require(ReplicatedStorage.Shared.Style)
local RegionLoader = require(ReplicatedStorage.Shared.Util.RegionLoader)
local WorldPaint = require(ReplicatedStorage.Shared.Util.WorldPaint)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Parts = require(script.Parent.Parts)

local WorldMap = {}

WorldMap.TINT_TAG = "RegionTint" -- kilitli bölgede soluklaşan parçalar (Region + BaseColor nitelikli)

local SEA_TILE = 2000
local SEA_MARGIN = 1600 -- dünyanın sınırından dışarı taşan deniz
local SEA_TOP = -0.6
local SHALLOW_TOP = -0.3
local LAND_TOP = 0
local SLAB = 1 -- deniz ve kara levhasının kalınlığı
local THIN = 0.2 -- sığlık levhası
local MAX_CELLS = 120 -- dikdörtgenin en çok hücresi (16 × 120 = 1 920 stud < 2 048)
local SMOOTH_COAST = true -- kıyı basamaklarını üçgenlerle düzle (kara ~5,1 bin, sığlık bandı ~2,3 bin parça)
local SMOOTH_RUN = 40 -- üçgenin dik kenarı en çok bu kadar hücre (640 stud)
local SMOOTH_DEVIATION = 1.45 -- içbükey köşe hipotenüse en çok bu kadar hücre uzak (2 × 2'lik basamak da düzlenir)
local BORDER_WIDTH = 1.6
local EDGE_WIDTH = 3.4
local BORDER_TOP = 0.12
local EDGE_TOP = 0.13
local LINE_THICK = 0.1
local BORDER_TOLERANCE = 7 -- Douglas–Peucker payı (stud); ülke tonlarının sınırı zaten 16 stud'luk basamak
local ROAD_TOP = City.ROAD_Y
local MAJOR_TOP = City.ROAD_Y - 0.02
local ROAD_THICK = 0.1
local TRUNK_WIDTH = 5
local MOTORWAY_WIDTH = 3.4 -- ana hat dışındaki otoyol
local MAJOR_WIDTH = 2.2
local FERRY_WIDTH = 2
local FERRY_TOP = -0.15 -- denizde görünür, karada kara örter
local FERRY_DASH = 14
local FERRY_GAP = 10
local TRUNK_TOLERANCE = 4.5 -- Douglas–Peucker payı (stud); en yakın görünümde de sapma ana hattın eninden az
local OTHER_TOLERANCE = 8
local URBAN_MIN = 7 -- şehir lekesinin yarıçapı: ağırlık 0,1 → 7, ağırlık 1 → 22 stud
local URBAN_MAX = 22
local URBAN_TOP = 0.16
local SIDE_PROBE = 10 -- sınırın iki yakasına bakış uzaklığı

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- silindirin ekseni yukarı

-- Haritanın boyası (World/WorldLabels okur): ızgara, kaba arazi, ülkeler ve tonlar
export type Painted = {
	grid: WorldPaint.Grid,
	coarse: buffer,
	paint: WorldPaint.Paint,
	projection: any,
}

local models: { [string]: Model } = {}
local painted: Painted? = nil

-- ---------------------------------------------------------------- yardımcılar

-- Bölgeye ait parça: istemci kilitli bölgede soluklaştırır (asıl rengi BaseColor'da; `dim` verilirse yalnız o kadar)
local function tint(part: BasePart, region: string, dim: number?)
	part:SetAttribute("Region", region)
	part:SetAttribute("BaseColor", part.Color)
	if dim then
		part:SetAttribute("Dim", dim)
	end
	CollectionService:AddTag(part, WorldMap.TINT_TAG)
end

-- Kıyı üçgeni (WorldPaint.coastHull): yatay dik üçgen, üstü `top`, kalınlığı `thick` (kama yatırılır: yerel X dik,
-- Y = u, Z = −v; kamanın dik köşesi yerel (y −, z +) kenarındadır)
local function coastWedge(
	folder: Instance,
	name: string,
	grid: WorldPaint.Grid,
	tri: WorldPaint.Tri,
	top: number,
	thick: number,
	color: Color3
): BasePart
	local px, pz, ux, uz, vx, vz, a, b = WorldPaint.triangleFrame(grid, tri)
	local u = Vector3.new(ux, 0, uz)
	local back = Vector3.new(-vx, 0, -vz)
	local centre = Vector3.new(px, top - thick / 2, pz) + u * (a / 2) - back * (b / 2)
	local frame = CFrame.fromMatrix(centre, u:Cross(back), u, back)
	return Parts.wedge(folder, name, Vector3.new(thick, a, b), frame, color)
end

-- Köşegen boğazın köprüsü (WorldPaint.coastHull): köşede 45° dönük kare levha, üstü `top`
local function coastPinch(
	folder: Instance,
	name: string,
	grid: WorldPaint.Grid,
	pinch: WorldPaint.Pinch,
	top: number,
	thick: number,
	color: Color3
): BasePart
	local x, z, side = WorldPaint.pinchFrame(grid, pinch)
	local frame = CFrame.new(x, top - thick / 2, z) * CFrame.Angles(0, math.pi / 4, 0)
	return Parts.part(folder, name, Vector3.new(side, thick, side), frame, color)
end

local function worldGrid(): WorldPaint.Grid
	return {
		minX = City.MIN_X,
		minZ = City.MIN_Z,
		cols = City.COLS,
		rows = City.ROWS,
		cell = City.CELL,
	}
end

-- Bir şerit parçası: (x1, z1) → (x2, z2), üstü `top`, eni `width`; `extend` ise uçlar çeyrek en kadar uzar (dönüşlerde
-- boşluk kalmaz)
local function strip(
	folder: Instance,
	name: string,
	x1: number,
	z1: number,
	x2: number,
	z2: number,
	width: number,
	top: number,
	thick: number,
	color: Color3,
	extend: boolean,
	region: string?,
	dim: number?
)
	local dx, dz = x2 - x1, z2 - z1
	local length = math.sqrt(dx * dx + dz * dz)
	if length < 0.05 then
		return
	end
	local y = top - thick / 2
	local middle = Vector3.new((x1 + x2) / 2, y, (z1 + z2) / 2)
	local frame = CFrame.lookAt(middle, middle + Vector3.new(dx, 0, dz))
	local long = if extend then length + width * 0.5 else length
	local part = Parts.part(folder, name, Vector3.new(width, thick, long), frame, color)
	if region then
		tint(part, region, dim)
	end
end

local function polyline(
	folder: Instance,
	name: string,
	xs: { number },
	zs: { number },
	width: number,
	top: number,
	thick: number,
	color: Color3,
	pace: () -> (),
	region: string,
	dim: number?
)
	for i = 1, #xs - 1 do
		strip(folder, name, xs[i], zs[i], xs[i + 1], zs[i + 1], width, top, thick, color, true, region, dim)
		pace()
	end
end

-- Kaba ızgarada (x, z)'nin değeri (dışarıda deniz)
local function landAt(grid: buffer, x: number, z: number): number
	local column = math.floor((x - City.MIN_X) / City.CELL)
	local row = math.floor((z - City.MIN_Z) / City.CELL)
	if column < 0 or column >= City.COLS or row < 0 or row >= City.ROWS then
		return RegionLoader.SEA
	end
	return buffer.readu8(grid, row * City.COLS + column)
end

-- ---------------------------------------------------------------- katmanlar

local function buildSea(folder: Folder)
	local minX, minZ = City.MIN_X - SEA_MARGIN, City.MIN_Z - SEA_MARGIN
	local maxX, maxZ = City.MAX_X + SEA_MARGIN, City.MAX_Z + SEA_MARGIN
	local x = minX
	while x < maxX do
		local width = math.min(SEA_TILE, maxX - x)
		local z = minZ
		while z < maxZ do
			local depth = math.min(SEA_TILE, maxZ - z)
			local centre = CFrame.new(x + width / 2, SEA_TOP - SLAB / 2, z + depth / 2)
			Parts.part(folder, "Sea", Vector3.new(width, SLAB, depth), centre, Style.world.sea)
			z += depth
		end
		x += width
	end
end

local function buildCoast(folder: Folder, shallow: buffer)
	local pace = Parts.pacer(50)
	for _, rect in RegionLoader.rectangles(shallow, City.COLS, City.ROWS, 0, MAX_CELLS) do
		local width, depth = rect.width * City.CELL, rect.height * City.CELL
		local x = City.MIN_X + rect.column * City.CELL + width / 2
		local z = City.MIN_Z + rect.row * City.CELL + depth / 2
		local frame = CFrame.new(x, SHALLOW_TOP - THIN / 2, z)
		Parts.part(folder, "Shallow", Vector3.new(width, THIN, depth), frame, Style.world.shallow)
		pace()
	end
	if not SMOOTH_COAST then
		return
	end
	-- bandın dış kenarı: basamaklar dik üçgenlerle düz çizgiye (aynı renk ve yükseklik; altı deniz)
	local grid = worldGrid()
	local tris, pinches = WorldPaint.coastHull(shallow, City.COLS, City.ROWS, SMOOTH_RUN, SMOOTH_DEVIATION)
	for _, tri in tris do
		coastWedge(folder, "ShallowEdge", grid, tri, SHALLOW_TOP, THIN, Style.world.shallow)
		pace()
	end
	for _, pinch in pinches do
		coastPinch(folder, "ShallowEdge", grid, pinch, SHALLOW_TOP, THIN, Style.world.shallow)
		pace()
	end
end

-- Anahtarın rengi ve bölgesi (yabancı karada bölge yok)
local function keyColor(key: number, regionIds: { [number]: string }): (Color3, string?)
	local foreign, order, tone = WorldPaint.keyInfo(key)
	if foreign then
		return Style.world.foreign, nil
	end
	local tints = Style.world.tints
	return tints[(tone - 1) % #tints + 1], regionIds[order]
end

local function buildLand(folder: Folder, keys: buffer, regionIds: { [number]: string })
	local pace = Parts.pacer(50)
	for _, rect in RegionLoader.rectangles(keys, City.COLS, City.ROWS, 0, MAX_CELLS) do
		local width, depth = rect.width * City.CELL, rect.height * City.CELL
		local x = City.MIN_X + rect.column * City.CELL + width / 2
		local z = City.MIN_Z + rect.row * City.CELL + depth / 2
		local color, region = keyColor(rect.value, regionIds)
		local frame = CFrame.new(x, LAND_TOP - SLAB / 2, z)
		local part = Parts.part(folder, "Land", Vector3.new(width, SLAB, depth), frame, color)
		if region then
			tint(part, region)
		end
		pace()
	end
	if not SMOOTH_COAST then
		return
	end
	-- kıyı basamakları: kara ile aynı renk ve yükseklikte dik üçgenler (WorldPaint.coastHull)
	local grid = worldGrid()
	local tris, pinches = WorldPaint.coastHull(keys, City.COLS, City.ROWS, SMOOTH_RUN, SMOOTH_DEVIATION)
	for _, tri in tris do
		local color, region = keyColor(tri.value, regionIds)
		local part = coastWedge(folder, "Coast", grid, tri, LAND_TOP, SLAB, color)
		if region then
			tint(part, region)
		end
		pace()
	end
	for _, pinch in pinches do
		local color, region = keyColor(pinch.value, regionIds)
		local part = coastPinch(folder, "Coast", grid, pinch, LAND_TOP, SLAB, color)
		if region then
			tint(part, region)
		end
		pace()
	end
end

-- Sınırın iki yakasının sahibi farklıysa (iki ayrı bölge ya da bölge / yabancı kara) bölge kenarıdır
local function isRegionEdge(grid: buffer, xs: { number }, zs: { number }): boolean
	local i = math.max(1, #xs // 2)
	local j = math.min(#xs, i + 1)
	local dx, dz = xs[j] - xs[i], zs[j] - zs[i]
	local length = math.sqrt(dx * dx + dz * dz)
	if length < 1e-3 then
		return false
	end
	local mx, mz = (xs[i] + xs[j]) / 2, (zs[i] + zs[j]) / 2
	local nx, nz = -dz / length * SIDE_PROBE, dx / length * SIDE_PROBE
	local left = landAt(grid, mx + nx, mz + nz)
	local right = landAt(grid, mx - nx, mz - nz)
	return left ~= RegionLoader.SEA and right ~= RegionLoader.SEA and left ~= right
end

local function buildBorders(folder: Folder, grid: buffer, regions: { CityStore.Region })
	local pace = Parts.pacer(50)
	for _, region in regions do
		for _, line in region.lines do
			local kind = line.kind
			-- kıyı ve göl kıyısı çizilmez; iki bölgede de bulunan sınırı küçük sıralı bölge çizer
			if kind < 2 or (kind == 2 and line.other ~= 0 and line.other < region.meta.order) then
				continue
			end
			-- çizgiyi çizen bölgenin (iki bölgenin sınırında küçük sıralı olanın) kilidiyle soluklaşır
			local xs, zs = RegionLoader.simplify(line.xs, line.zs, BORDER_TOLERANCE)
			if kind == 3 or isRegionEdge(grid, xs, zs) then
				local color = Style.world.regionEdge
				polyline(folder, "RegionEdge", xs, zs, EDGE_WIDTH, EDGE_TOP, LINE_THICK, color, pace, region.id)
			else
				local color = Style.world.border
				polyline(folder, "Border", xs, zs, BORDER_WIDTH, BORDER_TOP, LINE_THICK, color, pace, region.id)
			end
		end
	end
end

local function buildRoads(folder: Folder, regions: { CityStore.Region })
	local pace = Parts.pacer(50)
	for _, region in regions do
		for _, chain in WorldPaint.chains(region.graph) do
			local tolerance = if chain.trunk then TRUNK_TOLERANCE else OTHER_TOLERANCE
			local sx, sz = RegionLoader.simplify(chain.xs, chain.zs, tolerance)
			local id, dim = region.id, Style.ROAD_DIM
			if chain.class == 2 then
				for _, dash in WorldPaint.dashes(sx, sz, FERRY_DASH, FERRY_GAP) do
					local x1, z1, x2, z2 = dash[1], dash[2], dash[3], dash[4]
					local color = Style.world.ferry
					strip(folder, "Ferry", x1, z1, x2, z2, FERRY_WIDTH, FERRY_TOP, ROAD_THICK, color, false, id, dim)
					pace()
				end
			elseif chain.class == 1 then
				polyline(folder, "Major", sx, sz, MAJOR_WIDTH, MAJOR_TOP, ROAD_THICK, Style.world.major, pace, id, dim)
			else
				local width = if chain.trunk then TRUNK_WIDTH else MOTORWAY_WIDTH
				local color = Style.world.motorway
				polyline(folder, "Motorway", sx, sz, width, ROAD_TOP, ROAD_THICK, color, pace, id, dim)
			end
		end
	end
end

local function buildCities(folder: Folder)
	table.clear(models)
	for _, stop in City.STOPS do
		local model = Instance.new("Model")
		model.Name = stop.id
		local radius = URBAN_MIN + (URBAN_MAX - URBAN_MIN) * math.clamp((stop.weight - 0.1) / 0.9, 0, 1)
		local base = CFrame.new(stop.x, URBAN_TOP - 0.05, stop.z) * UPRIGHT
		local disc = Vector3.new(0.1, radius * 2, radius * 2)
		local urban = Parts.shaped(model, "Urban", disc, base, Style.world.urban, Enum.PartType.Cylinder)
		if stop.region and stop.region ~= "" then
			tint(urban, stop.region)
		end
		-- durak simgesinin yeri (istemci tabelayı buna göre koyar): görünmez, şehrin düğümünde
		local spot = CFrame.new(stop.x, ROAD_TOP, stop.z)
		local platform = Parts.part(model, "Platform", Vector3.new(2, 0.1, 2), spot, Style.world.urban)
		platform.Transparency = 1
		model.PrimaryPart = platform
		model:SetAttribute("StopId", stop.id)
		model:SetAttribute("StopName", stop.name)
		model:SetAttribute("StopNameEn", stop.nameEn or stop.name)
		model:SetAttribute("Region", stop.region or "")
		model:SetAttribute("Weight", stop.weight)
		model:SetAttribute("Waiting", 0)
		CollectionService:AddTag(model, "BusStop")
		model.Parent = folder
		models[stop.id] = model
	end
end

-- ---------------------------------------------------------------- API

--- Dünya haritasını `parent` altına kurar (WorldMap klasörü: Sea, Coast, Land, Borders, Roads; şehirler Stops
--- klasöründe).
function WorldMap.build(parent: Instance)
	local regions = CityStore.regions()
	local coarse = CityStore.worldLand()
	local regionIds: { [number]: string } = {}
	local sources: { WorldPaint.Source } = {}
	for _, region in regions do
		regionIds[region.meta.order] = region.id
		table.insert(sources, { meta = region.meta, land = region.land })
	end
	local grid = worldGrid()
	local paint = WorldPaint.paint(grid, coarse, sources, #Style.world.tints, Parts.pacer(4))
	local first = regions[1]
	painted = {
		grid = grid,
		coarse = coarse,
		paint = paint,
		projection = if first then (first.meta :: any).projection else nil,
	}
	local keys = WorldPaint.landKeys(grid, coarse, paint)
	local shallow = WorldPaint.shallow(grid, coarse, paint.lake)

	local root = Parts.folder(parent, "WorldMap")
	buildSea(Parts.folder(root, "Sea"))
	buildCoast(Parts.folder(root, "Coast"), shallow)
	buildLand(Parts.folder(root, "Land"), keys, regionIds)
	buildBorders(Parts.folder(root, "Borders"), coarse, regions)
	buildRoads(Parts.folder(root, "Roads"), regions)
	buildCities(Parts.folder(parent, "Stops"))
end

--- Şehrin modeli (sunucu "Waiting" niteliğini bunun üstüne yazar); bilinmeyen şehirde nil.
function WorldMap.model(stopId: string): Model?
	return models[stopId]
end

--- Haritanın boyası (kurulduktan sonra; World/WorldLabels okur). Kurulmadıysa nil.
function WorldMap.painted(): Painted?
	return painted
end

return WorldMap
