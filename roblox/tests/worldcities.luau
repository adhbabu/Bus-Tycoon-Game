--!strict
-- Dünya haritasının şehirleri (Util/WorldCities; veri server/RegionData/<Bölge>/Cities<n>, üreten
-- tools/build_world_cities.py). tests/run.luau çağırır. Denetimler: elle kurulmuş küçük veriyle biçimin gidiş-dönüşü ve
-- bozuk veriye hata; her bölgenin verisi çözülür; izler bölge ızgarasında; bloklar 1–6 stud, durak dairesinin dışında,
-- simgenin halkasında alçak, otoyolların (ham çizgi, şerit eni) dışında; maketler bölgenin şehrinde, 10–60 parça,
-- 6–14,5 stud; parça bütçesi 5 000; Avrupa en ayrıntılısı.

local Cities = require("../src/shared/Cities")
local CityCodec = require("../src/shared/Util/CityCodec")
local RegionLoader = require("../src/shared/Util/RegionLoader")
local WorldCities = require("../src/shared/Util/WorldCities")

type Check = (name: string, condition: boolean, detail: string?) -> ()

local MAX_MODULES = 8
local BUDGET = 5000
local STOP_CLEAR = 10 -- durak simgesinin boş dairesi (stud)
local LOW_RING = 18 -- bu yarıçapın içinde bloklar simgenin (y = 1,2) altında
local QUANT = 0.3 -- çeyrek stud'luk konum yuvarlamasının payı
-- World/WorldMap şerit enleri: ana hat otoyolu, öteki otoyol / ana yol, feribot
local TRUNK_WIDTH, OTHER_WIDTH, FERRY_WIDTH = 5, 3.2, 2.2

local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

local function chunksOf(folder: string): { string }
	local list: { string } = {}
	for i = 1, MAX_MODULES do
		local ok, value = pcall(function(): any
			return (require :: any)(`../src/server/RegionData/{folder}/{WorldCities.PREFIX}{i}`)
		end)
		if not ok or type(value) ~= "string" then
			break
		end
		table.insert(list, value)
	end
	return list
end

-- Küçük bir buffer yazıcısı (gidiş-dönüş denemesi için)
local function writer()
	local bytes: { number } = {}
	local self = {}
	function self.u8(v: number)
		table.insert(bytes, v % 256)
	end
	function self.u16(v: number)
		self.u8(v % 256)
		self.u8(v // 256)
	end
	function self.i16(v: number)
		self.u16(if v < 0 then v + 65536 else v)
	end
	function self.text(s: string)
		self.u8(#s)
		for i = 1, #s do
			self.u8(string.byte(s, i))
		end
	end
	function self.buffer(): buffer
		local out = buffer.create(#bytes)
		for i, v in bytes do
			buffer.writeu8(out, i - 1, v)
		end
		return out
	end
	return self
end

-- Bir parçanın (dönmüş kutu) en yüksek noktası. Dönüş Ry · Rx · Rz; Y satırı:
-- (cos rx · sin rz, cos rx · cos rz, −sin rx)
local function primTop(prim: WorldCities.Prim): number
	local rx, rz = math.rad(prim.rx), math.rad(prim.rz)
	local a = math.abs(math.cos(rx) * math.sin(rz)) * prim.sizeX
	local b = math.abs(math.cos(rx) * math.cos(rz)) * prim.sizeY
	local c = math.abs(math.sin(rx)) * prim.sizeZ
	return prim.y + (a + b + c) / 2
end

-- Bloğun yerdeki izinden örnek noktalar (köşeler, kenar ortaları, orta)
local function blockPoints(block: WorldCities.Block): { { number } }
	local yaw = math.rad(block.yaw)
	local c, s = math.cos(yaw), math.sin(yaw)
	local points = {}
	for _, u in { -0.5, 0, 0.5 } do
		for _, v in { -0.5, 0, 0.5 } do
			local lx, lz = u * block.width, v * block.depth
			table.insert(points, { block.x + c * lx + s * lz, block.z - s * lx + c * lz })
		end
	end
	return points
end

-- Otoyolların ham çizgileri: 32 stud'luk ızgarada parçalar (ax, az, bx, bz, yarım en)
local ROAD_GRID = 32
local function roadIndex(graph: RegionLoader.Graph): { [number]: { { number } } }
	local index: { [number]: { { number } } } = {}
	local function add(ax: number, az: number, bx: number, bz: number, half: number)
		local item = { ax, az, bx, bz, half }
		local reach = half + 1
		local gx0 = math.floor((math.min(ax, bx) - reach) / ROAD_GRID)
		local gx1 = math.floor((math.max(ax, bx) + reach) / ROAD_GRID)
		local gz0 = math.floor((math.min(az, bz) - reach) / ROAD_GRID)
		local gz1 = math.floor((math.max(az, bz) + reach) / ROAD_GRID)
		for gx = gx0, gx1 do
			for gz = gz0, gz1 do
				local key = gx * 100003 + gz
				local list = index[key]
				if not list then
					list = {}
					index[key] = list
				end
				table.insert(list, item)
			end
		end
	end
	for _, edge in graph.edges do
		local class = edge.flags % 4
		local trunk = (edge.flags // 16) % 2 == 1
		local width = if class == 2 then FERRY_WIDTH elseif class == 1 or not trunk then OTHER_WIDTH else TRUNK_WIDTH
		local xs = { graph.x[edge.a] }
		local zs = { graph.z[edge.a] }
		for i = 1, #edge.xs do
			table.insert(xs, edge.xs[i])
			table.insert(zs, edge.zs[i])
		end
		table.insert(xs, graph.x[edge.b])
		table.insert(zs, graph.z[edge.b])
		for i = 1, #xs - 1 do
			add(xs[i], zs[i], xs[i + 1], zs[i + 1], width / 2)
		end
	end
	return index
end

-- Noktanın en yakın şeridin kenarına uzaklığı (şeridin içinde negatif)
local function roadClearance(index: { [number]: { { number } } }, x: number, z: number): number
	local best = math.huge
	local list = index[math.floor(x / ROAD_GRID) * 100003 + math.floor(z / ROAD_GRID)]
	if not list then
		return best
	end
	for _, seg in list do
		local ax, az, bx, bz, half = seg[1], seg[2], seg[3], seg[4], seg[5]
		local dx, dz = bx - ax, bz - az
		local length2 = dx * dx + dz * dz
		local t = if length2 > 0 then math.clamp(((x - ax) * dx + (z - az) * dz) / length2, 0, 1) else 0
		local d = math.sqrt((x - ax - t * dx) ^ 2 + (z - az - t * dz) ^ 2) - half
		if d < best then
			best = d
		end
	end
	return best
end

return function(check: Check)
	-- ------------------------------------------------ biçim: elle kurulmuş küçük veri
	do
		local w = writer()
		w.u8(1) -- sürüm
		w.u16(1) -- bir iz
		w.u16(3)
		w.u16(5)
		w.u8(2)
		w.u8(4)
		w.u8(2) -- palet
		w.u8(200)
		w.u8(100)
		w.u8(50)
		w.u8(10)
		w.u8(20)
		w.u8(30)
		w.u16(1) -- bir blok
		w.u16(40) -- qx: 10 stud
		w.u16(81) -- qz: 20,25 stud
		w.u8(24) -- en 3
		w.u8(20) -- derinlik 2,5
		w.u8(36) -- boy 4,5
		w.u8(64) -- dönüş 45°
		w.u8(1) -- ikinci renk
		w.u8(1) -- bir maket
		w.text("paris")
		w.text("paris_eiffel")
		w.text("Eyfel")
		w.text("Eiffel")
		w.u16(400) -- 100 stud
		w.u16(8) -- 2 stud
		w.u16(9000) -- 90°
		w.u16(1) -- bir parça
		w.u8(2 + 128) -- silindir, gölgeli
		w.u8(0)
		w.i16(-64)
		w.i16(320)
		w.i16(128)
		w.u16(640)
		w.u16(64)
		w.u16(96)
		w.i16(-4500)
		w.i16(1000)
		w.i16(9000)
		local data = WorldCities.decode(w.buffer(), -800, 1600)
		local rect = data.rects[1]
		check(
			"world cities: rect decoded",
			#data.rects == 1
				and rect.column == 3
				and rect.row == 5
				and rect.width == 2
				and rect.height == 4
				and near(rect.x, -800 + 4 * 8)
				and near(rect.z, 1600 + 7 * 8)
				and rect.sizeX == 16
				and rect.sizeZ == 32
		)
		check(
			"world cities: palette decoded",
			#data.palette == 2 and data.palette[1][1] == 200 and data.palette[2][3] == 30
		)
		local block = data.blocks[1]
		check(
			"world cities: block decoded",
			#data.blocks == 1
				and near(block.x, -790)
				and near(block.z, 1620.25)
				and near(block.width, 3)
				and near(block.depth, 2.5)
				and near(block.height, 4.5)
				and near(block.yaw, 45)
				and block.color == 2
		)
		local landmark = data.landmarks[1]
		local prim = landmark and landmark.prims[1]
		check(
			"world cities: landmark decoded",
			landmark ~= nil
				and landmark.city == "paris"
				and landmark.id == "paris_eiffel"
				and landmark.nameTr == "Eyfel"
				and landmark.nameEn == "Eiffel"
				and near(landmark.x, -700)
				and near(landmark.z, 1602)
				and near(landmark.yaw, 90)
				and #landmark.prims == 1
		)
		check(
			"world cities: prim decoded",
			prim ~= nil
				and prim.shape == WorldCities.SHAPE_CYLINDER
				and prim.shadow
				and prim.color == 1
				and near(prim.x, -1)
				and near(prim.y, 5)
				and near(prim.z, 2)
				and near(prim.sizeX, 10)
				and near(prim.sizeY, 1)
				and near(prim.sizeZ, 1.5)
				and near(prim.rx, -45)
				and near(prim.ry, 10)
				and near(prim.rz, 90)
		)
		check("world cities: part count", WorldCities.partCount(data) == 3)
		-- yaw 90: yerel +X dünyada −Z'ye, yerel +Z dünyada +X'e
		local x1, y1, z1 = WorldCities.placeLocal(landmark, 1, 2, 0)
		local x2, _, z2 = WorldCities.placeLocal(landmark, 0, 0, 1)
		check(
			"world cities: local → world (yaw)",
			near(x1, -700)
				and near(z1, 1601)
				and near(y1, WorldCities.BLOCK_BASE + 2)
				and near(x2, -699)
				and near(z2, 1602),
			`{x1},{z1} {x2},{z2}`
		)
		-- bozuk veri: sürüm ve boy
		local bad = buffer.create(1)
		buffer.writeu8(bad, 0, 9)
		check("world cities: wrong version rejected", not pcall(WorldCities.decode, bad, 0, 0))
		local w2 = writer()
		w2.u8(1)
		w2.u16(0)
		w2.u8(0)
		w2.u16(0)
		w2.u8(0)
		w2.u8(7) -- fazladan bayt
		check("world cities: trailing bytes rejected", not pcall(WorldCities.decode, w2.buffer(), 0, 0))
		local empty = writer()
		empty.u8(1)
		empty.u16(0)
		empty.u8(0)
		empty.u16(0)
		empty.u8(0)
		check("world cities: empty data", WorldCities.partCount(WorldCities.decode(empty.buffer(), 0, 0)) == 0)
	end

	-- ------------------------------------------------ bölgelerin verisi
	local total = 0
	local perRegion: { [string]: number } = {}
	local landmarkIds: { [string]: boolean } = {}
	local landmarkCount = 0
	for _, region in Cities.REGIONS do
		local id = region.id
		local root = `../src/server/RegionData/{region.folder}/`
		local meta = (require :: any)(root .. "Meta") :: RegionLoader.Meta
		local chunks = chunksOf(region.folder)
		check(`world cities {id}: data modules`, #chunks >= 1, `{#chunks}`)
		if #chunks == 0 then
			continue
		end
		local ok, result = pcall(WorldCities.decode, CityCodec.decode(chunks), meta.minX, meta.minZ)
		check(`world cities {id}: decodes`, ok, if ok then nil else tostring(result))
		if not ok then
			continue
		end
		local data = result :: WorldCities.Data
		local parts = WorldCities.partCount(data)
		perRegion[id] = parts
		total += parts
		check(`world cities {id}: has footprints, blocks`, #data.rects > 0 and #data.blocks > 0)

		local rectsInside = true
		for _, rect in data.rects do
			local outside = rect.column + rect.width > meta.cols or rect.row + rect.height > meta.rows
			if rect.width < 1 or rect.height < 1 or outside then
				rectsInside = false
			end
		end
		check(`world cities {id}: footprints inside the region grid`, rectsInside)

		local graphChunks: { string } = {}
		for i = 1, meta.graphChunks do
			table.insert(graphChunks, (require :: any)(root .. `Graph{i}`))
		end
		local graph = RegionLoader.graph(CityCodec.decode(graphChunks), meta)
		local roads = roadIndex(graph)
		local badBlock: string? = nil
		for _, block in data.blocks do
			if block.height < 1 or block.height > WorldCities.MAX_HEIGHT or block.width < 1 or block.depth < 1 then
				badBlock = `boy {block.height}`
			elseif block.color < 1 or block.color > #data.palette then
				badBlock = `renk {block.color}`
			elseif block.x < meta.minX or block.x > meta.maxX or block.z < meta.minZ or block.z > meta.maxZ then
				badBlock = `konum {block.x},{block.z}`
			end
			for _, point in blockPoints(block) do
				for _, city in meta.cities do
					local d = math.sqrt((point[1] - city.x) ^ 2 + (point[2] - city.z) ^ 2)
					if d < STOP_CLEAR - QUANT then
						badBlock = `{city.id} durağına {d}`
					elseif d < LOW_RING - QUANT and block.height > 1.01 then
						badBlock = `{city.id} halkasında boy {block.height}`
					end
				end
				local clear = roadClearance(roads, point[1], point[2])
				if clear < 0.5 then
					badBlock = `yola {clear} ({block.x},{block.z})`
				end
			end
			if badBlock then
				break
			end
		end
		check(`world cities {id}: blocks 1–6 studs, off stop discs and roads`, badBlock == nil, badBlock)

		local cityIds: { [string]: boolean } = {}
		for _, city in meta.cities do
			cityIds[city.id] = true
		end
		for _, landmark in data.landmarks do
			landmarkCount += 1
			local top = 0
			local paletteOk = true
			for _, prim in landmark.prims do
				top = math.max(top, primTop(prim))
				if prim.color < 1 or prim.color > #data.palette or prim.shape > WorldCities.SHAPE_BALL then
					paletteOk = false
				end
			end
			check(
				`world cities {id}: landmark {landmark.id}`,
				cityIds[landmark.city] == true
					and not landmarkIds[landmark.id]
					and #landmark.prims >= 10
					and #landmark.prims <= 60
					and top >= 6
					and top <= 14.5
					and paletteOk
					and landmark.nameTr ~= ""
					and landmark.nameEn ~= "",
				`{landmark.city} {#landmark.prims} parça, boy {top}`
			)
			landmarkIds[landmark.id] = true
		end
	end
	check(`world cities: part budget ≤ {BUDGET}`, total > 2000 and total <= BUDGET, `{total}`)
	local europe = perRegion.europe or 0
	local richest = true
	for id, parts in perRegion do
		if id ~= "europe" and parts >= europe then
			richest = false
		end
	end
	check("world cities: Europe is the most detailed", richest, `{europe}`)
	check("world cities: landmarks", landmarkCount >= 30, `{landmarkCount}`)
	local famous =
		{ "paris_eiffel", "london_westminster", "rome_colosseum", "berlin_gate", "tokyo_tower", "new_york_harbor" }
	for _, id in famous do
		check(`world cities: landmark {id}`, landmarkIds[id] == true)
	end
end
