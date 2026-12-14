--!strict
-- Otobüs simülasyonu: her oyuncunun her aracı soyut bir durum makinesi (fizik yok, sunucuda parça yok).
-- Her yeni ayakta (yola çıkış, durakta bekleme, park) bütün istemcilere BusLeg yollanır; istemci aracı çizer.
--
-- Döngü: park → (hatta atanınca) garaj → A durağı ("toLine") → bekle ("loading": in, kazan, bin) → B'ye sür
-- ("driving") → bekle → A'ya sür → … Hat değişimi, garaja çekme ve hat silme, o anki ayak bitince uygulanır;
-- dönen araç garaja sürer ("returning") ve park eder. Satılan ya da sahibi çıkan araç hemen kalkar (BusRemoved).
-- Zamanlama: tek Heartbeat zamanlayıcısı (0,1 sn çözünürlük), zamanlar workspace:GetServerTimeNow() cinsinden.
--
-- Yol: gerçek yol ağı (Lib/Network). Garaj numarası = City.DEPOTS sırası. Garajdan çıkış: park yeri → kapı →
-- garajın yol düğümü → hattın ilk durağı. Duraklar arası: Network.route(durak düğümü, durak düğümü); araç durakta
-- olduğu yerden döner (sonraki ayak durduğu yerden başlar). Dönüş: garaj düğümü → kapı → park yeri.
-- Her sürüş ayağı aracın o anki konumundan başlar: ayaklar kesintisizdir.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local LineLevel = require(ReplicatedStorage.Shared.Util.LineLevel)
local RoadGraph = require(ReplicatedStorage.Shared.Util.RoadGraph)
local Network = require(script.Parent.Parent.Lib.Network)
local Signal = require(script.Parent.Parent.Lib.Signal)
local WorldApi = require(script.Parent.Parent.Lib.WorldApi)
local Garages = require(script.Parent.Garages)
local Income = require(script.Parent.Income)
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

-- Garaj avlusu: kapı (arsanın yola bakan kenarının ortası), yola doğru birim vektör ve arsa merkezi
type Yard = {
	gateX: number,
	gateZ: number,
	nodeX: number, -- garajın yoldaki düğümü
	nodeZ: number,
	ux: number,
	uz: number,
	centreX: number,
	centreZ: number,
}

local RULES: Economy.Rules = Rules
local LEVELS: LineLevel.Rules = Config :: any
local TICK = 0.1
local SMOOTH_RADIUS = 2.5 -- köşe yuvarlama yarıçapı (harita ölçeği: 1 stud = 8 m)
local SMOOTH_STEPS = 2
local GENTLE_COS = math.cos(math.rad(14)) -- bundan hafif kıvrımlar yuvarlanmaz (ayak verisi küçük kalsın)
local FACING = 2 -- bekleme ayağında yön için ikinci noktanın uzaklığı
local MIN_STEP = 0.05 -- bundan yakın ardışık noktalar tek nokta sayılır
local MIN_SEGMENT = 0.35 -- ayak çizgisinde bundan kısa parça kalmaz (yuvarlama kısa parçanın yönünü bozar)
local NEAR_STOP = 4 -- güzergâhın başı bu kadar yakınsa araç o durağın düğümünde duruyordur
local LANE = City.LANE_OFFSET
local GATE_DISTANCE = 23 -- garaj kapısı: arsa merkezinden yola doğru (arsanın yarı derinliği)
local EXIT_AHEAD = 2 -- park yerinden çıkan araç önce bu kadar düz ilerler
local BAY_SIDE = 2.15 -- park yerine dönen aracın geçtiği yan şerit (yarım bölme)
local BAY_AHEAD = 3 -- yan şeride park yerinin bu kadar önünden girer
local BAY_BEHIND = 6 -- park yerinin bu kadar arkasında döner, yerine arkadan girer (burnu yola bakar)
local U_TURN = 1.5 -- durakta geri dönerken öne doğru çizilen kavis
local MIN_LEG = 0.2
local DEPART_DELAY = 0.5 -- park eden araç yeniden hatta çıkmadan önce
local DEPART_STAGGER = 1.5 -- açılışta araçlar sırayla çıkar
local CATCH_UP = 1 -- bu kadar gecikmeli ayak kendi bitişinden başlar (kesintisiz), daha fazlası şimdiden

local BusSim = {}

--- Bir oyuncunun araç durumu değişti (State kirli işaretler).
BusSim.changed = Signal.new() :: Signal.Signal<Player>

local fleets: { [Player]: Fleet } = {}
local yards: { [number]: Yard } = {}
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

-- Garajın avlu ölçüleri (City.DEPOTS'tan; bilinmeyen garaj: nil)
local function yardOf(index: number?): Yard?
	if not index then
		return nil
	end
	local cached = yards[index]
	if cached then
		return cached
	end
	local depot = City.depot(index)
	if not depot then
		return nil
	end
	local ux, uz = normalize(depot.dirX, depot.dirZ, 0, -1)
	local yard: Yard = {
		gateX = depot.plotX + ux * GATE_DISTANCE,
		gateZ = depot.plotZ + uz * GATE_DISTANCE,
		nodeX = depot.x,
		nodeZ = depot.z,
		ux = ux,
		uz = uz,
		centreX = depot.plotX,
		centreZ = depot.plotZ,
	}
	yards[index] = yard
	return yard
end

-- Garajdan çıkış: park yerinden düz ileri, sonra kapının sağ yanından yola (sağ: gidiş yönü (ux, uz) için (-uz, ux))
local function exitYard(bus: Bus, yard: Yard, points: { Point })
	table.insert(points, { x = bus.x + bus.dirX * EXIT_AHEAD, z = bus.z + bus.dirZ * EXIT_AHEAD })
	table.insert(points, { x = yard.gateX - yard.uz * LANE, z = yard.gateZ + yard.ux * LANE })
end

-- Garaja giriş: kapının (giriş yönüne göre) sağ yanından avluya, park yerinin arsa ortasına bakan yanından geçer,
-- arkasında döner ve yerine burnu yola dönük girer (park ayağıyla aynı yön: araç yerinde dönmez)
local function enterYard(bus: Bus, yard: Yard, points: { Point })
	local sx, sz, lx, lz = slotPose(bus)
	table.insert(points, { x = yard.gateX + yard.uz * LANE, z = yard.gateZ - yard.ux * LANE })
	local rx, rz = -lz, lx -- park yönünün sağı
	local across = (sx - yard.centreX) * rx + (sz - yard.centreZ) * rz
	local side = if across >= 0 then -BAY_SIDE else BAY_SIDE
	local ax, az = sx + rx * side, sz + rz * side
	table.insert(points, { x = ax + lx * BAY_AHEAD, z = az + lz * BAY_AHEAD })
	table.insert(points, { x = ax - lx * BAY_BEHIND, z = az - lz * BAY_BEHIND })
	table.insert(points, { x = sx - lx * BAY_BEHIND, z = sz - lz * BAY_BEHIND })
	table.insert(points, { x = sx, z = sz })
end

-- Duraktan çıkış. Araç durağın düğümünde, geldiği yönün sağ şeridinde durur; güzergâhın ilk noktası aynı düğümün
-- gidiş yönüne göre sağ şerididir. Güzergâh aracın geldiği yöne geri gidiyorsa (aynı yoldan dönüş) araç karşı
-- şeride kısa bir U dönüşüyle geçer; değilse o ilk nokta atlanır (aracın yanında ya da arkasında kalır) ve araç
-- durduğu yerden doğrudan ikinci noktaya yönelir.
local function leaveStop(bus: Bus, route: { Point }): { Point }
	local points: { Point } = table.create(#route + 2)
	local first, second = route[1], route[2]
	local start = 1
	if first and second then
		local gap = RoadGraph.distance({ x = bus.x, z = bus.z }, first)
		if gap > MIN_STEP and gap < NEAR_STOP then
			local ex, ez = normalize(second.x - first.x, second.z - first.z, 0, 0)
			if ex * bus.dirX + ez * bus.dirZ < -0.3 then
				table.insert(points, { x = bus.x + bus.dirX * U_TURN, z = bus.z + bus.dirZ * U_TURN })
				table.insert(points, { x = first.x - ex * U_TURN, z = first.z - ez * U_TURN })
			else
				start = 2
			end
		end
	end
	for i = start, #route do
		table.insert(points, route[i])
	end
	return points
end

-- Köşeleri yuvarlar (RoadGraph.smooth). Gerçek yol ağında köşe çoktur: çok hafif kıvrımlar olduğu gibi kalır.
local function roundCorners(points: { Point }): { Point }
	local count = #points
	if count < 3 then
		return points
	end
	local result: { Point } = table.create(count * 2)
	table.insert(result, points[1])
	for i = 2, count - 1 do
		local before, corner, after = points[i - 1], points[i], points[i + 1]
		local inX, inZ = normalize(corner.x - before.x, corner.z - before.z, 0, 0)
		local outX, outZ = normalize(after.x - corner.x, after.z - corner.z, 0, 0)
		if inX * outX + inZ * outZ > GENTLE_COS then
			table.insert(result, corner)
		else
			local arc = RoadGraph.smooth({ before, corner, after }, SMOOTH_RADIUS, SMOOTH_STEPS)
			for k = 2, #arc - 1 do
				table.insert(result, arc[k])
			end
		end
	end
	table.insert(result, points[count])
	return result
end

-- Ayak çizgisini istemciye gidecek hâle getirir: koordinatlar 0,1 studa yuvarlanır (RoadGraph.flatten ile aynı;
-- sunucu ile istemci aynı çizgiyi ölçer) ve çok kısa parçalar atılır. Son nokta korunur.
local function tidy(path: { Point }): { Point }
	local count = #path
	local result: { Point } = table.create(count)
	for i, point in path do
		local rounded: Point = { x = math.round(point.x * 10) / 10, z = math.round(point.z * 10) / 10 }
		local last = result[#result]
		if not last or RoadGraph.distance(last, rounded) >= MIN_SEGMENT then
			table.insert(result, rounded)
		elseif i == count then
			if #result > 1 then
				result[#result] = rounded
			elseif RoadGraph.distance(last, rounded) > MIN_STEP then
				table.insert(result, rounded)
			end
		end
	end
	return result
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
		line = bus.line,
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

-- Şimdiki konumdan verilen noktalar boyunca sür (ayak her zaman aracın durduğu yerden başlar)
local function driveAlong(bus: Bus, phase: Phase, waypoints: { Point }, start: number)
	local points: { Point } = table.create(#waypoints + 1)
	table.insert(points, { x = bus.x, z = bus.z })
	for _, point in waypoints do
		if RoadGraph.distance(points[#points], point) > MIN_STEP then
			table.insert(points, point)
		end
	end
	local path = tidy(roundCorners(points))
	if #path < 2 then
		-- gidilecek yer aracın durduğu yer: kısa bir bekleme, sonra sıradaki adım
		holdAt(bus, phase, start, MIN_LEG)
		return
	end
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

-- Bulunduğu duraktan garaja: garajın yol düğümüne sürer, kapıdan girip park yerine yanaşır
local function returnHome(bus: Bus, start: number)
	bus.line = nil
	bus.stopA = nil
	bus.stopB = nil
	bus.passengers = 0
	local stop = bus.atStop
	bus.atStop = nil
	local index = Garages.indexOf(bus.owner)
	local yard = yardOf(index)
	local from = if stop then Network.stopNode(stop) else nil
	local depot = if index then Network.depotNode(index) else nil
	if not yard or not from or not depot then
		-- zaten garajda (ya da yol ağı bilinmiyor): doğrudan park
		park(bus, start, nil)
		return
	end
	local waypoints: { Point }
	if from == depot then
		waypoints = {} -- durak garajın önünde
	else
		local route = Network.route(from, depot)
		if not route then
			park(bus, start, nil)
			return
		end
		waypoints = leaveStop(bus, route)
	end
	enterYard(bus, yard, waypoints)
	driveAlong(bus, "returning", waypoints, start)
end

-- Durakta: inen yolcudan gelir (ve taşınan yolcu sayacı), sonra (hatta kalıyorsa) biniş; ardından bekleme ayağı.
local function beginDwell(bus: Bus, start: number)
	local owner = bus.owner
	local stopA, stopB = bus.stopA, bus.stopB
	if bus.passengers > 0 and stopA and stopB then
		-- Income: 2x geçişi × rebirth × grup × arkadaş × süreli 2x bileti; × hat seviyesi. Yalnız sefer gelirine
		-- (günlük ödül ve hedef ödülüne değil). Seviye, otobüsün bu ayağı taşıdığı hattınki (aynı iki durak).
		local multiplier = Income.multiplier(owner)
		local line = findLine(owner, bus.line)
		if line and ((line.a == stopA and line.b == stopB) or (line.a == stopB and line.b == stopA)) then
			multiplier *= LineLevel.factor(LEVELS, line.level or 0)
		end
		local income = Economy.tripIncome(RULES, Network.lineLength(stopA, stopB), bus.passengers, multiplier)
		if income > 0 and PlayerData.addMoney(owner, income, true) then
			PlayerData.addPassengers(owner, bus.passengers) -- ömür boyu yolcu sayacı (hedefler)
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
		bus.passengers = Passengers.board(here, bus.capacity, owner) -- yükselttiği durakta kendi havuzundan da
	end
	holdAt(bus, "dwell", start, Rules.DWELL_SECONDS)
end

-- İstenen hatta çıkılamadı (durak ya da yol yok): atama simülasyonda düşer, araç garaja döner
local function abandonLine(bus: Bus, start: number, stopId: string)
	warn(`[BusSim] {bus.key}: {stopId} durağına yol bulunamadı`)
	bus.targetLine = nil
	returnHome(bus, start)
end

-- Bulunduğu yerden (garaj ya da durak) istenen hattın ilk durağına
local function joinLine(bus: Bus, start: number)
	local line = findLine(bus.owner, bus.targetLine)
	if not line then
		bus.targetLine = nil
		returnHome(bus, start)
		return
	end
	local target = Network.stopNode(line.a)
	if not target then
		abandonLine(bus, start, line.a)
		return
	end
	local here = bus.atStop
	local waypoints: { Point }
	if here then
		-- duraktan durağa (hat değişimi)
		local from = Network.stopNode(here)
		if from == target then
			waypoints = {}
		else
			local route = if from then Network.route(from, target) else nil
			if not route then
				abandonLine(bus, start, line.a)
				return
			end
			waypoints = leaveStop(bus, route)
		end
	else
		-- garajdan: park yeri → kapı → garajın yol düğümü → durak
		local index = Garages.indexOf(bus.owner)
		local yard = yardOf(index)
		local depot = if index then Network.depotNode(index) else nil
		if not yard or not depot then
			abandonLine(bus, start, line.a)
			return
		end
		waypoints = {}
		exitYard(bus, yard, waypoints)
		if depot == target then
			table.insert(waypoints, { x = yard.nodeX, z = yard.nodeZ }) -- durak garajın önünde
		else
			local route = Network.route(depot, target)
			if not route then
				local stop = City.stopById(line.a)
				if not City.IS_WORLD or not stop then
					abandonLine(bus, start, line.a)
					return
				end
				-- dünya haritası: garajdan karayolu yok (başka kıta / ada); araç hattın ilk şehrinde başlar
				bus.x, bus.z = stop.x, stop.z
				waypoints = {}
			else
				for _, point in route do
					table.insert(waypoints, point)
				end
			end
		end
	end
	bus.line = line.id
	bus.stopA = line.a
	bus.stopB = line.b
	bus.passengers = 0
	bus.atStop = line.a
	if #waypoints == 0 then
		-- zaten o durakta
		beginDwell(bus, start)
		return
	end
	driveAlong(bus, "toLine", waypoints, start)
end

-- Hattın öbür durağına (araç durakta durduğu yerden döner)
local function driveOn(bus: Bus, start: number)
	local stopA, stopB, here = bus.stopA, bus.stopB, bus.atStop
	if not stopA or not stopB or not here then
		returnHome(bus, start)
		return
	end
	local nextStop = if here == stopA then stopB else stopA
	local from, to = Network.stopNode(here), Network.stopNode(nextStop)
	local route = if from and to then Network.route(from, to) else nil
	if not route then
		bus.targetLine = nil
		returnHome(bus, start)
		return
	end
	bus.atStop = nextStop
	driveAlong(bus, "driving", leaveStop(bus, route), start)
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

--- İki durak arası hat uzunluğu (stud, yol ortasından, önbellekli; geçersizse 0).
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

	-- yol bulucu açılışta kurulsun (ilk sefer beklemesin)
	Network.depotNode(1)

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
