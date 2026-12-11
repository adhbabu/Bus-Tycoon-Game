--!strict
-- Yollar: yol ağı kesintisiz, pürüzsüz şeritler olarak kurulur (köprü bayraklı kenarlar hariç: onları Bridges
-- çizer). Aynı sınıftan iki yolun buluştuğu düğümler boyunca kenarlar tek zincir sayılır; zincirin keskin
-- köşeleri kısa bir eğriyle yuvarlanır, her birleşimde parçalar gönye payı kadar uzar: dış köşede boşluk da
-- taşan köşe de kalmaz. Kavşakta en geniş iki yol düz devam eden çift olarak gönyelenir, öbür yollar düğümde
-- biter (uçları geniş yolun altında kalır); düz devam eden çift yoksa (çıkmaz sokak, sınıf değişimi, çok keskin
-- kavşak) düğüme yuvarlak bir disk konur. Üst yüz City.ROAD_Y'de; alt sınıflar birer kat aşağıda durur, böylece
-- üst üste binen yüzeyler titreşmez ve ana yollar kavşaklarda üstte kalır. Renkler Shared.Style'dan (gece: koyu mor asfalt).
-- Ayrıca yol doluluk ızgarası (2 studluk hücre): süs kurucuları Roads.isRoad ile yola taşmadıklarını denetler.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Style = require(ReplicatedStorage.Shared.Style)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Parts = require(script.Parent.Parts)

local Roads = {}

Roads.BRIDGE = 4 -- kenar bayrağı bu ve üstüyse köprü ya da tünel: yol olarak çizilmez
Roads.TUNNEL = 8 -- kenar bayrağı bu ve üstüyse su altı tüneli: yol ağında kalır, ne yol ne köprü olarak çizilir
Roads.THICKNESS = 0.5 -- yol parçasının kalınlığı (altı zemine gömülür)

local WIDTHS = { 6, 4.5, 3.2 } -- yol sınıfı + 1 → genişlik (stud)
local RADII = { 5, 4, 3.2 } -- yol sınıfı + 1 → köşe yuvarlama payı: eğri köşeden bu kadar önce başlar
local ROUND_MIN = math.rad(18) -- zincir içinde bundan keskin köşe yuvarlanır
local ROUND_STEP = math.rad(30) -- yuvarlanan köşe, dönüşün her bu kadarı için bir ara parça alır
local MITER_MAX = math.rad(100) -- bundan keskin birleşim gönyelenmez (sivri uç çıkar): disk konur
local MIN_PIECE = 0.05 -- bundan kısa parça kurulmaz
local NAMES = { "Main", "Secondary", "Minor" } -- yol sınıfı + 1 → klasör
local COLORS = { Style.map.road, Style.map.roadSecondary, Style.map.roadMinor } -- yol sınıfı + 1 → renk
local LAYER = 0.06 -- sınıflar arası yükseklik farkı
local CELL = 2 -- doluluk ızgarasının hücresi (stud)
local SAMPLE = 1.4 -- ızgaraya işlerken örnek aralığı (hücre kenarı / √2: yol içinde boş hücre kalmaz)

local MIN_X, MIN_Z = City.MIN_X, City.MIN_Z
local GRID_COLS = math.ceil((City.MAX_X - City.MIN_X) / CELL)
local GRID_ROWS = math.ceil((City.MAX_Z - City.MIN_Z) / CELL)

-- Düğüm ve kenar birleşim bilgisi (bir kez hesaplanır)
type Joints = {
	edges: { { number } }, -- düğüm → o düğüme değen kenarlar
	extA: { number }, -- kenar → a ucundaki gönye payı (0: uç düğümde biter)
	extB: { number },
	interior: { boolean }, -- düğüm zincir içi mi: yalnız aynı sınıftan iki yol, köprü yok
	bend: { number }, -- zincir içi düğümde dönüş açısı (radyan; 0 dümdüz)
	discWidth: { number }, -- düğüm → disk çapı (0: disk yok)
	discKind: { number }, -- diskin yol sınıfı
}

local occupancy: buffer? = nil
local joints: Joints? = nil

--- Yol sınıfının (0 ana, 1 ara, 2 mahalle) genişliği.
function Roads.width(kind: number): number
	return WIDTHS[kind + 1] or WIDTHS[3]
end

--- Yol sınıfının üst yüzünün yüksekliği (ana yol: City.ROAD_Y).
function Roads.top(kind: number): number
	return City.ROAD_Y - kind * LAYER
end

--- Yol sınıfının rengi.
function Roads.color(kind: number): Color3
	return COLORS[kind + 1] or COLORS[3]
end

-- Bütün kenarları (köprüler dahil) genişlikleriyle ızgaraya işler: dikdörtgenin içi SAMPLE aralıkla örneklenir.
local function rasterise(): buffer
	local cells = buffer.create(GRID_COLS * GRID_ROWS)
	local graph = CityStore.graph()
	for edge = 1, graph.edgeCount do
		local a, b = graph.a[edge], graph.b[edge]
		local ax, az = graph.x[a], graph.z[a]
		local dx, dz = graph.x[b] - ax, graph.z[b] - az
		local length = math.sqrt(dx * dx + dz * dz)
		if length > 0.05 then
			local ux, uz = dx / length, dz / length
			local width = Roads.width(graph.flags[edge] % 4)
			local alongSteps = math.ceil((length + width) / SAMPLE)
			local acrossSteps = math.ceil(width / SAMPLE)
			for s = 0, alongSteps do
				local along = (length + width) * s / alongSteps - width / 2
				local px, pz = ax + ux * along, az + uz * along
				for t = 0, acrossSteps do
					local across = width * t / acrossSteps - width / 2
					local column = math.floor((px - uz * across - MIN_X) / CELL)
					local row = math.floor((pz + ux * across - MIN_Z) / CELL)
					if column >= 0 and column < GRID_COLS and row >= 0 and row < GRID_ROWS then
						buffer.writeu8(cells, row * GRID_COLS + column, 1)
					end
				end
			end
		end
	end
	return cells
end

local function grid(): buffer
	local cached = occupancy
	if cached then
		return cached
	end
	local cells = rasterise()
	occupancy = cells
	return cells
end

--- (x, z) noktasının `margin` stud yakınında (varsayılan 0: tam üstünde) yol var mı? Köprüler de yoldur.
--- Izgara ilk çağrıda kurulur; Roads.build beklenmeden de kullanılabilir.
function Roads.isRoad(x: number, z: number, margin: number?): boolean
	local cells = grid()
	local reach = math.max(margin or 0, 0)
	local c0 = math.max(math.floor((x - reach - MIN_X) / CELL), 0)
	local c1 = math.min(math.floor((x + reach - MIN_X) / CELL), GRID_COLS - 1)
	local r0 = math.max(math.floor((z - reach - MIN_Z) / CELL), 0)
	local r1 = math.min(math.floor((z + reach - MIN_Z) / CELL), GRID_ROWS - 1)
	for row = r0, r1 do
		local base = row * GRID_COLS
		for column = c0, c1 do
			if buffer.readu8(cells, base + column) ~= 0 then
				return true
			end
		end
	end
	return false
end

-- Her düğümde yolların nasıl birleşeceğini hesaplar (köprü kenarları dahil: Bridges de aynı payları kullanır).
local function analyse(): Joints
	local cached = joints
	if cached then
		return cached
	end
	local graph = CityStore.graph()
	local nodeCount, edgeCount = graph.nodeCount, graph.edgeCount
	local edges: { { number } } = table.create(nodeCount)
	for node = 1, nodeCount do
		edges[node] = {}
	end
	for edge = 1, edgeCount do
		table.insert(edges[graph.a[edge]], edge)
		table.insert(edges[graph.b[edge]], edge)
	end
	local result: Joints = {
		edges = edges,
		extA = table.create(edgeCount, 0),
		extB = table.create(edgeCount, 0),
		interior = table.create(nodeCount, false),
		bend = table.create(nodeCount, 0),
		discWidth = table.create(nodeCount, 0),
		discKind = table.create(nodeCount, 0),
	}

	-- düğümden kenarın öbür ucuna doğru birim yön
	local function heading(node: number, edge: number): (number, number)
		local other = if graph.a[edge] == node then graph.b[edge] else graph.a[edge]
		local dx, dz = graph.x[other] - graph.x[node], graph.z[other] - graph.z[node]
		local length = math.sqrt(dx * dx + dz * dz)
		if length < 1e-6 then
			return 0, 0
		end
		return dx / length, dz / length
	end

	local function extend(edge: number, node: number, amount: number)
		if graph.a[edge] == node then
			result.extA[edge] = amount
		else
			result.extB[edge] = amount
		end
	end

	for node = 1, nodeCount do
		local list = edges[node]
		if #list > 0 then
			local widest, kind = 0, 2
			for _, edge in list do
				local edgeKind = graph.flags[edge] % 4
				local width = Roads.width(edgeKind)
				if width > widest then
					widest, kind = width, edgeKind
				end
			end
			-- en geniş yollar arasında en düz devam eden çift (yönleri birbirine en zıt olan)
			local first, second, lowest = 0, 0, 2
			for i = 1, #list do
				local e1 = list[i]
				if Roads.width(graph.flags[e1] % 4) == widest then
					local x1, z1 = heading(node, e1)
					for j = i + 1, #list do
						local e2 = list[j]
						if Roads.width(graph.flags[e2] % 4) == widest then
							local x2, z2 = heading(node, e2)
							local dot = x1 * x2 + z1 * z2
							if dot < lowest then
								first, second, lowest = e1, e2, dot
							end
						end
					end
				end
			end
			if first > 0 then
				local bend = math.acos(math.clamp(-lowest, -1, 1))
				local inner = #list == 2 and graph.flags[first] < Roads.BRIDGE and graph.flags[second] < Roads.BRIDGE
				if inner then
					result.interior[node] = true
					result.bend[node] = bend
				end
				if bend <= MITER_MAX then
					local amount = widest / 2 * math.tan(bend / 2)
					extend(first, node, amount)
					extend(second, node, amount)
				elseif not inner then
					result.discWidth[node] = widest
					result.discKind[node] = kind
				end
			else
				result.discWidth[node] = widest
				result.discKind[node] = kind
			end
		end
	end

	joints = result
	return result
end

--- Kenarın `node` ucundaki gönye payı: birleşim düz devam ediyorsa parça bu kadar uzatılır; 0 ise uç tam
--- düğümde biter. Köprü kenarları için de geçerlidir (Bridges tabliyeleri aynı payla kurar).
function Roads.extension(edge: number, node: number): number
	local info = analyse()
	local graph = CityStore.graph()
	return if graph.a[edge] == node then info.extA[edge] else info.extB[edge]
end

-- Bir zincirin noktalarından yol parçalarını kurar: iç birleşimler gönyeli, uçlar verilen paylarla.
local function lay(
	group: Instance,
	kind: number,
	px: { number },
	pz: { number },
	startExt: number,
	endExt: number,
	pace: () -> ()
)
	local count = #px
	if count < 2 then
		return
	end
	local width = Roads.width(kind)
	local y = Roads.top(kind) - Roads.THICKNESS / 2
	local color = Roads.color(kind)
	local ux: { number } = table.create(count - 1, 0)
	local uz: { number } = table.create(count - 1, 0)
	local lengths: { number } = table.create(count - 1, 0)
	for i = 1, count - 1 do
		local dx, dz = px[i + 1] - px[i], pz[i + 1] - pz[i]
		local length = math.max(math.sqrt(dx * dx + dz * dz), 1e-6)
		ux[i], uz[i], lengths[i] = dx / length, dz / length, length
	end
	-- i. noktadaki iç birleşimin gönye payı
	local function miter(i: number): number
		local dot = math.clamp(ux[i - 1] * ux[i] + uz[i - 1] * uz[i], -1, 1)
		return width / 2 * math.tan(math.min(math.acos(dot), MITER_MAX) / 2)
	end
	for i = 1, count - 1 do
		local before = if i == 1 then startExt else miter(i)
		local after = if i == count - 1 then endExt else miter(i + 1)
		local shift = (after - before) / 2
		local cx = (px[i] + px[i + 1]) / 2 + ux[i] * shift
		local cz = (pz[i] + pz[i + 1]) / 2 + uz[i] * shift
		local size = Vector3.new(width, Roads.THICKNESS, lengths[i] + before + after)
		local cframe = CFrame.lookAt(Vector3.new(cx, y, cz), Vector3.new(cx + ux[i], y, cz + uz[i]))
		Parts.part(group, "Road", size, cframe, color)
		pace()
	end
end

--- Yol parçalarını `parent` altındaki Roads klasörüne (Main, Secondary, Minor, Joints) kurar.
function Roads.build(parent: Instance)
	local folder = Parts.folder(parent, "Roads")
	local groups: { Folder } = {}
	for index, name in NAMES do
		groups[index] = Parts.folder(folder, name)
	end

	local graph = CityStore.graph()
	local info = analyse()
	local pace = Parts.pacer(200)
	local visited: { boolean } = table.create(graph.edgeCount, false)

	-- startNode'dan startEdge ile çıkan zinciri sonuna (ilk kavşağa ya da uca) kadar izler ve kurar
	local function walk(startNode: number, startEdge: number)
		local kind = graph.flags[startEdge] % 4
		local radius = RADII[kind + 1] or RADII[3]
		local px: { number } = { graph.x[startNode] }
		local pz: { number } = { graph.z[startNode] }
		local function append(x: number, z: number)
			local last = #px
			if (x - px[last]) ^ 2 + (z - pz[last]) ^ 2 > MIN_PIECE * MIN_PIECE then
				table.insert(px, x)
				table.insert(pz, z)
			end
		end

		local node, edge = startNode, startEdge
		while true do
			visited[edge] = true
			local nextNode = if graph.a[edge] == node then graph.b[edge] else graph.a[edge]
			local nextEdge = 0
			if info.interior[nextNode] and nextNode ~= startNode then
				local pair = info.edges[nextNode]
				local candidate = if pair[1] == edge then pair[2] else pair[1]
				if not visited[candidate] then
					nextEdge = candidate
				end
			end
			local cx, cz = graph.x[nextNode], graph.z[nextNode]
			if nextEdge == 0 then
				append(cx, cz)
				node = nextNode
				break
			end

			-- zincir içi düğüm: keskin köşe ikinci derece Bézier eğrisiyle yuvarlanır
			local afterNode = if graph.a[nextEdge] == nextNode then graph.b[nextEdge] else graph.a[nextEdge]
			local inX, inZ = cx - graph.x[node], cz - graph.z[node]
			local outX, outZ = graph.x[afterNode] - cx, graph.z[afterNode] - cz
			local inLength = math.sqrt(inX * inX + inZ * inZ)
			local outLength = math.sqrt(outX * outX + outZ * outZ)
			local bend = info.bend[nextNode]
			if bend > ROUND_MIN and inLength > 1e-6 and outLength > 1e-6 then
				local reach = math.min(radius, inLength / 2, outLength / 2)
				local ax, az = cx - inX / inLength * reach, cz - inZ / inLength * reach
				local bx, bz = cx + outX / outLength * reach, cz + outZ / outLength * reach
				local steps = math.max(1, math.ceil(bend / ROUND_STEP))
				for s = 0, steps do
					local t = s / steps
					local u = 1 - t
					append(u * u * ax + 2 * u * t * cx + t * t * bx, u * u * az + 2 * u * t * cz + t * t * bz)
				end
			else
				append(cx, cz)
			end
			node, edge = nextNode, nextEdge
		end

		local startExt = Roads.extension(startEdge, startNode)
		local endExt = Roads.extension(edge, node)
		lay(groups[kind + 1] or groups[3], kind, px, pz, startExt, endExt, pace)
	end

	for node = 1, graph.nodeCount do
		if not info.interior[node] then
			for _, edge in info.edges[node] do
				if not visited[edge] and graph.flags[edge] < Roads.BRIDGE then
					walk(node, edge)
				end
			end
		end
	end
	-- yalnız zincir içi düğümlerden oluşan kapalı halkalar (kavşaksız döngü)
	for edge = 1, graph.edgeCount do
		if not visited[edge] and graph.flags[edge] < Roads.BRIDGE then
			walk(graph.a[edge], edge)
		end
	end

	-- diskler: düz devam eden çifti olmayan düğümler yuvarlak kapanır (silindirin ekseni yerel X: dik çevrilir)
	local jointFolder = Parts.folder(folder, "Joints")
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	for node = 1, graph.nodeCount do
		local width = info.discWidth[node]
		if width > 0 then
			local kind = info.discKind[node]
			local y = Roads.top(kind) - Roads.THICKNESS / 2
			local size = Vector3.new(Roads.THICKNESS, width, width)
			local cframe = CFrame.new(graph.x[node], y, graph.z[node]) * upright
			Parts.shaped(jointFolder, "Joint", size, cframe, Roads.color(kind), Enum.PartType.Cylinder)
			pace()
		end
	end

	grid()
end

return Roads
