--!strict
-- Yol ağında en kısa yol (saf): ikili yığınlı Dijkstra, komşuluk dizileri önceden kurulur. 17 bin düğümlü
-- şehir ağında bir sorgu birkaç milisaniye sürer. Roblox API'si yok: CI'da düz Luau ile test edilir.
-- Maliyet = uzunluk × sınıf çarpanı (ana yollar tercih edilir); dönen uzunluk gerçek (çarpansız) uzunluktur.

export type Graph = {
	nodeCount: number,
	x: { number },
	z: { number },
	edgeCount: number,
	a: { number },
	b: { number },
	flags: { number },
}

export type Point = { x: number, z: number }

export type Finder = {
	nodeCount: number,
	x: { number },
	z: { number },
	start: { number }, -- düğümün komşu listesinin başı (CSR); start[n + 1] son + 1
	to: { number },
	cost: { number },
	length: { number },
	-- sorgu belleği (her sorguda yeniden ayrılmaz)
	dist: { number },
	prev: { number },
	prevLength: { number },
	stamp: { number },
	query: number,
}

local PathFinder = {}

--- classCost[sınıf + 1]: o sınıftaki yolun maliyet çarpanı (ör. { 1, 1.15, 1.4 }).
function PathFinder.new(graph: Graph, classCost: { number }): Finder
	local n = graph.nodeCount
	local degree: { number } = table.create(n + 1, 0)
	for i = 1, graph.edgeCount do
		degree[graph.a[i]] += 1
		degree[graph.b[i]] += 1
	end
	local start: { number } = table.create(n + 1, 0)
	local total = 1
	for i = 1, n do
		start[i] = total
		total += degree[i]
	end
	start[n + 1] = total
	local fill: { number } = table.create(n, 0)
	local to: { number } = table.create(total - 1, 0)
	local cost: { number } = table.create(total - 1, 0)
	local length: { number } = table.create(total - 1, 0)
	for i = 1, graph.edgeCount do
		local a, b = graph.a[i], graph.b[i]
		local dx, dz = graph.x[b] - graph.x[a], graph.z[b] - graph.z[a]
		local len = math.sqrt(dx * dx + dz * dz)
		local weighted = len * (classCost[graph.flags[i] % 4 + 1] or 1)
		local ia = start[a] + fill[a]
		fill[a] += 1
		to[ia], cost[ia], length[ia] = b, weighted, len
		local ib = start[b] + fill[b]
		fill[b] += 1
		to[ib], cost[ib], length[ib] = a, weighted, len
	end
	return {
		nodeCount = n,
		x = graph.x,
		z = graph.z,
		start = start,
		to = to,
		cost = cost,
		length = length,
		dist = table.create(n, 0),
		prev = table.create(n, 0),
		prevLength = table.create(n, 0),
		stamp = table.create(n, 0),
		query = 0,
	}
end

--- from → to en kısa yol: (düğüm listesi, gerçek uzunluk). Yol yoksa ya da düğüm geçersizse nil.
function PathFinder.path(finder: Finder, from: number, to: number): ({ number }?, number)
	local n = finder.nodeCount
	if from < 1 or from > n or to < 1 or to > n or from ~= from or to ~= to then
		return nil, 0
	end
	if from == to then
		return { from }, 0
	end
	finder.query += 1
	local query = finder.query
	local dist, prev, prevLength, stamp = finder.dist, finder.prev, finder.prevLength, finder.stamp
	local start, edgeTo, edgeCost, edgeLength = finder.start, finder.to, finder.cost, finder.length

	-- ikili yığın (anahtar: maliyet)
	local heapCost: { number } = { 0 }
	local heapNode: { number } = { from }
	local size = 1
	dist[from] = 0
	prev[from] = 0
	stamp[from] = query

	local found = false
	while size > 0 do
		local cost, node = heapCost[1], heapNode[1]
		-- kökü çıkar
		local lastCost, lastNode = heapCost[size], heapNode[size]
		heapCost[size], heapNode[size] = nil :: any, nil :: any
		size -= 1
		if size > 0 then
			local i = 1
			while true do
				local child = i * 2
				if child > size then
					break
				end
				if child < size and heapCost[child + 1] < heapCost[child] then
					child += 1
				end
				if heapCost[child] >= lastCost then
					break
				end
				heapCost[i], heapNode[i] = heapCost[child], heapNode[child]
				i = child
			end
			heapCost[i], heapNode[i] = lastCost, lastNode
		end

		if node == to then
			found = true
			break
		end
		if cost <= dist[node] then
			for e = start[node], start[node + 1] - 1 do
				local other = edgeTo[e]
				local candidate = cost + edgeCost[e]
				if stamp[other] ~= query or candidate < dist[other] then
					stamp[other] = query
					dist[other] = candidate
					prev[other] = node
					prevLength[other] = edgeLength[e]
					-- yığına ekle
					size += 1
					local i = size
					while i > 1 do
						local parent = i // 2
						if heapCost[parent] <= candidate then
							break
						end
						heapCost[i], heapNode[i] = heapCost[parent], heapNode[parent]
						i = parent
					end
					heapCost[i], heapNode[i] = candidate, other
				end
			end
		end
	end
	if not found then
		return nil, 0
	end
	local reversed: { number } = {}
	local total = 0
	local node = to
	while node ~= from do
		table.insert(reversed, node)
		total += prevLength[node]
		node = prev[node]
	end
	table.insert(reversed, from)
	local path: { number } = table.create(#reversed, 0)
	for i = #reversed, 1, -1 do
		path[#reversed - i + 1] = reversed[i]
	end
	return path, total
end

--- Düğüm listesi → nokta listesi.
function PathFinder.polyline(finder: Finder, path: { number }): { Point }
	local points: { Point } = table.create(#path)
	for i, node in path do
		points[i] = { x = finder.x[node], z = finder.z[node] }
	end
	return points
end

--- (x, z) noktasına en yakın düğüm (doğrusal tarama; açılışta birkaç kez çağrılır).
function PathFinder.nearest(finder: Finder, x: number, z: number): number
	local best, bestDistance = 1, math.huge
	for i = 1, finder.nodeCount do
		local dx, dz = finder.x[i] - x, finder.z[i] - z
		local d = dx * dx + dz * dz
		if d < bestDistance then
			best, bestDistance = i, d
		end
	end
	return best
end

return PathFinder
