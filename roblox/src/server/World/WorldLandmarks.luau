--!strict
-- Dünya haritasının şehirleri (yalnız dünya sunucusu; Systems/World "Cities" aşamasında kurar). Bölgelerin şehir verisi
-- (server/RegionData/<Bölge>/Cities<n>; üreten roblox/tools/build_world_cities.py, çözen Util/WorldCities) üç katman
-- olarak çizilir, hepsi "Cities" klasöründe:
--   Urban     : Natural Earth kentsel alanları: sıcak gri-bej yassı levhalar (üstü 0,14; şehir lekesinin 0,16 ve
--               yolların 0,3 altında). Renk Style.world'den türer: şehir lekesi (urban) bölge kenarına doğru koyulur
--   Blocks    : şehirlerin çevresinde küçük yapı blokları (taban 0,16, boy 1–6 stud): merkezde sık ve yüksek, kenarda
--               seyrek ve alçak. Renk: bölgenin soluk paleti kâğıt tonuna (Style.map.building) çekilir
--   Landmarks : ünlü yapıların sade maketleri (6–14 stud; her biri bir Model: City, LandmarkId, NameTr, NameEn)
-- Bloklar ve maketler yollara, durak simgesinin dairesine ve garaj avlularına değmez (üretici denetler; sim de bakar).
-- Her parça "RegionTint" etiketli; "Region" (bölge kimliği) ve "BaseColor" (kurulduğu renk) nitelikleri istemcinin
-- bölge boyamasına (kilitli bölge soluk) ve ışık ayarına dayanak olur. Parçalar sabit, çarpışmasız, sorgusuz;
-- yassı izler gölge düşürmez, bloklar ve maketler düşürür. Parça bütçesi: hepsi birlikte en çok 5 000.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local Style = require(ReplicatedStorage.Shared.Style)
local CityCodec = require(ReplicatedStorage.Shared.Util.CityCodec)
local WorldCities = require(ReplicatedStorage.Shared.Util.WorldCities)
local Parts = require(script.Parent.Parts)

local WorldLandmarks = {}

WorldLandmarks.TAG = "RegionTint" -- istemcinin bölge boyaması (Region, BaseColor nitelikleri)
WorldLandmarks.URBAN_DEEPEN = 0.26 -- kentsel alan: şehir lekesinin rengi bölge kenarına doğru bu kadar koyulur
WorldLandmarks.BLOCK_PAPER = 0.5 -- blok rengi kâğıt tonuna bu kadar çekilir (Style.BUILDING_PAPER 0,6'dan biraz canlı)
WorldLandmarks.BUDGET = 5000 -- bütün şehirlerin parça sınırı (tests/sim/worldcities.luau denetler)
WorldLandmarks.MAX_CHUNKS = 32

local SLAB = 0.1 -- kentsel alan levhasının kalınlığı

export type RegionCount = { urban: number, blocks: number, landmarks: number, landmarkParts: number }

local counts: { [string]: RegionCount } = {}

--- Kentsel alanın rengi (Style.world'den: ışık / renk ayarı değişirse bu da izler).
function WorldLandmarks.urbanColor(): Color3
	return Style.world.urban:Lerp(Style.world.regionEdge, WorldLandmarks.URBAN_DEEPEN)
end

--- Blok rengi: paletin ham rengi kâğıt tonuna çekilir.
function WorldLandmarks.blockColor(rgb: { number }): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3]):Lerp(Style.map.building, WorldLandmarks.BLOCK_PAPER)
end

local function tint(part: BasePart, region: string)
	CollectionService:AddTag(part, WorldLandmarks.TAG)
	part:SetAttribute("Region", region)
	part:SetAttribute("BaseColor", part.Color)
end

--- Bir bölgenin şehir verisi (çözülmüş) ya da veri yoksa nil.
function WorldLandmarks.load(folder: Instance, minX: number, minZ: number): WorldCities.Data?
	local chunks: { string } = {}
	for i = 1, WorldLandmarks.MAX_CHUNKS do
		local module = folder:FindFirstChild(WorldCities.PREFIX .. i)
		if not (module and module:IsA("ModuleScript")) then
			break
		end
		table.insert(chunks, (require :: any)(module) :: string)
	end
	if #chunks == 0 then
		return nil
	end
	return WorldCities.decode(CityCodec.decode(chunks), minX, minZ)
end

local function buildUrban(folder: Instance, region: string, data: WorldCities.Data, pace: () -> ())
	local color = WorldLandmarks.urbanColor()
	for _, rect in data.rects do
		local frame = CFrame.new(rect.x, WorldCities.URBAN_TOP - SLAB / 2, rect.z)
		local part = Parts.part(folder, "Urban", Vector3.new(rect.sizeX, SLAB, rect.sizeZ), frame, color)
		tint(part, region)
		pace()
	end
end

local function buildBlocks(folder: Instance, region: string, data: WorldCities.Data, pace: () -> ())
	local colors: { Color3 } = {}
	for i, rgb in data.palette do
		colors[i] = WorldLandmarks.blockColor(rgb)
	end
	for _, block in data.blocks do
		local frame = CFrame.new(block.x, WorldCities.BLOCK_BASE + block.height / 2, block.z)
			* CFrame.Angles(0, math.rad(block.yaw), 0)
		local size = Vector3.new(block.width, block.height, block.depth)
		local part = Parts.shadow(Parts.part(folder, "Block", size, frame, colors[block.color] or Style.map.building))
		tint(part, region)
		pace()
	end
end

local function buildLandmarks(folder: Instance, region: string, data: WorldCities.Data, pace: () -> ()): number
	local colors: { Color3 } = {}
	for i, rgb in data.palette do
		colors[i] = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	end
	local parts = 0
	for _, landmark in data.landmarks do
		local model = Instance.new("Model")
		model.Name = landmark.id
		model:SetAttribute("City", landmark.city)
		model:SetAttribute("LandmarkId", landmark.id)
		model:SetAttribute("NameTr", landmark.nameTr)
		model:SetAttribute("NameEn", landmark.nameEn)
		model:SetAttribute("Region", region)
		local base = CFrame.new(landmark.x, WorldCities.BLOCK_BASE, landmark.z)
			* CFrame.Angles(0, math.rad(landmark.yaw), 0)
		for _, prim in landmark.prims do
			local frame = base
				* CFrame.new(prim.x, prim.y, prim.z)
				* CFrame.fromEulerAnglesYXZ(math.rad(prim.rx), math.rad(prim.ry), math.rad(prim.rz))
			local size = Vector3.new(prim.sizeX, prim.sizeY, prim.sizeZ)
			local color = colors[prim.color] or Style.map.building
			local part: BasePart
			if prim.shape == WorldCities.SHAPE_WEDGE then
				part = Parts.wedge(model, "Part", size, frame, color)
			elseif prim.shape == WorldCities.SHAPE_CYLINDER then
				part = Parts.shaped(model, "Part", size, frame, color, Enum.PartType.Cylinder)
			elseif prim.shape == WorldCities.SHAPE_BALL then
				part = Parts.shaped(model, "Part", size, frame, color, Enum.PartType.Ball)
			else
				part = Parts.part(model, "Part", size, frame, color)
			end
			if prim.shadow then
				Parts.shadow(part)
			end
			tint(part, region)
			parts += 1
			pace()
		end
		model.Parent = folder
	end
	return parts
end

--- Şehirleri `parent` altına kurar ("Cities" klasörü: Urban, Blocks, Landmarks). Bir bölgenin verisi bozuksa o bölge
--- atlanır (uyarı yazılır), ötekiler kurulur.
function WorldLandmarks.build(parent: Instance)
	table.clear(counts)
	local root = Parts.folder(parent, "Cities")
	local urban = Parts.folder(root, "Urban")
	local blocks = Parts.folder(root, "Blocks")
	local landmarks = Parts.folder(root, "Landmarks")
	local dataRoot = script.Parent.Parent:WaitForChild("RegionData")
	local pace = Parts.pacer(50)
	for _, region in Cities.REGIONS do
		local ok, err = pcall(function(): boolean
			local folder = dataRoot:WaitForChild(region.folder)
			local meta = (require :: any)(folder:WaitForChild("Meta")) :: { minX: number, minZ: number }
			local data = WorldLandmarks.load(folder, meta.minX, meta.minZ)
			if not data then
				return false
			end
			buildUrban(urban, region.id, data, pace)
			buildBlocks(blocks, region.id, data, pace)
			local landmarkParts = buildLandmarks(landmarks, region.id, data, pace)
			counts[region.id] = {
				urban = #data.rects,
				blocks = #data.blocks,
				landmarks = #data.landmarks,
				landmarkParts = landmarkParts,
			}
			return true
		end)
		if not ok then
			warn(`[WorldLandmarks] {region.id} şehirleri kurulamadı: {tostring(err)}`)
		end
	end
end

--- Son kurulumun bölge başına sayıları (iz, blok, maket, maket parçası).
function WorldLandmarks.counts(): { [string]: RegionCount }
	return counts
end

return WorldLandmarks
