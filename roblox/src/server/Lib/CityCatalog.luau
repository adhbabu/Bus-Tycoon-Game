--!strict
-- Bütün şehirlerin özet verisi (yalnız sunucu): oyuncunun kaydındaki hatlar kendi şehrinin duraklarına göre
-- doğrulanır (başka şehirdeki ilerleme bu sunucuda düşmesin). Etkin şehrin verisi ortak City'den, ötekiler
-- ServerScriptService.Server.Data.<Şehir>.Meta'dan ilk istekte okunur ve bellekte tutulur.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local City = require(ReplicatedStorage.Shared.City)

local CityCatalog = {}

local stopSets: { [string]: { [string]: boolean } } = {}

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
	if id == City.ID then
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

--- Şehrin durak sayısı (bilinmeyen şehirde 0).
function CityCatalog.stopCount(cityId: string): number
	local count = 0
	for _ in stopSet(cityId) do
		count += 1
	end
	return count
end

return CityCatalog
