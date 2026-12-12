--!strict
-- Yollarda az sayıda süs araba (yalnız bu istemcide; yalnız şehir haritasında, dünya haritasında hiç yok). Sayı ve
-- yakınlık Util/Traffic'tedir: en çok 15, yalnız yakın görünümde (kamera 600 stud'dan uzaksa hiç), hepsi kameranın
-- baktığı yerin çevresinde. Her araba tek, yassı, yumuşak renkli SmoothPlastic parçadır (neon, ışık, gölge yok; sabit,
-- çarpışmasız, sorgusuz, dokunmasız). Tepesi ana yol yüzünün 0,1 üstündedir: bütün hat şeritlerinin altında kalır,
-- hatlar ve otobüsler hep öne çıkar. Yol ağı sunucunun kurduğu yol parçalarından okunur (City/Roads/{Main,Secondary,
-- Minor} altındaki "Road" parçaları: her biri düz bir şerit, boyu yerel Z); uçları 8 stud'luk ızgaraya dizilir. Araba
-- parçanın sonunda ucu yakın bir sonraki parçaya geçer (düz gitmeyi yeğler), çıkmazda geri döner; sağdan gider.
-- Arabalar havuzdan gelir (en çok 15 örnek; görünmeyen workspace'ten çıkarılır). Kare başına iş: etkin arabaların
-- CFrame'i, tek workspace:BulkMoveTo çağrısıyla (Instance.new yok); doğurma ve silme 0,5 sn'de bir.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Rules = require(Shared:WaitForChild("Util"):WaitForChild("Traffic"))
local Style = require(Shared:WaitForChild("Style"))

local Camera = require(script.Parent.Camera)

local Traffic = {}

type Car = {
	part: Part,
	piece: number,
	dir: number, -- +1 parçanın başından sonuna, −1 tersi
	t: number, -- giriş ucundan alınan yol (stud)
	speed: number,
	lane: number, -- yol ortasından sağa kayma
	active: boolean,
}

local FOLDER_NAME = "ClientTraffic"
local CHECK_INTERVAL = 0.5
local CELL = 8 -- uç ızgarası (stud)
local KEY_SHIFT = 100000
local SPAWN_TRIES = 8
local INDEX_BATCH = 2000 -- yol dizini bu kadar parçada bir bekler
local CITY_WAIT = 120 -- şehir klasörü en çok bu kadar sn beklenir
-- Şehir klasörü istemciye parça parça gelebilir (sunucu kurarken katılan oyuncu): yol dizini bu anlarda (sn, ilk
-- okumadan sonra) yeniden taranır, yalnız yeni gelen yol parçaları eklenir
local INDEX_RESCANS = { 5, 20, 60 }
local ROAD_FOLDERS = { "Main", "Secondary", "Minor" }
local EMPTY: { number } = {} -- boş göz (okunur, yazılmaz)
local CAR_SIZE = Vector3.new(Rules.WIDTH, Rules.HEIGHT, Rules.LENGTH)
-- Bütün arabalar ana yol yüzünde (City.ROAD_Y): alt sınıf yollar birer kat alçak durduğundan kendi parçasının
-- yüzüne konan araba ana yolu keserken onun altında kalıp kaybolurdu. Tepesi yine bütün şeritlerin altında.
local CAR_Y = City.ROAD_Y + Rules.HEIGHT / 2
-- Yumuşak tonlar: rengin Style.mute'la yarı yarıya karışımı (beyaz yolda seçilir, hat renkleri kadar canlı değil)
local function soft(hex: string): Color3
	local color = Color3.fromHex(hex)
	return color:Lerp(Style.mute(color), 0.5)
end
local CAR_COLORS: { Color3 } = {
	soft("#C0504D"), -- kiremit
	soft("#4F81BD"), -- çelik mavi
	soft("#D9A93A"), -- hardal
	soft("#5E9E6E"), -- adaçayı
	soft("#8A8F99"), -- gümüş
	soft("#3B3A40"), -- füme
}

local folder: Folder? = nil
local connections: { RBXScriptConnection } = {}
local random = Random.new()

-- yol dizini (paralel diziler) ve uç ızgarası
local pieceX: { number } = {}
local pieceZ: { number } = {}
local pieceUX: { number } = {}
local pieceUZ: { number } = {}
local pieceHalf: { number } = {}
local pieceWidth: { number } = {}
local grid: { [number]: { number } } = {}
local known: { [Instance]: boolean } = {} -- dizine girmiş yol parçaları (yeniden taramada atlanır)
local indexed = false
local indexRun = 0 -- destroy'da artar: eski yeniden taramalar durur

local cars: { Car } = {} -- havuz (en çok Rules.MAX)
local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}
local checkClock = 0

local function newCar(): Car
	local part = Instance.new("Part")
	part.Name = "Araba"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false -- harita seçimi (ışın) bunları görmez
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = CAR_COLORS[random:NextInteger(1, #CAR_COLORS)]
	part.Size = CAR_SIZE
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return { part = part, piece = 0, dir = 1, t = 0, speed = Rules.SPEED_MIN, lane = 0, active = false }
end

local function show(car: Car, on: boolean)
	if car.active == on then
		return
	end
	car.active = on
	car.part.Parent = if on then folder else nil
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
	local key = cellKey(cellOf(x, z))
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
	local index = #pieceX
	addEnd(index, 0)
	addEnd(index, 1)
end

-- Şehrin yol parçalarını okur (yavaş yavaş: oyun takılmasın)
local function buildIndex(city: Instance)
	local roads = city:FindFirstChild("Roads")
	if not roads then
		return
	end
	local seen = 0
	for _, name in ROAD_FOLDERS do
		local group = roads:FindFirstChild(name)
		if not group then
			continue
		end
		for _, child in group:GetChildren() do
			if child.Name == "Road" and child:IsA("BasePart") then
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
			for _, code in grid[cellKey(cx + dx, cz + dz)] or EMPTY do
				local other = code // 2
				if other ~= piece then
					local sign = if code % 2 == 1 then 1 else -1
					local ox = pieceX[other] + pieceUX[other] * pieceHalf[other] * sign
					local oz = pieceZ[other] + pieceUZ[other] * pieceHalf[other] * sign
					local tolerance = 0.35 * (pieceWidth[piece] + pieceWidth[other]) + 0.6
					local gx, gz = ox - ex, oz - ez
					if gx * gx + gz * gz <= tolerance * tolerance then
						-- o uçtan içeri girilir: başından girilirse +u, sonundan girilirse −u
						local enter = -sign
						local dot = (tx * pieceUX[other] + tz * pieceUZ[other]) * enter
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
	return best, bestDir
end

local function place(car: Car, piece: number, dir: number, t: number)
	car.piece = piece
	car.dir = dir
	car.t = t
	car.lane = math.min(pieceWidth[piece] * 0.22, 1.1)
end

local function position(car: Car): (number, number)
	local piece = car.piece
	local along = car.t - pieceHalf[piece]
	return pieceX[piece] + pieceUX[piece] * along * car.dir, pieceZ[piece] + pieceUZ[piece] * along * car.dir
end

-- ---------------------------------------------------------------- denetim (0,5 sn'de bir)

local function freeCar(): Car?
	for _, car in cars do
		if not car.active then
			return car
		end
	end
	if #cars >= Rules.MAX then
		return nil
	end
	local car = newCar()
	table.insert(cars, car)
	return car
end

local function check()
	local distance = Camera.distance()
	local wanted = if indexed then Rules.count(distance, City.IS_WORLD) else 0
	local fx, fz = Camera.focus()
	local radius = Rules.radius(distance)
	local limit = radius * Rules.DESPAWN_SLACK
	local alive = 0
	for _, car in cars do
		if car.active then
			local x, z = position(car)
			local dx, dz = x - fx, z - fz
			if alive >= wanted or dx * dx + dz * dz > limit * limit then
				show(car, false)
			else
				alive += 1
			end
		end
	end
	while alive < wanted do
		local piece = pieceNear(fx, fz, radius)
		if not piece then
			break
		end
		local car = freeCar()
		if not car then
			break
		end
		place(car, piece, if random:NextNumber(0, 1) < 0.5 then 1 else -1, random:NextNumber(0, pieceHalf[piece] * 2))
		car.speed = random:NextNumber(Rules.SPEED_MIN, Rules.SPEED_MAX)
		show(car, true)
		alive += 1
	end
end

-- ---------------------------------------------------------------- kare başına

local function step(car: Car, dt: number): CFrame
	car.t += car.speed * dt
	local guard = 0
	while car.t >= pieceHalf[car.piece] * 2 and guard < 4 do
		guard += 1
		local extra = car.t - pieceHalf[car.piece] * 2
		local following, dir = nextPiece(car.piece, car.dir)
		if following then
			place(car, following, dir, extra)
		else
			place(car, car.piece, -car.dir, extra) -- çıkmaz: geri dön
		end
	end
	local piece = car.piece
	local ux, uz = pieceUX[piece] * car.dir, pieceUZ[piece] * car.dir
	local x, z = position(car)
	local spot = Vector3.new(x - uz * car.lane, CAR_Y, z + ux * car.lane)
	return CFrame.lookAt(spot, spot + Vector3.new(ux, 0, uz))
end

local function onHeartbeat(dt: number)
	checkClock += dt
	if checkClock >= CHECK_INTERVAL then
		checkClock = 0
		check()
	end
	table.clear(moveParts)
	table.clear(moveFrames)
	local delta = math.min(dt, 0.1)
	for _, car in cars do
		if car.active then
			table.insert(moveParts, car.part)
			table.insert(moveFrames, step(car, delta))
		end
	end
	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

--- Deneme için: (etkin araba, havuzdaki araba, dizindeki yol parçası).
function Traffic.stats(): (number, number, number)
	local active = 0
	for _, car in cars do
		if car.active then
			active += 1
		end
	end
	return active, #cars, #pieceX
end

function Traffic.init()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	if City.IS_WORLD then
		return -- dünya haritasında araba yok
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	created.Parent = workspace
	folder = created
end

function Traffic.start()
	if City.IS_WORLD then
		return
	end
	table.insert(connections, RunService.Heartbeat:Connect(onHeartbeat))
	task.spawn(function()
		local run = indexRun
		local city = workspace:WaitForChild("City", CITY_WAIT)
		if not city or run ~= indexRun then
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

function Traffic.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
	for _, car in cars do
		car.part:Destroy()
	end
	table.clear(cars)
	table.clear(grid)
	table.clear(known)
	indexRun += 1
	for _, list in { pieceX, pieceZ, pieceUX, pieceUZ, pieceHalf, pieceWidth } do
		table.clear(list)
	end
	indexed = false
end

return Traffic
