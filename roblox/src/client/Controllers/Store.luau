--!strict
-- İstemci durum deposu: sunucudan gelen son PlayerState, değişim sinyali ve istek gönderme kapısı.
-- İstemci yalnız İSTER (Store.send); kararı sunucu verir ve yeni State yollar.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CityLayout = require(Shared:WaitForChild("CityLayout"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Util"):WaitForChild("Economy"))
local Net = require(Shared:WaitForChild("Net"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local RoadGraph = require(Shared:WaitForChild("Util"):WaitForChild("RoadGraph"))
local Types = require(Shared:WaitForChild("Types"))

local Signal = require(script.Parent.Parent.Ui.Signal)

local Store = {}

-- Ekonomi kuralları (istemcide yalnız tahmin için)
Store.RULES = (Config :: any) :: Economy.Rules

-- Durum her değiştiğinde (yeni State geldiğinde) yeni durumla ateşlenir
local changed: Signal.Signal<Types.PlayerState> = Signal.new()
Store.changed = changed

-- Yerel duraklar (CityLayout'tan; sunucuya sormadan)
Store.stops = CityLayout.STOPS

local current: Types.PlayerState? = nil
local network: CityLayout.Network? = nil
local stopNames: { [string]: string } = {}
for _, stop in CityLayout.STOPS do
	stopNames[stop.id] = stop.name
end

--- Son durum (henüz gelmediyse nil).
function Store.get(): Types.PlayerState?
	return current
end

--- Sunucuya istek gönderir.
function Store.send(name: Remotes.Name, ...: any)
	Net.event(name):FireServer(...)
end

function Store.stopName(id: string): string
	return stopNames[id] or id
end

--- "Kadıköy – Moda" gibi kısa hat adı.
function Store.lineName(line: Types.LineInfo): string
	return `{Store.stopName(line.a)} – {Store.stopName(line.b)}`
end

function Store.findLine(state: Types.PlayerState, lineId: string?): Types.LineInfo?
	if not lineId or lineId == "" then
		return nil
	end
	for _, line in state.lines do
		if line.id == lineId then
			return line
		end
	end
	return nil
end

--- Hatsız ilk araç: önce garajda bekleyen, yoksa garaja dönmekte olan.
function Store.idleBus(state: Types.PlayerState): Types.BusInfo?
	local returning: Types.BusInfo? = nil
	for _, bus in state.buses do
		if bus.line == nil or bus.line == "" then
			if bus.status == "garage" then
				return bus
			elseif not returning then
				returning = bus
			end
		end
	end
	return returning
end

function Store.countModel(state: Types.PlayerState, modelId: string): number
	local count = 0
	for _, bus in state.buses do
		if bus.model == modelId then
			count += 1
		end
	end
	return count
end

function Store.ownsPass(state: Types.PlayerState?, key: string): boolean
	return state ~= nil and state.passes[key] == true
end

--- Bu oyuncunun araç anahtarı mı ("<UserId>:<busId>")?
local ownPrefix = tostring(Players.LocalPlayer.UserId) .. ":"
function Store.isOwnKey(key: string): boolean
	return string.sub(key, 1, #ownPrefix) == ownPrefix
end

--- İki durak arasındaki tahmini hat uzunluğu (istemcide hesap; sunucunun değeri esastır).
function Store.estimateLength(stopA: string, stopB: string): number?
	if not network then
		network = CityLayout.buildNetwork(RoadGraph)
	end
	local net = network :: CityLayout.Network
	local from, to = net.stops[stopA], net.stops[stopB]
	if not from or not to or from == to then
		return nil
	end
	local path = RoadGraph.shortestPath(net.graph, from, to)
	if not path then
		return nil
	end
	return RoadGraph.length(RoadGraph.polyline(net.graph, path))
end

--- Ağ düğümlerinin konumu (mini harita yol çizgisi için).
function Store.routePoints(stopA: string, stopB: string): { RoadGraph.Point }?
	if not network then
		network = CityLayout.buildNetwork(RoadGraph)
	end
	local net = network :: CityLayout.Network
	local from, to = net.stops[stopA], net.stops[stopB]
	if not from or not to or from == to then
		return nil
	end
	local path = RoadGraph.shortestPath(net.graph, from, to)
	if not path then
		return nil
	end
	return RoadGraph.polyline(net.graph, path)
end

-- Gelen durumu sağlamlaştır: eksik alanlar boş/varsayılan olsun (arayüz hiç patlamasın)
local function normalize(raw: any): Types.PlayerState?
	if typeof(raw) ~= "table" then
		return nil
	end
	local function num(value: any, default: number): number
		return if typeof(value) == "number" and value == value then value else default
	end
	local buses: { Types.BusInfo } = {}
	if typeof(raw.buses) == "table" then
		for _, bus in raw.buses do
			if typeof(bus) == "table" and typeof(bus.id) == "string" and typeof(bus.model) == "string" then
				table.insert(buses, bus :: Types.BusInfo)
			end
		end
	end
	local lines: { Types.LineInfo } = {}
	if typeof(raw.lines) == "table" then
		for _, line in raw.lines do
			if typeof(line) == "table" and typeof(line.id) == "string" and typeof(line.a) == "string" then
				table.insert(lines, line :: Types.LineInfo)
			end
		end
	end
	local passes: { [string]: boolean } = {}
	if typeof(raw.passes) == "table" then
		for key, owned in raw.passes do
			if typeof(key) == "string" then
				passes[key] = owned == true
			end
		end
	end
	local upgrade = raw.nextUpgradeCost
	return {
		money = num(raw.money, 0),
		totalEarned = num(raw.totalEarned, 0),
		garageIndex = num(raw.garageIndex, 0),
		garageLevel = num(raw.garageLevel, 1),
		slots = num(raw.slots, 0),
		nextUpgradeCost = if typeof(upgrade) == "number" then upgrade else nil,
		multiplier = num(raw.multiplier, 1),
		passes = passes,
		buses = buses,
		lines = lines,
	}
end

function Store.start()
	Net.event("State").OnClientEvent:Connect(function(raw: any)
		local state = normalize(raw)
		if not state then
			return
		end
		current = state
		Store.changed.fire(state)
	end)
end

return Store
