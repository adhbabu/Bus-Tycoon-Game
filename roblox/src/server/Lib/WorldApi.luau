--!strict
-- Dünya sistemine (Systems/World) güvenli kapı: her çağrı pcall içinde, hata olursa şehir verisinden hesaplanan
-- yedek değer döner. Oyun sistemleri World'ü doğrudan değil, bu modül üzerinden kullanır.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)

-- Terminalin görünümü (Shared/TerminalCatalog): renk (nil = sahibin otomatik rengi), stil 1..#STYLES, alınmış süsler
export type GarageLook = { color: Color3?, style: number, decor: { string } }

type World = {
	parkingSlots: (index: number) -> { CFrame },
	setGarageOwner: (index: number, ownerName: string?, color: Color3?) -> (),
	setGarageLevel: (index: number, level: number) -> (),
	setGarageLook: (index: number, look: GarageLook) -> (),
	stopModel: (stopId: string) -> Model?,
}

local World: World = require(script.Parent.Parent.Systems.World) :: any

-- Yedek park düzeni (World/Depots ile aynı ölçüler): arsada 4 sıra × 7 bölme, ilk 25'i kullanılır
local SLOT_COUNT = 25
local ROWS = 4
local BAY_ORDER = { 0, -1, 1, -2, 2, -3, 3 } -- sıra içinde önce ortadaki bölmeler
local BAY_PITCH = 4.3 -- bölme eni
local ROW_PITCH = 10 -- bölme boyu
local FRONT_EDGE = 21.5 -- ön sıranın yola bakan kenarı (arsa merkezinden yola doğru)

local WorldApi = {}

local slotCache: { [number]: { CFrame } } = {}
local stopCache: { [string]: Model } = {}

-- Yedek: garaj arsasında ön sıradan (yola en yakın) başlayan park yerleri, burunlar yola dönük
local function fallbackSlots(index: number): { CFrame }
	local depot = City.depot(index) or City.DEPOTS[1]
	local length = math.sqrt(depot.dirX * depot.dirX + depot.dirZ * depot.dirZ)
	local ux, uz = 0, -1
	if length > 1e-3 then
		ux, uz = depot.dirX / length, depot.dirZ / length
	end
	local sideX, sideZ = -uz, ux
	local facing = Vector3.new(ux, 0, uz)
	local slots: { CFrame } = table.create(SLOT_COUNT)
	for row = 0, ROWS - 1 do
		local along = FRONT_EDGE - (row + 0.5) * ROW_PITCH
		for _, bay in BAY_ORDER do
			if #slots < SLOT_COUNT then
				local across = bay * BAY_PITCH
				local x = depot.plotX + ux * along + sideX * across
				local z = depot.plotZ + uz * along + sideZ * across
				local position = Vector3.new(x, City.ROAD_Y, z)
				table.insert(slots, CFrame.lookAt(position, position + facing))
			end
		end
	end
	return slots
end

--- Garajın park yerleri (en az bir eleman; ön sıralar önce, LookVector yola bakar). World hata verirse şehir
--- verisinden hesaplanır. Liste paylaşılır: çağıran değiştirmemeli.
function WorldApi.parkingSlots(index: number): { CFrame }
	local cached = slotCache[index]
	if cached then
		return cached
	end
	local ok, result = pcall(World.parkingSlots, index)
	if ok and typeof(result) == "table" and #result > 0 and typeof(result[1]) == "CFrame" then
		local slots = result :: { CFrame }
		slotCache[index] = slots
		return slots
	end
	warn(`[WorldApi] parkingSlots({index}) okunamadı, yedek park yerleri kullanılıyor`)
	local slots = fallbackSlots(index)
	slotCache[index] = slots
	return slots
end

--- Garaj tabelası: sahibin adı (nil: boş garaj) ve vurgu rengi.
function WorldApi.setGarageOwner(index: number, ownerName: string?, color: Color3?)
	local ok, err = pcall(function(): boolean
		World.setGarageOwner(index, ownerName, color)
		return true
	end)
	if not ok then
		warn(`[WorldApi] setGarageOwner({index}) başarısız: {tostring(err)}`)
	end
end

--- Garaj binasının seviyesi (bina o seviyenin yapısına büyür ya da küçülür; boş garaj 1).
function WorldApi.setGarageLevel(index: number, level: number)
	local ok, err = pcall(function(): boolean
		World.setGarageLevel(index, level)
		return true
	end)
	if not ok then
		warn(`[WorldApi] setGarageLevel({index}, {level}) başarısız: {tostring(err)}`)
	end
end

--- Terminalin görünümü: renk, cephe stili ve süsler (World/TerminalBuilding kurar). Garaj boşsa çağrılmaz.
function WorldApi.setGarageLook(index: number, look: GarageLook)
	local ok, err = pcall(function(): boolean
		World.setGarageLook(index, look)
		return true
	end)
	if not ok then
		warn(`[WorldApi] setGarageLook({index}) başarısız: {tostring(err)}`)
	end
end

--- Durağın modeli; dünya henüz kurulmadıysa ya da durak yoksa nil.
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
