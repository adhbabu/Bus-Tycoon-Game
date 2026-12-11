--!strict
-- Bütün şehirlerin özet verisi (yalnız sunucu): oyuncunun kaydındaki hatlar kendi şehrinin duraklarına göre
-- doğrulanır (başka şehirdeki ilerleme bu sunucuda düşmesin). Etkin şehrin verisi ortak City'den, ötekiler
-- ServerScriptService.Server.Data.<Şehir>.Meta'dan ilk istekte okunur ve bellekte tutulur.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local City = require(ReplicatedStorage.Shared.City)

local CityCatalog = {}

local stopSets: { [string]: { [string]: boolean } } = {}
local worldRegions: { [string]: string }? = nil -- dünya haritası: şehir → bölge

-- Dünya haritasının durakları (bütün bölgelerin şehirleri) ve bölgeleri: RegionData/<Bölge>/Meta'dan
local function worldStops(): { [string]: string }
	local cached = worldRegions
	if cached then
		return cached
	end
	local map: { [string]: string } = {}
	local root = script.Parent.Parent:FindFirstChild("RegionData")
	for _, region in Cities.REGIONS do
		local folder = root and root:FindFirstChild(region.folder)
		local module = folder and folder:FindFirstChild("Meta")
		if module and module:IsA("ModuleScript") then
			local data = (require :: any)(module)
			for _, city in data.cities do
				map[city.id] = region.id
			end
		end
	end
	worldRegions = map
	return map
end

local function meta(id: string): any?
	local destination = Cities.get(id)
	if not destination then
		return nil
	end
	local folder = script.Parent.Parent:WaitForChild("Data"):FindFirstChild(destination.folder)
	local module = folder and folder:FindFirstChild("Meta")
	if not module or not module:IsA("ModuleScript") then
		return nil
	end
	return (require :: any)(module)
end

-- Şehrin durak kimlikleri (bilinmeyen şehirde boş)
local function stopSet(id: string): { [string]: boolean }
	local cached = stopSets[id]
	if cached then
		return cached
	end
	local set: { [string]: boolean } = {}
	if id == Cities.WORLD then
		for stopId in worldStops() do
			set[stopId] = true
		end
	elseif id == City.ID then
		for _, stop in City.STOPS do
			set[stop.id] = true
		end
	else
		local data = meta(id)
		if data and typeof(data.stops) == "table" then
			for _, stop in data.stops do
				set[stop.id] = true
			end
		end
	end
	stopSets[id] = set
	return set
end

--- Bu şehirde bu durak var mı?
function CityCatalog.hasStop(cityId: string, stopId: string): boolean
	return stopSet(cityId)[stopId] == true
end

--- Dünya haritasında şehrin bölgesi (bilinmeyen şehirde nil). Oyuncu yalnız açtığı bölgelerin şehirlerinde hat açar.
function CityCatalog.regionOf(stopId: string): string?
	return worldStops()[stopId]
end

--- Dünya haritasındaki hat: iki şehir de oyuncunun açtığı bölgelerde mi?
function CityCatalog.unlocked(stopId: string, regions: { string }): boolean
	local region = worldStops()[stopId]
	return region ~= nil and table.find(regions, region) ~= nil
end

--- Şehrin durak sayısı (bilinmeyen şehirde 0).
function CityCatalog.stopCount(cityId: string): number
	local count = 0
	for _ in stopSet(cityId) do
		count += 1
	end
	return count
end

return CityCatalog
