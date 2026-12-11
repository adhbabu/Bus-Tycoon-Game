--!strict
-- Dünya haritasının çizimi (yalnız dünya sunucusu; Systems/World kurar, herkes aynı haritayı görür). Bütün bölgeler
-- gerçek yerlerinde, neon gece dilinde (Shared.Style.world) ve düşük parça sayısıyla:
--   Sea      : dünyanın sınırlarını (+ pay) örten deniz levhaları (en çok 2 000 stud)
--   Land     : kaba arazi ızgarası (16 stud; RegionLoader.coarseLand) açgözlü dikdörtgenlerle: bölgelere ait kara krem
--              ("Region" niteliği: bölge kimliği; istemci kilitli bölgeleri soluklaştırır), öteki kara gri
--   Borders  : ülke sınırları ince sönük menekşe çizgi; bölgenin kenarı (bölge kesimi ya da iki yakası farklı bölgede/
--              yabancı olan sınır) daha kalın sönük mavi. İkisi de parlamaz (yalnız oyuncunun hatları parlasın). Kıyılar
--              ayrıca çizilmez: deniz her karadan açıkça koyu
--   Roads    : otoyol ağı şerit şerit (Douglas–Peucker ile sadeleşmiş): ana hat otoyolları geniş mor asfalt, öteki
--              otoyollar ve ana yollar ince, feribotlar denizde mavi
--   Stops    : şehirler: nüfusla büyüyen yassı kehribar neon leke (şehir ışığı) ve "BusStop" etiketli model (StopId, StopName, StopNameEn, Waiting,
--              Region nitelikleri). Simge ve yazıyı istemci çizer (Controllers/StopVisuals), yükseklik sırası korunur
-- Parça bütçesi: ~25–30 bin (şehrin 56 bin sınırının çok altında; tests/sim/boot.luau "world" denetler).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Style = require(ReplicatedStorage.Shared.Style)
local RegionLoader = require(ReplicatedStorage.Shared.Util.RegionLoader)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Parts = require(script.Parent.Parts)

local WorldMap = {}

local SEA_TILE = 2000
local SEA_MARGIN = 1600 -- dünyanın sınırından dışarı taşan deniz
local SEA_TOP = -0.6
local LAND_TOP = 0
local SLAB = 1 -- levha kalınlığı
local MAX_CELLS = 120 -- kara dikdörtgeninin en çok hücresi (16 × 120 = 1 920 stud < 2 048)
local BORDER_WIDTH = 1.3
local EDGE_WIDTH = 2.6
local BORDER_TOP = 0.08
local BORDER_TOLERANCE = 4
local ROAD_TOP = City.ROAD_Y
local ROAD_THICK = 0.2
local TRUNK_WIDTH = 5
local MOTORWAY_WIDTH = 3.2 -- ana hat dışındaki otoyol
local MAJOR_WIDTH = 3.2
local FERRY_WIDTH = 2.2
local FERRY_TOP = SEA_TOP + 0.12
local TRUNK_TOLERANCE = 2.5
local OTHER_TOLERANCE = 5
local URBAN_MIN = 7 -- şehir lekesinin yarıçapı: ağırlık 0,1 → 7, ağırlık 1 → 22 stud
local URBAN_MAX = 22
local URBAN_TOP = 0.16
local SIDE_PROBE = 10 -- sınırın iki yakasına bakış uzaklığı

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- silindirin ekseni yukarı

local models: { [string]: Model } = {}

-- ---------------------------------------------------------------- yardımcılar

-- Bir şerit parçası: (x1, z1) → (x2, z2), üstü `top`, eni `width`; uçlar yarım en kadar uzar (dönüşlerde boşluk kalmaz)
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
	material: Enum.Material?
)
	local dx, dz = x2 - x1, z2 - z1
	local length = math.sqrt(dx * dx + dz * dz)
	if length < 0.05 then
		return
	end
	local y = top - thick / 2
	local middle = Vector3.new((x1 + x2) / 2, y, (z1 + z2) / 2)
	local frame = CFrame.lookAt(middle, middle + Vector3.new(dx, 0, dz))
	Parts.part(folder, name, Vector3.new(width, thick, length + width * 0.5), frame, color, material)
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
	material: Enum.Material?
)
	for i = 1, #xs - 1 do
		strip(folder, name, xs[i], zs[i], xs[i + 1], zs[i + 1], width, top, thick, color, material)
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

local function buildLand(folder: Folder, grid: buffer, regionIds: { [number]: string })
	local pace = Parts.pacer(50)
	for _, rect in RegionLoader.rectangles(grid, City.COLS, City.ROWS, RegionLoader.SEA, MAX_CELLS) do
		local width, depth = rect.width * City.CELL, rect.height * City.CELL
		local x = City.MIN_X + rect.column * City.CELL + width / 2
		local z = City.MIN_Z + rect.row * City.CELL + depth / 2
		local owner = regionIds[rect.value]
		local color = if owner then Style.world.land else Style.world.foreign
		local frame = CFrame.new(x, LAND_TOP - SLAB / 2, z)
		local part = Parts.part(folder, "Land", Vector3.new(width, SLAB, depth), frame, color)
		if owner then
			part:SetAttribute("Region", owner)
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
			local xs, zs = RegionLoader.simplify(line.xs, line.zs, BORDER_TOLERANCE)
			local edge = kind == 3 or isRegionEdge(grid, xs, zs)
			local width = if edge then EDGE_WIDTH else BORDER_WIDTH
			local color = if edge then Style.world.regionEdge else Style.world.border
			local name = if edge then "RegionEdge" else "Border"
			polyline(folder, name, xs, zs, width, BORDER_TOP, 0.1, color, pace)
		end
	end
end

local function buildRoads(folder: Folder, regions: { CityStore.Region })
	local pace = Parts.pacer(50)
	for _, region in regions do
		local graph = region.graph
		for _, edge in graph.edges do
			local xs: { number } = { graph.x[edge.a] }
			local zs: { number } = { graph.z[edge.a] }
			for i = 1, #edge.xs do
				table.insert(xs, edge.xs[i])
				table.insert(zs, edge.zs[i])
			end
			table.insert(xs, graph.x[edge.b])
			table.insert(zs, graph.z[edge.b])
			local class = edge.flags % 4
			local trunk = edge.flags // 16 % 2 == 1
			local sx, sz = RegionLoader.simplify(xs, zs, if trunk then TRUNK_TOLERANCE else OTHER_TOLERANCE)
			if class == 2 then
				polyline(folder, "Ferry", sx, sz, FERRY_WIDTH, FERRY_TOP, ROAD_THICK, Style.world.ferry, pace)
			elseif class == 1 then
				polyline(folder, "Major", sx, sz, MAJOR_WIDTH, ROAD_TOP - 0.02, ROAD_THICK, Style.world.major, pace)
			else
				local width = if trunk then TRUNK_WIDTH else MOTORWAY_WIDTH
				polyline(folder, "Motorway", sx, sz, width, ROAD_TOP, ROAD_THICK, Style.world.motorway, pace)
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
		Parts.shaped(model, "Urban", disc, base, Style.world.urban, Enum.PartType.Cylinder, Enum.Material.Neon)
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

--- Dünya haritasını `parent` altına kurar (WorldMap klasörü: Sea, Land, Borders, Roads; şehirler Stops klasöründe).
function WorldMap.build(parent: Instance)
	local regions = CityStore.regions()
	local grid = CityStore.worldLand()
	local regionIds: { [number]: string } = {}
	for _, region in regions do
		regionIds[1 + region.meta.order] = region.id
	end
	local root = Parts.folder(parent, "WorldMap")
	buildSea(Parts.folder(root, "Sea"))
	buildLand(Parts.folder(root, "Land"), grid, regionIds)
	buildBorders(Parts.folder(root, "Borders"), grid, regions)
	buildRoads(Parts.folder(root, "Roads"), regions)
	buildCities(Parts.folder(parent, "Stops"))
end

--- Şehrin modeli (sunucu "Waiting" niteliğini bunun üstüne yazar); bilinmeyen şehirde nil.
function WorldMap.model(stopId: string): Model?
	return models[stopId]
end

return WorldMap
