--!strict
-- Dünya haritasının doğa ayrıntısı (yalnız dünya sunucusu; Systems/World WorldMap'ten sonra kurar). Beş bölgenin
-- verisi server/RegionData/<Bölge>/Detail1… (tools/build_world_detail.py üretir; çözücü Util/WorldDetailCodec).
-- Detail klasörü, katman katman:
--   Forest : ormanlar, iki tonda (yaprak döken / iğne yapraklı)                      üst 0,03
--   Relief : yükselti renk kuşakları (500 m'den doruklara 5 kuşak; büyük bölgelerde daha seyrek), dağlık yerde
--            kuzeybatı ışığıyla üç tonlu gölge; ormanlı yamaçlar yeşilimsi tonda       üst 0,05
--   Snow   : karlı doruklar                                                            üst 0,06
--   Lakes  : göller (sadeleşmiş çokgenin üçgenleri, her biri iki kama; deniz renginde)   üst 0,08
--   Rivers : nehirler şerit şerit; akış aşağı genişler                                 üst 0,09
-- Hepsi 0,1 kalınlığında yassı levha (0,1'in üstüne çıkmaz: sınırlar, şehirler, yollar üstte kalır); sabit, çarpışma,
-- sorgu, dokunma ve gölge kapalı (Parts). Orman, yükselti ve kar kaba arazi ızgarasının (16 stud) bölgeye ait
-- hücrelerine oturur: kıyıdan denize ya da yabancı karaya taşmaz. Her parça "RegionTint" etiketli; "Region" (bölge
-- kimliği) ve "BaseColor" (asıl rengi) nitelikleri istemcinin kilitli bölgeyi soluklaştırması içindir.
-- Parça bütçesi: beş bölge toplamı ≤ 12 000 (WorldDetailCodec.BUDGET; tests/sim/world_detail.luau denetler).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local Style = require(ReplicatedStorage.Shared.Style)
local CityCodec = require(ReplicatedStorage.Shared.Util.CityCodec)
local WorldDetailCodec = require(ReplicatedStorage.Shared.Util.WorldDetailCodec)
local Parts = require(script.Parent.Parts)

local WorldDetail = {}

WorldDetail.TAG = "RegionTint"

local THICK = WorldDetailCodec.THICK
local TOPS = WorldDetailCodec.TOPS
local NAMES: { [string]: string } = {
	Forest = "Forest",
	Relief = "Relief",
	Snow = "Snow",
	Lakes = "Lake",
	Rivers = "River",
}

-- Bölgenin Detail1, Detail2, … parçaları (ilk eksik numarada biter)
local function chunksIn(folder: Instance): { string }
	local list: { string } = {}
	while true do
		local module = folder:FindFirstChild("Detail" .. (#list + 1))
		if not (module and module:IsA("ModuleScript")) then
			break
		end
		table.insert(list, (require :: any)(module) :: string)
	end
	return list
end

local function color3(rgb: WorldDetailCodec.RGB): Color3
	return Color3.new(rgb[1], rgb[2], rgb[3])
end

local function rgbOf(color: Color3): WorldDetailCodec.RGB
	return { color.R, color.G, color.B }
end

local function tag(part: BasePart, region: string)
	part:SetAttribute("Region", region)
	part:SetAttribute("BaseColor", part.Color)
	CollectionService:AddTag(part, WorldDetail.TAG)
end

local function buildRegion(
	detail: WorldDetailCodec.Detail,
	region: string,
	folders: { [string]: Folder },
	colors: { [number]: Color3 },
	lake: Color3,
	river: Color3,
	pace: () -> ()
)
	local cell = detail.cell
	for _, rect in detail.rects do
		local layer = WorldDetailCodec.layer(rect.class)
		local color = colors[rect.class]
		if not layer or not color then
			continue
		end
		local width, depth = rect.width * cell, rect.height * cell
		local x = detail.minX + rect.column * cell + width / 2
		local z = detail.minZ + rect.row * cell + depth / 2
		local frame = CFrame.new(x, TOPS[layer] - THICK / 2, z)
		tag(Parts.part(folders[layer], NAMES[layer], Vector3.new(width, THICK, depth), frame, color), region)
		pace()
	end

	local lakeY = TOPS.Lakes - THICK / 2
	for _, t in detail.triangles do
		for _, wedge in WorldDetailCodec.wedges(t[1], t[2], t[3], t[4], t[5], t[6], lakeY) do
			local p, s, r, u, b = wedge.position, wedge.size, wedge.right, wedge.up, wedge.back
			local frame = CFrame.fromMatrix(
				Vector3.new(p[1], p[2], p[3]),
				Vector3.new(r[1], r[2], r[3]),
				Vector3.new(u[1], u[2], u[3]),
				Vector3.new(b[1], b[2], b[3])
			)
			tag(Parts.wedge(folders.Lakes, NAMES.Lakes, Vector3.new(s[1], s[2], s[3]), frame, lake), region)
			pace()
		end
	end

	-- nehir: ardışık iki nokta bir şerit; en iki ucun ortalaması, uçlar yarım en kadar uzar (dönüşte boşluk kalmaz)
	local riverY = TOPS.Rivers - THICK / 2
	for _, line in detail.rivers do
		for i = 1, #line.xs - 1 do
			local dx, dz = line.xs[i + 1] - line.xs[i], line.zs[i + 1] - line.zs[i]
			local length = math.sqrt(dx * dx + dz * dz)
			if length < 0.05 then
				continue
			end
			local width = (line.widths[i] + line.widths[i + 1]) / 2
			local middle = Vector3.new((line.xs[i] + line.xs[i + 1]) / 2, riverY, (line.zs[i] + line.zs[i + 1]) / 2)
			local frame = CFrame.lookAt(middle, middle + Vector3.new(dx, 0, dz))
			local size = Vector3.new(width, THICK, length + width * 0.5)
			tag(Parts.part(folders.Rivers, NAMES.Rivers, size, frame, river), region)
			pace()
		end
	end
end

--- Doğa ayrıntısını `parent` altına kurar (Detail klasörü: Forest, Relief, Snow, Lakes, Rivers) ve klasörü döndürür.
function WorldDetail.build(parent: Instance): Folder
	local root = Parts.folder(parent, "Detail")
	local folders: { [string]: Folder } = {}
	for _, layer in WorldDetailCodec.LAYERS do
		folders[layer] = Parts.folder(root, layer)
	end
	local palette = WorldDetailCodec.palette(rgbOf(Style.world.land), rgbOf(Style.world.sea))
	local colors: { [number]: Color3 } = {}
	for class, rgb in palette.classes do
		colors[class] = color3(rgb)
	end
	local lake, river = color3(palette.lake), color3(palette.river)
	local dataFolder = script.Parent.Parent:WaitForChild("RegionData")
	local pace = Parts.pacer(50)
	for _, region in Cities.REGIONS do
		local folder = dataFolder:FindFirstChild(region.folder)
		local chunks = if folder then chunksIn(folder) else {}
		if #chunks == 0 then
			warn(`[WorldDetail] {region.id}: doğa ayrıntısı verisi yok`)
			continue
		end
		local detail = WorldDetailCodec.decode(CityCodec.decode(chunks))
		buildRegion(detail, region.id, folders, colors, lake, river, pace)
	end
	return root
end

return WorldDetail
