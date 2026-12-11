--!strict
-- Köprüler: köprü bayraklı kenarlar (ortası suyun üstünde) kalın tabliye + iki yanda korkuluk duvarı olur. Yol
-- yüzeyi Roads ile aynı ölçüde ve yükseklikte (City.ROAD_Y) kalır: otobüsler o yükseklikte sürer. Çoğu suyun
-- üstünde ve uzun açıklıklar (Boğaz ve Haliç köprüleri) asma köprüdür: iki yüksek kule (yalnız bunlar gölge
-- düşürür), sarkan ince halatlar ve askılar. Gece: korkuluklar neon camgöbeği (asma köprüde neon pembe), halatlar ve
-- askılar neon pembe parlar, kuleler koyu mor. Toplam parça sayısı LIMIT'i aşmaz.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Style = require(ReplicatedStorage.Shared.Style)
local CityCodec = require(ReplicatedStorage.Shared.Util.CityCodec)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Parts = require(script.Parent.Parts)
local Roads = require(script.Parent.Roads)

local Bridges = {}

type Point = { x: number, z: number }
type Span = { points: { Point }, length: number, kind: number }

local LIMIT = 500 -- en çok parça
local LONG_SPAN = 60 -- bundan uzun açıklık asma köprü olur (stud)
local WATER_SHARE = 0.55 -- asma köprü için açıklığın en az bu kadarı suyun üstünde olmalı
local SLAB = 0.9 -- tabliye kalınlığı
local BORDER = 0.5 -- korkuluk duvarının eni
local RAIL_HEIGHT = 0.7 -- duvarın yol yüzeyinden yüksekliği
local DECK_PARTS = 3 -- kenar başına: tabliye + iki duvar
local LEG = 1.3 -- kule ayağının kalınlığı
local SEA_FLOOR = -8 -- kule ayakları buraya kadar iner
local CABLE = 0.35
local HANGER = 0.18
local MAIN_SEGMENTS = 8 -- ana açıklıktaki halat parçası sayısı
local SUSPENSION_PARTS = 8 + 2 * (MAIN_SEGMENTS + 2) + 2 * (MAIN_SEGMENTS - 1) -- kuleler + halatlar + askılar
local PYLON = Parts.hex("#3A2E5C") -- asma köprü kulesi (koyu mor)
local CABLE_COLOR = Style.neon.pink -- halat, askı ve asma köprü korkuluğu (neon)
local RAIL_COLOR = Style.neon.cyan -- köprü korkuluğu (neon)
local NEON = Enum.Material.Neon

local count = 0 -- bu kurulumda eklenen parça

local function block(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
): Part
	count += 1
	return Parts.part(parent, name, size, cframe, color, material)
end

-- Köprü kenarlarını ortak düğümlerinden birleştirir: her eleman bir köprünün kenar listesi.
local function chains(graph: CityCodec.Graph): { { number } }
	local byNode: { [number]: { number } } = {}
	local edges: { number } = {}
	for edge = 1, graph.edgeCount do
		local flag = graph.flags[edge]
		if flag >= Roads.BRIDGE and flag < Roads.TUNNEL then -- su altı tüneli köprü değil (çizilmez)
			table.insert(edges, edge)
			for _, node in { graph.a[edge], graph.b[edge] } do
				local list = byNode[node] or {}
				byNode[node] = list
				table.insert(list, edge)
			end
		end
	end
	local seen: { [number]: boolean } = {}
	local result: { { number } } = {}
	for _, first in edges do
		if not seen[first] then
			seen[first] = true
			local members: { number } = {}
			local stack = { first }
			while #stack > 0 do
				local current = table.remove(stack) :: number
				table.insert(members, current)
				for _, node in { graph.a[current], graph.b[current] } do
					for _, other in byNode[node] do
						if not seen[other] then
							seen[other] = true
							table.insert(stack, other)
						end
					end
				end
			end
			table.insert(result, members)
		end
	end
	return result
end

-- Köprünün açıklığı: birbirine en uzak iki düğümü arasındaki yol (noktalar), uzunluğu ve yol sınıfı.
local function spanOf(graph: CityCodec.Graph, members: { number }): Span
	local neighbours: { [number]: { number } } = {}
	local nodes: { number } = {}
	local function link(from: number, to: number)
		local list = neighbours[from]
		if not list then
			list = {}
			neighbours[from] = list
			table.insert(nodes, from)
		end
		table.insert(list, to)
	end
	for _, edge in members do
		link(graph.a[edge], graph.b[edge])
		link(graph.b[edge], graph.a[edge])
	end

	local first, last, best = nodes[1], nodes[1], -1
	for i = 1, #nodes do
		for j = i + 1, #nodes do
			local p, q = nodes[i], nodes[j]
			local distance = (graph.x[p] - graph.x[q]) ^ 2 + (graph.z[p] - graph.z[q]) ^ 2
			if distance > best then
				first, last, best = p, q, distance
			end
		end
	end

	-- aralarındaki yol: genişlik öncelikli arama, sonra sondan başa geri izleme
	local previous: { [number]: number } = { [first] = first }
	local queue = { first }
	local head = 1
	while head <= #queue do
		local node = queue[head]
		head += 1
		for _, other in neighbours[node] do
			if not previous[other] then
				previous[other] = node
				table.insert(queue, other)
			end
		end
	end
	local points: { Point } = {}
	local cursor = last
	for _ = 1, #nodes do
		if cursor == first then
			break
		end
		table.insert(points, { x = graph.x[cursor], z = graph.z[cursor] })
		cursor = previous[cursor] or first
	end
	table.insert(points, { x = graph.x[first], z = graph.z[first] })

	local length = 0
	for i = 1, #points - 1 do
		local p, q = points[i], points[i + 1]
		length += math.sqrt((q.x - p.x) ^ 2 + (q.z - p.z) ^ 2)
	end
	return { points = points, length = length, kind = graph.flags[members[1]] % 4 }
end

-- Yol boyunca `distance` uzaklıktaki nokta ve oradaki yön (x, z, yönX, yönZ).
local function locate(points: { Point }, distance: number): (number, number, number, number)
	local remaining = math.max(distance, 0)
	local segments = #points - 1
	for i = 1, segments do
		local p, q = points[i], points[i + 1]
		local dx, dz = q.x - p.x, q.z - p.z
		local length = math.sqrt(dx * dx + dz * dz)
		if length > 0 and (remaining <= length or i == segments) then
			local t = math.min(remaining / length, 1)
			return p.x + dx * t, p.z + dz * t, dx / length, dz / length
		end
		remaining -= length
	end
	local last = points[#points]
	return last.x, last.z, 1, 0
end

-- Açıklığın suyun üstündeki payı (0..1)
local function waterShare(span: Span): number
	local samples = math.max(2, math.ceil(span.length / 4))
	local wet = 0
	for k = 0, samples do
		local x, z = locate(span.points, span.length * k / samples)
		if CityStore.classAt(x, z) == CityStore.WATER then
			wet += 1
		end
	end
	return wet / (samples + 1)
end

-- Bir köprü kenarı: yol renginde kalın tabliye (üst yüzü Roads ile aynı) ve iki yanda korkuluk duvarı.
local function deck(folder: Instance, graph: CityCodec.Graph, edge: number, railColor: Color3)
	local a, b = graph.a[edge], graph.b[edge]
	local ax, az, bx, bz = graph.x[a], graph.z[a], graph.x[b], graph.z[b]
	local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
	if length < 0.05 then
		return
	end
	local kind = graph.flags[edge] % 4
	local width = Roads.width(kind)
	local top = Roads.top(kind)
	local frame = CFrame.lookAt(Vector3.new((ax + bx) / 2, 0, (az + bz) / 2), Vector3.new(bx, 0, bz))

	-- uçlar Roads ile aynı gönye payıyla uzar: yolla ve komşu tabliyeyle boşluksuz, taşmasız birleşir
	local startExt, endExt = Roads.extension(edge, a), Roads.extension(edge, b)
	local total = length + startExt + endExt
	local shift = (endExt - startExt) / 2 -- b'ye doğru (çerçevenin önü: yerel −Z)

	local slabSize = Vector3.new(width, SLAB, total)
	block(folder, "Deck", slabSize, frame * CFrame.new(0, top - SLAB / 2, -shift), Roads.color(kind))

	local wallHeight = SLAB + RAIL_HEIGHT
	local wallSize = Vector3.new(BORDER, wallHeight, total)
	local wallY = top + RAIL_HEIGHT - wallHeight / 2
	for _, side in { -1, 1 } do
		local offset = CFrame.new(side * (width + BORDER) / 2, wallY, -shift)
		block(folder, "Rail", wallSize, frame * offset, railColor, NEON)
	end
end

-- Kule: tabliyenin iki yanında deniz tabanından yükselen iki ayak ve iki bağ kirişi. `frame` köprü yönüne bakar.
local function tower(folder: Instance, frame: CFrame, reach: number, deckY: number, topY: number)
	local legSize = Vector3.new(LEG, topY - SEA_FLOOR, LEG)
	local legY = (topY + SEA_FLOOR) / 2
	for _, side in { -1, 1 } do
		Parts.shadow(block(folder, "Pylon", legSize, frame * CFrame.new(side * reach, legY, 0), PYLON))
	end
	local tieSize = Vector3.new(2 * reach + LEG, LEG * 0.8, LEG * 0.8)
	for _, y in { topY - LEG, deckY + (topY - deckY) * 0.45 } do
		Parts.shadow(block(folder, "PylonTie", tieSize, frame * CFrame.new(0, y, 0), PYLON))
	end
end

-- Asma köprü süsü: açıklığın %20 ve %80'inde birer kule; her yanda uçtan kule tepesine çıkan, ana açıklıkta
-- sarkan halat ve halattan korkuluğa inen askılar.
local function suspension(folder: Instance, span: Span)
	local total = span.length
	local deckY = Roads.top(span.kind)
	local half = Roads.width(span.kind) / 2 + BORDER -- tabliyenin (duvarlarla) yarı genişliği
	local railY = deckY + RAIL_HEIGHT
	local topY = deckY + math.clamp(total * 0.16, 12, 30)
	local lowY = railY + 0.8 -- halatın en alçak noktası
	local s1, s2 = total * 0.2, total * 0.8

	for _, distance in { s1, s2 } do
		local x, z, ux, uz = locate(span.points, distance)
		local frame = CFrame.lookAt(Vector3.new(x, 0, z), Vector3.new(x + ux, 0, z + uz))
		tower(folder, frame, half + LEG / 2, deckY, topY)
	end

	for _, side in { -1, 1 } do
		local offset = side * (half - BORDER / 2) -- halat korkuluk duvarının üstünde
		local function point(distance: number, y: number): Vector3
			local x, z, ux, uz = locate(span.points, distance)
			return Vector3.new(x - uz * offset, y, z + ux * offset)
		end
		local from = point(0, railY)
		local function extend(distance: number, y: number)
			local to = point(distance, y)
			local length = (to - from).Magnitude
			if length > 0.05 then
				local size = Vector3.new(CABLE, CABLE, length)
				block(folder, "Cable", size, CFrame.lookAt((from + to) / 2, to), CABLE_COLOR, NEON)
			end
			from = to
		end
		extend(s1, topY)
		for k = 1, MAIN_SEGMENTS - 1 do
			local t = k / MAIN_SEGMENTS
			local y = lowY + (topY - lowY) * (2 * t - 1) ^ 2
			extend(s1 + (s2 - s1) * t, y)
			local hangerSize = Vector3.new(HANGER, y - railY, HANGER)
			block(folder, "Hanger", hangerSize, CFrame.new(from.X, (y + railY) / 2, from.Z), CABLE_COLOR, NEON)
		end
		extend(s2, topY)
		extend(total, railY)
	end
end

--- Köprüleri `parent` altındaki Bridges klasörüne kurar.
function Bridges.build(parent: Instance)
	count = 0
	local folder = Parts.folder(parent, "Bridges")
	local graph = CityStore.graph()
	local long: { Span } = {}
	for _, members in chains(graph) do
		local span = spanOf(graph, members)
		local suspended = span.length >= LONG_SPAN and waterShare(span) >= WATER_SHARE
		if suspended then
			table.insert(long, span)
		end
		for _, edge in members do
			if count + DECK_PARTS <= LIMIT then
				deck(folder, graph, edge, if suspended then CABLE_COLOR else RAIL_COLOR)
			end
		end
	end

	-- asma köprü süsleri: en uzundan başlayarak, parça sınırı elverdiğince
	table.sort(long, function(a: Span, b: Span): boolean
		return a.length > b.length
	end)
	for _, span in long do
		if count + SUSPENSION_PARTS <= LIMIT then
			suspension(folder, span)
		end
	end
end

return Bridges
