--!strict
-- Şehrin yol ağı: gerçek yol çizgesi (CityStore.graph) üstünde sunucudaki tek yol bulucu. Maliyet yol sınıfına
-- göredir (ana 1, ara 1,15, mahalle 1,4): otobüsler ana yolları yeğler; dönen uzunluklar gerçek uzunluktur.
--
-- Güzergâhlar düğüm çiftine göre önbelleklenir. Bir çiftin yolu hep küçük numaralı düğümden büyüğüne doğru
-- hesaplanır, ters yön onun tersidir: gidiş ile dönüş aynı yoldan geçer ve aynı uzunluktadır.
-- Dönen nokta listeleri paylaşılır ve dondurulmuştur (table.freeze): çağıran değiştiremez, kopyalayıp kullanır.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local PathFinder = require(ReplicatedStorage.Shared.Util.PathFinder)
local RoadGraph = require(ReplicatedStorage.Shared.Util.RoadGraph)
local CityStore = require(script.Parent.CityStore)

export type Point = RoadGraph.Point

type Entry = {
	centre: { Point }?, -- yol ortası (nil: yol yok)
	nodes: { number }?, -- yol ortasının noktalarıyla bire bir düğüm numaraları (başka oyunculara giden güzergâh)
	length: number, -- yol ortasından gerçek uzunluk (stud)
	lane: { Point }?, -- sağ şerit (ilk istekte hesaplanır)
	laneLength: number,
}

-- yol sınıfı 0 ana, 1 ara, 2 mahalle; dünya haritasında 0 otoyol, 1 ana yol, 2 feribot (bölge üreticisinin maliyetleri)
local CLASS_COST = if City.IS_WORLD then { 1, 1.25, 2.2 } else { 1, 1.15, 1.4 }
local KEY_BASE = 131072 -- önbellek anahtarı: from * KEY_BASE + to (düğüm numaraları 65536'yı geçmez)
local MAX_ROUTES = 1500 -- önbellekteki güzergâh bu sayıya varınca önbellek boşaltılır (gerekenler yeniden hesaplanır)
local MIN_STEP = 0.05 -- bundan yakın ardışık noktalar tek nokta sayılır

local Network = {}

local finder: PathFinder.Finder? = nil
local finderFailed = false
local nodeCount = 0
local routes: { [number]: Entry } = {}
local routeCount = 0
local lengths: { [number]: number } = {} -- hat uzunlukları (durak çifti; küçük sayılar, hiç boşaltılmaz)

-- Yol bulucu ilk istekte kurulur (şehir verisi o zaman çözülür). Veri bozuksa bir kez uyarılır, yol bulunmaz.
local function getFinder(): PathFinder.Finder?
	local current = finder
	if current or finderFailed then
		return current
	end
	local ok, result = pcall(function(): PathFinder.Finder
		return PathFinder.new(CityStore.graph(), CLASS_COST)
	end)
	if not ok then
		finderFailed = true
		warn(`[Network] yol ağı kurulamadı: {tostring(result)}`)
		return nil
	end
	finder = result
	nodeCount = result.nodeCount
	return result
end

local function validNode(node: number): boolean
	return node == node and node >= 1 and node <= nodeCount and node % 1 == 0
end

local function store(key: number, entry: Entry)
	if routeCount >= MAX_ROUTES then
		table.clear(routes)
		routeCount = 0
	end
	routes[key] = entry
	routeCount += 1
end

local function reversed<T>(list: { T }): { T }
	local count = #list
	local result: { T } = table.create(count)
	for i = count, 1, -1 do
		table.insert(result, list[i])
	end
	return table.freeze(result)
end

-- from → to en kısa yol (yol bulucuyla). Yol yoksa centre = nil.
local function compute(pathFinder: PathFinder.Finder, from: number, to: number): Entry
	local entry: Entry = { centre = nil, nodes = nil, length = 0, lane = nil, laneLength = 0 }
	local path, length = PathFinder.path(pathFinder, from, to)
	if not path or #path < 2 then
		return entry
	end
	-- üst üste binen ardışık düğümler atılır: sıfır boylu parçada şerit kaydırması sapar
	local points: { Point } = table.create(#path)
	local nodes: { number } = table.create(#path)
	for _, node in path do
		local point: Point = table.freeze({ x = pathFinder.x[node], z = pathFinder.z[node] })
		local last = points[#points]
		if not last or RoadGraph.distance(last, point) > MIN_STEP then
			table.insert(points, point)
			table.insert(nodes, node)
		end
	end
	if #points < 2 then
		return entry
	end
	entry.centre = table.freeze(points)
	entry.nodes = table.freeze(nodes)
	entry.length = length
	return entry
end

-- Düğüm çiftinin önbellek kaydı (geçersiz düğüm ya da aynı düğüm: nil).
local function lookup(from: number, to: number): Entry?
	local pathFinder = getFinder()
	if not pathFinder or not validNode(from) or not validNode(to) or from == to then
		return nil
	end
	local key = from * KEY_BASE + to
	local cached = routes[key]
	if cached then
		return cached
	end
	local entry: Entry
	if from < to then
		entry = compute(pathFinder, from, to)
	else
		-- ters yön: küçükten büyüğe hesaplanan yolun tersi
		local forward = lookup(to, from)
		local centre = if forward then forward.centre else nil
		local nodes = if forward then forward.nodes else nil
		entry = {
			centre = if centre then reversed(centre) else nil,
			nodes = if nodes then reversed(nodes) else nil,
			length = if forward then forward.length else 0,
			lane = nil,
			laneLength = 0,
		}
	end
	store(key, entry)
	return entry
end

--- Durağın yol ağındaki düğümü (bilinmeyen durak: nil).
function Network.stopNode(stopId: string): number?
	local stop = City.stopById(stopId)
	if not stop or not getFinder() or not validNode(stop.node) then
		return nil
	end
	return stop.node
end

--- Garajın yola bağlandığı düğüm (bilinmeyen garaj: nil).
function Network.depotNode(index: number): number?
	local depot = City.depot(index)
	if not depot or not getFinder() or not validNode(depot.node) then
		return nil
	end
	return depot.node
end

--- İki düğüm arası yol ortası çizgisi ve gerçek uzunluğu. Yol yoksa, düğüm geçersizse ya da iki düğüm aynıysa
--- (nil, 0). Liste paylaşılır ve dondurulmuştur.
function Network.centreline(fromNode: number, toNode: number): ({ Point }?, number)
	local entry = lookup(fromNode, toNode)
	local centre = if entry then entry.centre else nil
	if not entry or not centre then
		return nil, 0
	end
	return centre, entry.length
end

--- Aynı yol, gidiş yönünün sağına City.LANE_OFFSET kadar kaydırılmış (otobüsün şeridi; köşeler yuvarlanmamış) ve
--- o çizginin uzunluğu. Yol yoksa (nil, 0). Liste paylaşılır ve dondurulmuştur.
function Network.route(fromNode: number, toNode: number): ({ Point }?, number)
	local entry = lookup(fromNode, toNode)
	local centre = if entry then entry.centre else nil
	if not entry or not centre then
		return nil, 0
	end
	local lane = entry.lane
	if not lane then
		local shifted = RoadGraph.offset(centre, City.LANE_OFFSET)
		for _, point in shifted do
			table.freeze(point)
		end
		table.freeze(shifted)
		entry.lane = shifted
		entry.laneLength = RoadGraph.length(shifted)
		lane = shifted
	end
	return lane, entry.laneLength
end

--- Hattın güzergâhı düğüm numaralarıyla: stopA'dan stopB'ye yol ortası (Network.centreline ile aynı noktalar, aynı
--- sıra). Geçersiz, aynı ya da ulaşılamayan duraklar: nil. Liste paylaşılır ve dondurulmuştur.
function Network.lineNodes(stopA: string, stopB: string): { number }?
	local a, b = Network.stopNode(stopA), Network.stopNode(stopB)
	if not a or not b then
		return nil
	end
	local entry = lookup(a, b)
	return if entry then entry.nodes else nil
end

--- Düğümün konumu (x, z); geçersiz düğüm: nil.
function Network.nodePosition(node: number): (number?, number?)
	local pathFinder = getFinder()
	if not pathFinder or not validNode(node) then
		return nil, nil
	end
	return pathFinder.x[node], pathFinder.z[node]
end

--- Hat uzunluğu (yol ortasından, gidiş; iki yön aynı). Geçersiz, aynı ya da ulaşılamayan duraklar: 0.
function Network.lineLength(stopA: string, stopB: string): number
	local a, b = Network.stopNode(stopA), Network.stopNode(stopB)
	if not a or not b or a == b then
		return 0
	end
	local low, high = math.min(a, b), math.max(a, b)
	local key = low * KEY_BASE + high
	local cached = lengths[key]
	if cached then
		return cached
	end
	local entry = lookup(low, high)
	local length = if entry then entry.length else 0
	lengths[key] = length
	return length
end

return Network
