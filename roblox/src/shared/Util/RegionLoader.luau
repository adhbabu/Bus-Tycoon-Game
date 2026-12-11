--!strict
-- Bölge (şehirlerarası) haritalarının yükleyicisi (saf; Roblox API'si yok, hiçbir şey require etmez: CI'da düz Luau ile
-- test edilir). Biçim roblox/tools/build_region_data.py'nin başında. Base64 parçaları çağıran çözer (CityCodec.decode);
-- bu modül buffer'ları okur:
--   graph  : otoyol ağı (düğümler + kırık çizgili kenarlar), bölgenin kendi düğüm numaralarıyla
--   land   : arazi ızgarası (8 stud; değer 0 deniz, 1 göl, ≥ 2 kara, ≥ 128 bölgenin parçası) — CityCodec.cells(…, 8, …)
--   lines  : kıyı, göl kıyısı, ülke sınırı ve bölge kesimi çizgileri
--   stack  : birden çok bölgeyi tek dünyada üst üste koyar. Düğüm numaraları: önce bölgelerin kendi düğümleri sırayla
--            (bölge r'nin düğümü n → offset[r] + n; offset = önceki bölgelerin nodeCount toplamı), sonra kenarların ara
--            noktaları (her nokta bir düğüm: yol bulucu ve ortak harita iletisi düğümlerle çalışır). Komşu iki bölgenin
--            ortak geçidi (aynı kimlik) tek düğüme birleşir: ikinci bölgenin geçit düğümünün kenarları ilkine bağlanır
--            (kendisi kenarsız kalır). Böylece şehirlerin düğüm numarası yalnız özetlerden (Meta) hesaplanır: istemci de
--            aynı numarayı bilir (world).
--   world  : dünya sunucusunun ortak özeti (City.luau okur): duraklar = bölge şehirleri, garajlar, sınırlar.
-- Koordinatlar stud: X doğu, Z güney. Bütün bölgeler aynı dünya izdüşümünde (Mercator), gerçek yerlerinde.

export type City = {
	id: string,
	nameTr: string,
	nameEn: string,
	country: string,
	x: number,
	z: number,
	pop: number,
	weight: number,
	capital: boolean,
	node: number, -- bölgenin yol ağında (1'den)
	cityMap: string,
}

export type Gateway = {
	id: string,
	region: string, -- komşu bölge
	node: number,
	x: number,
	z: number,
	kind: string, -- "road" | "ferry"
}

export type Meta = {
	id: string,
	nameTr: string,
	nameEn: string,
	order: number,
	cell: number,
	cols: number,
	rows: number,
	minX: number,
	minZ: number,
	maxX: number,
	maxZ: number,
	nodeCount: number,
	edgeCount: number,
	graphChunks: number,
	landChunks: number,
	lineChunks: number,
	cities: { City },
	gateways: { Gateway },
}

export type Edge = {
	a: number, -- bölgenin düğümü (1'den)
	b: number,
	flags: number, -- bit 0–1 sınıf (0 otoyol, 1 ana yol, 2 feribot), 2 bağlantı yolu, 3 eklenmiş geçiş, 4 ana hat
	xs: { number }, -- a'dan b'ye ara noktalar (uçlar hariç)
	zs: { number },
}

export type Graph = {
	nodeCount: number,
	x: { number },
	z: { number },
	edges: { Edge },
}

export type Line = {
	kind: number, -- 0 kıyı, 1 göl kıyısı, 2 ülke sınırı, 3 bölge kesimi
	other: number, -- tür 2: sınırın öbür yakası başka bölgedeyse o bölgenin order'ı, değilse 0
	xs: { number },
	zs: { number },
}

export type Region = { meta: Meta, graph: Graph }

-- Üst üste konmuş dünya: yol ağı CityCodec.Graph / PathFinder.Graph biçiminde (bayrak = bölge kenar bayrağı)
export type Stacked = {
	nodeCount: number,
	x: { number },
	z: { number },
	edgeCount: number,
	a: { number },
	b: { number },
	flags: { number },
	offsets: { [string]: number }, -- bölge → düğüm ötelemesi
	merged: number, -- birleşen geçit sayısı
	segments: { number }, -- kenar → bölgedeki kaynak kenarın sırası (çizim için gerekmez; denemeler okur)
}

export type Depot = {
	index: number,
	name: string,
	node: number,
	x: number,
	z: number,
	plotX: number,
	plotZ: number,
	dirX: number,
	dirZ: number,
	region: string,
}

export type Stop = {
	id: string,
	name: string,
	nameEn: string,
	x: number,
	z: number,
	weight: number,
	node: number,
	region: string,
	pop: number,
	capital: boolean,
}

export type Bounds = { id: string, order: number, minX: number, minZ: number, maxX: number, maxZ: number }

export type WorldMeta = {
	id: string,
	name: string,
	metersPerStud: number,
	minX: number,
	minZ: number,
	maxX: number,
	maxZ: number,
	cell: number,
	cols: number,
	rows: number,
	stops: { Stop },
	landmarks: { any },
	depots: { Depot },
	regions: { Bounds },
	graphChunks: number,
	landChunks: number,
	buildChunks: number,
}

local RegionLoader = {}

RegionLoader.WORLD_ID = "world"
RegionLoader.LIMIT = 25000 -- bütün dünya ±25 000 stud içinde kalmalı (Roblox'un rahat bölgesi)
RegionLoader.COARSE = 16 -- dünya sunucusunun kaba arazi ızgarası (stud; bölgelerin 8 stud'luk ızgarasının 2 × 2'si)
RegionLoader.PLOT_DISTANCE = 64 -- garaj arsasının şehir düğümüne uzaklığı
-- Kaba ızgaranın değerleri: 0 deniz / göl, 1 bölgelere ait olmayan kara, 1 + order: o bölgenin karası
RegionLoader.SEA = 0
RegionLoader.FOREIGN = 1

-- Dünya haritasındaki garajlar: şehir ve arsanın şehirden yönü (karada kalan yön; tools ile denetlendi). Sıra merkezden
-- dışa değil bölgeye göre: oyuncu açtığı bölgelerdeki ilk boş garajı alır (Systems/Garages).
local DEPOT_SITES: { { city: string, dx: number, dz: number } } = {
	{ city = "paris", dx = 1, dz = 1 },
	{ city = "london", dx = -1, dz = 1 },
	{ city = "berlin", dx = 1, dz = 1 },
	{ city = "madrid", dx = 1, dz = 1 },
	{ city = "milan", dx = -1, dz = -1 },
	{ city = "vienna", dx = 1, dz = 1 },
	{ city = "frankfurt", dx = -1, dz = 1 },
	{ city = "rome", dx = 1, dz = -1 },
	{ city = "warsaw", dx = 1, dz = 1 },
	{ city = "budapest", dx = -1, dz = 1 },
	{ city = "beijing", dx = 1, dz = 1 },
	{ city = "shanghai", dx = -1, dz = 1 },
	{ city = "tokyo", dx = -1, dz = -1 },
	{ city = "osaka", dx = 1, dz = 1 },
	{ city = "new_york", dx = -1, dz = -1 },
	{ city = "chicago", dx = -1, dz = 1 },
}
RegionLoader.DEPOT_SITES = DEPOT_SITES

-- ---------------------------------------------------------------- çözücüler

--- Otoyol ağı: u32 N, u32 E; N × (u16 qx, u16 qz); E × (u16 a, u16 b, u8 bayrak, u16 k, k × (u16 qx, u16 qz)).
--- Konum = min + q / 4. Bozuk veri hata verir (çağıran pcall'la sarar).
function RegionLoader.graph(data: buffer, meta: Meta): Graph
	local nodeCount = buffer.readu32(data, 0)
	local edgeCount = buffer.readu32(data, 4)
	local minX, minZ = meta.minX, meta.minZ
	local x: { number } = table.create(nodeCount, 0)
	local z: { number } = table.create(nodeCount, 0)
	local at = 8
	for i = 1, nodeCount do
		x[i] = minX + buffer.readu16(data, at) / 4
		z[i] = minZ + buffer.readu16(data, at + 2) / 4
		at += 4
	end
	local edges: { Edge } = table.create(edgeCount)
	for _ = 1, edgeCount do
		local a = buffer.readu16(data, at) + 1
		local b = buffer.readu16(data, at + 2) + 1
		local flags = buffer.readu8(data, at + 4)
		local k = buffer.readu16(data, at + 5)
		at += 7
		local xs: { number } = table.create(k, 0)
		local zs: { number } = table.create(k, 0)
		for i = 1, k do
			xs[i] = minX + buffer.readu16(data, at) / 4
			zs[i] = minZ + buffer.readu16(data, at + 2) / 4
			at += 4
		end
		assert(
			a >= 1 and a <= nodeCount and b >= 1 and b <= nodeCount,
			"RegionLoader.graph: kenar ucu düğüm dışında"
		)
		table.insert(edges, { a = a, b = b, flags = flags, xs = xs, zs = zs })
	end
	assert(at == buffer.len(data), "RegionLoader.graph: veri boyu tutmuyor")
	return { nodeCount = nodeCount, x = x, z = z, edges = edges }
end

--- Çizgiler: u32 L, L × (u8 tür, u8 komşu, u16 k, k × (u16 qx, u16 qz)).
function RegionLoader.lines(data: buffer, meta: Meta): { Line }
	local count = buffer.readu32(data, 0)
	local minX, minZ = meta.minX, meta.minZ
	local list: { Line } = table.create(count)
	local at = 4
	for _ = 1, count do
		local kind = buffer.readu8(data, at)
		local other = buffer.readu8(data, at + 1)
		local k = buffer.readu16(data, at + 2)
		at += 4
		local xs: { number } = table.create(k, 0)
		local zs: { number } = table.create(k, 0)
		for i = 1, k do
			xs[i] = minX + buffer.readu16(data, at) / 4
			zs[i] = minZ + buffer.readu16(data, at + 2) / 4
			at += 4
		end
		table.insert(list, { kind = kind, other = other, xs = xs, zs = zs })
	end
	assert(at == buffer.len(data), "RegionLoader.lines: veri boyu tutmuyor")
	return list
end

-- ---------------------------------------------------------------- üst üste koyma

--- Bölgeleri tek yol ağında birleştirir (sıra: verilen sıra; dünya sunucusu Cities.REGIONS sırasını verir). Komşusu da
--- listede olan geçitler birleşir; komşusu olmayan geçit çıkmaz yol olarak kalır.
function RegionLoader.stack(regions: { Region }): Stacked
	local present: { [string]: boolean } = {}
	local offsets: { [string]: number } = {}
	local base = 0
	for _, region in regions do
		present[region.meta.id] = true
		offsets[region.meta.id] = base
		base += region.graph.nodeCount
	end
	-- geçit birleştirme: ikinci bölgenin geçit düğümü ilkininkine yönlenir
	local alias: { [string]: number } = {}
	local remap: { [number]: number } = {}
	local merged = 0
	for _, region in regions do
		local offset = offsets[region.meta.id]
		for _, gateway in region.meta.gateways do
			if present[gateway.region] then
				local global = offset + gateway.node
				local first = alias[gateway.id]
				if first then
					remap[global] = first
					merged += 1
				else
					alias[gateway.id] = global
				end
			end
		end
	end
	local x: { number } = table.create(base, 0)
	local z: { number } = table.create(base, 0)
	for _, region in regions do
		local offset = offsets[region.meta.id]
		local graph = region.graph
		for i = 1, graph.nodeCount do
			x[offset + i] = graph.x[i]
			z[offset + i] = graph.z[i]
		end
	end
	local a: { number } = {}
	local b: { number } = {}
	local flags: { number } = {}
	local segments: { number } = {}
	local nodeCount = base
	for _, region in regions do
		local offset = offsets[region.meta.id]
		for index, edge in region.graph.edges do
			local from = offset + edge.a
			from = remap[from] or from
			local to = offset + edge.b
			to = remap[to] or to
			local previous = from
			for i = 1, #edge.xs do
				nodeCount += 1
				x[nodeCount] = edge.xs[i]
				z[nodeCount] = edge.zs[i]
				table.insert(a, previous)
				table.insert(b, nodeCount)
				table.insert(flags, edge.flags)
				table.insert(segments, index)
				previous = nodeCount
			end
			if previous ~= to then
				table.insert(a, previous)
				table.insert(b, to)
				table.insert(flags, edge.flags)
				table.insert(segments, index)
			end
		end
	end
	return {
		nodeCount = nodeCount,
		x = x,
		z = z,
		edgeCount = #a,
		a = a,
		b = b,
		flags = flags,
		offsets = offsets,
		merged = merged,
		segments = segments,
	}
end

-- ---------------------------------------------------------------- dünya özeti

--- Dünya sunucusunun ortak özeti: bütün bölgelerin şehirleri durak (düğüm = stack'teki numara), garajlar, sınırlar.
--- `metas` stack ile aynı sırada olmalı. `lang` "en" ise durak adları İngilizce (istemci kendi dilinde okur).
function RegionLoader.world(metas: { Meta }, lang: string?): WorldMeta
	local english = lang == "en"
	local minX, minZ, maxX, maxZ = math.huge, math.huge, -math.huge, -math.huge
	local stops: { Stop } = {}
	local byId: { [string]: Stop } = {}
	local bounds: { Bounds } = {}
	-- stack ile aynı geçit birleştirmesi: geçit düğümündeki şehir ilk bölgenin düğümünü kullanır
	local present: { [string]: boolean } = {}
	for _, meta in metas do
		present[meta.id] = true
	end
	local alias: { [string]: number } = {}
	local remap: { [number]: number } = {}
	local base = 0
	for _, meta in metas do
		for _, gateway in meta.gateways do
			if present[gateway.region] then
				local global = base + gateway.node
				local first = alias[gateway.id]
				if first then
					remap[global] = first
				else
					alias[gateway.id] = global
				end
			end
		end
		base += meta.nodeCount
	end
	local offset = 0
	for _, meta in metas do
		minX = math.min(minX, meta.minX)
		minZ = math.min(minZ, meta.minZ)
		maxX = math.max(maxX, meta.maxX)
		maxZ = math.max(maxZ, meta.maxZ)
		table.insert(bounds, {
			id = meta.id,
			order = meta.order,
			minX = meta.minX,
			minZ = meta.minZ,
			maxX = meta.maxX,
			maxZ = meta.maxZ,
		})
		for _, city in meta.cities do
			local stop: Stop = {
				id = city.id,
				name = if english then city.nameEn else city.nameTr,
				nameEn = city.nameEn,
				x = city.x,
				z = city.z,
				weight = city.weight,
				node = remap[offset + city.node] or offset + city.node,
				region = meta.id,
				pop = city.pop,
				capital = city.capital,
			}
			table.insert(stops, stop)
			byId[city.id] = stop
		end
		offset += meta.nodeCount
	end
	local depots: { Depot } = {}
	for _, site in DEPOT_SITES do
		local stop = byId[site.city]
		if stop then
			local length = math.sqrt(site.dx * site.dx + site.dz * site.dz)
			local ux, uz = site.dx / length, site.dz / length
			table.insert(depots, {
				index = #depots + 1,
				name = stop.name,
				node = stop.node,
				x = stop.x,
				z = stop.z,
				plotX = stop.x + ux * RegionLoader.PLOT_DISTANCE,
				plotZ = stop.z + uz * RegionLoader.PLOT_DISTANCE,
				dirX = -ux,
				dirZ = -uz,
				region = stop.region,
			})
		end
	end
	local cell = RegionLoader.COARSE
	minX = math.floor(minX / cell) * cell
	minZ = math.floor(minZ / cell) * cell
	local cols = math.ceil((maxX - minX) / cell)
	local rows = math.ceil((maxZ - minZ) / cell)
	return {
		id = RegionLoader.WORLD_ID,
		name = if english then "World Map" else "Dünya Haritası",
		metersPerStud = 560, -- 45° enlemde ~0,56 km (Mercator: kuzeyde küçülür)
		minX = minX,
		minZ = minZ,
		maxX = minX + cols * cell,
		maxZ = minZ + rows * cell,
		cell = cell,
		cols = cols,
		rows = rows,
		stops = stops,
		landmarks = {},
		depots = depots,
		regions = bounds,
		graphChunks = 0,
		landChunks = 0,
		buildChunks = 0,
	}
end

-- ---------------------------------------------------------------- çizim yardımcıları

--- Kaba arazi ızgarası (cols × rows bayt; dünya özetinin cell/cols/rows'u): her kaba hücre bölgelerin 8 stud'luk
--- hücrelerinin çoğunluğuyla. Değer: SEA (deniz, göl), FOREIGN (bölgelere ait olmayan kara) ya da 1 + order (o bölgenin
--- karası). Bölgeler örtüşürse bölgeye ait kara yabancı karaya, önce gelen bölge sonrakine üstün gelir.
--- `lands[i]` metas[i]'nin 8 stud'luk ızgarası (CityCodec.cells(…, 8, cols, rows)).
function RegionLoader.coarseLand(world: WorldMeta, metas: { Meta }, lands: { buffer }): buffer
	local cell = world.cell
	local cols, rows = world.cols, world.rows
	local out = buffer.create(cols * rows)
	for index, meta in metas do
		local land = lands[index]
		local scale = cell // meta.cell
		local owned = 1 + meta.order
		local c0 = math.max(0, math.floor((meta.minX - world.minX) / cell))
		local r0 = math.max(0, math.floor((meta.minZ - world.minZ) / cell))
		local c1 = math.min(cols - 1, math.ceil((meta.maxX - world.minX) / cell) - 1)
		local r1 = math.min(rows - 1, math.ceil((meta.maxZ - world.minZ) / cell) - 1)
		local half = scale * scale / 2
		for row = r0, r1 do
			local z0 = world.minZ + row * cell
			local fineRow = math.floor((z0 - meta.minZ) / meta.cell)
			for column = c0, c1 do
				local x0 = world.minX + column * cell
				local fineCol = math.floor((x0 - meta.minX) / meta.cell)
				local landCount, ownCount = 0, 0
				for dr = 0, scale - 1 do
					local fr = fineRow + dr
					if fr >= 0 and fr < meta.rows then
						for dc = 0, scale - 1 do
							local fc = fineCol + dc
							if fc >= 0 and fc < meta.cols then
								local value = buffer.readu8(land, fr * meta.cols + fc)
								if value >= 2 then
									landCount += 1
									if value >= 128 then
										ownCount += 1
									end
								end
							end
						end
					end
				end
				if landCount > half or (landCount == half and landCount > 0) then
					local at = row * cols + column
					local current = buffer.readu8(out, at)
					local value = if ownCount * 2 >= landCount then owned else RegionLoader.FOREIGN
					local foreign = RegionLoader.FOREIGN
					if current == RegionLoader.SEA or (current == foreign and value ~= foreign) then
						buffer.writeu8(out, at, value)
					end
				end
			end
		end
	end
	return out
end

export type Rect = { value: number, column: number, row: number, width: number, height: number }

--- Izgarayı aynı değerli dikdörtgenlere böler (açgözlü: satır satır en geniş koşu, aşağı doğru büyütülür). `skip` değerli
--- hücreler atlanır. Dikdörtgen en çok maxSize hücre (Roblox parçası 2048 stud'u geçemez).
function RegionLoader.rectangles(grid: buffer, cols: number, rows: number, skip: number, maxSize: number): { Rect }
	local used = buffer.create(cols * rows)
	local list: { Rect } = {}
	for row = 0, rows - 1 do
		local column = 0
		while column < cols do
			local at = row * cols + column
			local value = buffer.readu8(grid, at)
			if value == skip or buffer.readu8(used, at) == 1 then
				column += 1
				continue
			end
			local width = 1
			while
				column + width < cols
				and width < maxSize
				and buffer.readu8(grid, at + width) == value
				and buffer.readu8(used, at + width) == 0
			do
				width += 1
			end
			local height = 1
			while row + height < rows and height < maxSize do
				local below = (row + height) * cols + column
				local same = true
				for i = 0, width - 1 do
					if buffer.readu8(grid, below + i) ~= value or buffer.readu8(used, below + i) == 1 then
						same = false
						break
					end
				end
				if not same then
					break
				end
				height += 1
			end
			for r = row, row + height - 1 do
				buffer.fill(used, r * cols + column, 1, width)
			end
			table.insert(list, { value = value, column = column, row = row, width = width, height = height })
			column += width
		end
	end
	return list
end

--- Kırık çizgiyi sadeleştirir (Douglas–Peucker, `tolerance` stud): uçlar kalır.
function RegionLoader.simplify(xs: { number }, zs: { number }, tolerance: number): ({ number }, { number })
	local count = #xs
	if count <= 2 then
		return table.clone(xs), table.clone(zs)
	end
	local keep: { boolean } = table.create(count, false)
	keep[1], keep[count] = true, true
	local stack: { number } = { 1, count }
	while #stack > 0 do
		local j = table.remove(stack) :: number
		local i = table.remove(stack) :: number
		local ax, az, bx, bz = xs[i], zs[i], xs[j], zs[j]
		local dx, dz = bx - ax, bz - az
		local length = math.sqrt(dx * dx + dz * dz)
		local best, bestIndex = -1, -1
		for k = i + 1, j - 1 do
			local px, pz = xs[k] - ax, zs[k] - az
			local d = if length < 1e-9 then math.sqrt(px * px + pz * pz) else math.abs(dx * pz - dz * px) / length
			if d > best then
				best, bestIndex = d, k
			end
		end
		if best > tolerance then
			keep[bestIndex] = true
			table.insert(stack, i)
			table.insert(stack, bestIndex)
			table.insert(stack, bestIndex)
			table.insert(stack, j)
		end
	end
	local outX: { number }, outZ: { number } = {}, {}
	for k = 1, count do
		if keep[k] then
			table.insert(outX, xs[k])
			table.insert(outZ, zs[k])
		end
	end
	return outX, outZ
end

--- Kırık çizginin uzunluğu.
function RegionLoader.length(xs: { number }, zs: { number }): number
	local total = 0
	for i = 1, #xs - 1 do
		local dx, dz = xs[i + 1] - xs[i], zs[i + 1] - zs[i]
		total += math.sqrt(dx * dx + dz * dz)
	end
	return total
end

return RegionLoader
