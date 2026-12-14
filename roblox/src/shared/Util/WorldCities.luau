--!strict
-- Dünya haritasının şehir verisinin çözücüsü (saf; Roblox API'si yok, hiçbir şey require etmez: CI'da düz Luau ile test
-- edilir). Veri roblox/tools/build_world_cities.py'nin ürettiği server/RegionData/<Bölge>/Cities<n> modülleridir (base64
-- parçalar; çağıran CityCodec.decode ile buffer'a çevirir). Biçim o betiğin başında; özetle:
--   kentsel alan izleri  : bölgenin 8 stud'luk ızgarasında dikdörtgenler (Natural Earth kentsel alanları)
--   palet                : RGB üçlüleri (bloklar kurucuda kâğıt tonuna çekilir, maket parçaları olduğu gibi)
--   bloklar              : şehirlerin çevresindeki küçük yapı blokları (taban ortası, en, derinlik, boy, dönüş, renk)
--   simge maketleri      : ünlü yapıların sade parça maketleri (şehir kimliği, adlar, konum, dönüş, parçalar)
-- Konumlar bölgenin Meta'sındaki minX/minZ'ye göre saklanır; çözücü dünya koordinatına (stud) çevirir.
-- Kurucu: server/World/WorldLandmarks.

export type Rect = {
	column: number, -- bölge ızgarasında (0'dan), 8 stud'luk hücre
	row: number,
	width: number, -- hücre
	height: number,
	x: number, -- dünyada orta (stud)
	z: number,
	sizeX: number, -- stud
	sizeZ: number,
}

export type Block = {
	x: number, -- taban ortası (stud)
	z: number,
	width: number, -- yerel X
	depth: number, -- yerel Z
	height: number,
	yaw: number, -- derece (Y ekseni çevresinde)
	color: number, -- paletteki sıra (1'den)
}

export type Prim = {
	shape: number, -- WorldCities.SHAPE_* (0 blok, 1 kama, 2 silindir: ekseni yerel X, 3 küre)
	shadow: boolean,
	color: number, -- paletteki sıra (1'den)
	x: number, -- maketin yerel uzayında (taban ortası 0, y yukarı, ön cephe +Z)
	y: number,
	z: number,
	sizeX: number,
	sizeY: number,
	sizeZ: number,
	rx: number, -- derece; dönüş = Ry(ry) · Rx(rx) · Rz(rz) (CFrame.fromEulerAnglesYXZ)
	ry: number,
	rz: number,
}

export type Landmark = {
	city: string, -- şehir (durak) kimliği
	id: string,
	nameTr: string,
	nameEn: string,
	x: number, -- taban ortası (stud)
	z: number,
	yaw: number, -- derece
	prims: { Prim },
}

export type Data = {
	version: number,
	rects: { Rect },
	palette: { { number } }, -- { r, g, b } (0–255)
	blocks: { Block },
	landmarks: { Landmark },
}

local WorldCities = {}

WorldCities.VERSION = 1
WorldCities.CELL = 8
WorldCities.URBAN_TOP = 0.14 -- kentsel alan levhasının üstü (ortak katman sözleşmesi)
WorldCities.BLOCK_BASE = 0.16 -- blokların ve maketlerin tabanı
WorldCities.MAX_HEIGHT = 6 -- blok boyu 1–6 stud
WorldCities.SHAPE_BLOCK = 0
WorldCities.SHAPE_WEDGE = 1
WorldCities.SHAPE_CYLINDER = 2
WorldCities.SHAPE_BALL = 3
WorldCities.PREFIX = "Cities" -- veri modüllerinin adı: Cities1, Cities2…

local function text(data: buffer, at: number): (string, number)
	local n = buffer.readu8(data, at)
	return buffer.readstring(data, at + 1, n), at + 1 + n
end

--- Bir bölgenin şehir verisini çözer (minX/minZ: bölgenin Meta'sı). Biçim tutmazsa hata verir.
function WorldCities.decode(data: buffer, minX: number, minZ: number): Data
	local size = buffer.len(data)
	local at = 0
	local version = buffer.readu8(data, at)
	assert(version == WorldCities.VERSION, `şehir verisinin sürümü {version}, beklenen {WorldCities.VERSION}`)
	at += 1

	local cell = WorldCities.CELL
	local rectCount = buffer.readu16(data, at)
	at += 2
	local rects: { Rect } = table.create(rectCount)
	for i = 1, rectCount do
		local column, row = buffer.readu16(data, at), buffer.readu16(data, at + 2)
		local width, height = buffer.readu8(data, at + 4), buffer.readu8(data, at + 5)
		at += 6
		rects[i] = {
			column = column,
			row = row,
			width = width,
			height = height,
			x = minX + (column + width / 2) * cell,
			z = minZ + (row + height / 2) * cell,
			sizeX = width * cell,
			sizeZ = height * cell,
		}
	end

	local paletteCount = buffer.readu8(data, at)
	at += 1
	local palette: { { number } } = table.create(paletteCount)
	for i = 1, paletteCount do
		palette[i] = { buffer.readu8(data, at), buffer.readu8(data, at + 1), buffer.readu8(data, at + 2) }
		at += 3
	end

	local blockCount = buffer.readu16(data, at)
	at += 2
	local blocks: { Block } = table.create(blockCount)
	for i = 1, blockCount do
		blocks[i] = {
			x = minX + buffer.readu16(data, at) / 4,
			z = minZ + buffer.readu16(data, at + 2) / 4,
			width = buffer.readu8(data, at + 4) / 8,
			depth = buffer.readu8(data, at + 5) / 8,
			height = buffer.readu8(data, at + 6) / 8,
			yaw = buffer.readu8(data, at + 7) * 180 / 256,
			color = buffer.readu8(data, at + 8) + 1,
		}
		at += 9
	end

	local landmarkCount = buffer.readu8(data, at)
	at += 1
	local landmarks: { Landmark } = table.create(landmarkCount)
	for i = 1, landmarkCount do
		local city: string, id: string, nameTr: string, nameEn: string = "", "", "", ""
		city, at = text(data, at)
		id, at = text(data, at)
		nameTr, at = text(data, at)
		nameEn, at = text(data, at)
		local x = minX + buffer.readu16(data, at) / 4
		local z = minZ + buffer.readu16(data, at + 2) / 4
		local yaw = buffer.readu16(data, at + 4) / 100
		local primCount = buffer.readu16(data, at + 6)
		at += 8
		local prims: { Prim } = table.create(primCount)
		for k = 1, primCount do
			local shape = buffer.readu8(data, at)
			prims[k] = {
				shape = shape % 128,
				shadow = shape >= 128,
				color = buffer.readu8(data, at + 1) + 1,
				x = buffer.readi16(data, at + 2) / 64,
				y = buffer.readi16(data, at + 4) / 64,
				z = buffer.readi16(data, at + 6) / 64,
				sizeX = buffer.readu16(data, at + 8) / 64,
				sizeY = buffer.readu16(data, at + 10) / 64,
				sizeZ = buffer.readu16(data, at + 12) / 64,
				rx = buffer.readi16(data, at + 14) / 100,
				ry = buffer.readi16(data, at + 16) / 100,
				rz = buffer.readi16(data, at + 18) / 100,
			}
			at += 20
		end
		landmarks[i] = {
			city = city,
			id = id,
			nameTr = nameTr,
			nameEn = nameEn,
			x = x,
			z = z,
			yaw = yaw,
			prims = prims,
		}
	end
	assert(at == size, `şehir verisinin boyu tutmuyor: {at} / {size}`)
	return { version = version, rects = rects, palette = palette, blocks = blocks, landmarks = landmarks }
end

--- Verinin kuracağı parça sayısı (iz + blok + maket parçaları).
function WorldCities.partCount(data: Data): number
	local count = #data.rects + #data.blocks
	for _, landmark in data.landmarks do
		count += #landmark.prims
	end
	return count
end

--- Maket parçasının dünyadaki yeri: taban ortası (x, BLOCK_BASE, z), Y çevresinde `yaw` dönmüş maketin yerel konumu
--- (px, py, pz) → dünya (x, y, z). Kurucu ve denetimler aynı hesabı kullanır.
function WorldCities.placeLocal(
	landmark: Landmark,
	px: number,
	py: number,
	pz: number
): (number, number, number)
	local yaw = math.rad(landmark.yaw)
	local c, s = math.cos(yaw), math.sin(yaw)
	-- Ry(yaw): yerel X → (cos, 0, −sin), yerel Z → (sin, 0, cos)
	return landmark.x + c * px + s * pz, WorldCities.BLOCK_BASE + py, landmark.z - s * px + c * pz
end

return WorldCities
