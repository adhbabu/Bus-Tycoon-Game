--!strict
-- Yol ağı: düğümler (kavşak, durak, garaj kapısı) ve aralarındaki yollar. Saf modül (Roblox API'si yok):
-- hem sunucu hem istemci kullanır, CI'da düz Luau ile test edilir. Koordinatlar XZ düzlemindedir (stud).
-- Trafik sağdan akar: otobüsün yolu, gidiş yönünün sağına kaydırılmış çizgidir (offset).

export type Point = { x: number, z: number }

export type Graph = {
	nodes: { Point },
	adj: { { number } },
}

local RoadGraph = {}

function RoadGraph.new(): Graph
	return { nodes = {}, adj = {} }
end

function RoadGraph.addNode(graph: Graph, point: Point): number
	table.insert(graph.nodes, { x = point.x, z = point.z })
	table.insert(graph.adj, {})
	return #graph.nodes
end

local function hasLink(list: { number }, id: number): boolean
	return table.find(list, id) ~= nil
end

function RoadGraph.connect(graph: Graph, a: number, b: number)
	assert(graph.nodes[a] and graph.nodes[b], "RoadGraph.connect: bilinmeyen düğüm")
	if a == b then
		return
	end
	if not hasLink(graph.adj[a], b) then
		table.insert(graph.adj[a], b)
	end
	if not hasLink(graph.adj[b], a) then
		table.insert(graph.adj[b], a)
	end
end

function RoadGraph.disconnect(graph: Graph, a: number, b: number)
	local ia = table.find(graph.adj[a], b)
	if ia then
		table.remove(graph.adj[a], ia)
	end
	local ib = table.find(graph.adj[b], a)
	if ib then
		table.remove(graph.adj[b], ib)
	end
end

function RoadGraph.distance(p: Point, q: Point): number
	local dx, dz = q.x - p.x, q.z - p.z
	return math.sqrt(dx * dx + dz * dz)
end

--- a–b yolunun t oranındaki noktasına yeni düğüm ekler (yol ikiye bölünür). Yeni düğümün numarasını döndürür.
function RoadGraph.splitEdge(graph: Graph, a: number, b: number, t: number): number
	assert(hasLink(graph.adj[a], b), "RoadGraph.splitEdge: a ile b bağlı değil")
	local pa, pb = graph.nodes[a], graph.nodes[b]
	local id = RoadGraph.addNode(graph, { x = pa.x + (pb.x - pa.x) * t, z = pa.z + (pb.z - pa.z) * t })
	RoadGraph.disconnect(graph, a, b)
	RoadGraph.connect(graph, a, id)
	RoadGraph.connect(graph, id, b)
	return id
end

--- En kısa yol (Dijkstra, kuş uçuşu uzunlukla). Düğüm numaraları listesi ya da yol yoksa nil.
--- blocked: içinden geçilmeyecek düğümler (başlangıç ve hedef hariç; ör. hattın kendi durakları).
function RoadGraph.shortestPath(graph: Graph, from: number, to: number, blocked: { [number]: boolean }?): { number }?
	local count = #graph.nodes
	if not graph.nodes[from] or not graph.nodes[to] then
		return nil
	end
	local dist: { number } = table.create(count, math.huge)
	local prev: { number } = table.create(count, 0)
	local done: { boolean } = table.create(count, false)
	dist[from] = 0
	for _ = 1, count do
		-- Düğüm sayısı küçük (yüz civarı): yığın gerekmez
		local best, bestDist = 0, math.huge
		for i = 1, count do
			if not done[i] and dist[i] < bestDist then
				best, bestDist = i, dist[i]
			end
		end
		if best == 0 or best == to then
			break
		end
		done[best] = true
		for _, nextId in graph.adj[best] do
			if blocked and blocked[nextId] and nextId ~= to then
				continue
			end
			local candidate = bestDist + RoadGraph.distance(graph.nodes[best], graph.nodes[nextId])
			if candidate < dist[nextId] then
				dist[nextId] = candidate
				prev[nextId] = best
			end
		end
	end
	if dist[to] == math.huge then
		return nil
	end
	local path = { to }
	local current = to
	while current ~= from do
		current = prev[current]
		table.insert(path, 1, current)
	end
	return path
end

function RoadGraph.polyline(graph: Graph, path: { number }): { Point }
	local points = {}
	for _, id in path do
		local p = graph.nodes[id]
		table.insert(points, { x = p.x, z = p.z })
	end
	return points
end

function RoadGraph.length(points: { Point }): number
	local total = 0
	for i = 2, #points do
		total += RoadGraph.distance(points[i - 1], points[i])
	end
	return total
end

local function direction(p: Point, q: Point): (number, number)
	local d = RoadGraph.distance(p, q)
	if d < 1e-6 then
		return 0, 0
	end
	return (q.x - p.x) / d, (q.z - p.z) / d
end

--- Çizgiyi gidiş yönünün sağına kaydırır (sağdan trafik şeridi). Sağ: (-dz, dx) — Roblox'ta -Z'ye bakan için +X.
--- Köşelerde iki komşu parçanın kaydırmalarının kesişimi alınır (dik dönüşte köşe √2 kat uzağa düşer).
function RoadGraph.offset(points: { Point }, amount: number): { Point }
	local n = #points
	if n < 2 then
		return points
	end
	local result = {}
	for i = 1, n do
		local inX, inZ = 0, 0
		local outX, outZ = 0, 0
		if i > 1 then
			inX, inZ = direction(points[i - 1], points[i])
		end
		if i < n then
			outX, outZ = direction(points[i], points[i + 1])
		end
		if i == 1 then
			inX, inZ = outX, outZ
		elseif i == n then
			outX, outZ = inX, inZ
		end
		-- iki parçanın sağ normallerinin ortalaması, kesişime göre ölçeklenir
		local nx, nz = -(inZ + outZ), inX + outX
		local len = math.sqrt(nx * nx + nz * nz)
		local p = points[i]
		if len < 1e-6 then
			-- geri dönüş (U dönüşü): gelen yönün sağı
			table.insert(result, { x = p.x - inZ * amount, z = p.z + inX * amount })
		else
			nx, nz = nx / len, nz / len
			local cosHalf = nx * -inZ + nz * inX -- normal ile gelen parçanın sağ normali arasındaki açının kosinüsü
			local scale = amount / math.max(cosHalf, 0.35)
			table.insert(result, { x = p.x + nx * scale, z = p.z + nz * scale })
		end
	end
	return result
end

--- Köşeleri yuvarlar: her iç köşe, yarıçapı komşu parçaların yarısını geçmeyen bir eğriyle değişir.
function RoadGraph.smooth(points: { Point }, radius: number, steps: number): { Point }
	local n = #points
	if n < 3 or radius <= 0 then
		return points
	end
	local result = { points[1] }
	for i = 2, n - 1 do
		local prev, corner, nextP = points[i - 1], points[i], points[i + 1]
		local inX, inZ = direction(prev, corner)
		local outX, outZ = direction(corner, nextP)
		local straight = math.abs(inX * outZ - inZ * outX) < 1e-3 and (inX * outX + inZ * outZ) > 0
		if straight then
			table.insert(result, corner)
		else
			local r = math.min(radius, RoadGraph.distance(prev, corner) * 0.5, RoadGraph.distance(corner, nextP) * 0.5)
			local a = { x = corner.x - inX * r, z = corner.z - inZ * r }
			local b = { x = corner.x + outX * r, z = corner.z + outZ * r }
			for s = 0, steps do
				local t = s / steps
				local u = 1 - t
				-- ikinci derece Bézier: a → köşe → b
				table.insert(result, {
					x = u * u * a.x + 2 * u * t * corner.x + t * t * b.x,
					z = u * u * a.z + 2 * u * t * corner.z + t * t * b.z,
				})
			end
		end
	end
	table.insert(result, points[n])
	return result
end

--- Çizgi üzerinde baştan `distance` stud ilerideki nokta ve o andaki yön (birim vektör).
function RoadGraph.sample(points: { Point }, distance: number): (Point, number, number)
	local n = #points
	if n == 0 then
		return { x = 0, z = 0 }, 0, 1
	end
	if n == 1 then
		return points[1], 0, 1
	end
	local remaining = math.max(distance, 0)
	for i = 2, n do
		local p, q = points[i - 1], points[i]
		local seg = RoadGraph.distance(p, q)
		if remaining <= seg or i == n then
			local t = if seg > 1e-6 then math.clamp(remaining / seg, 0, 1) else 1
			local dx, dz = direction(p, q)
			return { x = p.x + (q.x - p.x) * t, z = p.z + (q.z - p.z) * t }, dx, dz
		end
		remaining -= seg
	end
	return points[n], 0, 1
end

--- Uzaktan gönderim için düz sayı dizisi {x1, z1, x2, z2, ...} (yuvarlanmış: ağ trafiği az olsun).
function RoadGraph.flatten(points: { Point }): { number }
	local flat = table.create(#points * 2)
	for _, p in points do
		table.insert(flat, math.round(p.x * 10) / 10)
		table.insert(flat, math.round(p.z * 10) / 10)
	end
	return flat
end

function RoadGraph.unflatten(flat: { number }): { Point }
	local points = {}
	for i = 1, #flat - 1, 2 do
		table.insert(points, { x = flat[i], z = flat[i + 1] })
	end
	return points
end

return RoadGraph
