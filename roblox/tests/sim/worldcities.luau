--!nocheck
-- Dünya haritasının şehirleri (World/WorldLandmarks) — tests/sim/world.luau çağırır (dünya sunucusu kurulduktan sonra).
-- Denetimler: workspace.City.Cities klasörü (Urban, Blocks, Landmarks); bölge başına parça sayısı (yazılır) ve toplam
-- 5 000 sınırı; her maketin şehri dünyada bir durak; bütün parçalar "RegionTint" etiketli, Region (bölge kimliği) ve
-- BaseColor (parçanın rengi) nitelikli; sabit, çarpışmasız, sorgusuz, dokunmasız; parlak / cam malzeme yok; kentsel
-- alan levhalarının üstü 0,14, gölgesiz ve karada; blok tabanı 0,16, boyu 1–6; blokların ve maket parçalarının
-- izinden örnek noktalar durak dairesinde (10 stud), garaj parçalarında ve yol şeritlerinde değil.

local STOP_CLEAR = 10
local QUANT = 0.3 -- veri çeyrek stud'a yuvarlı
local GRID = 32

-- XZ düzleminde dönmüş kutu: (orta x, z, sağ ekseni x, z, ön ekseni x, z, yarım en, yarım derinlik)
local function footprint(part)
	local cf = part.CFrame
	local right, look = cf.RightVector, cf.LookVector
	local size = part.Size
	return {
		x = cf.Position.X,
		z = cf.Position.Z,
		rx = right.X,
		rz = right.Z,
		lx = look.X,
		lz = look.Z,
		hw = size.X / 2,
		hd = size.Z / 2,
	}
end

local function inside(box, x, z, margin)
	local dx, dz = x - box.x, z - box.z
	local a = math.abs(dx * box.rx + dz * box.rz)
	local b = math.abs(dx * box.lx + dz * box.lz)
	return a <= box.hw - margin and b <= box.hd - margin
end

-- Kutuların ızgara dizini (her kutu kapsadığı hücrelere)
local function index(parts)
	local cells = {}
	for _, part in parts do
		local box = footprint(part)
		-- kutunun eksenlere hizalı sınırı (uzun şeritler için daireden çok daha dar)
		local ex = math.abs(box.rx) * box.hw + math.abs(box.lx) * box.hd
		local ez = math.abs(box.rz) * box.hw + math.abs(box.lz) * box.hd
		for gx = math.floor((box.x - ex) / GRID), math.floor((box.x + ex) / GRID) do
			for gz = math.floor((box.z - ez) / GRID), math.floor((box.z + ez) / GRID) do
				local key = gx * 100003 + gz
				local list = cells[key]
				if not list then
					list = {}
					cells[key] = list
				end
				table.insert(list, box)
			end
		end
	end
	return cells
end

local function hit(cells, x, z, margin)
	local list = cells[math.floor(x / GRID) * 100003 + math.floor(z / GRID)]
	if list then
		for _, box in list do
			if inside(box, x, z, margin) then
				return box
			end
		end
	end
	return nil
end

-- Parçanın yerdeki izinden örnek noktalar: blokta 1,5 stud'luk ızgara (kenarlar dahil); maket parçasında köşeler + orta
local function samples(part, dense)
	local cf = part.CFrame
	local size = part.Size
	local points = {}
	if dense then
		local nx = math.max(2, math.ceil(size.X / 1.5) + 1)
		local nz = math.max(2, math.ceil(size.Z / 1.5) + 1)
		local right, look = cf.RightVector, cf.LookVector
		for i = 0, nx - 1 do
			for k = 0, nz - 1 do
				local u = (i / (nx - 1) - 0.5) * size.X
				local v = (k / (nz - 1) - 0.5) * size.Z
				local x = cf.Position.X + right.X * u + look.X * v
				local z = cf.Position.Z + right.Z * u + look.Z * v
				table.insert(points, { x, z })
			end
		end
	else
		-- köşeler: orta + sağ · x + üst · y − ön · z (yerel +Z = −LookVector)
		local right, up, look = cf.RightVector, cf.UpVector, cf.LookVector
		table.insert(points, { cf.Position.X, cf.Position.Z })
		for _, sx in { -0.5, 0.5 } do
			for _, sy in { -0.5, 0.5 } do
				for _, sz in { -0.5, 0.5 } do
					local a, b, c = sx * size.X, sy * size.Y, sz * size.Z
					local x = cf.Position.X + right.X * a + up.X * b - look.X * c
					local z = cf.Position.Z + right.Z * a + up.Z * b - look.Z * c
					table.insert(points, { x, z })
				end
			end
		end
	end
	return points
end

return function(Sim, check, City, Cities, cityFolder)
	local CollectionService = Sim.game:GetService("CollectionService")
	local root = cityFolder and cityFolder:FindFirstChild("Cities")
	local urban = root and root:FindFirstChild("Urban")
	local blocks = root and root:FindFirstChild("Blocks")
	local landmarks = root and root:FindFirstChild("Landmarks")
	check("workspace.City.Cities (Urban, Blocks, Landmarks) var", urban ~= nil and blocks ~= nil and landmarks ~= nil)
	if not (urban and blocks and landmarks) then
		return
	end

	-- sayılar: bölge başına ve toplam
	local regionIds = {}
	for _, region in Cities.REGIONS do
		regionIds[region.id] = true
	end
	local perRegion = {}
	local all = {}
	local tagged, attributed, physical, material = true, true, true, true
	local firstBad = nil
	for _, part in root:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(all, part)
			local region = part:GetAttribute("Region")
			local base = part:GetAttribute("BaseColor")
			local counts = perRegion[region or "?"] or { urban = 0, blocks = 0, landmarks = 0 }
			perRegion[region or "?"] = counts
			if part:IsDescendantOf(urban) then
				counts.urban += 1
			elseif part:IsDescendantOf(blocks) then
				counts.blocks += 1
			else
				counts.landmarks += 1
			end
			if not CollectionService:HasTag(part, "RegionTint") then
				tagged = false
				firstBad = firstBad or part:GetFullName()
			end
			local sameColor = Sim.Types.typeof(base) == "Color3"
				and math.abs(base.R - part.Color.R) < 1e-6
				and math.abs(base.G - part.Color.G) < 1e-6
				and math.abs(base.B - part.Color.B) < 1e-6
			if not (type(region) == "string" and regionIds[region] and sameColor) then
				attributed = false
				firstBad = firstBad or part:GetFullName()
			end
			if not part.Anchored or part.CanCollide or part.CanQuery or part.CanTouch then
				physical = false
			end
			if part.Material == Sim.Types.Enum.Material.Neon or part.Material == Sim.Types.Enum.Material.Glass then
				material = false
			end
		end
	end
	local total = 0
	for _, region in Cities.REGIONS do
		local counts = perRegion[region.id] or { urban = 0, blocks = 0, landmarks = 0 }
		local sum = counts.urban + counts.blocks + counts.landmarks
		total += sum
		print(`  Cities {region.id}: {sum} parça (iz {counts.urban}, blok {counts.blocks}, maket {counts.landmarks})`)
		check(`{region.id} şehirleri kuruldu`, counts.urban > 0 and counts.blocks > 0, `{sum}`)
	end
	print(`  Cities toplam: {total} parça`)
	check(
		"şehirlerin parçası 5 000'i aşmıyor",
		#all == total and total > 2000 and total <= 5000,
		`{#all} / {total}`
	)
	check("şehir parçaları RegionTint etiketli", tagged, firstBad)
	check("şehir parçalarında Region ve BaseColor", attributed, firstBad)
	check("şehir parçaları sabit, çarpışmasız, sorgusuz, dokunmasız", physical)
	check("şehir parçalarında parlak / cam malzeme yok", material)

	-- maketler: şehirleri dünyada durak; Paris, Londra, Roma, Berlin, Tokyo, New York'unki var
	local stopIds = {}
	for _, stop in City.STOPS do
		stopIds[stop.id] = stop
	end
	local models = landmarks:GetChildren()
	local orphan = nil
	local named = {}
	for _, model in models do
		local city = model:GetAttribute("City")
		named[model.Name] = true
		if not stopIds[city] or model:GetAttribute("NameTr") == nil or model:GetAttribute("NameEn") == nil then
			orphan = orphan or `{model.Name} → {tostring(city)}`
		end
	end
	check("her maketin şehri dünyada var", #models >= 30 and orphan == nil, orphan or `{#models} maket`)
	local missing = {}
	local famous =
		{ "paris_eiffel", "london_westminster", "rome_colosseum", "berlin_gate", "tokyo_tower", "new_york_harbor" }
	for _, id in famous do
		if not named[id] then
			table.insert(missing, id)
		end
	end
	check("ünlü maketler kuruldu", #missing == 0, table.concat(missing, ", "))

	-- yükseklikler: iz üstü 0,14 ve gölgesiz; blok tabanı 0,16, boyu 1–6
	local layered = true
	local layerBad = nil
	for _, part in urban:GetChildren() do
		local top = part.Position.Y + part.Size.Y / 2
		if math.abs(top - 0.14) > 1e-4 or part.CastShadow then
			layered = false
			layerBad = layerBad or `iz {top}`
		end
	end
	for _, part in blocks:GetChildren() do
		local bottom = part.Position.Y - part.Size.Y / 2
		if math.abs(bottom - 0.16) > 1e-4 or part.Size.Y < 1 - 1e-4 or part.Size.Y > 6 + 1e-4 then
			layered = false
			layerBad = layerBad or `blok {bottom} / {part.Size.Y}`
		end
	end
	check("katmanlar: iz üstü 0,14 (gölgesiz), blok tabanı 0,16 ve boyu 1–6", layered, layerBad)

	-- kentsel alan levhaları karada (WorldMap.Land)
	local map = cityFolder:FindFirstChild("WorldMap")
	local landFolder = map and map:FindFirstChild("Land")
	local roadFolder = map and map:FindFirstChild("Roads")
	if landFolder then
		local land = index(landFolder:GetChildren())
		local wet = 0
		for _, part in urban:GetChildren() do
			if not hit(land, part.Position.X, part.Position.Z, -0.01) then
				wet += 1
			end
		end
		check("kentsel alanlar karada", wet == 0, `{wet} levha denizde`)
	end

	-- bloklar ve maket parçaları: durak dairesinde, garajda, yol şeridinde değil
	local roadParts = {}
	if roadFolder then
		for _, part in roadFolder:GetDescendants() do
			if part:IsA("BasePart") then
				table.insert(roadParts, part)
			end
		end
	end
	local depotParts = {}
	local depotFolder = cityFolder:FindFirstChild("Depots")
	if depotFolder then
		for _, part in depotFolder:GetDescendants() do
			if part:IsA("BasePart") then
				table.insert(depotParts, part)
			end
		end
	end
	local roads = index(roadParts)
	local depots = index(depotParts)
	local stopGrid = {}
	for _, stop in City.STOPS do
		local key = math.floor(stop.x / GRID) * 100003 + math.floor(stop.z / GRID)
		for dx = -1, 1 do
			for dz = -1, 1 do
				local k = key + dx * 100003 + dz
				stopGrid[k] = stopGrid[k] or {}
				table.insert(stopGrid[k], stop)
			end
		end
	end
	local onStop, onDepot, onRoad = nil, nil, nil
	local tested = 0
	local function probe(part, dense)
		for _, point in samples(part, dense) do
			tested += 1
			local x, z = point[1], point[2]
			for _, stop in stopGrid[math.floor(x / GRID) * 100003 + math.floor(z / GRID)] or {} do
				local d = math.sqrt((x - stop.x) ^ 2 + (z - stop.z) ^ 2)
				if d < STOP_CLEAR - QUANT then
					onStop = onStop or `{part:GetFullName()} → {stop.id} {d}`
				end
			end
			if hit(depots, x, z, 0.05) then
				onDepot = onDepot or `{part:GetFullName()} ({x}, {z})`
			end
			if hit(roads, x, z, 0.05) then
				onRoad = onRoad or `{part:GetFullName()} ({x}, {z})`
			end
		end
	end
	for _, part in blocks:GetChildren() do
		probe(part, true)
	end
	for _, model in models do
		for _, part in model:GetChildren() do
			if part:IsA("BasePart") then
				probe(part, false)
			end
		end
	end
	print(`  şehir parçalarında {tested} örnek nokta denendi ({#roadParts} yol, {#depotParts} garaj parçası)`)
	check("bloklar ve maketler durak dairelerinin dışında", onStop == nil, onStop)
	check("bloklar ve maketler garajlara değmiyor", onDepot == nil, onDepot)
	check("bloklar ve maketler yol şeritlerine değmiyor", onRoad == nil and #roadParts > 1000, onRoad)
end
