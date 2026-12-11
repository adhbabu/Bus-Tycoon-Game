--!strict
-- Zemin: düz renkli harita. Roblox arazisi (dokulu malzemeler, dalgalı su) kullanılmaz; kara, park ve deniz
-- dokusuz parçalardır (sade "toplu taşıma haritası" görünümü, bkz. Shared.Style).
--
-- CityStore.land() ızgarası (hücre = 4 stud, satır 0 kuzey) önce temizlenir: çoğunluk süzgeci kıyıdaki
-- tek hücrelik pürüzleri, küçük ada ve göl temizliği de benekleri siler. Sonra "yürüyen kareler" ile
-- kıyı çizgisi 45°'lik kesiklerle yumuşatılır: her ikili kare dört çeyreğe bölünür; çeyrek ya dolu, ya boş,
-- ya da köşegenden yarım (dik üçgen = tek kama parçası). Dolu çeyrekler açgözlü birleştirmeyle büyük
-- dikdörtgenlere toplanır. Parklar ve ormanlar aynı yolla, daha iri (12 studluk) ızgarada çizilir.
-- Deniz, haritanın altında ve çevresinde ufka uzanan büyük levhalardır (önce kurulur).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local City = require(ReplicatedStorage.Shared.City)
local Style = require(ReplicatedStorage.Shared.Style)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Parts = require(script.Parent.Parts)

local Terrain = {}

local COLS, ROWS, CELL = City.COLS, City.ROWS, City.CELL
local MIN_X, MIN_Z, MAX_X, MAX_Z = City.MIN_X, City.MIN_Z, City.MAX_X, City.MAX_Z
local GROUND_Y = City.GROUND_Y
local WATER = CityStore.WATER
local PARK, FOREST = 3, 4 -- CityStore arazi sınıfları

-- Katmanlar üst üste binmez (her biri ince bir levha): deniz en altta, kara ortada, yeşil karanın hemen üstünde,
-- yollar ve duraklar daha yukarıda. Hacimleri kesişen dev levhalar bazı çizicilerde birbirini gizleyebilir.
local LAND_THICKNESS = 0.4 -- [GROUND_Y − 0.4, GROUND_Y]
local GREEN_TOP = GROUND_Y + 0.06 -- yeşil alan karanın biraz üstünde (durak simgesi ve yollar daha üstte)
local GREEN_THICKNESS = 0.05 -- [GROUND_Y + 0.01, GROUND_Y + 0.06]
local WATER_TOP = GROUND_Y - 0.6
local WATER_THICKNESS = 0.3 -- [GROUND_Y − 0.9, GROUND_Y − 0.6]
local MAX_PART = 2048 -- Roblox'ta bir parçanın en büyük kenarı

local SMOOTH_PASSES = 2 -- çoğunluk süzgeci tekrarı (kara)
local MIN_BLOB = 12 -- bundan küçük ada / göl silinir (hücre)
local GREEN_FACTOR = 3 -- yeşil ızgaranın hücresi = 3 × 3 kara hücresi
local GREEN_PASSES = 3
local GREEN_MIN_BLOB = 12

local SEA_MARGIN = 256 -- denizin harita dışına taşma payı (kamera kenara kaydığında boşluk görünmez)
local SEA_TILE = 2048
local SEA_SKIRT = 3 -- haritanın çevresinde her yönde bu kadar levha daha (ufuk)

type Mask = { cells: buffer, cols: number, rows: number }

local function newMask(cols: number, rows: number): Mask
	return { cells = buffer.create(cols * rows), cols = cols, rows = rows }
end

-- 3 × 3 çoğunluk süzgeci (harita dışı boş sayılır): yarıdan çoğu doluysa hücre dolu.
local function majority(mask: Mask, pace: () -> ()): Mask
	local cols, rows, cells = mask.cols, mask.rows, mask.cells
	local out = newMask(cols, rows)
	for row = 0, rows - 1 do
		local r0, r1 = math.max(row - 1, 0), math.min(row + 1, rows - 1)
		for column = 0, cols - 1 do
			local c0, c1 = math.max(column - 1, 0), math.min(column + 1, cols - 1)
			local sum = 0
			for r = r0, r1 do
				local base = r * cols
				for c = c0, c1 do
					sum += buffer.readu8(cells, base + c)
				end
			end
			if sum >= 5 then
				buffer.writeu8(out.cells, row * cols + column, 1)
			end
		end
		pace()
	end
	return out
end

-- Değeri `value` olan, `minimum` hücreden küçük bağlı bölgeleri (4 komşuluk) tersine çevirir.
local function dropBlobs(mask: Mask, value: number, minimum: number, pace: () -> ())
	local cols, rows, cells = mask.cols, mask.rows, mask.cells
	local total = cols * rows
	local seen = buffer.create(total)
	local stack = buffer.create(total * 4)
	local region = buffer.create(total * 4)
	for start = 0, total - 1 do
		if buffer.readu8(seen, start) == 0 and buffer.readu8(cells, start) == value then
			buffer.writeu8(seen, start, 1)
			buffer.writeu32(stack, 0, start)
			local top, size = 1, 0
			while top > 0 do
				top -= 1
				local index = buffer.readu32(stack, top * 4)
				buffer.writeu32(region, size * 4, index)
				size += 1
				local row, column = index // cols, index % cols
				for side = 1, 4 do
					local neighbour = -1
					if side == 1 and column > 0 then
						neighbour = index - 1
					elseif side == 2 and column < cols - 1 then
						neighbour = index + 1
					elseif side == 3 and row > 0 then
						neighbour = index - cols
					elseif side == 4 and row < rows - 1 then
						neighbour = index + cols
					end
					if
						neighbour >= 0
						and buffer.readu8(seen, neighbour) == 0
						and buffer.readu8(cells, neighbour) == value
					then
						buffer.writeu8(seen, neighbour, 1)
						buffer.writeu32(stack, top * 4, neighbour)
						top += 1
					end
				end
			end
			if size < minimum then
				for k = 0, size - 1 do
					buffer.writeu8(cells, buffer.readu32(region, k * 4), 1 - value)
				end
			end
			pace()
		end
	end
end

local function clean(mask: Mask, passes: number, minimum: number, pace: () -> ()): Mask
	local result = mask
	for _ = 1, passes do
		result = majority(result, pace)
	end
	dropBlobs(result, 1, minimum, pace)
	dropBlobs(result, 0, minimum, pace)
	return result
end

-- Kara maskesi (su olmayan her hücre)
local function landMask(land: buffer): Mask
	local mask = newMask(COLS, ROWS)
	for index = 0, COLS * ROWS - 1 do
		if buffer.readu8(land, index) ~= WATER then
			buffer.writeu8(mask.cells, index, 1)
		end
	end
	return mask
end

-- Park ve orman maskesi, GREEN_FACTOR kat iri ızgarada (blok yarıdan çok yeşilse dolu); temiz karada kalır
local function greenMask(land: buffer, ground: Mask): Mask
	local f = GREEN_FACTOR
	local cols, rows = COLS // f, ROWS // f
	local mask = newMask(cols, rows)
	local need = (f * f) // 2 + 1
	for row = 0, rows - 1 do
		for column = 0, cols - 1 do
			local count = 0
			for r = row * f, row * f + f - 1 do
				local base = r * COLS
				for c = column * f, column * f + f - 1 do
					local kind = buffer.readu8(land, base + c)
					if (kind == PARK or kind == FOREST) and buffer.readu8(ground.cells, base + c) == 1 then
						count += 1
					end
				end
			end
			if count >= need then
				buffer.writeu8(mask.cells, row * cols + column, 1)
			end
		end
	end
	return mask
end

-- Dolgu katmanı: maskeyi kıyıları 45° kesilmiş parçalara çevirir.
-- Örnekler hücre merkezlerindedir; maske kenarda bir hücre kopyalanarak genişletilir (kenar boş kalmaz).
type Layer = {
	folder: Instance,
	name: string,
	color: Color3,
	top: number,
	thickness: number,
	originX: number,
	originZ: number,
	cell: number,
}

local function wedge(layer: Layer, px: number, pz: number, dx: number, dz: number, leg: number)
	-- dik açı köşesi (px, pz); dik kenarlar +dx·x ve +dz·z yönünde, ikisi de `leg` boyunda
	local d1 = Vector3.new(dx, 0, 0)
	local d2 = Vector3.new(0, 0, dz)
	local right = d2:Cross(-d1)
	local centre = Vector3.new(px + dx * leg / 2, layer.top - layer.thickness / 2, pz + dz * leg / 2)
	local frame = CFrame.fromMatrix(centre, right, d2)
	Parts.wedge(layer.folder, layer.name, Vector3.new(layer.thickness, leg, leg), frame, layer.color)
end

local function fill(mask: Mask, layer: Layer, pace: () -> ()): number
	local cols, rows, cells = mask.cols, mask.rows, mask.cells
	local function sample(pc: number, pr: number): boolean
		local c = math.clamp(pc - 1, 0, cols - 1)
		local r = math.clamp(pr - 1, 0, rows - 1)
		return buffer.readu8(cells, r * cols + c) == 1
	end
	local half = layer.cell / 2
	local x0 = layer.originX - layer.cell / 2
	local z0 = layer.originZ - layer.cell / 2
	local qcols, qrows = 2 * (cols + 1), 2 * (rows + 1)
	local quarters = buffer.create(qcols * qrows)
	local made = 0

	-- dört köşe: (köşe, yatay komşu, dikey komşu); çeyrek (kx, kz)
	for j = 0, rows do
		for i = 0, cols do
			local a, b = sample(i, j), sample(i + 1, j)
			local c, d = sample(i, j + 1), sample(i + 1, j + 1)
			if a or b or c or d then
				for k = 0, 3 do
					local kx, kz = k % 2, k // 2
					local corner = if k == 0 then a elseif k == 1 then b elseif k == 2 then c else d
					local across = if k == 0 then b elseif k == 1 then a elseif k == 2 then d else c
					local along = if k == 0 then c elseif k == 1 then d elseif k == 2 then a else b
					local qx, qz = 2 * i + kx, 2 * j + kz
					if corner and (across or along) then
						buffer.writeu8(quarters, qz * qcols + qx, 1)
					elseif corner ~= (across and along) then
						-- yarım çeyrek: dış köşede (yalnız köşe dolu) ya da karenin ortasında (yalnız komşular dolu)
						local left, top = x0 + qx * half, z0 + qz * half
						local outer = corner
						local cornerX = if (kx == 1) == outer then left + half else left
						local cornerZ = if (kz == 1) == outer then top + half else top
						local dx = if cornerX == left then 1 else -1
						local dz = if cornerZ == top then 1 else -1
						wedge(layer, cornerX, cornerZ, dx, dz, half)
						made += 1
					end
				end
			end
		end
		pace()
	end

	-- dolu çeyrekleri açgözlü dikdörtgenlere topla
	local longest = math.max(1, math.floor(MAX_PART / half))
	for qz = 0, qrows - 1 do
		local qx = 0
		while qx < qcols do
			if buffer.readu8(quarters, qz * qcols + qx) ~= 1 then
				qx += 1
				continue
			end
			local width = 1
			while qx + width < qcols and width < longest and buffer.readu8(quarters, qz * qcols + qx + width) == 1 do
				width += 1
			end
			local height = 1
			while qz + height < qrows and height < longest do
				local base = (qz + height) * qcols + qx
				local full = true
				for w = 0, width - 1 do
					if buffer.readu8(quarters, base + w) ~= 1 then
						full = false
						break
					end
				end
				if not full then
					break
				end
				height += 1
			end
			for h = 0, height - 1 do
				buffer.fill(quarters, (qz + h) * qcols + qx, 0, width)
			end
			local size = Vector3.new(width * half, layer.thickness, height * half)
			local centre =
				CFrame.new(x0 + (qx + width / 2) * half, layer.top - layer.thickness / 2, z0 + (qz + height / 2) * half)
			Parts.part(layer.folder, layer.name, size, centre, layer.color)
			made += 1
			qx += width
			pace()
		end
	end
	return made
end

-- [low, high] aralığını en çok SEA_TILE boyunda eş parçalara böler; dışa doğru SEA_SKIRT levha ekler
local function boundaries(low: number, high: number): { number }
	local list: { number } = {}
	for k = SEA_SKIRT, 1, -1 do
		table.insert(list, low - k * SEA_TILE)
	end
	local pieces = math.ceil((high - low) / SEA_TILE)
	for k = 0, pieces do
		table.insert(list, low + (high - low) * k / pieces)
	end
	for k = 1, SEA_SKIRT do
		table.insert(list, high + k * SEA_TILE)
	end
	return list
end

-- Deniz: haritanın altını ve çevresini kaplayan düz levhalar (iç levhalar biraz daha açık). Kurulan levha sayısını
-- döndürür.
local function sea(parent: Instance): number
	local folder = Parts.folder(parent, "Sea")
	local xs = boundaries(MIN_X - SEA_MARGIN, MAX_X + SEA_MARGIN)
	local zs = boundaries(MIN_Z - SEA_MARGIN, MAX_Z + SEA_MARGIN)
	local y = WATER_TOP - WATER_THICKNESS / 2
	local made = 0
	for i = 1, #xs - 1 do
		local outerX = i <= SEA_SKIRT or i >= #xs - SEA_SKIRT
		for j = 1, #zs - 1 do
			local outer = outerX or j <= SEA_SKIRT or j >= #zs - SEA_SKIRT
			local size = Vector3.new(xs[i + 1] - xs[i], WATER_THICKNESS, zs[j + 1] - zs[j])
			local frame = CFrame.new((xs[i] + xs[i + 1]) / 2, y, (zs[j] + zs[j + 1]) / 2)
			Parts.part(folder, "Sea", size, frame, if outer then Style.map.waterDeep else Style.map.water)
			made += 1
		end
	end
	return made
end

--- Zemini kurar: `parent` altına Sea (önce: harita altında gök hiç görünmesin) ve Ground (kara, yeşil) klasörleri.
--- Roblox arazisi temizlenir. Sunucu kaydına katman başına parça sayısı yazılır.
function Terrain.build(parent: Instance?)
	local root = parent or Workspace
	Workspace.Terrain:Clear()
	local seaParts = sea(root)

	local pace = Parts.pacer(64)
	local land = CityStore.land()
	local ground = clean(landMask(land), SMOOTH_PASSES, MIN_BLOB, pace)
	local green = clean(greenMask(land, ground), GREEN_PASSES, GREEN_MIN_BLOB, pace)

	local folder = Parts.folder(root, "Ground")
	local landParts = fill(ground, {
		folder = Parts.folder(folder, "Land"),
		name = "Land",
		color = Style.map.land,
		top = GROUND_Y,
		thickness = LAND_THICKNESS,
		originX = MIN_X,
		originZ = MIN_Z,
		cell = CELL,
	}, pace)
	local greenParts = fill(green, {
		folder = Parts.folder(folder, "Green"),
		name = "Green",
		color = Style.map.green,
		top = GREEN_TOP,
		thickness = GREEN_THICKNESS,
		originX = MIN_X,
		originZ = MIN_Z,
		cell = CELL * GREEN_FACTOR,
	}, pace)
	print(`[World] zemin: {seaParts} deniz, {landParts} kara, {greenParts} yeşil parça`)
end

return Terrain
