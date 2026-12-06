--!strict
-- Şehrin planı (saf veri + yol ağı kurucu). Dünya kurucusu (sunucu) binaları, yolları, durakları ve garajları
-- buradan yerleştirir; otobüs simülasyonu ve arayüz de aynı ağı kullanır. Roblox API'si yok: CI'da test edilir.
--
-- Şehir 5 × 5 adalık bir ızgaradır; 6 × 6 yol çizgisi. Koordinatlar XZ (stud), merkez (0, 0). Kuzey −Z.
-- Güneyde (+Z) sahil ve deniz; garajlar kuzey, doğu ve batı çevre yolunun dışında.

local CityLayout = {}

CityLayout.GRID = 5 -- ada sayısı (her eksende)
CityLayout.BLOCK = 112 -- ada kenarı (stud)
CityLayout.ROAD = 28 -- yol genişliği (iki şerit + kenar)
CityLayout.LANE_OFFSET = 6.5 -- otobüsün yol ortasından sağa uzaklığı
CityLayout.PITCH = CityLayout.BLOCK + CityLayout.ROAD -- iki yol çizgisi arası
CityLayout.HALF = CityLayout.GRID * CityLayout.PITCH / 2 -- en dış yol çizgisinin merkeze uzaklığı (350)
CityLayout.GROUND_Y = 0 -- zeminin üst yüzü
CityLayout.ROAD_Y = 0.2 -- asfaltın üst yüzü
CityLayout.SHORE_Z = CityLayout.HALF + CityLayout.ROAD / 2 + 56 -- kıyı çizgisi (sahil yolu + kumsal)
CityLayout.GARAGE_SIZE = 64 -- garaj arsasının kenarı
CityLayout.GARAGE_GAP = 20 -- çevre yolu ile garaj arsası arası (bağlantı yolu)

export type StopDef = {
	id: string,
	name: string,
	-- duraklar iki kavşak arasındaki yolun ortasındadır: kavşaklar ızgara indeksleriyle (0..GRID)
	a: { number },
	b: { number },
}

export type GarageDef = {
	index: number,
	-- garajın bağlandığı çevre yolu parçası (iki kavşak) ve arsanın yönü (dışarı doğru birim vektör)
	a: { number },
	b: { number },
	outX: number,
	outZ: number,
}

export type Landmark = {
	kind: string, -- "spawn" | "gallery" | "park" | "tower"
	block: { number }, -- ada indeksi (0..GRID-1)
}

-- Durak adları: İstanbul semtlerinden esinlenilmiş, şehir kurgusaldır
CityLayout.STOPS = table.freeze({
	{ id = "kadikoy", name = "Kadıköy", a = { 0, 5 }, b = { 1, 5 } },
	{ id = "moda", name = "Moda", a = { 3, 5 }, b = { 4, 5 } },
	{ id = "uskudar", name = "Üsküdar", a = { 4, 4 }, b = { 5, 4 } },
	{ id = "besiktas", name = "Beşiktaş", a = { 5, 2 }, b = { 5, 3 } },
	{ id = "sariyer", name = "Sarıyer", a = { 4, 1 }, b = { 5, 1 } },
	{ id = "levent", name = "Levent", a = { 2, 0 }, b = { 3, 0 } },
	{ id = "sisli", name = "Şişli", a = { 0, 0 }, b = { 0, 1 } },
	{ id = "fatih", name = "Fatih", a = { 0, 2 }, b = { 0, 3 } },
	{ id = "taksim", name = "Taksim", a = { 2, 2 }, b = { 3, 2 } },
	{ id = "eminonu", name = "Eminönü", a = { 2, 3 }, b = { 2, 4 } },
	{ id = "ortakoy", name = "Ortaköy", a = { 4, 2 }, b = { 4, 3 } },
	{ id = "bakirkoy", name = "Bakırköy", a = { 1, 1 }, b = { 1, 2 } },
} :: { StopDef })

-- 8 garaj: kuzeyde 4, doğuda 2, batıda 2 (güney sahil)
CityLayout.GARAGES = table.freeze({
	{ index = 1, a = { 0, 0 }, b = { 1, 0 }, outX = 0, outZ = -1 },
	{ index = 2, a = { 1, 0 }, b = { 2, 0 }, outX = 0, outZ = -1 },
	{ index = 3, a = { 3, 0 }, b = { 4, 0 }, outX = 0, outZ = -1 },
	{ index = 4, a = { 4, 0 }, b = { 5, 0 }, outX = 0, outZ = -1 },
	{ index = 5, a = { 5, 1 }, b = { 5, 2 }, outX = 1, outZ = 0 },
	{ index = 6, a = { 5, 3 }, b = { 5, 4 }, outX = 1, outZ = 0 },
	{ index = 7, a = { 0, 1 }, b = { 0, 2 }, outX = -1, outZ = 0 },
	{ index = 8, a = { 0, 3 }, b = { 0, 4 }, outX = -1, outZ = 0 },
} :: { GarageDef })

CityLayout.LANDMARKS = table.freeze({
	{ kind = "spawn", block = { 2, 2 } }, -- merkez meydan (doğuş noktası)
	{ kind = "gallery", block = { 3, 2 } }, -- otobüs galerisi
	{ kind = "park", block = { 1, 3 } }, -- park ve saat kulesi
	{ kind = "tower", block = { 3, 3 } }, -- seyir kulesi
} :: { Landmark })

--- i. yol çizgisinin koordinatı (i = 0..GRID).
function CityLayout.roadLine(i: number): number
	return -CityLayout.HALF + i * CityLayout.PITCH
end

--- (i, j) kavşağının konumu.
function CityLayout.intersection(i: number, j: number): (number, number)
	return CityLayout.roadLine(i), CityLayout.roadLine(j)
end

--- (bi, bj) adasının merkezi (bi, bj = 0..GRID-1).
function CityLayout.blockCenter(bi: number, bj: number): (number, number)
	local x = CityLayout.roadLine(bi) + CityLayout.PITCH / 2
	local z = CityLayout.roadLine(bj) + CityLayout.PITCH / 2
	return x, z
end

local function midpoint(a: { number }, b: { number }): (number, number)
	local ax, az = CityLayout.intersection(a[1], a[2])
	local bx, bz = CityLayout.intersection(b[1], b[2])
	return (ax + bx) / 2, (az + bz) / 2
end

--- Durağın yol üzerindeki noktası (yol ortası).
function CityLayout.stopPoint(stop: StopDef): (number, number)
	return midpoint(stop.a, stop.b)
end

--- Garaj arsasının merkezi ve kapı noktası (çevre yolu üstünde).
function CityLayout.garagePlot(garage: GarageDef): (number, number)
	local gx, gz = midpoint(garage.a, garage.b)
	local distance = CityLayout.ROAD / 2 + CityLayout.GARAGE_GAP + CityLayout.GARAGE_SIZE / 2
	return gx + garage.outX * distance, gz + garage.outZ * distance
end

function CityLayout.garageGate(garage: GarageDef): (number, number)
	return midpoint(garage.a, garage.b)
end

function CityLayout.stopById(id: string): StopDef?
	for _, stop in CityLayout.STOPS do
		if stop.id == id then
			return stop
		end
	end
	return nil
end

export type Network = {
	graph: any, -- RoadGraph.Graph (modül türü döngüsel require olmasın diye any)
	intersections: { { number } }, -- [i + 1][j + 1] → düğüm
	stops: { [string]: number }, -- durak kimliği → düğüm
	stopEnds: { [string]: { a: number, b: number } }, -- durağın yolunun iki ucu (kavşak düğümleri)
	garages: { [number]: number }, -- garaj → garajın içindeki düğüm (otobüs park yeri)
	gates: { [number]: number }, -- garaj → çevre yolundaki kapı düğümü
}

--- Yol ağını kurar. RoadGraph modülü parametreyle verilir (saf modüller birbirini require etmez; test kolay).
function CityLayout.buildNetwork(RoadGraph: any): Network
	local graph = RoadGraph.new()
	local grid: { { number } } = {}
	for i = 0, CityLayout.GRID do
		grid[i + 1] = {}
		for j = 0, CityLayout.GRID do
			local x, z = CityLayout.intersection(i, j)
			grid[i + 1][j + 1] = RoadGraph.addNode(graph, { x = x, z = z })
		end
	end
	for i = 0, CityLayout.GRID do
		for j = 0, CityLayout.GRID do
			if i < CityLayout.GRID then
				RoadGraph.connect(graph, grid[i + 1][j + 1], grid[i + 2][j + 1])
			end
			if j < CityLayout.GRID then
				RoadGraph.connect(graph, grid[i + 1][j + 1], grid[i + 1][j + 2])
			end
		end
	end

	-- Durak ve garaj kapıları yol parçalarının ortasına eklenir. Bir parça bölününce sonraki ekleme o parçanın
	-- yeni uçlarını kullanmalı: bu yüzden her parça en çok bir kez bölünür (planda çakışma yok, testte denetlenir).
	local function split(a: { number }, b: { number }): number
		return RoadGraph.splitEdge(graph, grid[a[1] + 1][a[2] + 1], grid[b[1] + 1][b[2] + 1], 0.5)
	end

	local stops: { [string]: number } = {}
	local stopEnds: { [string]: { a: number, b: number } } = {}
	for _, stop in CityLayout.STOPS do
		stops[stop.id] = split(stop.a, stop.b)
		stopEnds[stop.id] = { a = grid[stop.a[1] + 1][stop.a[2] + 1], b = grid[stop.b[1] + 1][stop.b[2] + 1] }
	end

	local garages: { [number]: number } = {}
	local gates: { [number]: number } = {}
	for _, garage in CityLayout.GARAGES do
		local gate = split(garage.a, garage.b)
		local px, pz = CityLayout.garagePlot(garage)
		local depot = RoadGraph.addNode(graph, { x = px, z = pz })
		RoadGraph.connect(graph, gate, depot)
		garages[garage.index] = depot
		gates[garage.index] = gate
	end

	return {
		graph = graph,
		intersections = grid,
		stops = stops,
		stopEnds = stopEnds,
		garages = garages,
		gates = gates,
	}
end

return CityLayout
