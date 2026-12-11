--!strict
-- Kazanç efektleri: Earned gelince seferin bittiği yerde yavaşça yükselip silinen küçük, düz "+X" yazısı (1,6 sn;
-- parçacık ve parlama yok). Kendi araçların: hattın renginde (Style.lineColorFor), ince beyaz konturlu. Başkalarınınki:
-- daha küçük ve soluk, yalnız kameranın baktığı yere yakınsa ve harita çok uzaktan görülmüyorsa. Hattı bilinmeyen
-- kazanç yeşil (Style.lines[4]). Yazılar ekranda hep aynı boydadır (piksel ölçülü BillboardGui); başlangıç kayması
-- ve yükselme kameraya göre yukarı doğrudur ve kamera uzaklığıyla ölçeklenir ki her yakınlıkta ve eğimde aynı
-- görünsün. Yazılar havuzdan gelir (görünmez sabit parça + BillboardGui); aynı anda en çok 24 tane. Para kartındaki
-- "pıt"ı Hud kendi dinler.
-- Garaj binası bir üst seviyeye büyüyünce (yalnız sahibinin ekranında): garajın üstünde yükselip silinen büyük
-- "<bina> açıldı!" yazısı ve yerde yayılıp kaybolan iki altın halka (2,6 sn; fanfarı SoundController çalar).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Net = require(Shared:WaitForChild("Net"))
local Palette = require(Shared:WaitForChild("Models"):WaitForChild("Palette"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)
local Text = require(script.Parent.Parent.Ui.Text)

local Effects = {}

type Floater = {
	part: Part,
	billboard: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	busy: boolean,
	token: number,
}

local FOLDER_NAME = "ClientEffects"
local POOL_LIMIT = 24
local LIFETIME = 1.6
local FADE_TIME = 0.7 -- ömrün sonundaki silinme
local FADE_DELAY = LIFETIME - FADE_TIME
local BASE_Y = City.ROAD_Y + 1.2 -- şeritlerin ve durak simgelerinin üstü
local LIFT_RATIO = 0.009 -- başlangıç kayması (kameraya göre yukarı) = kamera uzaklığı × bu
local LIFT_MIN = 1
local RISE_RATIO = 0.022 -- yükselme = kamera uzaklığı × bu (ekranda hep aynı yol, ~%5 ekran boyu)
local RISE_MIN = 2
local LABEL_DISTANCE = 20000 -- en uzak görünümde de çizilsin
local OTHER_ZOOM = 1760 -- kamera bundan uzaksa başkalarının kazancı gösterilmez
local OTHER_RATIO = 0.4 -- başkalarının kazancı: bakılan noktaya kamera uzaklığı × bu kadar yakınsa (≈ ekran)
local OTHER_MIN = 330
local OWN_SIZE = UDim2.fromOffset(120, 26)
local OTHER_SIZE = UDim2.fromOffset(84, 18)
local OTHER_FADE = 0.25 -- başkalarının yazısı bu kadar saydam başlar
local UNKNOWN_COLOR = Style.map.ink

local RISE_INFO = TweenInfo.new(LIFETIME, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
local FADE_INFO = TweenInfo.new(FADE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, FADE_DELAY)

-- Garaj kutlaması
type Celebration = {
	part: Part,
	billboard: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	rings: { Part },
	token: number,
}

local PARTY_TIME = 2.6
local PARTY_FADE = 0.9
local PARTY_SIZE = UDim2.fromOffset(300, 46)
local PARTY_HEIGHT = 14 -- yazının garajın üstündeki yüksekliği (en büyük binanın üstü)
local RING_TIME = 1.3
local RING_SIZES = { 14, 6 } -- halkaların başlangıç çapı (stud); ikisi de RING_END'e yayılır
local RING_END = 78 -- arsadan biraz geniş
local RING_GAP = 0.3 -- ikinci halkanın gecikmesi (sn)
local RING_Y = City.ROAD_Y + 0.6
local RING_UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindirin ekseni dik: yere yatık disk
local PARTY_RISE_INFO = TweenInfo.new(PARTY_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
local PARTY_FADE_INFO =
	TweenInfo.new(PARTY_FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, PARTY_TIME - PARTY_FADE)

local pool: { Floater } = {}
local connections: { RBXScriptConnection } = {}
local folder: Folder? = nil
local counter = 0
local celebration: Celebration? = nil
local storeConnection: { disconnect: () -> () }? = nil
local lastLevel: number? = nil
local lastGarage = 0

local function create(parent: Folder): Floater
	local part = Instance.new("Part")
	part.Name = "KazancYazisi"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Yazi"
	billboard.Adornee = part
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.Size = OWN_SIZE -- piksel: ekranda hep aynı boy
	billboard.Enabled = false

	local label = Instance.new("TextLabel")
	label.Name = "Tutar"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.BuilderSansBold
	label.TextScaled = true
	label.TextColor3 = UNKNOWN_COLOR
	label.TextStrokeTransparency = 1
	local stroke = Instance.new("UIStroke")
	stroke.Color = Style.map.stop
	stroke.Thickness = 2
	stroke.Parent = label
	label.Parent = billboard
	billboard.Parent = part

	part.Parent = parent
	return { part = part, billboard = billboard, label = label, stroke = stroke, busy = false, token = 0 }
end

local function acquire(): Floater?
	for _, floater in pool do
		if not floater.busy then
			return floater
		end
	end
	local parent = folder
	if not parent or #pool >= POOL_LIMIT then
		return nil -- çok kalabalık: bu yazıyı atla
	end
	local floater = create(parent)
	table.insert(pool, floater)
	return floater
end

-- Kendi aracının hattının rengi (araç anahtarı "<UserId>:<busId>"); bilinmiyorsa yeşil
local function colorOf(key: string): Color3
	local state = Store.get()
	local busId = string.match(key, ":(.+)$")
	if not state or not busId then
		return UNKNOWN_COLOR
	end
	for _, bus in state.buses do
		if bus.id == busId then
			local line = bus.line
			if line and line ~= "" then
				return Style.lineColorFor(line)
			end
			break
		end
	end
	return UNKNOWN_COLOR
end

local function show(amount: number, x: number, z: number, own: boolean, color: Color3)
	local floater = acquire()
	if not floater then
		return
	end
	counter += 1
	local token = counter
	floater.busy = true
	floater.token = token
	local distance = Camera.distance()
	local lift = math.max(distance * LIFT_RATIO, LIFT_MIN)
	local rise = math.max(distance * RISE_RATIO, RISE_MIN)
	floater.part.CFrame = CFrame.new(x, BASE_Y, z)

	local billboard, label, stroke = floater.billboard, floater.label, floater.stroke
	local start = if own then 0 else OTHER_FADE
	billboard.Size = if own then OWN_SIZE else OTHER_SIZE
	billboard.StudsOffset = Vector3.new(0, lift, 0)
	label.Text = `+{Format.compact(amount)}`
	label.TextColor3 = color
	label.TextTransparency = start
	stroke.Transparency = start
	billboard.Enabled = true

	-- yükselme kameraya göre yukarı (StudsOffset): dik bakışta da ekranda yükselir
	TweenService:Create(billboard, RISE_INFO, { StudsOffset = Vector3.new(0, lift + rise, 0) }):Play()
	TweenService:Create(label, FADE_INFO, { TextTransparency = 1 }):Play()
	TweenService:Create(stroke, FADE_INFO, { Transparency = 1 }):Play()
	task.delay(LIFETIME, function()
		if floater.token == token then
			floater.billboard.Enabled = false
			floater.busy = false
		end
	end)
end

local function createCelebration(parent: Folder): Celebration
	local part = Instance.new("Part")
	part.Name = "GarajKutlama"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Yazi"
	billboard.Adornee = part
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.Size = PARTY_SIZE
	billboard.Enabled = false

	local label = Instance.new("TextLabel")
	label.Name = "Bina"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.TextScaled = true
	label.TextColor3 = Palette.gold
	label.TextStrokeTransparency = 1
	local stroke = Instance.new("UIStroke")
	stroke.Color = Style.map.ink
	stroke.Thickness = 2.5
	stroke.Parent = label
	label.Parent = billboard
	billboard.Parent = part
	part.Parent = parent

	local rings: { Part } = {}
	for index in RING_SIZES do
		local ring = Instance.new("Part")
		ring.Name = `KutlamaHalkasi{index}`
		ring.Shape = Enum.PartType.Cylinder
		ring.Material = Enum.Material.SmoothPlastic
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CanTouch = false
		ring.CastShadow = false
		ring.Color = Palette.gold
		ring.Transparency = 1
		ring.Size = Vector3.new(0.2, RING_END, RING_END)
		ring.Parent = parent
		table.insert(rings, ring)
	end
	return { part = part, billboard = billboard, label = label, stroke = stroke, rings = rings, token = 0 }
end

-- Garajın (index) üstünde "<bina> açıldı!" yazısı ve yayılan halkalar
local function celebrate(index: number, level: number)
	local depot = City.depot(index)
	local parent = folder
	if not depot or not parent then
		return
	end
	local party = celebration or createCelebration(parent)
	celebration = party
	party.token += 1
	local token = party.token
	local x, z = depot.plotX, depot.plotZ
	local distance = Camera.distance()
	local lift = math.max(distance * LIFT_RATIO, LIFT_MIN)
	local rise = math.max(distance * RISE_RATIO, RISE_MIN)
	party.part.CFrame = CFrame.new(x, BASE_Y + PARTY_HEIGHT, z)
	party.billboard.StudsOffset = Vector3.new(0, lift, 0)
	party.label.Text = Text.fill(Text.Garage.grew, { name = Config.garageLevelName(level, Text.lang) })
	party.label.TextTransparency = 0
	party.stroke.Transparency = 0
	party.billboard.Enabled = true
	TweenService:Create(party.billboard, PARTY_RISE_INFO, { StudsOffset = Vector3.new(0, lift + rise, 0) }):Play()
	TweenService:Create(party.label, PARTY_FADE_INFO, { TextTransparency = 1 }):Play()
	TweenService:Create(party.stroke, PARTY_FADE_INFO, { Transparency = 1 }):Play()
	for k, ring in party.rings do
		local start = RING_SIZES[k]
		ring.CFrame = CFrame.new(x, RING_Y + k * 0.05, z) * RING_UPRIGHT
		ring.Size = Vector3.new(0.2, start, start)
		ring.Transparency = 0.3
		local info =
			TweenInfo.new(RING_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, (k - 1) * RING_GAP)
		TweenService:Create(ring, info, { Size = Vector3.new(0.2, RING_END, RING_END), Transparency = 1 }):Play()
	end
	task.delay(PARTY_TIME, function()
		if party.token == token then
			party.billboard.Enabled = false
			for _, ring in party.rings do
				ring.Transparency = 1
			end
		end
	end)
end

-- Kendi garajı bir üst seviyeye çıktı mı (ilk durumda ve garaj değişince kutlama yok)
local function onState(state: Types.PlayerState)
	local previous = lastLevel
	local garage = state.garageIndex
	if previous and garage > 0 and garage == lastGarage and state.garageLevel > previous then
		celebrate(garage, state.garageLevel)
	end
	lastLevel = state.garageLevel
	lastGarage = garage
end

local function finite(value: any): boolean
	return typeof(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function onEarned(raw: any)
	if typeof(raw) ~= "table" then
		return
	end
	local key, amount, x, z = raw.key, raw.amount, raw.x, raw.z
	if typeof(key) ~= "string" or not finite(amount) or not finite(x) or not finite(z) or amount <= 0 then
		return
	end
	if Store.isOwnKey(key) then
		show(amount, x, z, true, colorOf(key))
		return
	end
	local distance = Camera.distance()
	if distance > OTHER_ZOOM then
		return
	end
	local fx, fz = Camera.focus()
	local dx, dz = fx - x, fz - z
	local reach = math.max(distance * OTHER_RATIO, OTHER_MIN)
	if dx * dx + dz * dz <= reach * reach then
		show(amount, x, z, false, UNKNOWN_COLOR)
	end
end

function Effects.init()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	created.Parent = workspace
	folder = created
end

function Effects.start()
	table.insert(connections, Net.event("Earned").OnClientEvent:Connect(onEarned))
	storeConnection = Store.changed.connect(onState)
end

function Effects.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local connection = storeConnection
	if connection then
		connection.disconnect()
	end
	storeConnection = nil
	celebration = nil
	lastLevel = nil
	table.clear(pool)
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
end

return Effects
