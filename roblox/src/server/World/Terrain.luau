--!strict
-- Arazi: CityStore.land() ızgarasını Roblox arazisine yazar (hücre = 4 studluk voksel sütunu, satır 0 kuzey).
-- Kara üstü Y = 0, üç voksel kalın. Su hücreleri kum tabanın üstünde Water; yüzeyi karadan biraz aşağıda
-- (Y ≈ −1.2): kıyılar set gibi görünür, kıyıya yakın su sığdır (taban bir voksel yüksek, renk açılır).
-- Haritanın çevresine bir halka deniz, onun da dışına deniz renkli büyük levhalar konur: kenar kesik görünmez.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local City = require(ReplicatedStorage.Shared.City)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Parts = require(script.Parent.Parts)

local Terrain = {}

local VOXEL = 4 -- arazi vokseli (stud) = City.CELL
local LAYERS = 3 -- kat sayısı (writeVoxels üç katı elle doldurur)
local CHUNK = 64 -- WriteVoxels bloğunun kenarı (hücre)
local SHALLOW = 2 -- karaya bu kadar hücre yakın su sığdır
local RING = 256 -- haritanın çevresindeki arazi denizinin eni (stud)
local SEGMENT = 1024 -- halkayı dolduran FillBlock'ların en çok boyu
local TILE = 2048 -- dış levhaların kenarı (en büyük parça boyu)
local SKIRT_TILES = 3 -- halkanın dışına her yönde bu kadar levha
local SKIRT_THICKNESS = 2

local COLS, ROWS = City.COLS, City.ROWS
local MIN_X, MIN_Z, MAX_X, MAX_Z = City.MIN_X, City.MIN_Z, City.MAX_X, City.MAX_Z
local GROUND_Y = City.GROUND_Y
local BOTTOM = GROUND_Y - LAYERS * VOXEL -- arazinin altı
local WATER_TOP = GROUND_Y - 1.2 -- su yüzeyi
local SURFACE = (WATER_TOP - (GROUND_Y - VOXEL)) / VOXEL -- en üst su vokselinin doluluğu
local WATER = CityStore.WATER
local SEABED = Enum.Material.Sand

-- Arazi sınıfı + 1 → malzeme
local GROUND: { Enum.Material } = {
	Enum.Material.Pavement, -- 0 kara
	Enum.Material.Concrete, -- 1 konut
	Enum.Material.Grass, -- 2 çim
	Enum.Material.LeafyGrass, -- 3 park
	Enum.Material.Ground, -- 4 orman
	Enum.Material.Limestone, -- 5 kamu
	SEABED, -- 6 su (taban)
	Enum.Material.Sand, -- 7 kum
}

type Chunk = { materials: { { { Enum.Material } } }, occupancies: { { { number } } } }

-- Sıcak malzeme renkleri ve sakin, yarı saydam su
local function look(terrain: Terrain)
	terrain.Decoration = false
	terrain.WaterColor = Palette.sea
	terrain.WaterTransparency = 0.3
	terrain.WaterReflectance = 0.12
	terrain.WaterWaveSize = 0.08
	terrain.WaterWaveSpeed = 6
	terrain:SetMaterialColor(Enum.Material.Pavement, Parts.hex("#E2D6AB"))
	terrain:SetMaterialColor(Enum.Material.Concrete, Parts.hex("#E9DEBE"))
	terrain:SetMaterialColor(Enum.Material.Limestone, Parts.hex("#F0E4CB"))
	terrain:SetMaterialColor(Enum.Material.Grass, Parts.hex("#AFC872"))
	terrain:SetMaterialColor(Enum.Material.LeafyGrass, Parts.hex("#97BE62"))
	terrain:SetMaterialColor(Enum.Material.Ground, Parts.hex("#86B358"))
	terrain:SetMaterialColor(Enum.Material.Sand, Palette.sand)
end

-- WriteVoxels biçiminde [x][y][z] tabloları: nx × LAYERS × nz
local function chunkTables(nx: number, nz: number): Chunk
	local materials: { { { Enum.Material } } } = table.create(nx)
	local occupancies: { { { number } } } = table.create(nx)
	for x = 1, nx do
		local materialColumn: { { Enum.Material } } = table.create(LAYERS)
		local occupancyColumn: { { number } } = table.create(LAYERS)
		for y = 1, LAYERS do
			materialColumn[y] = table.create(nz, Enum.Material.Air)
			occupancyColumn[y] = table.create(nz, 0)
		end
		materials[x] = materialColumn
		occupancies[x] = occupancyColumn
	end
	return { materials = materials, occupancies = occupancies }
end

-- Su hücresinin SHALLOW hücre yakınında kara var mı (harita dışı su sayılır)
local function nearLand(cells: buffer, column: number, row: number): boolean
	local c0, c1 = math.max(column - SHALLOW, 0), math.min(column + SHALLOW, COLS - 1)
	for r = math.max(row - SHALLOW, 0), math.min(row + SHALLOW, ROWS - 1) do
		local base = r * COLS
		for c = c0, c1 do
			if buffer.readu8(cells, base + c) ~= WATER then
				return true
			end
		end
	end
	return false
end

-- Bütün haritayı CHUNK × CHUNK hücrelik bloklar hâlinde yazar. Katlar alttan üste: [−12, −8], [−8, −4], [−4, 0].
local function writeVoxels(terrain: Terrain, cells: buffer, pace: () -> ())
	local cache: { [number]: Chunk } = {}
	for r0 = 0, ROWS - 1, CHUNK do
		local nz = math.min(CHUNK, ROWS - r0)
		for c0 = 0, COLS - 1, CHUNK do
			local nx = math.min(CHUNK, COLS - c0)
			local key = nx * 1024 + nz
			local chunk = cache[key] or chunkTables(nx, nz)
			cache[key] = chunk
			for ix = 1, nx do
				local column = c0 + ix - 1
				local materials, occupancies = chunk.materials[ix], chunk.occupancies[ix]
				local m1, m2, m3 = materials[1], materials[2], materials[3]
				local o1, o2, o3 = occupancies[1], occupancies[2], occupancies[3]
				for iz = 1, nz do
					local row = r0 + iz - 1
					local kind = buffer.readu8(cells, row * COLS + column)
					if kind == WATER then
						-- kum taban; kıyıda taban bir kat yüksek (sığ su), üst voksel kısmen dolu
						local shallow = nearLand(cells, column, row)
						m1[iz] = SEABED
						m2[iz] = if shallow then SEABED else Enum.Material.Water
						m3[iz] = Enum.Material.Water
						o1[iz] = 1
						o2[iz] = 1
						o3[iz] = SURFACE
					else
						local material = GROUND[kind + 1]
						m1[iz] = material
						m2[iz] = material
						m3[iz] = material
						o1[iz] = 1
						o2[iz] = 1
						o3[iz] = 1
					end
				end
			end
			local low = Vector3.new(MIN_X + c0 * VOXEL, BOTTOM, MIN_Z + r0 * VOXEL)
			local high = Vector3.new(MIN_X + (c0 + nx) * VOXEL, GROUND_Y, MIN_Z + (r0 + nz) * VOXEL)
			terrain:WriteVoxels(Region3.new(low, high), VOXEL, chunk.materials :: any, chunk.occupancies :: any)
			pace()
		end
	end
end

-- Deniz bloğu: bir voksel kum taban + üstünde su (yüzey WATER_TOP). Kenarlar voksel ızgarasında olmalı.
local function seaBlock(terrain: Terrain, x0: number, x1: number, z0: number, z1: number)
	local x, z = (x0 + x1) / 2, (z0 + z1) / 2
	local floorSize = Vector3.new(x1 - x0, VOXEL, z1 - z0)
	terrain:FillBlock(CFrame.new(x, BOTTOM + VOXEL / 2, z), floorSize, SEABED)
	local depth = WATER_TOP - (BOTTOM + VOXEL)
	local waterSize = Vector3.new(x1 - x0, depth, z1 - z0)
	terrain:FillBlock(CFrame.new(x, WATER_TOP - depth / 2, z), waterSize, Enum.Material.Water)
end

-- Yedek yol (WriteVoxels reddederse): her satırda aynı sınıfın ardışık hücreleri tek FillBlock. Yavaş, sığlık yok.
local function fillRuns(terrain: Terrain, cells: buffer, pace: () -> ())
	local landSize = GROUND_Y - BOTTOM
	for row = 0, ROWS - 1 do
		local base = row * COLS
		local z0 = MIN_Z + row * VOXEL
		local start = 0
		local kind = buffer.readu8(cells, base)
		for column = 1, COLS do
			local nextKind = if column < COLS then buffer.readu8(cells, base + column) else -1
			if nextKind ~= kind then
				local x0, x1 = MIN_X + start * VOXEL, MIN_X + column * VOXEL
				if kind == WATER then
					seaBlock(terrain, x0, x1, z0, z0 + VOXEL)
				else
					local centre = CFrame.new((x0 + x1) / 2, GROUND_Y - landSize / 2, z0 + VOXEL / 2)
					terrain:FillBlock(centre, Vector3.new(x1 - x0, landSize, VOXEL), GROUND[kind + 1])
				end
				pace()
				start = column
				kind = nextKind
			end
		end
	end
end

-- Haritanın çevresinde RING eninde deniz (arazi suyu: harita içindeki denizle aynı görünür)
local function ring(terrain: Terrain)
	local west, east = MIN_X - RING, MAX_X + RING
	local x = west
	while x < east do
		local nextX = math.min(x + SEGMENT, east)
		seaBlock(terrain, x, nextX, MIN_Z - RING, MIN_Z)
		seaBlock(terrain, x, nextX, MAX_Z, MAX_Z + RING)
		x = nextX
	end
	local z = MIN_Z
	while z < MAX_Z do
		local nextZ = math.min(z + SEGMENT, MAX_Z)
		seaBlock(terrain, west, MIN_X, z, nextZ)
		seaBlock(terrain, MAX_X, east, z, nextZ)
		z = nextZ
	end
end

-- [low, high] aralığının levha sınırları: dışa doğru SKIRT_TILES levha, içi en çok TILE boyunda eş parçalar
local function boundaries(low: number, high: number): { number }
	local list: { number } = {}
	for k = SKIRT_TILES, 1, -1 do
		table.insert(list, low - k * TILE)
	end
	local pieces = math.ceil((high - low) / TILE)
	for k = 0, pieces do
		table.insert(list, low + (high - low) * k / pieces)
	end
	for k = 1, SKIRT_TILES do
		table.insert(list, high + k * TILE)
	end
	return list
end

-- Halkanın dışında ufka uzanan deniz renkli levhalar (halkanın içi boş kalır: orada arazi var)
local function skirt(parent: Instance)
	local folder = Parts.folder(parent, "Sea")
	local xs = boundaries(MIN_X - RING, MAX_X + RING)
	local zs = boundaries(MIN_Z - RING, MAX_Z + RING)
	local y = WATER_TOP - 0.1 - SKIRT_THICKNESS / 2
	for i = 1, #xs - 1 do
		local x0, x1 = xs[i], xs[i + 1]
		local outerX = i <= SKIRT_TILES or i >= #xs - SKIRT_TILES
		for j = 1, #zs - 1 do
			local z0, z1 = zs[j], zs[j + 1]
			if outerX or j <= SKIRT_TILES or j >= #zs - SKIRT_TILES then
				local size = Vector3.new(x1 - x0, SKIRT_THICKNESS, z1 - z0)
				Parts.part(folder, "Sea", size, CFrame.new((x0 + x1) / 2, y, (z0 + z1) / 2), Palette.sea)
			end
		end
	end
end

--- Araziyi kurar (workspace.Terrain); deniz levhaları `parent` altına (yoksa Workspace'e) konur.
function Terrain.build(parent: Instance?)
	local terrain = Workspace.Terrain
	terrain:Clear()
	look(terrain)

	local cells = CityStore.land()
	local ok, err = pcall(function(): boolean
		writeVoxels(terrain, cells, Parts.pacer(1))
		return true
	end)
	if not ok then
		warn(`[Terrain] WriteVoxels başarısız, FillBlock ile kuruluyor: {tostring(err)}`)
		terrain:Clear()
		fillRuns(terrain, cells, Parts.pacer(100))
	end

	ring(terrain)
	skirt(parent or Workspace)
end

return Terrain
