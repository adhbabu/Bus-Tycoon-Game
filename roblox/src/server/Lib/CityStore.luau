--!strict
-- Şehrin sunucudaki verisi: yol ağı, arazi sınıfları ve bina ızgarası. Dünya sunucusunda (City.IS_WORLD) bütün
-- bölgelerin verisi (server/RegionData): yol ağı üst üste konmuş bölgelerin ağıdır (Util/RegionLoader.stack), arazi
-- kaba ızgaradır (16 stud; sınıfları farklı: worldLand), bina yoktur. Parçalar (Server/Data/<Şehir>/Graph1… vb.)
-- ilk istekte çözülür ve bellekte tutulur. Dünya kurucusu ve yol bulucu buradan okur.
--
-- Arazi sınıfları: 0 kara, 1 konut, 2 çim, 3 park, 4 orman, 5 kamu (okul, hastane, stadyum), 6 su, 7 kum.
-- Bina hücresi: yoğunluk (0..3) | yükseklik (0..3) << 2. Hücre City.CELL studdur; satır 0 kuzey, sütun 0 batı.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local City = require(ReplicatedStorage.Shared.City)
local CityCodec = require(ReplicatedStorage.Shared.Util.CityCodec)
local RegionLoader = require(ReplicatedStorage.Shared.Util.RegionLoader)

local CityStore = {}

CityStore.WATER = 6

-- Dünya haritasının bir bölgesi: özet, yol ağı, 8 stud'luk arazi ızgarası, çizgiler (ilk istekte çözülür)
export type Region = {
	id: string,
	meta: RegionLoader.Meta,
	graph: RegionLoader.Graph,
	land: buffer,
	lines: { RegionLoader.Line },
}

local dataFolder: Instance = if City.IS_WORLD
	then script.Parent.Parent:WaitForChild("RegionData")
	else script.Parent.Parent:WaitForChild("Data"):WaitForChild(City.DATA_FOLDER)

local function chunksIn(folder: Instance, prefix: string, count: number): { string }
	local list: { string } = table.create(count)
	for i = 1, count do
		local module = folder:FindFirstChild(prefix .. i)
		assert(module and module:IsA("ModuleScript"), `şehir verisi eksik: {folder.Name}/{prefix}{i}`)
		list[i] = (require :: any)(module) :: string
	end
	return list
end

local function chunks(prefix: string, count: number): { string }
	return chunksIn(dataFolder, prefix, count)
end

local regionCache: { Region }? = nil
local worldLand: buffer? = nil

--- Dünya haritası: bütün bölgeler (Cities.REGIONS sırasıyla) çözülmüş hâlde. Şehir sunucusunda boş.
function CityStore.regions(): { Region }
	local cached = regionCache
	if cached then
		return cached
	end
	local list: { Region } = {}
	if City.IS_WORLD then
		for _, region in Cities.REGIONS do
			local folder = dataFolder:WaitForChild(region.folder)
			local meta = (require :: any)(folder:WaitForChild("Meta")) :: RegionLoader.Meta
			local graph = RegionLoader.graph(CityCodec.decode(chunksIn(folder, "Graph", meta.graphChunks)), meta)
			local landData = CityCodec.decode(chunksIn(folder, "Land", meta.landChunks))
			local land = CityCodec.cells(landData, 8, meta.cols, meta.rows)
			local lines = RegionLoader.lines(CityCodec.decode(chunksIn(folder, "Lines", meta.lineChunks)), meta)
			table.insert(list, { id = region.id, meta = meta, graph = graph, land = land, lines = lines })
		end
	end
	regionCache = list
	return list
end

local graphCache: CityCodec.Graph? = nil
local landCache: buffer? = nil
local buildingCache: buffer? = nil

--- Yol ağı (düğümler stud; kenar bayrağı: sınıf 0..2 | köprü << 2).
function CityStore.graph(): CityCodec.Graph
	local cached = graphCache
	if cached then
		return cached
	end
	local graph: CityCodec.Graph
	if City.IS_WORLD then
		-- bütün bölgeler tek ağda; komşu bölgelerin ortak geçitleri birleşir (bayrak: bölge kenar bayrağı, sınıf % 4)
		local stacked: { RegionLoader.Region } = {}
		for _, region in CityStore.regions() do
			table.insert(stacked, { meta = region.meta, graph = region.graph })
		end
		local world = RegionLoader.stack(stacked)
		graph = {
			nodeCount = world.nodeCount,
			x = world.x,
			z = world.z,
			edgeCount = world.edgeCount,
			a = world.a,
			b = world.b,
			flags = world.flags,
		}
	else
		graph = CityCodec.graph(CityCodec.decode(chunks("Graph", City.GRAPH_CHUNKS)))
	end
	graphCache = graph
	return graph
end

--- Arazi sınıfları: City.COLS × City.ROWS bayt (satır r, sütun c → r * COLS + c).
function CityStore.land(): buffer
	local cached = landCache
	if cached then
		return cached
	end
	local land: buffer
	if City.IS_WORLD then
		land = CityStore.worldLand()
	else
		land = CityCodec.cells(CityCodec.decode(chunks("Land", City.LAND_CHUNKS)), 3, City.COLS, City.ROWS)
	end
	landCache = land
	return land
end

--- Bina ızgarası: City.COLS × City.ROWS bayt (yoğunluk | yükseklik << 2).
function CityStore.buildings(): buffer
	local cached = buildingCache
	if cached then
		return cached
	end
	local cells = if City.IS_WORLD
		then buffer.create(City.COLS * City.ROWS) -- dünya haritasında bina yok
		else CityCodec.cells(CityCodec.decode(chunks("Build", City.BUILD_CHUNKS)), 4, City.COLS, City.ROWS)
	buildingCache = cells
	return cells
end

--- Dünya haritası: kaba arazi ızgarası (City.CELL = 16 stud; RegionLoader.coarseLand: 0 deniz, 1 bölgelere ait
--- olmayan kara, 1 + order o bölgenin karası). Şehir sunucusunda boş buffer.
function CityStore.worldLand(): buffer
	local cached = worldLand
	if cached then
		return cached
	end
	local metas: { RegionLoader.Meta } = {}
	local lands: { buffer } = {}
	for _, region in CityStore.regions() do
		table.insert(metas, region.meta)
		table.insert(lands, region.land)
	end
	local grid = if City.IS_WORLD
		then RegionLoader.coarseLand(RegionLoader.world(metas), metas, lands)
		else buffer.create(0)
	worldLand = grid
	return grid
end

--- Dünya konumunun hücresi (sütun, satır; 0'dan). Harita dışındaysa nil.
function CityStore.cellAt(x: number, z: number): (number?, number?)
	local column = math.floor((x - City.MIN_X) / City.CELL)
	local row = math.floor((z - City.MIN_Z) / City.CELL)
	if column < 0 or column >= City.COLS or row < 0 or row >= City.ROWS then
		return nil, nil
	end
	return column, row
end

--- Dünya konumundaki arazi sınıfı (harita dışı: su).
function CityStore.classAt(x: number, z: number): number
	local column, row = CityStore.cellAt(x, z)
	if not column or not row then
		return CityStore.WATER
	end
	return buffer.readu8(CityStore.land(), row * City.COLS + column)
end

--- Hücrenin merkezi (dünya konumu).
function CityStore.cellCentre(column: number, row: number): (number, number)
	return City.MIN_X + (column + 0.5) * City.CELL, City.MIN_Z + (row + 0.5) * City.CELL
end

return CityStore
