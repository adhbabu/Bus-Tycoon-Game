--!strict
-- Şehrin yol ağı: sunucuda tek kopya (CityLayout.buildNetwork bir kez çağrılır). Güzergâh ve hat uzunlukları
-- önbelleğe alınır (ağ değişmez).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local RoadGraph = require(ReplicatedStorage.Shared.Util.RoadGraph)

type Point = RoadGraph.Point

local built = CityLayout.buildNetwork(RoadGraph)
local graph: RoadGraph.Graph = built.graph

local Network = {}

Network.graph = graph
Network.stops = built.stops -- durak kimliği → düğüm
Network.garages = built.garages -- garaj → garaj içindeki düğüm
Network.gates = built.gates -- garaj → çevre yolundaki kapı düğümü

local routeCache: { [string]: { Point } } = {}
local lengthCache: { [string]: number } = {}

--- Durağın düğümü (bilinmeyen durak: nil).
function Network.stopNode(stopId: string): number?
	return built.stops[stopId]
end

--- Garajın içindeki düğüm (bilinmeyen garaj: nil).
function Network.depotNode(index: number): number?
	return built.garages[index]
end

--- İki düğüm arası şerit çizgisi: en kısa yol → sağ şeride kaydırılmış (yuvarlanmamış). Paylaşılan tablo:
--- çağıran değiştirmemeli. Yol yoksa nil.
function Network.route(from: number, to: number): { Point }?
	local key = `{from}>{to}`
	local cached = routeCache[key]
	if cached then
		return cached
	end
	local path = RoadGraph.shortestPath(graph, from, to)
	if not path or #path < 2 then
		return nil
	end
	local points = RoadGraph.offset(RoadGraph.polyline(graph, path), CityLayout.LANE_OFFSET)
	table.freeze(points)
	routeCache[key] = points
	return points
end

local function lane(points: { Point }): { Point }
	local result = RoadGraph.offset(points, CityLayout.LANE_OFFSET)
	table.freeze(result)
	return result
end

local function append(path: { number }, middle: { number })
	for _, id in middle do
		if path[#path] ~= id then
			table.insert(path, id)
		end
	end
end

local function garageDef(index: number): CityLayout.GarageDef?
	for _, garage in CityLayout.GARAGES do
		if garage.index == index then
			return garage
		end
	end
	return nil
end

export type YardFrame = { x: number, z: number, outX: number, outZ: number }

--- Garaj arsasının merkezi ve dışarı yönü (kapıdan arsaya doğru birim vektör).
function Network.yardFrame(index: number): YardFrame?
	local garage = garageDef(index)
	if not garage then
		return nil
	end
	local cx, cz = CityLayout.garagePlot(garage)
	return { x = cx, z = cz, outX = garage.outX, outZ = garage.outZ }
end

--- Avlu girişi: arsanın kapıya bakan kenarının biraz önü (bağlantı yolunun üstü).
local function yardEntrance(index: number): Point?
	local frame = Network.yardFrame(index)
	if not frame then
		return nil
	end
	local back = CityLayout.GARAGE_SIZE / 2 + 4
	return { x = frame.x - frame.outX * back, z = frame.z - frame.outZ * back }
end

--- Duraktan durağa sefer: durak yolunun b ucuna doğru çıkar, hedefe a ucundan girer. Böylece araç durakta U
--- dönüşü yapmaz (bir ada dolanır) ve hep sığınağın olduğu şeritte (a → b yönünün sağı) durur. Yol yoksa nil.
function Network.stopToStop(fromStop: string, toStop: string): { Point }?
	local key = `s{fromStop}>s{toStop}`
	local cached = routeCache[key]
	if cached then
		return cached
	end
	local s1, s2 = built.stops[fromStop], built.stops[toStop]
	local e1, e2 = built.stopEnds[fromStop], built.stopEnds[toStop]
	if not s1 or not s2 or not e1 or not e2 or s1 == s2 then
		return nil
	end
	local middle = if e1.b == e2.a
		then { e1.b }
		else RoadGraph.shortestPath(graph, e1.b, e2.a, { [s1] = true, [s2] = true })
	if not middle then
		return nil
	end
	local path = { s1 }
	append(path, middle)
	append(path, { s2 })
	local points = lane(RoadGraph.polyline(graph, path))
	routeCache[key] = points
	return points
end

--- Garajdan durağa: avlu girişi → kapı → … → durağa a ucundan. Yol yoksa nil.
function Network.garageToStop(index: number, toStop: string): { Point }?
	local key = `g{index}>s{toStop}`
	local cached = routeCache[key]
	if cached then
		return cached
	end
	local gate, s2, e2 = built.gates[index], built.stops[toStop], built.stopEnds[toStop]
	local entrance = yardEntrance(index)
	if not gate or not s2 or not e2 or not entrance then
		return nil
	end
	local middle = if gate == e2.a then { gate } else RoadGraph.shortestPath(graph, gate, e2.a, { [s2] = true })
	if not middle then
		return nil
	end
	local path: { number } = {}
	append(path, middle)
	append(path, { s2 })
	local points = RoadGraph.polyline(graph, path)
	table.insert(points, 1, entrance)
	points = lane(points)
	routeCache[key] = points
	return points
end

--- Duraktan garaja: durak yolunun b ucuna doğru çıkar → … → kapı → avlu girişi. Yol yoksa nil.
function Network.stopToGarage(fromStop: string, index: number): { Point }?
	local key = `s{fromStop}>g{index}`
	local cached = routeCache[key]
	if cached then
		return cached
	end
	local s1, e1, gate = built.stops[fromStop], built.stopEnds[fromStop], built.gates[index]
	local entrance = yardEntrance(index)
	if not s1 or not e1 or not gate or not entrance then
		return nil
	end
	local middle = if e1.b == gate then { gate } else RoadGraph.shortestPath(graph, e1.b, gate, { [s1] = true })
	if not middle then
		return nil
	end
	local path = { s1 }
	append(path, middle)
	local points = RoadGraph.polyline(graph, path)
	table.insert(points, entrance)
	points = lane(points)
	routeCache[key] = points
	return points
end

--- Hat uzunluğu (yol ortasından, gidiş; iki yön aynı). Geçersiz ya da ulaşılamaz duraklar: 0.
function Network.lineLength(stopA: string, stopB: string): number
	local key = if stopA < stopB then `{stopA}|{stopB}` else `{stopB}|{stopA}`
	local cached = lengthCache[key]
	if cached then
		return cached
	end
	local a, b = built.stops[stopA], built.stops[stopB]
	if not a or not b or a == b then
		return 0
	end
	local path = RoadGraph.shortestPath(graph, a, b)
	local length = if path then RoadGraph.length(RoadGraph.polyline(graph, path)) else 0
	lengthCache[key] = length
	return length
end

return Network
