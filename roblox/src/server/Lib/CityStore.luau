--!strict
-- Şehrin sunucudaki verisi: yol ağı, arazi sınıfları ve bina ızgarası. Parçalar (Server/Data/<Şehir>/Graph1… vb.)
-- ilk istekte çözülür ve bellekte tutulur. Dünya kurucusu ve yol bulucu buradan okur.
--
-- Arazi sınıfları: 0 kara, 1 konut, 2 çim, 3 park, 4 orman, 5 kamu (okul, hastane, stadyum), 6 su, 7 kum.
-- Bina hücresi: yoğunluk (0..3) | yükseklik (0..3) << 2. Hücre City.CELL studdur; satır 0 kuzey, sütun 0 batı.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local CityCodec = require(ReplicatedStorage.Shared.Util.CityCodec)

local CityStore = {}

CityStore.WATER = 6

local dataFolder = script.Parent.Parent:WaitForChild("Data"):WaitForChild(City.DATA_FOLDER)

local function chunks(prefix: string, count: number): { string }
	local list: { string } = table.create(count)
	for i = 1, count do
		local module = dataFolder:FindFirstChild(prefix .. i)
		assert(module and module:IsA("ModuleScript"), `şehir verisi eksik: {prefix}{i}`)
		list[i] = (require :: any)(module) :: string
	end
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
	local graph = CityCodec.graph(CityCodec.decode(chunks("Graph", City.GRAPH_CHUNKS)))
	graphCache = graph
	return graph
end

--- Arazi sınıfları: City.COLS × City.ROWS bayt (satır r, sütun c → r * COLS + c).
function CityStore.land(): buffer
	local cached = landCache
	if cached then
		return cached
	end
	local land = CityCodec.cells(CityCodec.decode(chunks("Land", City.LAND_CHUNKS)), 3, City.COLS, City.ROWS)
	landCache = land
	return land
end

--- Bina ızgarası: City.COLS × City.ROWS bayt (yoğunluk | yükseklik << 2).
function CityStore.buildings(): buffer
	local cached = buildingCache
	if cached then
		return cached
	end
	local cells = CityCodec.cells(CityCodec.decode(chunks("Build", City.BUILD_CHUNKS)), 4, City.COLS, City.ROWS)
	buildingCache = cells
	return cells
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
