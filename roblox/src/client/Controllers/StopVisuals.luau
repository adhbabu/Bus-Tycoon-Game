--!strict
-- Durak simgeleri ve harita yazıları (yalnız bu istemcide). "BusStop" etiketli her durağın yol düğümünde
-- (StopId → City.STOPS) şeritlerin hemen üstünde yassı bir harita simgesi: koyu dairenin çevresinde parlayan neon
-- halka (iki yassı silindir, halka dairenin ~1,35 katı; hatsız durakta açık lavanta). Oyuncunun hatlarından biri
-- durağa uğruyorsa halka o hattın rengini alır;
-- iki ya da daha çok hattın uğradığı aktarma durağının simgesi biraz büyüktür. Bekleyen yolcular simgenin yanında
-- kısa bir sıra küçük sıcak sarı nokta (sayı = min(6, ⌈bekleyen / 8⌉); 0'da yok). Simge ve noktalar kamera uzaklığıyla
-- büyür (ekranda aşağı yukarı aynı boyda kalır; boy belirgin değişince kare başına birkaç durak yeniden
-- yerleşir); nokta sırası hep ekranın sağına doğru dizilir. Durak seçilirken (MapPicker açıkken) bütün simgeler,
-- imlecin altındaki durak biraz daha büyür.
-- Oyuncunun yükselttiği duraklar (PlayerState.stopLevels; yalnız kendi yükseltmeleri, yalnız bu ekranda) seviye
-- başına %12 büyür ve halkanın dışında ince altın neon bir kenar alır: ek yolcu da yalnız yükseltenin araçlarına gider.
-- Simgenin hemen üstünde ekranda hep aynı boyda duran sakin bir tabela (açık yazı, koyu kontur): adı ve bekleyen
-- sayısı (sunucunun
-- yazdığı StopName / Waiting nitelikleri). Sonradan eklenen ve kaldırılan duraklar da izlenir.
-- Kalabalık olmasın diye kamera uzaklığına göre (bant değişince, her kare değil): ~1650'den uzakta yalnız
-- kalabalık durakların (ağırlık ≥ 0,8) yazısı, ~1980'den yakında ünlü mekânların adları görünür.
-- Dünya haritasında duraklar şehirlerdir: simge kıta ölçeğinde büyür (Style.stopSize), yazılar bölgesindeki sırasına
-- göre (nüfus ağırlığı) bantlanır: ~1 700'den yakında hepsi, ~3 800'e dek her bölgenin ilk 12'si, ~7 000'e dek ilk
-- 6'sı, daha uzakta ilk 3'ü. Kilitli bölgenin şehri (rebirth ile açılır) sönük: gri halka (parlamaz), koyu daire, soluk yazı,
-- bekleyen noktası ve sayısı yok.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Camera = require(script.Parent.Camera)
local MapPicker = require(script.Parent.MapPicker)
local Store = require(script.Parent.Store)

local Ui = script.Parent.Parent.Ui
local Signal = require(Ui.Signal)
local Text = require(Ui.Text)

local StopVisuals = {}

type StopEntry = {
	model: Model,
	stopId: string,
	x: number, -- simgenin yeri (durağın yol düğümü)
	z: number,
	ring: Part?,
	disc: Part?,
	halo: Part?, -- yükseltilmiş durağın altın kenarı (yalnız seviye ≥ 1)
	level: number, -- oyuncunun bu duraktaki yükseltmesi (0..3)
	dots: { Part },
	billboard: BillboardGui?,
	nameLabel: TextLabel?,
	countLabel: TextLabel?,
	connections: { RBXScriptConnection },
	big: boolean, -- kalabalık durak: yazısı uzaktan da görünür
	color: Color3, -- halka rengi
	interchange: boolean, -- oyuncunun iki ya da daha çok hattı uğruyor
	hovered: boolean, -- seçerken imlecin altında
	region: string, -- dünya haritası: şehrin bölgesi ("" şehirde)
	rank: number, -- dünya haritası: bölgesinde ağırlık sırası (1 en kalabalık; şehirde 1)
	locked: boolean, -- dünya haritası: bölgesi oyuncuya kilitli (soluk çizilir)
	size: number, -- uygulanan simge çapı
	angle: number, -- uygulanan nokta sırası yönü
	alive: boolean,
}

type Served = { color: Color3, count: number } -- durağa uğrayan kendi hatlar: ilkinin rengi, sayısı

type LandmarkEntry = {
	landmark: City.Landmark,
	anchor: Part,
	billboard: BillboardGui,
	placed: boolean, -- sunucunun kurduğu modelin tepesine oturtuldu mu
}

local TAG = "BusStop"
local STOPS_FOLDER = "ClientStops"
local LABELS_FOLDER = "ClientLabels"
local SYMBOL_Y = City.ROAD_Y + 0.9 -- simgenin yüksekliği: hat şeritlerinin hemen üstü
local SYMBOL_THICK = 0.08 -- yassı silindirlerin kalınlığı
local DISC_LIFT = 0.05 -- koyu daire halkanın kıl payı üstünde
local RING_RATIO = 1.35 -- halka çapı / koyu daire çapı
local INTERCHANGE = 1.25 -- aktarma durağının simgesi bu kat
local PICK_GROW = 1.15 -- durak seçilirken bütün simgeler bu kat
local HOVER_GROW = 1.2 -- seçerken imlecin altındaki durak ayrıca bu kat
local LEVEL_GROW = 0.12 -- yükseltilmiş durağın simgesi seviye başına bu kadar büyür
local HALO_RATIO = 1.16 -- altın kenarın çapı / halka çapı
local HALO_DROP = 0.02 -- altın kenar halkanın kıl payı altında
local MAX_DOTS = 6
local PER_DOT = 8 -- her nokta kaç bekleyeni temsil eder
local DOT_RATIO = 0.28 -- nokta çapı / simge çapı
local DOT_SPACING = 1.5 -- noktalar arası (nokta çapının katı)
local DOT_GAP = 0.35 -- simgenin kenarından ilk noktanın ortasına (simge çapının katı)
local RESIZE_CHANGE = 0.06 -- simge çapı bu oranda değişince yeniden yerleşir
local TURN_CHANGE = math.rad(4) -- kamera bu kadar dönünce nokta sırası yeniden yönlenir
local RESIZE_BUDGET = 30 -- kare başına yeniden yerleşen durak
local PLATFORM_WAIT = 10
local BIG_WEIGHT = 0.8
local FAR_BAND = 1650 -- kamera bundan uzaksa yalnız kalabalık durakların yazısı
local LANDMARK_BAND = 1980 -- mekân adları bundan yakında
local HYSTERESIS = 0.04 -- bant sınırında titremeyi önleyen pay
local CHECK_INTERVAL = 0.2
local LABEL_DISTANCE = 20000 -- yazılar en uzak görünümde de çizilsin
local NAME_HEIGHT = 16
local COUNT_HEIGHT = 13
local LABEL_GAP = 3 -- yazının simgeden boşluğu (piksel)
local SIGN_SIZE = UDim2.fromOffset(200, NAME_HEIGHT + COUNT_HEIGHT + LABEL_GAP)
local HALO = 1.5 -- yazının koyu konturu (piksel)
local LANDMARK_HEIGHT = 8 -- model bulunamazsa mekân yazısının yüksekliği
local SETTLE_RETRY = 5
local SETTLE_TRIES = 12 -- dünya geç kurulursa (ör. Studio'da sunucuyla aynı anda açılış) bir dakika boyunca denenir
local FONT = Enum.Font.BuilderSansMedium
local FONT_BOLD = Enum.Font.BuilderSansBold
local INK = Color3.fromHex("#F2F4FF") -- harita yazısı (gece zemininde açık)
local SOFT_INK = Color3.fromHex("#B7C0E6") -- ikincil yazı
local HALO_COLOR = Color3.fromHex("#0B1022") -- yazının koyu konturu
-- Hatsız durağın halkası: sönük ve parlamaz (hatlardan, özellikle buz beyazı 9. hattan açıkça ayrı); hat geçince
-- durak o hattın renginde neon yanar
local RING_IDLE = Color3.fromHex("#5A64A8")
local DOT_COLOR = Style.neon.warm -- bekleyen yolcu noktası
local NEON = Enum.Material.Neon
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)
local WORLD = City.IS_WORLD
-- Dünya haritasında yazı bantları: kamera bu uzaklıktan yakınsa bölgesinde ilk `rank` şehrin yazısı görünür
local WORLD_BANDS = table.freeze({
	{ distance = 1700, rank = math.huge },
	{ distance = 3800, rank = 12 },
	{ distance = 7000, rank = 6 },
	{ distance = math.huge, rank = 3 },
})
local LOCKED_RING = Style.world.lockedUrban
local LOCKED_DISC = Style.world.locked
local LOCKED_INK = SOFT_INK:Lerp(Style.world.locked, 0.35)

-- Dünya haritası: her şehrin bölgesindeki ağırlık sırası (yazı bantları)
local ranks: { [string]: number } = {}
if WORLD then
	local byRegion: { [string]: { City.Stop } } = {}
	for _, stop in City.STOPS do
		local key = stop.region or ""
		local list = byRegion[key]
		if not list then
			list = {}
			byRegion[key] = list
		end
		table.insert(list, stop)
	end
	for _, list in byRegion do
		table.sort(list, function(a: City.Stop, b: City.Stop): boolean
			if a.weight ~= b.weight then
				return a.weight > b.weight
			end
			return a.id < b.id
		end)
		for index, stop in list do
			ranks[stop.id] = index
		end
	end
end

local stops: { [Instance]: StopEntry } = {}
local byId: { [string]: StopEntry } = {}
local served: { [string]: Served } = {}
local levels: { [string]: number } = {} -- kendi durak yükseltmelerin
local landmarks: { LandmarkEntry } = {}
local connections: { RBXScriptConnection } = {}
local storeConnection: Signal.Connection? = nil
local symbolFolder: Folder? = nil
local labelFolder: Folder? = nil
local elapsed = 0
local showAll = true -- bütün durak yazıları (yakın bant)
local showLandmarks = true
local symbolSize = Style.STOP_SIZE_MIN -- geçerli simge çapı (yakınlaşmaya göre)
local dotAngle = 0 -- nokta sırasının yönü: kameranın sağı (XZ düzleminde açı)
local hoveredId: string? = nil
local worldBand = 1 -- dünya haritasında geçerli yazı bandı (WORLD_BANDS sırası)
local unlocked: { [string]: boolean } = {} -- dünya haritası: oyuncunun açtığı bölgeler

local function waitingOf(model: Model): number
	local value = model:GetAttribute("Waiting")
	if typeof(value) ~= "number" or value ~= value then
		return 0
	end
	return math.max(math.floor(value), 0)
end

local function stopNameOf(model: Model): string
	-- dünya haritası: şehrin İngilizce adı ayrı nitelikte
	local english = model:GetAttribute("StopNameEn")
	if Text.lang == "en" and typeof(english) == "string" and english ~= "" then
		return english
	end
	local name = model:GetAttribute("StopName")
	if typeof(name) == "string" and name ~= "" then
		return name
	end
	local id = model:GetAttribute("StopId")
	if typeof(id) == "string" then
		local def = City.stopById(id)
		if def then
			return def.name
		end
	end
	return model.Name
end

-- Sınırda titremesin: açıkken sınırın biraz ötesinde kapanır, kapalıyken biraz berisinde açılır
local function within(distance: number, limit: number, current: boolean): boolean
	if current then
		return distance < limit * (1 + HYSTERESIS)
	end
	return distance < limit * (1 - HYSTERESIS)
end

-- radyan farkını [-π, π) aralığına çeker
local function wrapAngle(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

-- Yakınlaşmaya göre simge çapı (durak seçilirken biraz büyük)
local function wantedSize(): number
	local size = Style.stopSize(Camera.distance(), WORLD)
	return if MapPicker.isEnabled() then size * PICK_GROW else size
end

-- Kameranın sağ yönünün XZ düzlemindeki açısı
local function cameraAngle(): number
	local camera = workspace.CurrentCamera
	if not camera then
		return dotAngle
	end
	local right = camera.CFrame.RightVector
	return math.atan2(right.Z, right.X)
end

-- Harita yazısı: çerçevesiz, açık renk, ince koyu konturlu (her zeminde okunur)
local function makeLabel(name: string, font: Enum.Font, size: number, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = font
	label.TextSize = size
	label.TextColor3 = color
	label.TextStrokeTransparency = 1
	label.Text = ""
	local stroke = Instance.new("UIStroke")
	stroke.Color = HALO_COLOR
	stroke.Thickness = HALO
	stroke.Transparency = 0.1
	stroke.Parent = label
	return label
end

local function makeBillboard(name: string, adornee: BasePart, size: UDim2): BillboardGui
	local billboard = Instance.new("BillboardGui")
	billboard.Name = name
	billboard.Adornee = adornee
	billboard.Size = size -- piksel: ekranda hep aynı boy
	billboard.SizeOffset = Vector2.new(0, 0.5) -- alt kenarı tutturulduğu noktada
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.AlwaysOnTop = true -- yapılar yazıyı örtmesin
	billboard.LightInfluence = 0
	billboard.ResetOnSpawn = false
	return billboard
end

-- Yassı yuvarlak parça (dik çevrilmiş silindir): simge halkası, koyu daire, bekleyen noktası
local function flatPart(name: string, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Cylinder
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = color
	part.Size = Vector3.new(SYMBOL_THICK, 1, 1)
	return part
end

-- Simgeyi, bekleyen noktalarını ve tabelayı geçerli çapa ve kamera yönüne göre yerleştirir
local function layout(entry: StopEntry)
	local ring, disc = entry.ring, entry.disc
	if not ring or not disc then
		return
	end
	local size = symbolSize
	entry.size, entry.angle = size, dotAngle
	local outer = size
		* (if entry.interchange then INTERCHANGE else 1)
		* (if entry.hovered then HOVER_GROW else 1)
		* (1 + LEVEL_GROW * entry.level)
	local inner = outer / RING_RATIO
	ring.Size = Vector3.new(SYMBOL_THICK, outer, outer)
	ring.CFrame = CFrame.new(entry.x, SYMBOL_Y, entry.z) * UPRIGHT
	local halo = entry.halo
	if halo then
		local rim = outer * HALO_RATIO
		halo.Size = Vector3.new(SYMBOL_THICK, rim, rim)
		halo.CFrame = CFrame.new(entry.x, SYMBOL_Y - HALO_DROP, entry.z) * UPRIGHT
	end
	disc.Size = Vector3.new(SYMBOL_THICK, inner, inner)
	disc.CFrame = CFrame.new(entry.x, SYMBOL_Y + DISC_LIFT, entry.z) * UPRIGHT

	-- bekleyenler: simgenin ekrana göre sağında kısa bir sıra
	local dot = size * DOT_RATIO
	local rx, rz = math.cos(dotAngle), math.sin(dotAngle)
	for index, part in entry.dots do
		local along = outer / 2 + size * DOT_GAP + (index - 1) * dot * DOT_SPACING
		part.Size = Vector3.new(SYMBOL_THICK, dot, dot)
		part.CFrame = CFrame.new(entry.x + rx * along, SYMBOL_Y, entry.z + rz * along) * UPRIGHT
	end

	-- tabela kameraya göre yukarı kayar: yazı simgenin hemen üstünde durur
	local billboard = entry.billboard
	if billboard then
		billboard.StudsOffset = Vector3.new(0, outer / 2, 0)
	end
end

-- Bekleyen noktalarının sayısını bekleyen yolcuya göre ayarlar
local function syncDots(entry: StopEntry)
	local folder = symbolFolder
	if not folder or not entry.alive or not entry.ring then
		return
	end
	local dots = entry.dots
	-- kilitli bölgenin şehrinde bekleyen noktaları çizilmez (orada hat açılamaz)
	local wanted = if entry.locked then 0 else math.min(MAX_DOTS, math.ceil(waitingOf(entry.model) / PER_DOT))
	if #dots == wanted then
		return
	end
	while #dots > wanted do
		local extra = table.remove(dots)
		if extra then
			extra:Destroy()
		end
	end
	while #dots < wanted do
		local dot = flatPart("Bekleyen", DOT_COLOR)
		dot:SetAttribute("Durak", entry.stopId) -- denemeler okur
		table.insert(dots, dot)
	end
	layout(entry)
	for _, part in dots do
		if part.Parent ~= folder then
			part.Parent = folder
		end
	end
end

-- Yükseltilmiş durağın altın kenarı: seviye ≥ 1 ise bir yassı parça, değilse yok
local function syncHalo(entry: StopEntry)
	local folder = symbolFolder
	if not folder or not entry.alive or not entry.ring then
		return
	end
	local halo = entry.halo
	if entry.level > 0 and not halo then
		local part = flatPart("Seviye", Style.neon.gold)
		part.Material = NEON
		entry.halo = part
		layout(entry)
		part.Parent = folder
	elseif entry.level <= 0 and halo then
		halo:Destroy()
		entry.halo = nil
	end
end

local function updateSign(entry: StopEntry)
	local nameLabel, countLabel = entry.nameLabel, entry.countLabel
	if nameLabel then
		nameLabel.Text = stopNameOf(entry.model)
	end
	if countLabel then
		local waiting = waitingOf(entry.model)
		countLabel.Text = `{Text.Icons.people} {waiting}`
		countLabel.Visible = waiting > 0 and not entry.locked
	end
end

-- Tabela görünsün mü: şehirde yakın bantta hepsi, uzakta kalabalıklar; dünyada bölgesindeki sırası banda göre
local function labelShown(entry: StopEntry): boolean
	if WORLD then
		return entry.rank <= WORLD_BANDS[worldBand].rank
	end
	return showAll or entry.big
end

-- Halka yalnız hat geçen ve kilitsiz durakta parlar
local function ringMaterial(entry: StopEntry): Enum.Material
	return if entry.locked or entry.color == RING_IDLE then Enum.Material.SmoothPlastic else NEON
end

-- Kilitli bölgenin şehri soluk (dünya haritası); açılınca olağan renklerine döner
local function paintLock(entry: StopEntry)
	local ring, disc, name = entry.ring, entry.disc, entry.nameLabel
	if ring then
		ring.Color = if entry.locked then LOCKED_RING else entry.color
		ring.Material = ringMaterial(entry)
	end
	if disc then
		disc.Color = if entry.locked then LOCKED_DISC else Style.map.stopCore
	end
	if name then
		name.TextColor3 = if entry.locked then LOCKED_INK else INK
	end
	entry.model:SetAttribute("Kilitli", entry.locked) -- denemeler okur
	updateSign(entry)
	syncDots(entry)
end

-- Simgenin iki yassı parçası ve üstündeki tabela
local function buildSymbol(entry: StopEntry, folder: Folder)
	local ring = flatPart("Halka", if entry.locked then LOCKED_RING else entry.color)
	local disc = flatPart("Durak", if entry.locked then LOCKED_DISC else Style.map.stopCore)

	local billboard = makeBillboard("DurakYazisi", disc, SIGN_SIZE)
	billboard.Enabled = labelShown(entry)
	-- ad en altta (simgenin hemen üstünde); bekleyen sayısı adın üstünde, daha küçük ve soluk
	local nameColor = if entry.locked then LOCKED_INK else INK
	local name = makeLabel("Ad", if entry.big then FONT_BOLD else FONT, if entry.big then 14 else 13, nameColor)
	name.AnchorPoint = Vector2.new(0.5, 1)
	name.Position = UDim2.new(0.5, 0, 1, -LABEL_GAP)
	name.Size = UDim2.new(1, 0, 0, NAME_HEIGHT)
	name.Parent = billboard
	local count = makeLabel("Bekleyen", FONT, 11, SOFT_INK)
	count.AnchorPoint = Vector2.new(0.5, 1)
	count.Position = UDim2.new(0.5, 0, 1, -LABEL_GAP - NAME_HEIGHT)
	count.Size = UDim2.new(1, 0, 0, COUNT_HEIGHT)
	count.Visible = false
	count.Parent = billboard
	billboard.Parent = disc

	entry.ring, entry.disc = ring, disc
	entry.billboard, entry.nameLabel, entry.countLabel = billboard, name, count
	layout(entry)
	ring.Parent = folder
	disc.Parent = folder
end

local function onWaitingChanged(entry: StopEntry)
	updateSign(entry)
	syncDots(entry)
end

local function setup(entry: StopEntry, x: number, z: number)
	local folder = symbolFolder
	if not entry.alive or entry.ring or not folder then
		return
	end
	entry.x, entry.z = x, z
	local info = served[entry.stopId]
	entry.color = if info then info.color else RING_IDLE
	entry.interchange = info ~= nil and info.count >= 2
	entry.level = levels[entry.stopId] or 0
	buildSymbol(entry, folder)
	paintLock(entry)
	syncHalo(entry)
	local model = entry.model
	local waitingChanged = model:GetAttributeChangedSignal("Waiting"):Connect(function()
		onWaitingChanged(entry)
	end)
	table.insert(entry.connections, waitingChanged)
	local nameChanged = model:GetAttributeChangedSignal("StopName"):Connect(function()
		updateSign(entry)
	end)
	table.insert(entry.connections, nameChanged)
	onWaitingChanged(entry)
end

local function findPlatform(model: Model): BasePart?
	local primary = model.PrimaryPart
	if primary then
		return primary
	end
	local child = model:FindFirstChild("Platform", true)
	if child and child:IsA("BasePart") then
		return child
	end
	return nil
end

local function attach(instance: Instance)
	if not instance:IsA("Model") or stops[instance] then
		return
	end
	local model = instance :: Model
	local id = model:GetAttribute("StopId")
	local key: string = if typeof(id) == "string" then id else model.Name
	local def = City.stopById(key)
	local entry: StopEntry = {
		model = model,
		stopId = key,
		x = 0,
		z = 0,
		ring = nil,
		disc = nil,
		halo = nil,
		level = 0,
		dots = {},
		billboard = nil,
		nameLabel = nil,
		countLabel = nil,
		connections = {},
		big = if def then def.weight >= BIG_WEIGHT else false,
		color = RING_IDLE,
		interchange = false,
		hovered = false,
		region = if def and def.region then def.region else "",
		rank = ranks[key] or 1,
		locked = false,
		size = 0,
		angle = 0,
		alive = true,
	}
	entry.locked = WORLD and entry.region ~= "" and not unlocked[entry.region]
	stops[instance] = entry
	byId[key] = entry

	if def then
		setup(entry, def.x, def.z)
		return
	end
	-- veride olmayan durak: simge platformun yanında (platform henüz gelmediyse ayrı iş parçacığında beklenir)
	local platform = findPlatform(model)
	if platform then
		setup(entry, platform.Position.X, platform.Position.Z)
	else
		task.spawn(function()
			local found = model:WaitForChild("Platform", PLATFORM_WAIT)
			if found and found:IsA("BasePart") then
				setup(entry, found.Position.X, found.Position.Z)
			end
		end)
	end
end

local function detach(instance: Instance)
	local entry = stops[instance]
	if not entry then
		return
	end
	stops[instance] = nil
	if byId[entry.stopId] == entry then
		byId[entry.stopId] = nil
	end
	entry.alive = false
	for _, connection in entry.connections do
		connection:Disconnect()
	end
	table.clear(entry.connections)
	for _, part in entry.dots do
		part:Destroy()
	end
	table.clear(entry.dots)
	-- tabela koyu dairenin içinde: onunla gider
	local ring, disc = entry.ring, entry.disc
	if ring then
		ring:Destroy()
	end
	if disc then
		disc:Destroy()
	end
	local halo = entry.halo
	if halo then
		halo:Destroy()
	end
	entry.ring, entry.disc, entry.billboard, entry.halo = nil, nil, nil, nil
end

-- Oyuncunun hatları değişti: uğranan durakların halka rengi ve aktarma boyu
local function onState(state: Types.PlayerState)
	local fresh: { [string]: Served } = {}
	local function note(stopId: string, color: Color3)
		local info = fresh[stopId]
		if info then
			info.count += 1
		else
			fresh[stopId] = { color = color, count = 1 }
		end
	end
	for _, line in state.lines do
		local lineColor = Style.lineColorFor(line.id)
		note(line.a, lineColor)
		if line.b ~= line.a then
			note(line.b, lineColor)
		end
	end
	served = fresh
	levels = state.stopLevels
	local open: { [string]: boolean } = {}
	for _, id in state.rebirth.regions do
		open[id] = true
	end
	unlocked = open
	for _, entry in stops do
		local locked = WORLD and entry.region ~= "" and not open[entry.region]
		if locked ~= entry.locked then
			entry.locked = locked
			paintLock(entry)
		end
		local info = fresh[entry.stopId]
		local ringColor = if info then info.color else RING_IDLE
		local interchange = info ~= nil and info.count >= 2
		local level = levels[entry.stopId] or 0
		if ringColor ~= entry.color or interchange ~= entry.interchange or level ~= entry.level then
			entry.color, entry.interchange, entry.level = ringColor, interchange, level
			local ring = entry.ring
			if ring then
				ring.Color = if entry.locked then LOCKED_RING else ringColor
				ring.Material = ringMaterial(entry)
				syncHalo(entry)
				layout(entry)
			end
		end
	end
end

-- Ünlü mekânların adları: her biri için görünmez bir tutturma parçası ve sakin, küçük bir yazı
local function buildLandmarks(parent: Folder)
	for _, landmark in City.LANDMARKS do
		local anchor = Instance.new("Part")
		anchor.Name = landmark.name
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.CastShadow = false
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)
		anchor.CFrame = CFrame.new(landmark.x, LANDMARK_HEIGHT, landmark.z)

		local billboard = makeBillboard("MekanYazisi", anchor, UDim2.fromOffset(240, 18))
		billboard.Enabled = showLandmarks
		local label = makeLabel("Ad", FONT, 13, SOFT_INK)
		label.Size = UDim2.fromScale(1, 1)
		label.Text = landmark.name
		label.Parent = billboard
		billboard.Parent = anchor
		anchor.Parent = parent

		local entry: LandmarkEntry = { landmark = landmark, anchor = anchor, billboard = billboard, placed = false }
		table.insert(landmarks, entry)
	end
end

-- Yazıları sunucunun kurduğu modellerin tepesine oturtur (model veri noktasından kaydırılmış ya da yüksek
-- olabilir). Hepsi oturduysa true.
local function settleLandmarks(): boolean
	local city = workspace:FindFirstChild("City")
	local folder = if city then city:FindFirstChild("Landmarks") else nil
	if not folder then
		return false
	end
	local all = true
	for _, entry in landmarks do
		if not entry.placed then
			local model = folder:FindFirstChild(entry.landmark.name)
			if model and model:IsA("Model") then
				local box, size = model:GetBoundingBox()
				local centre = box.Position
				entry.anchor.CFrame = CFrame.new(centre.X, centre.Y + size.Y / 2 + 0.5, centre.Z)
				entry.placed = true
			else
				all = false
			end
		end
	end
	return all
end

-- Kamera uzaklığına göre hangi yazıların görüneceği; yalnız bant değişince iş yapar (force: ilk kurulum)
local function refreshBands(force: boolean)
	local distance = Camera.distance()
	if WORLD then
		-- yakın bantta kalırken sınırın biraz ötesine dek kalır (titremesin)
		local band = #WORLD_BANDS
		for index, entry in WORLD_BANDS do
			if within(distance, entry.distance, worldBand <= index) then
				band = index
				break
			end
		end
		if band ~= worldBand or force then
			worldBand = band
			for _, entry in stops do
				local billboard = entry.billboard
				if billboard then
					billboard.Enabled = labelShown(entry)
				end
			end
		end
	end
	local all = within(distance, FAR_BAND, showAll)
	if all ~= showAll or force then
		showAll = all
		for _, entry in stops do
			local billboard = entry.billboard
			if billboard and not WORLD then
				billboard.Enabled = all or entry.big
			end
		end
	end
	local marks = within(distance, LANDMARK_BAND, showLandmarks)
	if marks ~= showLandmarks or force then
		showLandmarks = marks
		for _, entry in landmarks do
			entry.billboard.Enabled = marks
		end
	end
end

-- Seçerken imlecin altındaki durağın simgesi biraz büyür
local function refreshHover()
	local hovered = MapPicker.hovered()
	local previous = hoveredId
	if hovered == previous then
		return
	end
	local before = if previous then byId[previous] else nil
	local after = if hovered then byId[hovered] else nil
	hoveredId = hovered
	if before then
		before.hovered = false
		layout(before)
	end
	if after then
		after.hovered = true
		layout(after)
	end
end

local function onHeartbeat(dt: number)
	elapsed += dt
	if elapsed >= CHECK_INTERVAL then
		elapsed = 0
		refreshBands(false)
	end
	refreshHover()

	-- çap ve yön belirgin değişince duraklar kare başına RESIZE_BUDGET kadar yeniden yerleşir
	local wanted = wantedSize()
	if math.abs(wanted - symbolSize) > symbolSize * RESIZE_CHANGE then
		symbolSize = wanted
	end
	local angle = cameraAngle()
	if math.abs(wrapAngle(angle - dotAngle)) > TURN_CHANGE then
		dotAngle = angle
	end
	local budget = RESIZE_BUDGET
	for _, entry in stops do
		if budget <= 0 then
			break
		end
		if entry.ring and (entry.size ~= symbolSize or entry.angle ~= dotAngle) then
			budget -= 1
			layout(entry)
		end
	end
end

function StopVisuals.init()
	for _, name in { STOPS_FOLDER, LABELS_FOLDER } do
		local existing = workspace:FindFirstChild(name)
		if existing then
			existing:Destroy()
		end
	end
	local symbols = Instance.new("Folder")
	symbols.Name = STOPS_FOLDER
	symbols.Parent = workspace
	symbolFolder = symbols
	local labels = Instance.new("Folder")
	labels.Name = LABELS_FOLDER
	labels.Parent = workspace
	labelFolder = labels
end

-- Dünya geç geldiyse yazılar aralıklarla yeniden oturtulur: hepsi oturunca, deneme bitince ya da yıkılınca durur
local function settleLater(triesLeft: number)
	task.delay(SETTLE_RETRY, function()
		if labelFolder and not settleLandmarks() and triesLeft > 1 then
			settleLater(triesLeft - 1)
		end
	end)
end

function StopVisuals.start()
	local labels = labelFolder
	if labels then
		buildLandmarks(labels)
		if not settleLandmarks() then
			settleLater(SETTLE_TRIES)
		end
	end
	symbolSize = wantedSize()
	dotAngle = cameraAngle()
	local current = Store.get()
	if current then
		onState(current)
	end
	storeConnection = Store.changed.connect(onState)
	table.insert(connections, CollectionService:GetInstanceAddedSignal(TAG):Connect(attach))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal(TAG):Connect(detach))
	for _, instance in CollectionService:GetTagged(TAG) do
		attach(instance)
	end
	refreshBands(true)
	table.insert(connections, RunService.Heartbeat:Connect(onHeartbeat))
end

function StopVisuals.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local store = storeConnection
	if store then
		store.disconnect()
	end
	storeConnection = nil
	local tracked: { Instance } = {}
	for instance in stops do
		table.insert(tracked, instance)
	end
	for _, instance in tracked do
		detach(instance)
	end
	table.clear(byId)
	table.clear(landmarks)
	served = {}
	levels = {}
	hoveredId = nil
	local symbols = symbolFolder
	if symbols then
		symbols:Destroy()
	end
	symbolFolder = nil
	local labels = labelFolder
	if labels then
		labels:Destroy()
	end
	labelFolder = nil
end

return StopVisuals
