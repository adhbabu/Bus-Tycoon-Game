--!strict
-- Yaşayan şehir (yalnız bu istemcide, süs: çarpışmasız, sorgusuz, gölgesiz; düzey SoundController.effects, sayılar
-- Util/Fx). Hepsi kameranın baktığı yerin çevresinde, havuzdan gelir; görünmeyenler workspace'ten çıkarılır.
--   * Şehir: yollarda küçük renkli arabalar (gövde + neon beyaz far + neon kırmızı stop lambası). Yol ağı sunucunun
--     kurduğu yol parçalarından okunur (City/Roads/{Main,Secondary,Minor}: her "Road" parçası düz bir şerit, boyu
--     yerel Z): uçları 8 studluk ızgaraya dizilir; araba parçanın sonunda ucu yakın bir sonraki parçaya geçer
--     (düz gitmeyi yeğler), çıkmazda geri döner. Sağdan gider. Tam düzeyde yakında (≤ 700) en çok 40, uzaklaştıkça
--     azalır, 1 800'den uzakta yok (Fx.cars; az düzeyde 14).
--   * Duraklarda bekleyen minik yolcular (gövde + baş; iki parça): durağın Waiting niteliğiyle orantılı (tam: her 4
--     bekleyene bir, durak başına en çok 6; az: her 8'e bir, en çok 3), yalnız yakın görünümde (≤ 900) ve bakılan
--     yerin çevresindeki duraklarda; hafifçe kıpırdarlar. Haritadaki bekleyen noktaları (StopVisuals) yerinde kalır.
--   * Yakın görünümde gökte yanıp sönen ışıklı dronlar (tam 4, az 0) bakılan yerin üstünden geçer.
--   * Dünya haritası: büyük şehirler arasında yanıp sönen ışıklı küçük uçaklar (tam 4, az 2) ve otoyollarda kayan
--     araba ışıkları (tam 12, az 4).
-- Kare başına iş: yalnız etkin araçların ve figürlerin CFrame'i, tek workspace:BulkMoveTo çağrısıyla (Instance.new
-- yok). Doğurma/silme, bütçe ve görünürlük denetimi 0,5 sn'de bir.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Fx = require(Shared:WaitForChild("Util"):WaitForChild("Fx"))
local Style = require(Shared:WaitForChild("Style"))

local Camera = require(script.Parent.Camera)
local SoundController = require(script.Parent.SoundController)

local CityLife = {}

type Mover = {
	parts: { BasePart },
	offsets: { CFrame }, -- araç çerçevesine göre (−Z ileri)
	blink: BasePart?, -- yanıp sönen ışık (dron, uçak)
	piece: number, -- yolda: parça; gökte: 0
	dir: number, -- +1 parçanın başından sonuna, −1 tersi
	t: number, -- giriş ucundan alınan yol (stud); gökte: 0..1 arası ilerleme
	speed: number,
	lane: number, -- yol ortasından sağa kayma
	lift: number, -- araç çerçevesinin yol üstünden yüksekliği
	ax: number, -- gökte: başlangıç ve bitiş
	az: number,
	bx: number,
	bz: number,
	y: number,
	length: number, -- gökte: yolun boyu
	active: boolean,
	phase: number,
}

type Figure = {
	body: Part,
	head: Part,
	base: CFrame, -- gövdenin durgun konumu
	phase: number,
	active: boolean,
}

local FOLDER_NAME = "ClientLife"
local CHECK_INTERVAL = 0.5
local BOB_INTERVAL = 1 / 15 -- yolcuların kıpırtısı (sn)
local CELL = 8 -- uç ızgarası (stud)
local KEY_SHIFT = 100000
local SPAWN_TRIES = 8
local SPAWN_PER_CHECK = 8 -- bir denetimde en çok bu kadar yeni araç (takılma olmasın)
local DESPAWN_SLACK = 1.35 -- doğum yarıçapının bu katından uzaklaşan araç havuza döner
local INDEX_BATCH = 2000 -- yol dizini bu kadar parçada bir bekler
local CITY_WAIT = 120 -- şehir klasörü en çok bu kadar sn beklenir
-- Şehir klasörü istemciye parça parça gelebilir (sunucu kurarken katılan oyuncu): yol dizini bu anlarda (sn, ilk
-- okumadan sonra) yeniden taranır, yalnız yeni gelen yol parçaları eklenir
local INDEX_RESCANS = { 5, 20, 60 }
local WORLD = City.IS_WORLD

-- Arabalar yassı ve soluk: tepeleri (yol üstü + 0,1) kendi hatlarının kılıfının (yol + 0,124) altında kalır, yani hat
-- şeritleri arabaları örter; gövde rengi Style.mute (hat renklerine, otobüslere benzemez), farlar parlamaz (neon far
-- ve stop lambası yalnız oyuncunun kendi otobüslerinde: onları ayırt eden işaret)
local CAR_SIZE = Vector3.new(1.15, 0.1, 2.3)
local LAMP_SIZE = Vector3.new(CAR_SIZE.X * 0.8, 0.08, 0.12)
local CAR_SPEED = { 8, 13 }
local CAR_COLORS: { Color3 } = {
	Style.mute(Color3.fromHex("#D9534F")), -- mercan
	Style.mute(Color3.fromHex("#3B7DD8")), -- mavi
	Style.mute(Color3.fromHex("#E0B23C")), -- sarı
	Style.mute(Color3.fromHex("#45B07C")), -- nane
	Style.mute(Color3.fromHex("#9B6BD6")), -- lila
	Style.mute(Color3.fromHex("#E07A3A")), -- turuncu
	Style.mute(Color3.fromHex("#C9CFE6")), -- gümüş
	Style.mute(Color3.fromHex("#2FB3B8")), -- camgöbeği
}
local HEADLIGHT = Style.neon.warm
local TAILLIGHT = Style.mute(Style.neon.red)
local HIGHWAY_SIZE = Vector3.new(2.4, 0.1, 4.5) -- dünya: otoyoldaki araba ışığı (yassı: hatların altında kalır)
local HIGHWAY_SPEED = { 55, 85 }
local HIGHWAY_COLORS: { Color3 } = { Style.neon.warm, Style.neon.white, Style.neon.lamp }

local PERSON_BODY = Vector3.new(0.42, 0.62, 0.3)
local PERSON_HEAD = 0.36
local PERSON_GAP = 0.62 -- figürler arası (platform boyunca)
local PLATFORM_TOP = 0.45 -- Stops.luau: platformun üst yüzü
local SHIRTS: { Color3 } = {
	Style.neon.pink,
	Style.neon.cyan,
	Style.neon.warm,
	Style.neon.violet,
	Color3.fromHex("#FF8C2E"),
	Color3.fromHex("#2EE88A"),
	Color3.fromHex("#F4F8FF"),
}
local SKINS: { Color3 } = {
	Color3.fromHex("#F1C9A5"),
	Color3.fromHex("#D9A27A"),
	Color3.fromHex("#A8724F"),
	Color3.fromHex("#6E4A34"),
}
local BOB_HEIGHT = 0.05

local DRONE_SPEED = 16
local DRONE_HEIGHT = { 24, 36 }
local PLANE_SPEED = 170
local PLANE_HEIGHT = 140
local BLINK_PERIOD = 0.9 -- ışığın yanıp sönme dönemi (sn); ışık dönemin ilk %35'inde yanar

local folder: Folder? = nil
local connections: { RBXScriptConnection } = {}
local levelConnection: { disconnect: () -> () }? = nil
local random = Random.new()

-- yol dizini (paralel diziler) ve uç ızgarası
local pieceX: { number } = {}
local pieceZ: { number } = {}
local pieceUX: { number } = {}
local pieceUZ: { number } = {}
local pieceHalf: { number } = {}
local pieceWidth: { number } = {}
local pieceTop: { number } = {}
local grid: { [number]: { number } } = {}
local known: { [Instance]: boolean } = {} -- dizine girmiş yol parçaları (yeniden taramada atlanır)
local indexed = false
local indexRun = 0 -- destroy'da artar: eski yeniden taramalar durur

local cars: { Mover } = {} -- havuz (şehirde araba, dünyada otoyol ışığı)
local flyers: { Mover } = {} -- havuz (şehirde dron, dünyada uçak)
local figures: { Figure } = {}
local stops: { [Model]: { Figure } } = {} -- durak → üstündeki figürler
local bigStops: { { x: number, z: number } } = {} -- dünya: uçakların uğradığı büyük şehirler

local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}
local checkClock = 0
local bobClock = 0
local level: Fx.Level = "full"

-- ---------------------------------------------------------------- parçalar

local function lifePart(
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false -- harita seçimi (ışın) bunları görmez
	part.CanTouch = false
	part.CastShadow = false
	part.Locked = true
	part.Material = material
	part.Color = color
	part.Size = size
	if shape then
		part.Shape = shape
	end
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function newCar(): Mover
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	if WORLD then
		local glow = HIGHWAY_COLORS[random:NextInteger(1, #HIGHWAY_COLORS)]
		table.insert(parts, lifePart("OtoyolIsigi", HIGHWAY_SIZE, glow, Enum.Material.Neon))
		table.insert(offsets, CFrame.identity)
	else
		local paint = CAR_COLORS[random:NextInteger(1, #CAR_COLORS)]
		table.insert(parts, lifePart("Araba", CAR_SIZE, paint, Enum.Material.SmoothPlastic))
		table.insert(offsets, CFrame.identity)
		table.insert(parts, lifePart("Far", LAMP_SIZE, HEADLIGHT, Enum.Material.SmoothPlastic))
		table.insert(offsets, CFrame.new(0, 0, -CAR_SIZE.Z / 2 - 0.03))
		table.insert(parts, lifePart("StopLambasi", LAMP_SIZE, TAILLIGHT, Enum.Material.SmoothPlastic))
		table.insert(offsets, CFrame.new(0, 0, CAR_SIZE.Z / 2 + 0.03))
	end
	return {
		parts = parts,
		offsets = offsets,
		blink = nil,
		piece = 0,
		dir = 1,
		t = 0,
		speed = 10,
		lane = 0,
		lift = if WORLD then HIGHWAY_SIZE.Y / 2 else CAR_SIZE.Y / 2,
		ax = 0,
		az = 0,
		bx = 0,
		bz = 0,
		y = 0,
		length = 0,
		active = false,
		phase = 0,
	}
end

local function newFlyer(): Mover
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	local blink: BasePart
	if WORLD then
		local body = lifePart("Ucak", Vector3.new(3.2, 1.1, 12), Color3.fromHex("#C9D2F0"), Enum.Material.SmoothPlastic)
		local wing = lifePart("Kanat", Vector3.new(14, 0.4, 3), Color3.fromHex("#AEB8DC"), Enum.Material.SmoothPlastic)
		blink = lifePart("Isik", Vector3.new(1.6, 1.6, 1.6), Style.neon.red, Enum.Material.Neon, Enum.PartType.Ball)
		table.insert(parts, body)
		table.insert(offsets, CFrame.identity)
		table.insert(parts, wing)
		table.insert(offsets, CFrame.new(0, 0, 0.5))
		table.insert(parts, blink)
		table.insert(offsets, CFrame.new(0, 0.9, 5.5))
	else
		local body =
			lifePart("Dron", Vector3.new(1.3, 0.22, 1.3), Color3.fromHex("#1C2142"), Enum.Material.SmoothPlastic)
		blink = lifePart("Isik", Vector3.new(0.42, 0.42, 0.42), Style.neon.red, Enum.Material.Neon, Enum.PartType.Ball)
		table.insert(parts, body)
		table.insert(offsets, CFrame.identity)
		table.insert(parts, blink)
		table.insert(offsets, CFrame.new(0, -0.22, 0))
	end
	return {
		parts = parts,
		offsets = offsets,
		blink = blink,
		piece = 0,
		dir = 1,
		t = 0,
		speed = if WORLD then PLANE_SPEED else DRONE_SPEED,
		lane = 0,
		lift = 0,
		ax = 0,
		az = 0,
		bx = 0,
		bz = 0,
		y = 0,
		length = 1,
		active = false,
		phase = random:NextNumber(0, BLINK_PERIOD),
	}
end

local function newFigure(): Figure
	local body = lifePart("Yolcu", PERSON_BODY, SHIRTS[random:NextInteger(1, #SHIRTS)], Enum.Material.SmoothPlastic)
	local head = lifePart(
		"Bas",
		Vector3.new(PERSON_HEAD, PERSON_HEAD, PERSON_HEAD),
		SKINS[random:NextInteger(1, #SKINS)],
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball
	)
	return {
		body = body,
		head = head,
		base = CFrame.identity,
		phase = random:NextNumber(0, math.pi * 2),
		active = false,
	}
end

local function show(mover: Mover, on: boolean)
	if mover.active == on then
		return
	end
	mover.active = on
	local parent = if on then folder else nil
	for _, part in mover.parts do
		part.Parent = parent
	end
end

local function showFigure(figure: Figure, on: boolean)
	if figure.active == on then
		return
	end
	figure.active = on
	local parent = if on then folder else nil
	figure.body.Parent = parent
	figure.head.Parent = parent
end

-- ---------------------------------------------------------------- yol dizini

local function cellKey(cx: number, cz: number): number
	return (cx + KEY_SHIFT // 2) * KEY_SHIFT + (cz + KEY_SHIFT // 2)
end

local function cellOf(x: number, z: number): (number, number)
	return math.floor(x / CELL), math.floor(z / CELL)
end

local function addEnd(piece: number, side: number)
	local sign = if side == 1 then 1 else -1
	local x = pieceX[piece] + pieceUX[piece] * pieceHalf[piece] * sign
	local z = pieceZ[piece] + pieceUZ[piece] * pieceHalf[piece] * sign
	local cx, cz = cellOf(x, z)
	local key = cellKey(cx, cz)
	local list = grid[key]
	if not list then
		list = {}
		grid[key] = list
	end
	table.insert(list, piece * 2 + side)
end

local function addPiece(part: BasePart)
	if known[part] then
		return
	end
	known[part] = true
	local size = part.Size
	if size.Z < 0.5 then
		return
	end
	local frame = part.CFrame
	local look = frame.LookVector
	local flat = math.sqrt(look.X * look.X + look.Z * look.Z)
	if flat < 0.5 then
		return
	end
	table.insert(pieceX, frame.X)
	table.insert(pieceZ, frame.Z)
	table.insert(pieceUX, look.X / flat)
	table.insert(pieceUZ, look.Z / flat)
	table.insert(pieceHalf, size.Z / 2)
	table.insert(pieceWidth, size.X)
	table.insert(pieceTop, frame.Y + size.Y / 2)
	local index = #pieceX
	addEnd(index, 0)
	addEnd(index, 1)
end

-- Şehrin yol parçalarını okur (yavaş yavaş: oyun takılmasın)
local function buildIndex(city: Instance)
	local roots: { Instance } = {}
	local names: { [string]: boolean } = {}
	if WORLD then
		local map = city:FindFirstChild("WorldMap")
		local roads = map and map:FindFirstChild("Roads")
		if roads then
			table.insert(roots, roads)
		end
		names.Motorway = true
		names.Major = true
	else
		local roads = city:FindFirstChild("Roads")
		if roads then
			for _, child in roads:GetChildren() do
				if child.Name ~= "Joints" then
					table.insert(roots, child)
				end
			end
		end
		names.Road = true
	end
	local seen = 0
	for _, root in roots do
		for _, child in root:GetChildren() do
			if child:IsA("BasePart") and names[child.Name] then
				addPiece(child)
				seen += 1
				if seen % INDEX_BATCH == 0 then
					task.wait()
				end
			end
		end
	end
	indexed = #pieceX > 0
end

-- (x, z)'nin çevresindeki uçlardan rastgele bir parça
local function pieceNear(x: number, z: number, radius: number): number?
	for _ = 1, SPAWN_TRIES do
		local angle = random:NextNumber(0, math.pi * 2)
		local reach = radius * math.sqrt(random:NextNumber(0, 1))
		local cx, cz = cellOf(x + math.cos(angle) * reach, z + math.sin(angle) * reach)
		for dx = -1, 1 do
			for dz = -1, 1 do
				local list = grid[cellKey(cx + dx, cz + dz)]
				if list and #list > 0 then
					return list[random:NextInteger(1, #list)] // 2
				end
			end
		end
	end
	return nil
end

-- Parçanın sonundan geçilecek parça ve yön (yoksa nil: geri dönülür)
local function nextPiece(piece: number, dir: number): (number?, number)
	local half = pieceHalf[piece]
	local ex = pieceX[piece] + pieceUX[piece] * half * dir
	local ez = pieceZ[piece] + pieceUZ[piece] * half * dir
	local tx, tz = pieceUX[piece] * dir, pieceUZ[piece] * dir
	local cx, cz = cellOf(ex, ez)
	local best: number? = nil
	local bestDir = 1
	local total = 0
	for dx = -1, 1 do
		for dz = -1, 1 do
			local list = grid[cellKey(cx + dx, cz + dz)]
			if list then
				for _, code in list do
					local other = code // 2
					if other ~= piece then
						local side = code % 2
						local sign = if side == 1 then 1 else -1
						local ox = pieceX[other] + pieceUX[other] * pieceHalf[other] * sign
						local oz = pieceZ[other] + pieceUZ[other] * pieceHalf[other] * sign
						local tolerance = 0.35 * (pieceWidth[piece] + pieceWidth[other]) + 0.6
						local gx, gz = ox - ex, oz - ez
						if gx * gx + gz * gz <= tolerance * tolerance then
							-- o uçtan içeri girilir: başından girilirse +u, sonundan girilirse −u
							local enter = if side == 0 then 1 else -1
							local dot = tx * pieceUX[other] * enter + tz * pieceUZ[other] * enter
							if dot > -0.2 then
								local weight = 0.6 + math.max(dot, 0) * 1.5
								total += weight
								if random:NextNumber(0, total) <= weight then
									best = other
									bestDir = enter
								end
							end
						end
					end
				end
			end
		end
	end
	return best, bestDir
end

local function placeCar(car: Mover, piece: number, dir: number, t: number)
	car.piece = piece
	car.dir = dir
	car.t = t
	local width = pieceWidth[piece]
	car.lane = if WORLD then width * 0.22 else math.min(width * 0.22, 1.1)
end

-- ---------------------------------------------------------------- denetim (0,5 sn'de bir)

local function freeMover(list: { Mover }, make: () -> Mover): Mover
	for _, mover in list do
		if not mover.active then
			return mover
		end
	end
	local mover = make()
	table.insert(list, mover)
	return mover
end

local function activeCount(list: { Mover }): number
	local count = 0
	for _, mover in list do
		if mover.active then
			count += 1
		end
	end
	return count
end

local function carPosition(car: Mover): (number, number)
	local piece = car.piece
	local half = pieceHalf[piece]
	local along = car.t - half
	return pieceX[piece] + pieceUX[piece] * along * car.dir, pieceZ[piece] + pieceUZ[piece] * along * car.dir
end

local function checkCars(budget: Fx.Budget, distance: number, fx: number, fz: number)
	local wanted = if WORLD then Fx.highway(budget, distance) else Fx.cars(budget, distance)
	if not indexed then
		wanted = 0
	end
	local radius = Fx.spawnRadius(distance, WORLD)
	local limit = radius * DESPAWN_SLACK
	local alive = 0
	for _, car in cars do
		if car.active then
			local x, z = carPosition(car)
			local dx, dz = x - fx, z - fz
			if alive >= wanted or dx * dx + dz * dz > limit * limit then
				show(car, false)
			else
				alive += 1
			end
		end
	end
	local spawned = 0
	while alive < wanted and spawned < SPAWN_PER_CHECK do
		local piece = pieceNear(fx, fz, radius)
		if not piece then
			break
		end
		local car = freeMover(cars, newCar)
		local dir = if random:NextNumber(0, 1) < 0.5 then 1 else -1
		placeCar(car, piece, dir, random:NextNumber(0, pieceHalf[piece] * 2))
		local speeds = if WORLD then HIGHWAY_SPEED else CAR_SPEED
		car.speed = random:NextNumber(speeds[1], speeds[2])
		show(car, true)
		alive += 1
		spawned += 1
	end
end

local function launch(flyer: Mover, fx: number, fz: number, radius: number)
	if WORLD and #bigStops >= 2 then
		-- iki büyük şehir arası (bakılan yerin çevresinden biri)
		local from = bigStops[random:NextInteger(1, #bigStops)]
		local nearest: { x: number, z: number }? = nil
		local best = math.huge
		for _ = 1, 6 do
			local candidate = bigStops[random:NextInteger(1, #bigStops)]
			local gap = (candidate.x - fx) ^ 2 + (candidate.z - fz) ^ 2
			if candidate ~= from and gap < best then
				best = gap
				nearest = candidate
			end
		end
		local to = nearest or bigStops[1]
		flyer.ax, flyer.az, flyer.bx, flyer.bz = from.x, from.z, to.x, to.z
		flyer.y = PLANE_HEIGHT + random:NextNumber(-20, 20)
	else
		-- bakılan yerin bir yanından öbür yanına
		local angle = random:NextNumber(0, math.pi * 2)
		local side = random:NextNumber(-0.6, 0.6) * radius
		local cx, cz = math.cos(angle), math.sin(angle)
		flyer.ax = fx - cx * radius - cz * side
		flyer.az = fz - cz * radius + cx * side
		flyer.bx = fx + cx * radius - cz * side
		flyer.bz = fz + cz * radius + cx * side
		flyer.y = City.ROAD_Y + random:NextNumber(DRONE_HEIGHT[1], DRONE_HEIGHT[2])
	end
	flyer.length = math.max(math.sqrt((flyer.bx - flyer.ax) ^ 2 + (flyer.bz - flyer.az) ^ 2), 1)
	flyer.t = 0
end

local function checkFlyers(budget: Fx.Budget, distance: number, fx: number, fz: number)
	local wanted = if WORLD then Fx.planes(budget, distance) else Fx.drones(budget, distance)
	local radius = Fx.spawnRadius(distance, WORLD) * 1.1
	local alive = 0
	for _, flyer in flyers do
		if flyer.active then
			if alive >= wanted or flyer.t >= 1 then
				show(flyer, false)
			else
				alive += 1
			end
		end
	end
	while alive < wanted do
		local flyer = freeMover(flyers, newFlyer)
		launch(flyer, fx, fz, radius)
		flyer.t = random:NextNumber(0, 0.5)
		show(flyer, true)
		alive += 1
	end
end

local function platformOf(model: Model): BasePart?
	local primary = model.PrimaryPart
	if primary then
		return primary
	end
	local child = model:FindFirstChild("Platform")
	return if child and child:IsA("BasePart") then child else nil
end

local function freeFigure(): Figure
	for _, figure in figures do
		if not figure.active then
			return figure
		end
	end
	local figure = newFigure()
	table.insert(figures, figure)
	return figure
end

local function releaseStop(model: Model)
	local list = stops[model]
	if list then
		for _, figure in list do
			showFigure(figure, false)
		end
		stops[model] = nil
	end
end

local function checkPeople(budget: Fx.Budget, distance: number, fx: number, fz: number)
	local visible = not WORLD and Fx.peopleVisible(budget, distance)
	local radius = Fx.spawnRadius(distance, false) * 1.25
	local nearby: { { model: Model, gap: number, platform: BasePart } } = {}
	if visible then
		for _, instance in CollectionService:GetTagged("BusStop") do
			if instance:IsA("Model") then
				local platform = platformOf(instance)
				if platform then
					local position = platform.Position
					local gap = (position.X - fx) ^ 2 + (position.Z - fz) ^ 2
					if gap <= radius * radius then
						table.insert(nearby, { model = instance, gap = gap, platform = platform })
					end
				end
			end
		end
		table.sort(nearby, function(a, b)
			return a.gap < b.gap
		end)
	end
	local keep: { [Model]: boolean } = {}
	local used = 0
	for _, entry in nearby do
		local waiting = entry.model:GetAttribute("Waiting")
		local count =
			math.min(Fx.people(budget, if typeof(waiting) == "number" then waiting else 0), budget.people - used)
		if count <= 0 then
			continue
		end
		keep[entry.model] = true
		used += count
		local list = stops[entry.model]
		if not list then
			list = {}
			stops[entry.model] = list
		end
		local current = list :: { Figure }
		while #current > count do
			local extra = table.remove(current)
			if extra then
				showFigure(extra, false)
			end
		end
		local frame = entry.platform.CFrame
		local top = entry.platform.Position.Y + entry.platform.Size.Y / 2
		local surface = if top > 0.1 then top else PLATFORM_TOP
		while #current < count do
			local figure = freeFigure()
			local slot = #current
			local along = (slot - (count - 1) / 2) * PERSON_GAP + random:NextNumber(-0.08, 0.08)
			local back = if slot % 2 == 0 then -0.25 else 0.2
			local spot = frame * CFrame.new(along, 0, back)
			local turn = CFrame.Angles(0, random:NextNumber(-0.5, 0.5), 0)
			figure.base = CFrame.new(spot.X, surface + PERSON_BODY.Y / 2, spot.Z) * frame.Rotation * turn
			table.insert(current, figure)
			showFigure(figure, true)
		end
	end
	for model in stops do
		if not keep[model] then
			releaseStop(model)
		end
	end
end

local function check()
	local budget = Fx.budget(level)
	local distance = Camera.distance()
	local fx, fz = Camera.focus()
	checkCars(budget, distance, fx, fz)
	checkFlyers(budget, distance, fx, fz)
	checkPeople(budget, distance, fx, fz)
end

-- ---------------------------------------------------------------- kare başına

local function pushMover(mover: Mover, frame: CFrame)
	for index, part in mover.parts do
		table.insert(moveParts, part)
		table.insert(moveFrames, frame * mover.offsets[index])
	end
end

local function stepCar(car: Mover, dt: number)
	car.t += car.speed * dt
	local guard = 0
	while car.t >= pieceHalf[car.piece] * 2 and guard < 4 do
		guard += 1
		local extra = car.t - pieceHalf[car.piece] * 2
		local following, dir = nextPiece(car.piece, car.dir)
		if following then
			placeCar(car, following, dir, extra)
		else
			placeCar(car, car.piece, -car.dir, extra) -- çıkmaz: geri dön
		end
	end
	local piece = car.piece
	local half = pieceHalf[piece]
	local ux, uz = pieceUX[piece] * car.dir, pieceUZ[piece] * car.dir
	local along = car.t - half
	local x = pieceX[piece] + pieceUX[piece] * along * car.dir - uz * car.lane
	local z = pieceZ[piece] + pieceUZ[piece] * along * car.dir + ux * car.lane
	local y = pieceTop[piece] + car.lift
	local position = Vector3.new(x, y, z)
	pushMover(car, CFrame.lookAt(position, position + Vector3.new(ux, 0, uz)))
end

local function stepFlyer(flyer: Mover, dt: number, now: number)
	flyer.t += flyer.speed * dt / flyer.length
	local t = math.min(flyer.t, 1)
	local x = flyer.ax + (flyer.bx - flyer.ax) * t
	local z = flyer.az + (flyer.bz - flyer.az) * t
	local position = Vector3.new(x, flyer.y, z)
	local heading = Vector3.new(flyer.bx - flyer.ax, 0, flyer.bz - flyer.az)
	pushMover(flyer, CFrame.lookAt(position, position + heading))
	local light = flyer.blink
	if light then
		local lit = (now + flyer.phase) % BLINK_PERIOD < BLINK_PERIOD * 0.35
		local wanted = if lit then 0 else 0.85
		if light.Transparency ~= wanted then
			light.Transparency = wanted
		end
	end
end

local function onHeartbeat(dt: number)
	checkClock += dt
	if checkClock >= CHECK_INTERVAL then
		checkClock = 0
		check()
	end
	table.clear(moveParts)
	table.clear(moveFrames)
	local step = math.min(dt, 0.1)
	for _, car in cars do
		if car.active then
			stepCar(car, step)
		end
	end
	local now = os.clock()
	for _, flyer in flyers do
		if flyer.active then
			stepFlyer(flyer, step, now)
		end
	end
	bobClock += dt
	if bobClock >= BOB_INTERVAL then
		bobClock = 0
		for _, figure in figures do
			if figure.active then
				local bob = math.max(0, math.sin(now * 3 + figure.phase)) * BOB_HEIGHT
				local body = figure.base + Vector3.new(0, bob, 0)
				table.insert(moveParts, figure.body)
				table.insert(moveFrames, body)
				table.insert(moveParts, figure.head)
				table.insert(moveFrames, body * CFrame.new(0, PERSON_BODY.Y / 2 + PERSON_HEAD / 2 - 0.02, 0))
			end
		end
	end
	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- ---------------------------------------------------------------- düzey

local function hideAll()
	for _, car in cars do
		show(car, false)
	end
	for _, flyer in flyers do
		show(flyer, false)
	end
	for model in stops do
		releaseStop(model)
	end
end

local function applyLevel()
	local now: Fx.Level = SoundController.effects()
	if now == level then
		return
	end
	level = now
	hideAll()
	checkClock = CHECK_INTERVAL -- yeni bütçe bir sonraki karede
end

--- Deneme için: (etkin araba, etkin gökteki, etkin yolcu figürü, havuzdaki toplam parça, dizindeki yol parçası).
function CityLife.stats(): (number, number, number, number, number)
	local people = 0
	for _, figure in figures do
		if figure.active then
			people += 1
		end
	end
	local pooled = #figures * 2
	for _, car in cars do
		pooled += #car.parts
	end
	for _, flyer in flyers do
		pooled += #flyer.parts
	end
	return activeCount(cars), activeCount(flyers), people, pooled, #pieceX
end

function CityLife.init()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	created.Parent = workspace
	folder = created
	if WORLD then
		-- uçakların uğradığı büyük şehirler: nüfus ağırlığı en yüksek 40 şehir
		local list = table.clone(City.STOPS)
		table.sort(list, function(a, b)
			return a.weight > b.weight
		end)
		for index = 1, math.min(40, #list) do
			table.insert(bigStops, { x = list[index].x, z = list[index].z })
		end
	end
end

function CityLife.start()
	level = SoundController.effects()
	table.insert(connections, RunService.Heartbeat:Connect(onHeartbeat))
	levelConnection = SoundController.changed.connect(applyLevel)
	task.spawn(function()
		local run = indexRun
		local city = workspace:WaitForChild("City", CITY_WAIT)
		if not city then
			return
		end
		buildIndex(city)
		local waited = 0
		for _, at in INDEX_RESCANS do
			task.wait(at - waited)
			waited = at
			if run ~= indexRun or city.Parent == nil then
				return
			end
			buildIndex(city)
		end
	end)
end

function CityLife.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local subscription = levelConnection
	if subscription then
		subscription.disconnect()
	end
	levelConnection = nil
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
	table.clear(cars)
	table.clear(flyers)
	table.clear(figures)
	table.clear(stops)
	table.clear(bigStops)
	table.clear(grid)
	table.clear(known)
	indexRun += 1
	for _, list in { pieceX, pieceZ, pieceUX, pieceUZ, pieceHalf, pieceWidth, pieceTop } do
		table.clear(list)
	end
	indexed = false
end

return CityLife
