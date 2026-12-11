--!strict
-- Yapılar: bina ızgarasından (CityStore.buildings) kurulan düşük poligon evler ve kuleler. Hepsi
-- workspace.City.Buildings altında düz parçalardır: "Body" (gövde), "Roof" (çatı ya da neon çatı kenarı), "Window"
-- (neon pencere şeridi).
-- Harita 16 studluk karolara bölünür; yapılaşmış her karo bir adaydır. Aday en yakın yola hizalanır, sığıyorsa
-- yolun kenarına çekilir ve yola, suya, durağa, garaja, simgeye ya da başka bir yapıya taşmayan en büyük tabanı
-- alır. Neon gece şehri: gövdeler koyu doygun renklerde (mor, lacivert, erik, koyu camgöbeği); her yapı
-- Style.NEON_BUILDING'den tohumla kendi neon rengini çeker (sıcak sarı, camgöbeği, pembe, menekşe). Düz çatılı evlerin
-- çoğunda çatı levhası yerine gövdenin tepesinin hemen altında ince neon bir kenar parlar (kuş bakışı koyu çatının
-- çevresinde ışık çizgisi; parça sayısı aynı). Eğik çatılar koyu renkte kalır. Yüksek yapılarda da çatı kenarı neondur,
-- pencere şeritleri (her biri gövdeyi saran tek parça, dört yanda ışık bandı) aynı renkte yanar.
--
-- Bütçe kesindir: en çok 14 000 parça (çatılar ve pencere şeritleri dahil; şeritlere 1 800'e kadar pay, gövdelerden
-- alınır: kabuk hedefi 11 000, şerit hedefi 1 600; toplam önceki ~12 600 ile aynı). Önce bütün adaylar
-- sayılır, sonra her biri yoğunluğuyla orantılı olasılıkla kurulur: yapılar tarama sırasıyla haritanın bir
-- ucunda yığılmaz, bütün mahallelere dağılır. Zarlar tohumludur: her sunucuda aynı şehir çıkar.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Style = require(ReplicatedStorage.Shared.Style)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Depots = require(script.Parent.Depots)
local Landmarks = require(script.Parent.Landmarks)
local Parts = require(script.Parent.Parts)
local Roads = require(script.Parent.Roads)
local Stops = require(script.Parent.Stops)

local Buildings = {}

local BUDGET = 14000 -- en çok parça (çatılar dahil; düz harita zemini de parça olduğu için pay küçüldü)
local WINDOW_BUDGET = 1800 -- en çok "Window" parçası (neon pencere şeridi)
local SHELL_TARGET = 11000 -- beklenen gövde + çatı parçası (şeritlere pay kalsın diye 12 600'den indi)
local WINDOW_TARGET = 1600 -- beklenen pencere şeridi sayısı
local TILE = 4 -- karo kenarı (hücre): 16 stud
local MIN_DENSITY = 0.9 -- karonun ortalama yoğunluğu (0..3) bundan azsa yapı konmaz
local JITTER = 2 -- aday karo ortasından en çok bu kadar kayar (stud)
local HALVES = { 7.2, 6.2, 5.2, 4.2, 3.2, 2.2 } -- taban yarı kenarı adayları (büyükten küçüğe)
local ROAD_GAP = 1 -- yoklama noktalarının çevresinde yola bırakılan pay
local ROAD_HALVES = { 3, 2.25, 1.6 } -- yol sınıfı + 1 → yolun yarı eni (ana, ara, mahalle)
local FRONT = 3 -- yola cephe veren yapının yol kenarına uzaklığı (yol ızgarasının payı dahil)
local MAX_SHIFT = 9 -- aday, yola cephe vermek için en çok bu kadar kayar
local SPREAD = 1.15 -- iki yapının ortaları arasında yarı kenarlar toplamının en az bu katı kalır
local HASH = 24 -- yol kenarı ızgarasının gözü (stud)
local LOT = 20 -- yerleşmiş tasarıların ızgara gözü (stud)
local SINK = 0.3 -- gövdenin zemine gömülen kısmı
local BAND = 0.45 -- pencere şeridinin yüksekliği
local HEIGHTS = { 1.5, 3, 6, 9 } -- yükseklik sınıfı + 1 → en az yükseklik
local SPANS = { 1.5, 3, 3, 5 } -- … ve üstüne eklenen rastgele pay
local PROBES = { -1, 0, 1 }
local HALF_TURN = CFrame.Angles(0, math.pi, 0)
local NEON = Enum.Material.Neon
local RIM_SHARE = 0.7 -- düz çatılı evlerin bu kadarında çatı kenarı neon (ötekiler koyu levha)
local RIM_OUT = 0.25 -- neon kenarın gövdeden taşması (her yanda)
local RIM_THICK = 0.22
local RIM_DROP = 0.35 -- neon kenarın ortası gövdenin tepesinden bu kadar aşağıda (üstten koyu çatı görünür)

-- Gece renkleri: koyu, doygun gövdeler (ışık altında lacivert zeminden açık kalır), daha koyu eğik çatılar
local WALLS = {
	Parts.hex("#3B2F6B"), -- mor
	Parts.hex("#2C3E6E"), -- lacivert
	Parts.hex("#4A2B5E"), -- erik
	Parts.hex("#1F4A5C"), -- koyu camgöbeği
	Parts.hex("#563055"), -- dut
	Parts.hex("#2F3560"), -- arduvaz lacivert
	Parts.hex("#3D4F7A"), -- alacakaranlık mavisi
	Parts.hex("#5B3A6E"), -- menekşe
}
local ROOFS = { Parts.hex("#241D45"), Parts.hex("#1B2A4A"), Parts.hex("#3A1F45"), Parts.hex("#2A2350") }
local TEALS = { Parts.hex("#16323F"), Parts.hex("#1E4F5A") }
local TOWER_WALLS = { Parts.hex("#2A3466"), Parts.hex("#34306A"), Parts.hex("#223C5E"), Parts.hex("#3A3B78") }

type Plan = {
	x: number,
	z: number,
	yaw: number, -- en yakın yola hizalı açı (radyan)
	half: number, -- taban yarı kenarı
	level: number, -- 0 alçak, 1 orta, 2 yüksek, 3 kule
	style: number, -- alçak ve orta: 0 düz, 1 tek eğimli, 2 beşik çatı; kule: 1 ise çatı katı var
	parts: number, -- penceresiz parça sayısı
	bands: number, -- pencere şeridi sayısı (ışıklıysa)
	weight: number, -- kurulma olasılığının çarpanı
	roll: number, -- kurulma zarı
	glow: number, -- pencere zarı
	seed: number, -- görünüm tohumu
}
type Edges = { [number]: { number } } -- ızgara gözü → oradan geçen yol kenarları
type Lots = { [number]: { Plan } } -- ızgara gözü → oraya yerleşmiş tasarılar

-- Yol kenarlarını üstünden geçtikleri ızgara gözlerine dağıtır (en yakın yolu bulmak için)
local function hashEdges(): Edges
	local graph = CityStore.graph()
	local cells: Edges = {}
	for edge = 1, graph.edgeCount do
		local a, b = graph.a[edge], graph.b[edge]
		local ax, az = graph.x[a], graph.z[a]
		local dx, dz = graph.x[b] - ax, graph.z[b] - az
		local steps = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / (HASH / 2)))
		local last = math.huge
		for step = 0, steps do
			local t = step / steps
			local key = math.floor((ax + dx * t) / HASH) * 8192 + math.floor((az + dz * t) / HASH)
			if key ~= last then
				last = key
				local list = cells[key]
				if not list then
					list = {}
					cells[key] = list
				end
				table.insert(list, edge)
			end
		end
	end
	return cells
end

-- En yakın yol: yapının açısı (yerel X ekseni yol boyunca uzanır), yoldan adaya doğru birim vektör, yol
-- ortasına uzaklık ve yolun yarı eni. Yakında yol yoksa uzaklık math.huge
local function street(edges: Edges, x: number, z: number): (number, number, number, number, number)
	local graph = CityStore.graph()
	local column, row = math.floor(x / HASH), math.floor(z / HASH)
	local best, nearest, awayX, awayZ = math.huge, 0, 0, 0
	for c = column - 1, column + 1 do
		for r = row - 1, row + 1 do
			local list = edges[c * 8192 + r]
			if list then
				for _, edge in list do
					local a, b = graph.a[edge], graph.b[edge]
					local ax, az = graph.x[a], graph.z[a]
					local dx, dz = graph.x[b] - ax, graph.z[b] - az
					local lengthSq = dx * dx + dz * dz
					if lengthSq > 0.01 then
						local t = math.clamp(((x - ax) * dx + (z - az) * dz) / lengthSq, 0, 1)
						local px, pz = x - ax - dx * t, z - az - dz * t
						local distanceSq = px * px + pz * pz
						if distanceSq < best then
							best, nearest, awayX, awayZ = distanceSq, edge, px, pz
						end
					end
				end
			end
		end
	end
	if nearest == 0 then
		return 0, 1, 0, math.huge, 0
	end
	local from, to = graph.a[nearest], graph.b[nearest]
	local alongX, alongZ = graph.x[to] - graph.x[from], graph.z[to] - graph.z[from]
	local distance = math.sqrt(best)
	if distance > 0.1 then
		awayX, awayZ = awayX / distance, awayZ / distance
	else
		-- aday yolun tam üstünde: yola dik yön
		local length = math.sqrt(alongX * alongX + alongZ * alongZ)
		awayX, awayZ = -alongZ / length, alongX / length
	end
	local roadHalf = ROAD_HALVES[graph.flags[nearest] % 4 + 1] or ROAD_HALVES[3]
	return -math.atan2(alongZ, alongX), awayX, awayZ, distance, roadHalf
end

-- Taban (yarı kenarı half, açısı cos/sin) yola ve suya taşmıyor mu: köşeler, kenar ortaları ve orta yoklanır
local function fits(x: number, z: number, half: number, cos: number, sin: number): boolean
	for _, i in PROBES do
		for _, j in PROBES do
			local lx, lz = i * half, j * half
			local qx, qz = x + lx * cos + lz * sin, z - lx * sin + lz * cos
			if Roads.isRoad(qx, qz, ROAD_GAP) or CityStore.classAt(qx, qz) == CityStore.WATER then
				return false
			end
		end
	end
	return true
end

-- Yakında, bu tabana değecek kadar yakın başka bir tasarı yok mu
local function vacant(lots: Lots, x: number, z: number, half: number): boolean
	local column, row = math.floor(x / LOT), math.floor(z / LOT)
	for c = column - 1, column + 1 do
		for r = row - 1, row + 1 do
			local list = lots[c * 8192 + r]
			if list then
				for _, other in list do
					local gap = (half + other.half) * SPREAD + 0.5
					local dx, dz = x - other.x, z - other.z
					if dx * dx + dz * dz < gap * gap then
						return false
					end
				end
			end
		end
	end
	return true
end

-- Taban bu konuma yerleşebilir mi: boş, yola ve suya taşmıyor, durak, simge ve garajlardan uzak
local function settles(lots: Lots, x: number, z: number, half: number, cos: number, sin: number): boolean
	if not vacant(lots, x, z, half) or not fits(x, z, half, cos, sin) then
		return false
	end
	local reach = half * 1.42
	return not (Stops.near(x, z, reach + 4) or Landmarks.near(x, z, reach + 1) or Depots.inPlot(x, z, reach + 1))
end

-- Karonun yapı tasarısı; taban hiçbir boyda yerleşemiyorsa nil. Her boy önce yolun kenarında (yola cephe),
-- sonra adayın kendi yerinde denenir
local function draft(
	edges: Edges,
	lots: Lots,
	x: number,
	z: number,
	dense: number,
	tall: number,
	rng: () -> number
): Plan?
	-- zarlar her adayda aynı sayıda atılır: bir aday elense de sonrakilerin zarı değişmez
	local roll, glow, promote, shape, form, seed = rng(), rng(), rng(), rng(), rng(), rng()
	local level = tall
	if level == 0 and dense >= 2.4 and promote < 0.35 then
		level = 1 -- sıkışık mahallede alçak evlerin bir kısmı bir kat yükselir
	end
	local yaw, awayX, awayZ, distance, roadHalf = street(edges, x, z)
	local cos, sin = math.cos(yaw), math.sin(yaw)
	local first = if level >= 2 or form < 0.4 then 2 else 1 -- kuleler ve evlerin bir kısmı daha dar başlar
	local half, px, pz = 0, x, z
	for index = first, #HALVES do
		local size = HALVES[index]
		local shift = roadHalf + FRONT + size - distance
		if math.abs(shift) <= MAX_SHIFT and settles(lots, x + awayX * shift, z + awayZ * shift, size, cos, sin) then
			half, px, pz = size, x + awayX * shift, z + awayZ * shift
			break
		end
		if settles(lots, x, z, size, cos, sin) then
			half = size
			break
		end
	end
	if half == 0 then
		return nil
	end
	local style, parts, bands = 0, 2, 0
	if level >= 2 then
		bands = level
		if level == 3 and shape < 0.5 then
			style, parts = 1, 3
		end
	elseif shape >= 0.65 then
		style, parts = 2, 3
	elseif shape >= 0.45 then
		style = 1
	end
	local plan: Plan = {
		x = px,
		z = pz,
		yaw = yaw,
		half = half,
		level = level,
		style = style,
		parts = parts,
		bands = bands,
		weight = (0.3 + 0.7 * dense / 3) * (if level >= 2 then 1.25 else 1),
		roll = roll,
		glow = glow,
		seed = math.floor(seed * 1000000),
	}
	local key = math.floor(px / LOT) * 8192 + math.floor(pz / LOT)
	local list = lots[key]
	if not list then
		list = {}
		lots[key] = list
	end
	table.insert(list, plan)
	return plan
end

-- Birinci geçiş: bütün karoları dolaşır, yapı konabilecek her karonun tasarısını çıkarır
local function survey(): { Plan }
	local cells = CityStore.buildings()
	local edges = hashEdges()
	local lots: Lots = {}
	local rng = Parts.rng(7301)
	local pace = Parts.pacer(48)
	local plans: { Plan } = {}
	local size = TILE * City.CELL
	for tileRow = 0, math.floor(City.ROWS / TILE) - 1 do
		for tileColumn = 0, math.floor(City.COLS / TILE) - 1 do
			local dense, tall = 0, 0
			for row = tileRow * TILE, tileRow * TILE + TILE - 1 do
				local base = row * City.COLS
				for column = tileColumn * TILE, tileColumn * TILE + TILE - 1 do
					local cell = buffer.readu8(cells, base + column)
					local density = cell % 4
					if density > 0 then
						dense += density
						tall = math.max(tall, math.floor(cell / 4) % 4)
					end
				end
			end
			dense /= TILE * TILE
			if dense >= MIN_DENSITY then
				local x = City.MIN_X + (tileColumn + 0.5) * size + (rng() * 2 - 1) * JITTER
				local z = City.MIN_Z + (tileRow + 0.5) * size + (rng() * 2 - 1) * JITTER
				local plan = draft(edges, lots, x, z, dense, tall, rng)
				if plan then
					table.insert(plans, plan)
				end
			end
			pace()
		end
	end
	return plans
end

local function colour(list: { Color3 }, rng: () -> number): Color3
	return list[1 + math.floor(rng() * #list)]
end

-- Alçak ya da orta yapı: gövde ve kiremit çatı (düz levha, tek eğim ya da beşik)
local function house(folder: Folder, plan: Plan, rng: () -> number)
	local width = plan.half * 2
	local depth = width * (0.72 + rng() * 0.28)
	local height = HEIGHTS[plan.level + 1] + rng() * SPANS[plan.level + 1]
	local turn = if rng() < 0.5 then math.pi / 2 else 0
	local frame = CFrame.new(plan.x, City.GROUND_Y, plan.z) * CFrame.Angles(0, plan.yaw + turn, 0)
	local wall = colour(WALLS, rng)
	local clay = if rng() < 0.85 then colour(ROOFS, rng) else colour(TEALS, rng)
	local neon = colour(Style.NEON_BUILDING, rng)
	local lit = rng() < RIM_SHARE
	local body = Vector3.new(width, height + SINK, depth)
	Parts.shadow(Parts.part(folder, "Body", body, frame * CFrame.new(0, (height - SINK) / 2, 0), wall))
	if plan.style == 0 then
		if lit then
			-- neon çatı kenarı: gövdenin tepesinin hemen altında, her yanda biraz taşan ince levha
			local rim = Vector3.new(width + RIM_OUT * 2, RIM_THICK, depth + RIM_OUT * 2)
			Parts.part(folder, "Roof", rim, frame * CFrame.new(0, height - RIM_DROP, 0), neon, NEON)
			return
		end
		local slab = Vector3.new(width + 0.6, 0.5, depth + 0.6)
		Parts.shadow(Parts.part(folder, "Roof", slab, frame * CFrame.new(0, height + 0.25, 0), clay))
		return
	end
	local rise = 0.8 + rng() * 0.7
	local top = frame * CFrame.new(0, height + rise / 2, 0)
	if plan.style == 1 then
		local slope = Vector3.new(width + 0.5, rise, depth + 0.5)
		local facing = if rng() < 0.5 then top else top * HALF_TURN
		Parts.shadow(Parts.wedge(folder, "Roof", slope, facing, clay))
		return
	end
	-- beşik çatı: mahya yerel X boyunca, iki kama sırt sırta
	local side = Vector3.new(width + 0.5, rise, depth / 2 + 0.25)
	local shift = depth / 4 + 0.125
	Parts.shadow(Parts.wedge(folder, "Roof", side, top * CFrame.new(0, 0, -shift), clay))
	Parts.shadow(Parts.wedge(folder, "Roof", side, top * CFrame.new(0, 0, shift) * HALF_TURN, clay))
end

-- Yüksek yapı: koyu gövde, neon çatı kenarı, istenirse çatı katı; `bands` kadar neon pencere şeridi (aynı renk)
local function tower(folder: Folder, plan: Plan, rng: () -> number, bands: number)
	local width = plan.half * 2 * (0.8 + rng() * 0.2)
	local depth = width * (0.7 + rng() * 0.3)
	local height = HEIGHTS[plan.level + 1] + rng() * SPANS[plan.level + 1]
	local turn = if rng() < 0.5 then math.pi / 2 else 0
	local frame = CFrame.new(plan.x, City.GROUND_Y, plan.z) * CFrame.Angles(0, plan.yaw + turn, 0)
	local wall = colour(TOWER_WALLS, rng)
	local neon = colour(Style.NEON_BUILDING, rng)
	local body = Vector3.new(width, height + SINK, depth)
	Parts.shadow(Parts.part(folder, "Body", body, frame * CFrame.new(0, (height - SINK) / 2, 0), wall))
	local rim = Vector3.new(width + RIM_OUT * 2, RIM_THICK, depth + RIM_OUT * 2)
	Parts.part(folder, "Roof", rim, frame * CFrame.new(0, height - RIM_DROP, 0), neon, NEON)
	if plan.style == 1 then
		local attic = Vector3.new(width * 0.5, 1.3, depth * 0.5)
		local corner = frame * CFrame.new(width * 0.12, height + 0.65, -depth * 0.1)
		Parts.shadow(Parts.part(folder, "Roof", attic, corner, wall))
	end
	local pane = Vector3.new(width + 0.2, BAND, depth + 0.2)
	for band = 1, bands do
		local y = height * (0.1 + 0.62 * band / bands)
		Parts.part(folder, "Window", pane, frame * CFrame.new(0, y, 0), neon, NEON)
	end
end

--- Yapıları `parent` altındaki Buildings klasörüne kurar.
function Buildings.build(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Buildings"
	local plans = survey()

	-- kurulma oranı: beklenen parça sayısı hedefi tutsun (olasılık 1'i aşamadığı için birkaç adımda düzeltilir)
	local keep = 1
	for _ = 1, 4 do
		local expected = 0
		for _, plan in plans do
			expected += math.min(1, keep * plan.weight) * plan.parts
		end
		if expected > 0 then
			keep *= SHELL_TARGET / expected
		end
	end
	-- pencere oranı: yüksek yapıların ancak bu kadarı ışıklı olur
	local glowing = 0
	for _, plan in plans do
		glowing += math.min(1, keep * plan.weight) * plan.bands
	end
	local lit = if glowing > WINDOW_TARGET then WINDOW_TARGET / glowing else 1

	-- ikinci geçiş: zarı tutan tasarılar kurulur; bütçe dolarsa durulur
	local count, windows = 0, 0
	local pace = Parts.pacer(8)
	for _, plan in plans do
		if plan.roll < keep * plan.weight then
			local bands = if plan.glow < lit then plan.bands else 0
			if windows + bands > WINDOW_BUDGET then
				bands = 0
			end
			if count + plan.parts + bands > BUDGET then
				break
			end
			local rng = Parts.rng(plan.seed)
			if plan.level >= 2 then
				tower(folder, plan, rng, bands)
			else
				house(folder, plan, rng)
			end
			count += plan.parts + bands
			windows += bands
			pace()
		end
	end
	folder:SetAttribute("PartCount", count)
	folder:SetAttribute("WindowCount", windows)
	folder.Parent = parent
end

return Buildings
