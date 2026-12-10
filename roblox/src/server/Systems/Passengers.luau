--!strict
-- Duraklarda bekleyen yolcular (sunucu yetkili; bütün oyuncular aynı duraktan alır). Saniyede bir artar: geliş hızı
-- durağın ağırlığıyla (City.STOPS[].weight) çarpılır, kalabalık semtler daha çabuk dolar. Durak modelinin
-- "Waiting" özniteliği yalnız tam sayı değişince yazılır (istemci kalabalığı buradan çizer).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local WorldApi = require(script.Parent.Parent.Lib.WorldApi)

local RULES: Economy.Rules = Config :: any
local START_SHARE = 0.25 -- açılışta durak (ağırlığı oranında) bu kadar dolu başlar
local ATTRIBUTE = "Waiting"

local Passengers = {}

local waiting: { [string]: number } = {}
local shown: { [string]: number } = {}

local function publish(stopId: string)
	local value = math.floor(waiting[stopId] or 0)
	if shown[stopId] == value then
		return
	end
	local model = WorldApi.stopModel(stopId)
	if model then
		model:SetAttribute(ATTRIBUTE, value)
		shown[stopId] = value
	end
end

--- Duraktaki bekleyen (tam sayı).
function Passengers.waiting(stopId: string): number
	return math.floor(waiting[stopId] or 0)
end

--- Araç durağa yanaştı: binen yolcu sayısını döndürür ve duraktan alınanları düşer.
function Passengers.board(stopId: string, capacity: number): number
	local current: number? = waiting[stopId]
	if not current then
		return 0
	end
	local boarded, taken = Economy.board(RULES, capacity, current)
	waiting[stopId] = math.max(current - taken, 0)
	publish(stopId)
	return boarded
end

function Passengers.init()
	for _, stop in City.STOPS do
		waiting[stop.id] = math.floor(Config.PASSENGER_CAP * START_SHARE * math.clamp(stop.weight, 0, 1))
	end
end

function Passengers.start()
	for _, stop in City.STOPS do
		publish(stop.id)
	end
	local last = os.clock()
	while true do
		task.wait(1)
		local now = os.clock()
		local dt = math.min(now - last, 5)
		last = now
		for _, stop in City.STOPS do
			local id = stop.id
			local arrivals = Config.PASSENGER_RATE * math.max(stop.weight, 0) * dt
			waiting[id] = math.min((waiting[id] or 0) + arrivals, Config.PASSENGER_CAP)
			publish(id)
		end
	end
end

return Passengers
