--!strict
-- Şehir: bu sunucunun çalıştırdığı şehrin ortak verisi (duraklar, ünlü mekânlar, garaj yerleri, sınırlar) ve ölçüler.
-- Her sunucu tek şehir çalıştırır: sunucu açılışta şehri seçer (server/Lib/CityBoot), o şehrin özet modülünü
-- (server/Data/<Şehir>/Meta.luau, roblox/tools/build_city_data.py üretir) ReplicatedStorage'a "CityMeta" adıyla
-- kopyalar ve "CityId" niteliğini yazar. Bu modül o niteliği bekler: istemciye yalnız etkin şehrin verisi gider.
-- Koordinatlar stud: X doğu, Z güney (kuzey −Z); 1 stud = 8 metre. Zemin Y = 0.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Cities = require(script.Parent.Cities)
local RegionLoader = require(script.Parent.Util.RegionLoader)

local function activeCity(): string
	local id = ReplicatedStorage:GetAttribute(Cities.ATTRIBUTE)
	while typeof(id) ~= "string" do
		ReplicatedStorage:GetAttributeChangedSignal(Cities.ATTRIBUTE):Wait()
		id = ReplicatedStorage:GetAttribute(Cities.ATTRIBUTE)
	end
	return id
end

local activeId = activeCity()
local destination = Cities.get(activeId)
assert(destination, `bilinmeyen şehir: {activeId}`)

-- Dünya sunucusu: CityBoot bölgelerin özetlerini (RegionData/<Bölge>/Meta) ReplicatedStorage.RegionMeta altına
-- kopyalar; duraklar (bölge şehirleri), garajlar ve sınırlar onlardan hesaplanır (Util/RegionLoader.world). İstemci
-- durak adlarını kendi dilinde okur.
local function worldData(): any
	local folder = ReplicatedStorage:WaitForChild(Cities.REGION_META_NAME)
	local metas: { RegionLoader.Meta } = {}
	for _, region in Cities.REGIONS do
		table.insert(metas, (require :: any)(folder:WaitForChild(region.folder)))
	end
	local lang = "tr"
	if RunService:IsClient() then
		local player = Players.LocalPlayer
		local locale = string.lower(if player then player.LocaleId else "")
		lang = if string.sub(locale, 1, 2) == "tr" then "tr" else "en"
	end
	return RegionLoader.world(metas, lang)
end

local data: any = if destination.kind == "world"
	then worldData()
	else (require :: any)(ReplicatedStorage:WaitForChild(Cities.META_NAME))
assert(data.id == activeId, `şehir verisi ({data.id}) sunucunun şehriyle ({activeId}) uyuşmuyor`)

export type Stop = {
	id: string,
	name: string,
	x: number,
	z: number,
	weight: number, -- 0..1: durağın kalabalıklığı (yolcu geliş hızı)
	node: number, -- yol ağındaki düğüm
	nameEn: string?, -- dünya haritası: İngilizce ad (name istemcide oyuncunun dilinde, sunucuda Türkçe)
	region: string?, -- dünya haritası: şehrin bölgesi (Cities.REGIONS kimliği)
	pop: number?, -- dünya haritası: metropol nüfusu
}

export type Landmark = {
	name: string,
	kind: number, -- 0 saray/kale, 1 cami, 2 stadyum, 3 müze, 4 kule/simge, 5 çarşı, 6 üniversite, 7 park, 8 kilise
	x: number,
	z: number,
	fame: number,
}

export type Depot = {
	index: number,
	name: string, -- en yakın semt
	node: number, -- garajın yola bağlandığı düğüm
	x: number, -- o düğümün konumu
	z: number,
	plotX: number, -- arsanın merkezi (yolun kenarında, boş arazide)
	plotZ: number,
	dirX: number, -- arsadan yola doğru birim vektör
	dirZ: number,
	region: string?, -- dünya haritası: garajın bölgesi
}

-- Dünya haritasında bir bölgenin sınırları
export type RegionBounds = { id: string, order: number, minX: number, minZ: number, maxX: number, maxZ: number }

local City = {}

City.ID = data.id
City.NAME = data.name
City.KIND = destination.kind -- "city" sokak ölçeğinde şehir, "world" şehirlerarası dünya haritası
City.IS_WORLD = destination.kind == "world"
City.METERS_PER_STUD = data.metersPerStud

City.MIN_X = data.minX
City.MIN_Z = data.minZ
City.MAX_X = data.maxX
City.MAX_Z = data.maxZ
City.CELL = data.cell -- arazi hücresi (stud)
City.COLS = data.cols
City.ROWS = data.rows

City.GROUND_Y = 0 -- karanın üst yüzü
City.ROAD_Y = 0.3 -- yol yüzeyi: otobüslerin tabanı
City.LANE_OFFSET = if City.IS_WORLD then 2.4 else 0.9 -- otobüsün yol ortasından sağa uzaklığı
-- otobüs modellerinin harita ölçeği (BusModels 12–30 stud boyunda kurulur; dünya haritası çok daha geniş: otobüsler büyük)
City.BUS_SCALE = if City.IS_WORLD then 1.4 else 0.45

City.STOPS = data.stops :: { Stop }
City.LANDMARKS = data.landmarks :: { Landmark }
City.DEPOTS = data.depots :: { Depot }
City.REGIONS = (data.regions or {}) :: { RegionBounds } -- dünya haritası: bölgelerin sınırları (şehirde boş)

-- Sunucudaki veri modülleri (ServerScriptService.Server.Data.<Şehir>)
City.DATA_FOLDER = destination.folder
City.GRAPH_CHUNKS = data.graphChunks
City.LAND_CHUNKS = data.landChunks
City.BUILD_CHUNKS = data.buildChunks

local stopsById: { [string]: Stop } = {}
for _, stop in City.STOPS do
	stopsById[stop.id] = stop
end

function City.stopById(id: string): Stop?
	return stopsById[id]
end

--- Durağın oyuncunun dilindeki adı ("en" İngilizce; şehir duraklarının tek adı vardır).
function City.stopName(stop: Stop, lang: string): string
	local english = stop.nameEn
	return if lang == "en" and english then english else stop.name
end

function City.depot(index: number): Depot?
	return City.DEPOTS[index]
end

--- Nokta harita sınırları içinde mi (kenardan pay bırakarak).
function City.inside(x: number, z: number, margin: number?): boolean
	local m = margin or 0
	return x >= City.MIN_X + m and x <= City.MAX_X - m and z >= City.MIN_Z + m and z <= City.MAX_Z - m
end

return City
