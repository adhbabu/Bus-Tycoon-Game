--!strict
-- Yollar: yol ağının her kenarı için ince bir parça (köprü bayraklı kenarlar hariç: onları Bridges çizer). Üst
-- yüz City.ROAD_Y'de; alt sınıflar birer kat aşağıda durur, böylece üst üste binen yüzeyler titreşmez ve ana
-- yollar (sıcak sarı) kavşaklarda üstte kalır. Her parça iki ucundan yarı genişliği kadar uzar: ekler kapanır.
-- Ayrıca yol doluluk ızgarası (2 studluk hücre): süs kurucuları Roads.isRoad ile yola taşmadıklarını denetler.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Parts = require(script.Parent.Parts)

local Roads = {}

Roads.BRIDGE = 4 -- kenar bayrağı bu ve üstüyse köprü
Roads.THICKNESS = 0.5 -- yol parçasının kalınlığı (altı zemine gömülür)

local WIDTHS = { 6, 4.5, 3.2 } -- yol sınıfı + 1 → genişlik (stud)
local NAMES = { "Main", "Secondary", "Minor" } -- yol sınıfı + 1 → klasör
local MAIN_COLOR = Parts.hex("#F4CB72")
local OTHER_COLOR = Parts.hex("#FAF2DA")
local LAYER = 0.06 -- sınıflar arası yükseklik farkı
local CELL = 2 -- doluluk ızgarasının hücresi (stud)
local SAMPLE = 1.4 -- ızgaraya işlerken örnek aralığı (hücre kenarı / √2: yol içinde boş hücre kalmaz)

local MIN_X, MIN_Z = City.MIN_X, City.MIN_Z
local GRID_COLS = math.ceil((City.MAX_X - City.MIN_X) / CELL)
local GRID_ROWS = math.ceil((City.MAX_Z - City.MIN_Z) / CELL)

local occupancy: buffer? = nil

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
	return if kind == 0 then MAIN_COLOR else OTHER_COLOR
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

--- Yol parçalarını `parent` altındaki Roads klasörüne (Main, Secondary, Minor) kurar.
function Roads.build(parent: Instance)
	local folder = Parts.folder(parent, "Roads")
	local groups: { Folder } = {}
	for index, name in NAMES do
		groups[index] = Parts.folder(folder, name)
	end

	local graph = CityStore.graph()
	local pace = Parts.pacer(200)
	for edge = 1, graph.edgeCount do
		local kind = graph.flags[edge]
		if kind < Roads.BRIDGE then
			local a, b = graph.a[edge], graph.b[edge]
			local ax, az, bx, bz = graph.x[a], graph.z[a], graph.x[b], graph.z[b]
			local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			if length > 0.05 then
				local width = Roads.width(kind)
				local y = Roads.top(kind) - Roads.THICKNESS / 2
				local size = Vector3.new(width, Roads.THICKNESS, length + width)
				local cframe = CFrame.lookAt(Vector3.new((ax + bx) / 2, y, (az + bz) / 2), Vector3.new(bx, y, bz))
				Parts.part(groups[kind + 1] or groups[3], "Road", size, cframe, Roads.color(kind))
				pace()
			end
		end
	end

	grid()
end

return Roads
