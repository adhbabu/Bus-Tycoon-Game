--!strict
-- Duraklar: City.STOPS'taki 110 durak; her biri bir yol düğümünün üstünde. workspace.City.Stops altında durak
-- kimliğiyle adlandırılmış Model ("BusStop" etiketi; StopId, StopName, Waiting nitelikleri). PrimaryPart =
-- "Platform": yolun kenarında, yolcuların beklediği yassı döşeme (Size.X yol boyunca, LookVector yola bakar).
-- Arkasında küçük sundurma, ucunda yuvarlak levhalı direk; yerde, yol yüzeyinin altında koyu halkalı beyaz daire
-- (harita durak simgesi): duraklar çok yukarıdan da seçilir. Platformun yanı: yola ve suya taşmayan, arkası en boş taraf.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Style = require(ReplicatedStorage.Shared.Style)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Depots = require(script.Parent.Depots)
local Parts = require(script.Parent.Parts)
local Roads = require(script.Parent.Roads)

local Stops = {}

local LENGTH, DEPTH, THICK = 5, 2.4, 0.4 -- platform: yol boyunca × yoldan dışarı × kalınlık
local TOP = 0.45 -- platformun üst yüzü (zeminden)
local RING = 14 -- yerdeki durak simgesinin çapı
local RING_PAD = RING / 2 - 4 -- Stops.near: durak düğümünün çevresinde halka için eklenen pay
local OFFSETS = { 4.5, 5.5, 6.5, 7.5 } -- platform ortasının yol ortasına uzaklığı (sığan ilki)
local RADIAL_OFFSETS = { 5.5, 6.5, 7.5, 8.5 } -- kavşakta yedek: düğümün çevresindeki 16 yön
local ALONG = { -2.2, 0, 2.2 } -- platformun sığdığını yoklayan noktalar (yol boyunca × yoldan dışarı)
local ACROSS = { -0.6, 0.6, 2.2 }
local FAR_ALONG = { -5, 0, 5 } -- arkadaki boşluğu ölçen noktalar
local FAR_ACROSS = { 4, 7, 10 }
local SIDES = { 1, -1 }
local CELL = 32 -- Stops.near ızgarasının gözü (stud)
local CYLINDER = Enum.PartType.Cylinder
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)

type Dir = { x: number, z: number, rank: number, angle: number } -- düğümden dışarı birim yön, yol sınıfı
type Spot = { x: number, z: number, nx: number, nz: number, score: number, blocked: number }
type Point = { x: number, z: number, pad: number } -- pad: sorgu yarıçapına eklenen pay

local models: { [string]: Model } = {}
local buckets: { [number]: { Point } } = {} -- platform ortaları ve durak düğümleri (Stops.near için)

local function remember(x: number, z: number, pad: number)
	local key = math.floor(x / CELL) * 8192 + math.floor(z / CELL)
	local bucket = buckets[key]
	if not bucket then
		bucket = {}
		buckets[key] = bucket
	end
	table.insert(bucket, { x = x, z = z, pad = pad })
end

-- Durak düğümlerine değen kenarların yönleri
local function directions(): { [number]: { Dir } }
	local graph = CityStore.graph()
	local byNode: { [number]: { Dir } } = {}
	for _, stop in City.STOPS do
		byNode[stop.node] = {}
	end
	local function note(from: number, to: number, rank: number)
		local list = byNode[from]
		if not list then
			return
		end
		local dx, dz = graph.x[to] - graph.x[from], graph.z[to] - graph.z[from]
		local length = math.sqrt(dx * dx + dz * dz)
		if length < 0.05 then
			return
		end
		local x, z = dx / length, dz / length
		for _, dir in list do
			if dir.x * x + dir.z * z > 0.999 then
				dir.rank = math.min(dir.rank, rank)
				return
			end
		end
		table.insert(list, { x = x, z = z, rank = rank, angle = math.atan2(z, x) })
	end
	for edge = 1, graph.edgeCount do
		local kind = graph.flags[edge] % 4
		note(graph.a[edge], graph.b[edge], kind)
		note(graph.b[edge], graph.a[edge], kind)
	end
	return byNode
end

-- Platform (nx, nz) yönünde `offset` uzağa konursa: yola, suya ya da garaja taşan nokta sayısı ve puanı
-- (arkadaki boş alan çok, uzaklık az olsun)
local function evaluate(sx: number, sz: number, nx: number, nz: number, offset: number, penalty: number): Spot
	local px, pz = sx + nx * offset, sz + nz * offset
	local tx, tz = -nz, nx
	local blocked = 0
	for _, along in ALONG do
		for _, across in ACROSS do
			local qx, qz = px + tx * along + nx * across, pz + tz * along + nz * across
			if Roads.isRoad(qx, qz, 0.2) or CityStore.classAt(qx, qz) == CityStore.WATER then
				blocked += 1
			end
		end
	end
	if Depots.inPlot(px, pz, 3) then
		blocked += 9
	end
	local free = 0
	for _, along in FAR_ALONG do
		for _, across in FAR_ACROSS do
			local qx, qz = px + tx * along + nx * across, pz + tz * along + nz * across
			if not Roads.isRoad(qx, qz) and CityStore.classAt(qx, qz) ~= CityStore.WATER then
				free += 1
			end
		end
	end
	local score = free - blocked * 100 - (offset - OFFSETS[1]) * 3 - penalty
	return { x = px, z = pz, nx = nx, nz = nz, score = score, blocked = blocked }
end

-- Durağın platform yeri: önce yolun iki yanı, hiçbiri sığmıyorsa (kavşak) düğümün çevresi
local function choose(stop: City.Stop, dirs: { Dir }): Spot
	table.sort(dirs, function(p: Dir, q: Dir): boolean
		if p.rank ~= q.rank then
			return p.rank < q.rank
		end
		return p.angle < q.angle
	end)
	-- yol doğrultuları: en önemli iki kenarın ortak doğrultusu önce, sonra her kenarın kendi yönü
	local tangents: { Dir } = {}
	local first, second = dirs[1], dirs[2]
	if first and second then
		local tx, tz = first.x - second.x, first.z - second.z
		local length = math.sqrt(tx * tx + tz * tz)
		if length > 0.3 then
			table.insert(tangents, { x = tx / length, z = tz / length, rank = 0, angle = 0 })
		end
	end
	for _, dir in dirs do
		table.insert(tangents, dir)
	end
	if #tangents == 0 then
		table.insert(tangents, { x = 1, z = 0, rank = 0, angle = 0 })
	end

	local best = evaluate(stop.x, stop.z, -tangents[1].z, tangents[1].x, OFFSETS[1], 0)
	for index, tangent in tangents do
		for _, side in SIDES do
			for _, offset in OFFSETS do
				local spot = evaluate(stop.x, stop.z, -tangent.z * side, tangent.x * side, offset, index * 0.5)
				if spot.score > best.score then
					best = spot
				end
			end
		end
	end
	if best.blocked > 0 then
		for k = 0, 15 do
			local angle = k * math.pi / 8
			for _, offset in RADIAL_OFFSETS do
				local spot = evaluate(stop.x, stop.z, math.cos(angle), math.sin(angle), offset, 4)
				if spot.score > best.score then
					best = spot
				end
			end
		end
	end
	return best
end

local function buildStop(folder: Folder, stop: City.Stop, spot: Spot): Model
	local model = Instance.new("Model")
	model.Name = stop.id

	-- yerde durak simgesi (koyu daire, açık halka; halkayı World'ün neon aşaması parlatır): parkın üstünde, yol
	-- yüzeylerinin altında kalır
	local base = CFrame.new(stop.x, City.GROUND_Y, stop.z)
	local ring = Vector3.new(0.1, RING, RING)
	Parts.shaped(model, "Ring", ring, base * CFrame.new(0, 0.08, 0) * UPRIGHT, Style.map.glow, CYLINDER)
	local inner = Vector3.new(0.1, RING - 4, RING - 4)
	Parts.shaped(model, "Plaza", inner, base * CFrame.new(0, 0.11, 0) * UPRIGHT, Style.map.stopCore, CYLINDER)

	-- bekleme platformu
	local centre = Vector3.new(spot.x, City.GROUND_Y + TOP - THICK / 2, spot.z)
	local frame = CFrame.lookAt(centre, centre - Vector3.new(spot.nx, 0, spot.nz))
	local platform = Parts.part(model, "Platform", Vector3.new(LENGTH, THICK, DEPTH), frame, Palette.pavingDark)

	-- yerel yükseklikler: platformun üstü ve zemin
	local floor = THICK / 2
	local soil = THICK / 2 - TOP
	local function add(name: string, size: Vector3, x: number, y: number, z: number, color: Color3): Part
		return Parts.part(model, name, size, frame * CFrame.new(x, floor + y, z), color)
	end

	-- sundurma platformun arkasında durur (bekleyenlerin üstünü örtmez): arka duvar, çatı, iki direk
	local back = DEPTH / 2 + 1
	add("ShelterWall", Vector3.new(3.6, 1.7, 0.15), 0, 0.85, back, Palette.trim)
	Parts.shadow(add("ShelterRoof", Vector3.new(4.2, 0.2, 1.7), 0, 1.8, back - 0.65, Palette.teal))
	for _, side in SIDES do
		add("ShelterPost", Vector3.new(0.15, 1.7, 0.15), side * 1.9, 0.85, back - 1.35, Palette.ink)
	end

	-- durak direği: tepesinde yatay altın levha (kuş bakışı tam daire görünür)
	local pole = frame * CFrame.new(LENGTH / 2 + 0.5, soil + 1.6, -0.7) * UPRIGHT
	Parts.shaped(model, "SignPole", Vector3.new(3.2, 0.2, 0.2), pole, Palette.ink, CYLINDER)
	local disc = frame * CFrame.new(LENGTH / 2 + 0.5, soil + 3.3, -0.7) * UPRIGHT
	Parts.shadow(Parts.shaped(model, "StopSign", Vector3.new(0.25, 1.6, 1.6), disc, Palette.gold, CYLINDER))

	model.PrimaryPart = platform
	model:SetAttribute("StopId", stop.id)
	model:SetAttribute("StopName", stop.name)
	model:SetAttribute("Waiting", 0)
	CollectionService:AddTag(model, "BusStop")
	model.Parent = folder
	return model
end

--- Durağın modeli (sunucu "Waiting" niteliğini bunun üstüne yazar); bilinmeyen ya da kurulmamış durakta nil.
function Stops.model(stopId: string): Model?
	return models[stopId]
end

--- (x, z) bir durak platformunun ya da yerdeki altın halkanın `radius` stud (en çok 28) yakınında mı? Yapılar ve
--- ağaçlar durakların üstüne konmasın diye; duraklar kurulmadan hep false.
function Stops.near(x: number, z: number, radius: number): boolean
	local column, row = math.floor(x / CELL), math.floor(z / CELL)
	for c = column - 1, column + 1 do
		for r = row - 1, row + 1 do
			local bucket = buckets[c * 8192 + r]
			if bucket then
				for _, point in bucket do
					local dx, dz = x - point.x, z - point.z
					local reach = radius + point.pad
					if dx * dx + dz * dz < reach * reach then
						return true
					end
				end
			end
		end
	end
	return false
end

--- Durakları `parent` altındaki Stops klasörüne kurar.
function Stops.build(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Stops"
	table.clear(models)
	table.clear(buckets)
	local byNode = directions()
	local pace = Parts.pacer(1)
	for _, stop in City.STOPS do
		local dirs: { Dir } = byNode[stop.node] or {}
		local spot = choose(stop, dirs)
		models[stop.id] = buildStop(folder, stop, spot)
		remember(spot.x, spot.z, 0)
		remember(stop.x, stop.z, RING_PAD)
		pace()
	end
	folder.Parent = parent
end

return Stops
