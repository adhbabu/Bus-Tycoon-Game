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
