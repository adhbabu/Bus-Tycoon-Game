--!strict
-- Dünya sistemine (Systems/World) güvenli kapı: her çağrı pcall içinde, hata olursa şehir planından hesaplanan
-- yedek değer döner. Oyun sistemleri World'ü doğrudan değil, bu modül üzerinden kullanır.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)

type World = {
	spawnCFrame: () -> CFrame,
	garageSpawnCFrame: (index: number) -> CFrame,
	parkingSlots: (index: number) -> { CFrame },
	setGarageOwner: (index: number, ownerName: string?, color: Color3?) -> (),
	stopModel: (stopId: string) -> Model,
}

local World: World = require(script.Parent.Parent.Systems.World) :: any

local SLOT_COUNT = 25

local WorldApi = {}

local slotCache: { [number]: { CFrame } } = {}
local stopCache: { [string]: Model } = {}

local function garageDef(index: number): CityLayout.GarageDef?
	for _, garage in CityLayout.GARAGES do
		if garage.index == index then
			return garage
		end
	end
	return nil
end

-- Yedek: arsada 5 × 5 park yeri, burunlar kapıya (şehre) dönük
local function fallbackSlots(index: number): { CFrame }
	local garage = garageDef(index) or CityLayout.GARAGES[1]
	local cx, cz = CityLayout.garagePlot(garage)
	local inX, inZ = -garage.outX, -garage.outZ -- kapıya doğru
	local sideX, sideZ = -inZ, inX
	local slots: { CFrame } = table.create(SLOT_COUNT)
	for k = 0, SLOT_COUNT - 1 do
		local row, column = k // 5, k % 5
		local along = (row - 2) * 11
		local across = (column - 2) * 11
		local x = cx + inX * along + sideX * across
		local z = cz + inZ * along + sideZ * across
		local position = Vector3.new(x, CityLayout.ROAD_Y, z)
		table.insert(slots, CFrame.lookAt(position, position + Vector3.new(inX, 0, inZ)))
	end
	return slots
end

function WorldApi.spawnCFrame(): CFrame
	local ok, result = pcall(World.spawnCFrame)
	if ok and typeof(result) == "CFrame" then
		return result
	end
	local x, z = CityLayout.blockCenter(2, 2)
	return CFrame.new(x, CityLayout.GROUND_Y + 4, z)
end

function WorldApi.garageSpawnCFrame(index: number): CFrame
	local ok, result = pcall(World.garageSpawnCFrame, index)
	if ok and typeof(result) == "CFrame" then
		return result
	end
	local garage = garageDef(index)
	if not garage then
		return WorldApi.spawnCFrame()
	end
	local x, z = CityLayout.garagePlot(garage)
	return CFrame.new(x, CityLayout.GROUND_Y + 4, z)
end

--- Garajın park yerleri (en az bir eleman; World hata verirse plandan hesaplanır).
function WorldApi.parkingSlots(index: number): { CFrame }
	local cached = slotCache[index]
	if cached then
		return cached
	end
	local ok, result = pcall(World.parkingSlots, index)
	if ok and typeof(result) == "table" and #result > 0 then
		local slots = result :: { CFrame }
		slotCache[index] = slots
		return slots
	end
	warn(`[WorldApi] parkingSlots({index}) okunamadı, yedek park yerleri kullanılıyor`)
	local slots = fallbackSlots(index)
	slotCache[index] = slots
	return slots
end

function WorldApi.setGarageOwner(index: number, ownerName: string?, color: Color3?)
	local ok, err = pcall(function(): boolean
		World.setGarageOwner(index, ownerName, color)
		return true
	end)
	if not ok then
		warn(`[WorldApi] setGarageOwner({index}) başarısız: {err}`)
	end
end

--- Durağın modeli; dünya henüz kurulmadıysa nil.
function WorldApi.stopModel(stopId: string): Model?
	local cached = stopCache[stopId]
	if cached and cached.Parent then
		return cached
	end
	local ok, result = pcall(World.stopModel, stopId)
	if ok and typeof(result) == "Instance" and result:IsA("Model") then
		local model = result :: Model
		stopCache[stopId] = model
		return model
	end
	return nil
end

return WorldApi
