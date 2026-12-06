--!strict
-- Dünya: şehri (ışık, zemin, yollar, adalar, simgeler, duraklar, garajlar, sahil) açılışta bir kez, eşzamanlı
-- kurar ve diğer sistemlere konum bilgisi verir. Her şey workspace.City altında. Konum işlevleri (doğuş, park
-- yerleri) yalnız şehir planından hesaplanır; dünya kurulmadan da çağrılabilir.

local Workspace = game:GetService("Workspace")

local WorldParts = script.Parent.Parent.World
local Atmosphere = require(WorldParts.Atmosphere)
local Buildings = require(WorldParts.Buildings)
local Coast = require(WorldParts.Coast)
local Garages = require(WorldParts.Garages)
local Ground = require(WorldParts.Ground)
local Landmarks = require(WorldParts.Landmarks)
local Roads = require(WorldParts.Roads)
local Stops = require(WorldParts.Stops)

local World = {}

local built = false
local stopModels: { [string]: Model } = {}

--- Bütün şehri workspace.City altında kurar (ikinci çağrı bir şey yapmaz).
function World.init()
	if built then
		return
	end
	built = true

	local old = Workspace:FindFirstChild("City")
	if old then
		old:Destroy()
	end
	local city = Instance.new("Folder")
	city.Name = "City"

	Atmosphere.apply()
	Ground.build(city)
	Roads.build(city)
	Buildings.build(city)
	Landmarks.build(city)
	stopModels = Stops.build(city)
	Garages.build(city)
	Coast.build(city)

	-- hazır klasör tek seferde dünyaya girer
	city.Parent = Workspace
end

--- Merkez meydandaki doğuş noktası (ayakta durma yüksekliği, galeriye bakar).
function World.spawnCFrame(): CFrame
	return Landmarks.spawnCFrame()
end

--- Garaj ofisinin önü, avluya bakar.
function World.garageSpawnCFrame(index: number): CFrame
	return Garages.spawnCFrame(index)
end

--- Garajdaki 25 park yeri (ön sıradan, ortadan başlayarak). Konum otobüsün taban ortası (Y = ROAD_Y),
--- LookVector otobüsün önü: arsanın çıkışına (şehre) bakar.
function World.parkingSlots(index: number): { CFrame }
	return Garages.parkingSlots(index)
end

--- Garaj tabelası (ownerName yoksa "BOŞ GARAJ") ve ofis çatısı / tabela çerçevesi vurgu rengi.
function World.setGarageOwner(index: number, ownerName: string?, color: Color3?)
	World.init()
	Garages.setOwner(index, ownerName, color)
end

--- Durağın modeli (sunucu "Waiting" niteliğini bunun üstüne yazar).
function World.stopModel(stopId: string): Model
	World.init()
	local model = stopModels[stopId]
	assert(model, `World.stopModel: bilinmeyen durak "{stopId}"`)
	return model
end

return World
