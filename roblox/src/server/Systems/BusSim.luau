--!strict
-- Otobüs simülasyonu: her oyuncunun her aracı soyut bir durum makinesi (fizik yok, sunucuda parça yok).
-- Her yeni ayakta (yola çıkış, durakta bekleme, park) bütün istemcilere BusLeg yollanır; istemci aracı çizer.
--
-- Döngü: park → (hatta atanınca) garaj → A durağı ("toLine") → bekle ("loading": in, kazan, bin) → B'ye sür
-- ("driving") → bekle → A'ya sür → … Hat değişimi, garaja çekme ve hat silme, o anki ayak bitince uygulanır;
-- dönen araç garaja sürer ("returning") ve park eder. Satılan ya da sahibi çıkan araç hemen kalkar (BusRemoved).
-- Zamanlama: tek Heartbeat zamanlayıcısı (0,1 sn çözünürlük), zamanlar workspace:GetServerTimeNow() cinsinden.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local RoadGraph = require(ReplicatedStorage.Shared.Util.RoadGraph)
local Network = require(script.Parent.Parent.Lib.Network)
local Signal = require(script.Parent.Parent.Lib.Signal)
local WorldApi = require(script.Parent.Parent.Lib.WorldApi)
local GamePasses = require(script.Parent.GamePasses)
local Garages = require(script.Parent.Garages)
local Passengers = require(script.Parent.Passengers)
local PlayerData = require(script.Parent.PlayerData)

type Point = RoadGraph.Point
type Phase = "parked" | "toLine" | "dwell" | "driving" | "returning"

type Bus = {
	owner: Player,
	id: string,
	key: string, -- "<UserId>:<busId>"
	model: string,
	capacity: number,
	speed: number,
	slot: number, -- park yeri (1..25)
	targetLine: string?, -- istenen hat (ayak bitince uygulanır)
	line: string?, -- şu an çalıştığı hat
	stopA: string?, -- çalıştığı hattın durakları (hat silinse de sefer tamamlanır)
	stopB: string?,
	atStop: string?, -- ayak bitince bulunacağı durak; nil = garaj
	phase: Phase,
	passengers: number,
	endsAt: number?, -- ayağın bitişi (sunucu saati); nil = süresiz
	leg: Types.BusLeg?, -- son yollanan ayak (geç katılana)
	x: number, -- ayak sonundaki konum ve yön
	z: number,
	dirX: number,
	dirZ: number,
	removed: boolean,
}

type Fleet = {
	buses: { [string]: Bus },
	earned: { [string]: number }, -- hat → bu oturumdaki kazanç
}

local RULES: Economy.Rules = Config :: any
local TICK = 0.1
local SMOOTH_RADIUS = 8
local SMOOTH_STEPS = 4
local FACING = 4 -- bekleme ayağında yön için ikinci noktanın uzaklığı
local AISLE_U = -(CityLayout.GARAGE_SIZE / 2 - 2) -- garaj avlusunda ön sıranın önündeki koridor (merkezden kapıya)
local MIN_LEG = 0.2
local DEPART_DELAY = 0.5 -- park eden araç yeniden hatta çıkmadan önce
local DEPART_STAGGER = 1.5 -- açılışta araçlar sırayla çıkar
local CATCH_UP = 1 -- bu kadar gecikmeli ayak kendi bitişinden başlar (kesintisiz), daha fazlası şimdiden

local BusSim = {}

--- Bir oyuncunun araç durumu değişti (State kirli işaretler).
BusSim.changed = Signal.new() :: Signal.Signal<Player>

local fleets: { [Player]: Fleet } = {}
local due: { Bus } = {}
local accumulator = 0

local legEvent: RemoteEvent
local removedEvent: RemoteEvent
local earnedEvent: RemoteEvent

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function fleetOf(player: Player): Fleet
	local fleet = fleets[player]
	if not fleet then
		fleet = { buses = {}, earned = {} }
		fleets[player] = fleet
	end
	return fleet
end

local function findLine(player: Player, lineId: string?): Types.SavedLine?
	if not lineId then
		return nil
	end
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end
	for _, line in profile.lines do
		if line.id == lineId then
			return line
		end
	end
	return nil
end

local function statusOf(phase: Phase): Types.BusStatus
	if phase == "parked" then
		return "garage"
	elseif phase == "dwell" then
		return "loading"
	elseif phase == "toLine" then
		return "toLine"
	elseif phase == "returning" then
		return "returning"
	end
	return "driving"
end

local function normalize(x: number, z: number, fallbackX: number, fallbackZ: number): (number, number)
	local length = math.sqrt(x * x + z * z)
	if length < 1e-4 then
		return fallbackX, fallbackZ
	end
	return x / length, z / length
end

-- Park yerinin konumu ve burnunun yönü (XZ)
local function slotPose(bus: Bus): (number, number, number, number)
	local slots = WorldApi.parkingSlots(Garages.indexOf(bus.owner) or 1)
	local cframe = slots[(bus.slot - 1) % #slots + 1]
	local look = cframe.LookVector
	local lx, lz = normalize(look.X, look.Z, 0, -1)
	return cframe.Position.X, cframe.Position.Z, lx, lz
end

-- Park yerinin tam önündeki koridor noktası: araç park yerinden düz ileri çıkar, sonra avlu girişine döner
-- (garaja dönüşte de bu noktadan park yerine girer). Park yeri zaten koridorun önündeyse nil.
local function aislePoint(bus: Bus): Point?
	local frame = Network.yardFrame(Garages.indexOf(bus.owner) or 0)
	if not frame then
		return nil
	end
	local sx, sz = slotPose(bus)
	local rx, rz = sx - frame.x, sz - frame.z
	local u = rx * frame.outX + rz * frame.outZ -- dışarı ekseni
	local w = rx * -frame.outZ + rz * frame.outX -- yan eksen
	if u <= AISLE_U + 2 then
		return nil
	end
	return {
		x = frame.x + frame.outX * AISLE_U - frame.outZ * w,
		z = frame.z + frame.outZ * AISLE_U + frame.outX * w,
	}
end

local function send(bus: Bus, kind: "drive" | "dwell", points: { Point }, startTime: number, duration: number)
	local leg: Types.BusLeg = {
		key = bus.key,
		owner = bus.owner.UserId,
		model = bus.model,
		kind = kind,
		points = RoadGraph.flatten(points),
		startTime = startTime,
		speed = if kind == "drive" then bus.speed else 0,
		duration = duration,
		passengers = bus.passengers,
		capacity = bus.capacity,
	}
	bus.leg = leg
	legEvent:FireAllClients(leg)
end

-- Bulunduğu yerde bekle (duration nil: süresiz, istemciye 0 gider)
local function holdAt(bus: Bus, phase: Phase, start: number, duration: number?)
	bus.phase = phase
	bus.endsAt = if duration then start + duration else nil
	local points: { Point } = {
		{ x = bus.x, z = bus.z },
		{ x = bus.x + bus.dirX * FACING, z = bus.z + bus.dirZ * FACING },
	}
	send(bus, "dwell", points, start, duration or 0)
	BusSim.changed.fire(bus.owner)
end

-- Şimdiki konumdan güzergâh boyunca sür (tail: sona eklenen nokta, ör. park yeri)
local function driveAlong(bus: Bus, phase: Phase, route: { Point }, start: number, tail: Point?)
	local points: { Point } = table.create(#route + 2)
	local first = route[1]
	if not first or RoadGraph.distance({ x = bus.x, z = bus.z }, first) > 0.5 then
		table.insert(points, { x = bus.x, z = bus.z })
	end
	for _, point in route do
		table.insert(points, point)
	end
	if tail then
		table.insert(points, tail)
	end
	if #points < 2 then
		table.insert(points, { x = bus.x + bus.dirX, z = bus.z + bus.dirZ })
	end
	local path = RoadGraph.smooth(points, SMOOTH_RADIUS, SMOOTH_STEPS)
	local duration = math.max(RoadGraph.length(path) / bus.speed, MIN_LEG)

	-- ayak sonu: konum ve son anlamlı parçanın yönü
	local last = path[#path]
	local dirX, dirZ = bus.dirX, bus.dirZ
	for i = #path - 1, 1, -1 do
		local dx, dz = last.x - path[i].x, last.z - path[i].z
		if dx * dx + dz * dz > 1e-4 then
			dirX, dirZ = normalize(dx, dz, dirX, dirZ)
			break
		end
	end
	bus.x, bus.z = last.x, last.z
	bus.dirX, bus.dirZ = dirX, dirZ
	bus.phase = phase
	bus.endsAt = start + duration
	send(bus, "drive", path, start, duration)
	BusSim.changed.fire(bus.owner)
end

local function park(bus: Bus, start: number, departDelay: number?)
	local x, z, lx, lz = slotPose(bus)
	bus.x, bus.z, bus.dirX, bus.dirZ = x, z, lx, lz
	bus.atStop = nil
	bus.line = nil
	bus.stopA = nil
	bus.stopB = nil
	bus.passengers = 0
	holdAt(bus, "parked", start, nil)
	if bus.targetLine then
		bus.endsAt = start + (departDelay or DEPART_DELAY)
	end
end

local function returnHome(bus: Bus, start: number)
	bus.line = nil
	bus.stopA = nil
	bus.stopB = nil
	bus.passengers = 0
	local stop = bus.atStop
	local index = Garages.indexOf(bus.owner)
	local route: { Point }? = nil
	local home = if stop and index then Network.stopToGarage(stop, index) else nil
	if home then
		-- durak yolunun ileri ucundan çıkar, avlu girişinden koridora, oradan park yerine
		local points = table.clone(home)
		local aisle = aislePoint(bus)
		if aisle then
			table.insert(points, aisle)
		end
		route = points
	else
		local depot = Network.depotNode(index or 0)
		local from = if stop then Network.stopNode(stop) else nil
		route = if from and depot then Network.route(from, depot) else nil
	end
	bus.atStop = nil
	if not route then
		park(bus, start, nil)
		return
	end
	local sx, sz = slotPose(bus)
	driveAlong(bus, "returning", route, start, { x = sx, z = sz })
end

-- Durakta: inen yolcudan gelir, sonra (hatta kalıyorsa) biniş; ardından bekleme ayağı.
local function beginDwell(bus: Bus, start: number)
	local owner = bus.owner
	local stopA, stopB = bus.stopA, bus.stopB
	if bus.passengers > 0 and stopA and stopB then
		local multiplier = if GamePasses.has(owner, "doubleIncome") then 2 else 1
		local income = Economy.tripIncome(RULES, Network.lineLength(stopA, stopB), bus.passengers, multiplier)
		if income > 0 and PlayerData.addMoney(owner, income, true) then
			local fleet = fleets[owner]
			local lineId = bus.line
			if fleet and lineId and findLine(owner, lineId) then
				fleet.earned[lineId] = (fleet.earned[lineId] or 0) + income
			end
			local earned: Types.Earned = { key = bus.key, amount = income, x = bus.x, z = bus.z }
			earnedEvent:FireAllClients(earned)
		end
	end
	bus.passengers = 0
	local here = bus.atStop
	if here and bus.line and bus.targetLine == bus.line then
		bus.passengers = Passengers.board(here, bus.capacity)
	end
	holdAt(bus, "dwell", start, Config.DWELL_SECONDS)
end

-- Bulunduğu yerden (garaj ya da durak) istenen hattın ilk durağına
local function joinLine(bus: Bus, start: number)
	local line = findLine(bus.owner, bus.targetLine)
	if not line then
		bus.targetLine = nil
		returnHome(bus, start)
		return
	end
	local here = bus.atStop
	local from = if here then Network.stopNode(here) else Network.depotNode(Garages.indexOf(bus.owner) or 0)
	local target = Network.stopNode(line.a)
	bus.line = line.id
	bus.stopA = line.a
	bus.stopB = line.b
	bus.passengers = 0
	if from and from == target then
		bus.atStop = line.a
		beginDwell(bus, start)
		return
	end
	-- Yönlü güzergâh: duraktan ileri çıkış, hedefe sığınak şeridinden giriş; garajdan önce koridora düz çıkış
	local route: { Point }? = nil
	if here then
		route = Network.stopToStop(here, line.a)
	else
		local index = Garages.indexOf(bus.owner)
		local fromGarage = if index then Network.garageToStop(index, line.a) else nil
		if fromGarage then
			local points: { Point } = {}
			local aisle = aislePoint(bus)
			if aisle then
				table.insert(points, aisle)
			end
			for _, point in fromGarage do
				table.insert(points, point)
			end
			route = points
		end
	end
	if not route and from and target then
		route = Network.route(from, target)
	end
	if not route then
		warn(`[BusSim] {bus.key}: {line.a} durağına yol bulunamadı`)
		bus.targetLine = nil
		returnHome(bus, start)
		return
	end
	-- garajdan çıkışta driveAlong güzergâhın başına şimdiki konumu (park yerini) ekler
	bus.atStop = line.a
	driveAlong(bus, "toLine", route, start, nil)
end

-- Hattın öbür durağına
local function driveOn(bus: Bus, start: number)
	local stopA, stopB, here = bus.stopA, bus.stopB, bus.atStop
	if not stopA or not stopB or not here then
		returnHome(bus, start)
		return
	end
	local nextStop = if here == stopA then stopB else stopA
	local route = Network.stopToStop(here, nextStop)
	if not route then
		local from, to = Network.stopNode(here), Network.stopNode(nextStop)
		route = if from and to then Network.route(from, to) else nil
	end
	if not route then
		bus.targetLine = nil
		returnHome(bus, start)
		return
	end
	bus.atStop = nextStop
	driveAlong(bus, "driving", route, start, nil)
end

local function leaveLine(bus: Bus, start: number)
	bus.passengers = 0
	if bus.targetLine then
		joinLine(bus, start)
	else
		returnHome(bus, start)
	end
end

local function onLegEnd(bus: Bus, start: number)
	local phase = bus.phase
	if phase == "parked" then
		if bus.targetLine then
			joinLine(bus, start)
		else
			bus.endsAt = nil
		end
	elseif phase == "returning" then
		park(bus, start, nil)
	elseif phase == "toLine" or phase == "driving" then
		if bus.targetLine ~= bus.line and bus.passengers == 0 then
			leaveLine(bus, start)
		else
			beginDwell(bus, start)
		end
	else -- dwell
		if bus.targetLine ~= bus.line then
			leaveLine(bus, start)
		else
			driveOn(bus, start)
		end
	end
end

local function step(dt: number)
	accumulator += dt
	if accumulator < TICK then
		return
	end
	accumulator = 0
	local now = serverNow()
	for _, fleet in fleets do
		for _, bus in fleet.buses do
			local endsAt = bus.endsAt
			if endsAt and now >= endsAt then
				table.insert(due, bus)
			end
		end
	end
	for _, bus in due do
		local endsAt = bus.endsAt
		if not bus.removed and endsAt then
			local start = if now - endsAt < CATCH_UP then endsAt else now
			local ok, err = pcall(function(): boolean
				onLegEnd(bus, start)
				return true
			end)
			if not ok then
				warn(`[BusSim] {bus.key}: ayak sonu hatası: {err}`)
				bus.targetLine = nil
				bus.endsAt = nil
				pcall(function(): boolean
					park(bus, now, nil)
					return true
				end)
			end
		end
	end
	table.clear(due)
end

local function removeFromWorld(bus: Bus)
	bus.removed = true
	bus.endsAt = nil
	removedEvent:FireAllClients(bus.key)
end

-- ---------------------------------------------------------------- API

--- Kayıtlı aracı dünyaya koyar: park yerinde başlar; hattı varsa sırayla yola çıkar.
function BusSim.addBus(player: Player, saved: Types.SavedBus)
	local model = Config.busModel(saved.model)
	if not model or not Garages.indexOf(player) or player.Parent ~= Players then
		return
	end
	local fleet = fleetOf(player)
	if fleet.buses[saved.id] then
		return
	end
	local used: { [number]: boolean } = {}
	for _, other in fleet.buses do
		used[other.slot] = true
	end
	local slot = 1
	while used[slot] do
		slot += 1
	end
	local bus: Bus = {
		owner = player,
		id = saved.id,
		key = `{player.UserId}:{saved.id}`,
		model = model.id,
		capacity = model.capacity,
		speed = math.max(model.speed, 1),
		slot = slot,
		targetLine = if saved.line and findLine(player, saved.line) then saved.line else nil,
		line = nil,
		stopA = nil,
		stopB = nil,
		atStop = nil,
		phase = "parked",
		passengers = 0,
		endsAt = nil,
		leg = nil,
		x = 0,
		z = 0,
		dirX = 0,
		dirZ = -1,
		removed = false,
	}
	fleet.buses[saved.id] = bus
	local queued = 0
	for _, other in fleet.buses do
		if other ~= bus and other.phase == "parked" and other.endsAt then
			queued += 1
		end
	end
	park(bus, serverNow(), DEPART_DELAY + queued * DEPART_STAGGER)
end

--- Aracı hemen dünyadan kaldırır (satış).
function BusSim.removeBus(player: Player, busId: string)
	local fleet = fleets[player]
	local bus = fleet and fleet.buses[busId]
	if not fleet or not bus then
		return
	end
	fleet.buses[busId] = nil
	removeFromWorld(bus)
	BusSim.changed.fire(player)
end

--- Oyuncunun bütün araçlarını kaldırır (çıkış, QA sıfırlama).
function BusSim.clearPlayer(player: Player)
	local fleet = fleets[player]
	if not fleet then
		return
	end
	fleets[player] = nil
	for _, bus in fleet.buses do
		removeFromWorld(bus)
	end
	BusSim.changed.fire(player)
end

--- Aracı hatta ata (lineId nil: garaja çek). Parktaysa hemen çıkar, yoldaysa ayak bitince uygulanır.
function BusSim.setLine(player: Player, busId: string, lineId: string?)
	local fleet = fleets[player]
	local bus = fleet and fleet.buses[busId]
	if not bus then
		return
	end
	bus.targetLine = lineId
	if bus.phase == "parked" then
		bus.endsAt = nil
		if lineId then
			joinLine(bus, serverNow())
		end
	end
	BusSim.changed.fire(player)
end

--- Hat silindi ya da değişti: artık olmayan hatta atanmış araçlar garaja döner.
function BusSim.lineChanged(player: Player, lineId: string)
	local fleet = fleets[player]
	if not fleet or findLine(player, lineId) then
		return
	end
	fleet.earned[lineId] = nil
	for _, bus in fleet.buses do
		if bus.targetLine == lineId then
			bus.targetLine = nil
			if bus.phase == "parked" then
				bus.endsAt = nil
			end
		end
	end
	BusSim.changed.fire(player)
end

--- Aracın durumu ve içindeki yolcu.
function BusSim.status(player: Player, busId: string): (Types.BusStatus, number)
	local fleet = fleets[player]
	local bus = fleet and fleet.buses[busId]
	if not bus then
		return "garage", 0
	end
	return statusOf(bus.phase), bus.passengers
end

--- İki durak arası hat uzunluğu (stud, önbellekli; geçersizse 0).
function BusSim.lineLength(stopA: string, stopB: string): number
	return Network.lineLength(stopA, stopB)
end

--- Hattın bu oturumdaki kazancı.
function BusSim.lineEarned(player: Player, lineId: string): number
	local fleet = fleets[player]
	return if fleet then fleet.earned[lineId] or 0 else 0
end

--- Geç katılan: dünyadaki bütün araçların son ayakları bu oyuncuya.
function BusSim.sendAllLegsTo(player: Player)
	if player.Parent ~= Players then
		return
	end
	for _, fleet in fleets do
		for _, bus in fleet.buses do
			local leg = bus.leg
			if leg and not bus.removed then
				legEvent:FireClient(player, leg)
			end
		end
	end
end

function BusSim.init()
	legEvent = Net.event("BusLeg")
	removedEvent = Net.event("BusRemoved")
	earnedEvent = Net.event("Earned")

	Garages.assigned.connect(function(player: Player, _index: number)
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		for _, saved in profile.buses do
			BusSim.addBus(player, saved)
		end
	end)
	PlayerData.removing.connect(BusSim.clearPlayer)
	Players.PlayerRemoving:Connect(BusSim.clearPlayer)
end

function BusSim.start()
	RunService.Heartbeat:Connect(step)
end

return BusSim
