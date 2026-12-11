--!strict
-- Araç çizici: sunucunun BusLeg ayaklarından her aracı istemcide çizer (workspace.ClientBuses, yalnız bu
-- istemcide). Yolda: konum = çizgi üzerinde (sunucuSaati - startTime) × speed, sona kırpılır; yön yumuşak döner.
-- Durakta/parkta: points[1]'de, points[2]'ye bakar. Tek RenderStepped bağlantısı; araç başına iş parçacığı yok.
-- Görünüm: neon gecede tıknaz harita jetonu. Gövde hattın renginde (Style.lineColorFor; kendi araçlarının hattı
-- durumdan okunur, hatsız ya da hattı bilinmeyen araç açık arduvaz gri), çatı aynı rengin açık tonu (parlayan şeridin
-- üstünde açık bir çip gibi okunur), camlar koyu, tekerlekler görünür. Kendi araçlarının farları beyaz, arka
-- lambaları kırmızı, tabelası kehribar neon yanar; başka oyuncuların araçları soluk renkte (Style.mute), lambaları
-- sönük (gizli). Gövde düz malzeme, gölgesiz. Hat değişince araç yeniden boyanır.
-- Hattının şeridi çiziliyse araç şeridin üstünden gider (LineRenderer.snap; demette kendi bandında). Başka
-- oyuncunun aracı da sahibinin soluk şeridine oturur (şerit anahtarı "<UserId>:<hat>"; LineMap / OtherLines).
-- Harita ölçeği: model City.BUS_SCALE × yakınlık çarpanı kadar küçültülür; çarpan kamera uzaklığıyla büyür
-- (uzaklık / Style.CAMERA_DISTANCE_DEFAULT, 0,75–4 arası, 0,25'lik basamaklarla): araçlar uzaktan da seçilir
-- ama en uzakta da durak simgesinden küçük kalır. Yeniden ölçekleme yalnız basamak değişince ve kare başına
-- birkaç araçla yapılır.
-- Kameranın baktığı noktaya ~900 stud'dan uzak araçlar seyrek (0,25 sn'de bir) güncellenir.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Net = require(Shared:WaitForChild("Net"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Camera = require(script.Parent.Camera)
local LineRenderer = require(script.Parent.LineRenderer)
local Store = require(script.Parent.Store)

local Ui = script.Parent.Parent.Ui
local ModelKit = require(Ui.ModelKit)
local Signal = require(Ui.Signal)
local Text = require(Ui.Text)

local BusRenderer = {}

type Entry = {
	key: string,
	busId: string, -- anahtarın oyuncu içindeki kısmı ("b12")
	modelId: string,
	model: Model,
	own: boolean,
	owner: number, -- sahibin UserId'si
	body: { BasePart }, -- hat rengine boyanan gövde parçaları
	shaded: { BasePart }, -- gövdenin koyu tonu (körük)
	roof: { BasePart }, -- tavan: hat renginin açık tonu (yukarıdan bakınca jeton hat renginde okunsun)
	lineId: string?, -- boyandığı hat (nil: hatsız)
	ribbonKey: string?, -- oturduğu şeridin anahtarı: kendi hattı için hat kimliği, başkasınınki için "<UserId>:<hat>"
	legLine: string?, -- ayakta gelen hat kimliği (sunucu yollarsa; başkalarının araçları için)
	billboard: BillboardGui?,
	label: TextLabel?,
	height: number, -- modelin ölçeksiz yüksekliği (etiket tepeye otursun)
	step: number, -- uygulanmış ölçek basamağı
	-- ayak verisi
	drive: boolean,
	xs: { number },
	zs: { number },
	cum: { number }, -- baştan her noktaya kümülatif uzunluk
	total: number,
	seg: number, -- son bulunan parça (ileri doğru aranır)
	startTime: number,
	speed: number,
	-- çizim durumu
	rawX: number, -- sunucu ayağından hesaplanan konum (yol ortasının sağı)
	rawZ: number,
	dirX: number, -- gidiş yönü (birim; bilinmiyorsa 0, 0)
	dirZ: number,
	snapSeg: number, -- son bulunan şerit parçası (LineRenderer.snap ipucu; 0: yok)
	geometry: number, -- oturtulduğu şerit geometrisi sürümü (-1: yeniden oturt)
	x: number, -- çizilen konum (kendi hattının şeridi varsa onun üstünde)
	z: number,
	yaw: number,
	targetYaw: number,
	placed: boolean,
	stale: boolean, -- yeni ayak geldi, konum henüz uygulanmadı (duran araç da bir kez taşınsın)
	nextFar: number, -- uzak araçta bir sonraki güncelleme zamanı
}

local FOLDER_NAME = "ClientBuses"
local NEAR_DISTANCE = 900 -- kameranın baktığı noktadan (stud)
local FAR_INTERVAL = 0.25
local TURN_RATE = 9 -- yön yumuşatma (büyük: daha hızlı döner)
local ZOOM_BASE = Style.CAMERA_DISTANCE_DEFAULT -- bu uzaklıkta çarpan 1
local STEP_SIZE = 0.25 -- çarpan basamağı
local MIN_STEP = 3 -- çarpan 0,75: yakın çekimde araçlar küçük kalır
local MAX_STEP = 16 -- çarpan 4: en uzakta da seçilir, durak simgesinden küçük kalır
local STEP_HYSTERESIS = 0.6 -- basamak sınırında gidip gelmeyi önler
local RESCALE_BUDGET = 8 -- kare başına yeniden ölçeklenen araç
local LABEL_DISTANCE = 1500 -- yolcu etiketi kamera bundan yakınken görünür
local LABEL_GAP = 0.6 -- etiketin aracın tepesinden boşluğu (stud)
local GLASS_COLOR = Style.map.ink
local ROOF_LIFT = 0.45 -- tavan: gövde rengi beyaza doğru bu kadar
local UNASSIGNED = Color3.fromHex("#9AA3C7") -- hatsız araç: açık arduvaz gri (gece zemininde görünür)
local SHADE = 0.3 -- körük: gövde rengi koyuya doğru bu kadar
local ALIGN_MIN = 0.5 -- şeride oturtma: gidiş yönü ile şerit arasındaki kosinüs bundan küçükse çekme yok
local ALIGN_FULL = 0.8 -- bundan büyükse tam çekme (arada yumuşak geçiş)

-- Model parçalarının jeton görünümündeki rolü (BusModels parça adları; geri kalan her şey gövde rengi)
local GLASS: { [string]: boolean } = {
	Window = true,
	UpperWindow = true,
	Windshield = true,
	UpperWindshield = true,
	RearWindow = true,
	UpperRearWindow = true,
}
local ROOF: { [string]: boolean } = {
	Roof = true,
	RoofUnit = true,
	RoofSign = true,
	Battery = true,
	BatteryNose = true,
	BatteryTail = true,
}
local HIDDEN: { [string]: boolean } = {
	Root = true,
	Hub = true,
	Mirror = true,
	Marker = true,
	Grille = true,
}
-- Işıklar: kendi araçlarında neon yanar (far beyaz, arka lamba kırmızı, tabela ve ışık çubuğu modelin renginde),
-- başka oyuncularınkinde gizli
local LIGHTS: { [string]: Color3? } = {
	Headlight = Style.neon.white,
	Taillight = Style.neon.red,
}
local LIT: { [string]: boolean } = { Headlight = true, Taillight = true, Display = true, LightBar = true }
local KEEP: { [string]: boolean } = { Wheel = true } -- modelin kendi rengi (koyu lastik)
local SHADED: { [string]: boolean } = { Bellow = true }

local LocalPlayer = Players.LocalPlayer
local ROAD_Y = City.ROAD_Y

local entries: { [string]: Entry } = {}
local connections: { RBXScriptConnection } = {}
local storeConnection: Signal.Connection? = nil
local folder: Folder? = nil
local zoomStep = MIN_STEP

-- radyan farkını [-π, π] aralığına çeker
local function wrapAngle(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

-- (dx, dz) yönüne bakan dönüş açısı: CFrame.Angles(0, yaw, 0) ön yüzü -Z → (-sin yaw, -cos yaw)
local function yawOf(dx: number, dz: number): number
	return math.atan2(-dx, -dz)
end

-- Kamera uzaklığından ölçek basamağı (sınırda titremesin diye paylı)
local function refreshZoomStep()
	local raw = Camera.distance() / ZOOM_BASE / STEP_SIZE
	if math.abs(raw - zoomStep) > STEP_HYSTERESIS then
		zoomStep = math.clamp(math.round(raw), MIN_STEP, MAX_STEP)
	end
end

-- Kendi araçların üstündeki küçük yolcu etiketi (ekranda sabit boy)
local function makeLabel(entry: Entry)
	local root = entry.model.PrimaryPart
	if not root then
		return
	end
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Yolcular"
	billboard.Adornee = root
	billboard.Size = UDim2.fromOffset(56, 18)
	billboard.SizeOffset = Vector2.new(0, 0.5) -- alt kenarı aracın tepesinde
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.AlwaysOnTop = true -- yapılar etiketi örtmesin
	billboard.LightInfluence = 0
	billboard.ResetOnSpawn = false

	-- sade beyaz hap, koyu yazı
	local label = Instance.new("TextLabel")
	label.Name = "Sayi"
	label.BackgroundColor3 = Style.map.stop
	label.BackgroundTransparency = 0.05
	label.BorderSizePixel = 0
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.BuilderSansBold
	label.TextSize = 12
	label.TextColor3 = Style.map.ink
	label.Text = ""
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = label
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = 1
	stroke.Color = Style.map.ink
	stroke.Transparency = 0.6
	stroke.Parent = label
	label.Parent = billboard
	billboard.Parent = root
	entry.billboard = billboard
	entry.label = label
end

-- Modeli harita jetonuna çevirir: düz malzeme, gölgesiz; camlar koyu, tekerlekler kendi renginde, ayna ve ızgara
-- gizli; lambalar kendi aracında neon, başkasınınkinde gizli. Dönüş: hat rengine boyanacak gövde, koyu ton ve çatı
-- parçaları.
local function restyle(model: Model, own: boolean): ({ BasePart }, { BasePart }, { BasePart })
	local body: { BasePart } = {}
	local shaded: { BasePart } = {}
	local roof: { BasePart } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			local part = descendant :: BasePart
			local name = part.Name
			part.Reflectance = 0
			part.CastShadow = false
			if LIT[name] then
				if own then
					part.Material = Enum.Material.Neon
					part.Color = LIGHTS[name] or part.Color
				else
					part.Transparency = 1
				end
				continue
			end
			part.Material = Enum.Material.SmoothPlastic
			if HIDDEN[name] then
				part.Transparency = 1
			elseif KEEP[name] then
				continue
			elseif GLASS[name] then
				part.Color = GLASS_COLOR
			elseif ROOF[name] then
				table.insert(roof, part)
			elseif SHADED[name] then
				table.insert(shaded, part)
			else
				table.insert(body, part)
			end
		end
	end
	return body, shaded, roof
end

-- Gövdeyi hattın rengine boyar (nil: hatsız, arduvaz gri)
local function applyColor(entry: Entry, lineId: string?)
	entry.lineId = lineId
	if lineId == nil then
		entry.ribbonKey = nil
	elseif entry.own then
		entry.ribbonKey = lineId
	else
		entry.ribbonKey = `{entry.owner}:{lineId}`
	end
	entry.geometry = -1 -- hat değişti: başka şeride oturur
	local color = if lineId then Style.lineColorFor(lineId) else UNASSIGNED
	if not entry.own then
		color = Style.mute(color) -- başka oyuncunun aracı da şeridi gibi soluk: kendi araçların en okunur kalır
	end
	local dark = color:Lerp(Style.map.ink, SHADE)
	for _, part in entry.body do
		part.Color = color
	end
	for _, part in entry.shaded do
		part.Color = dark
	end
	local light = color:Lerp(Style.map.stop, ROOF_LIFT)
	for _, part in entry.roof do
		part.Color = light
	end
end

-- Aracın hattı: kendi aracınsa son durumdan, değilse ayakta geldiyse oradan; bilinmiyorsa nil
local function lineOf(entry: Entry): string?
	if not entry.own then
		return entry.legLine
	end
	local state = Store.get()
	if not state then
		return nil
	end
	for _, bus in state.buses do
		if bus.id == entry.busId then
			local line = bus.line
			return if line and line ~= "" then line else nil
		end
	end
	return nil
end

local function refreshColor(entry: Entry)
	local lineId = lineOf(entry)
	if lineId ~= entry.lineId then
		applyColor(entry, lineId)
	end
end

-- Modeli basamağa göre ölçekler (pivot alt-ortada: tekerlekler yolda kalır) ve etiketi tepeye taşır
local function applyScale(entry: Entry, step: number)
	entry.step = step
	local scale = City.BUS_SCALE * step * STEP_SIZE
	entry.model:ScaleTo(scale)
	local billboard = entry.billboard
	if billboard then
		billboard.StudsOffsetWorldSpace = Vector3.new(0, entry.height * scale + LABEL_GAP, 0)
	end
end

local function destroyEntry(entry: Entry)
	entry.model:Destroy()
	entries[entry.key] = nil
end

-- Ayak verisini girdiye yükler (çizgi uzunlukları bir kez hesaplanır)
local function applyLeg(entry: Entry, leg: Types.BusLeg)
	local flat = leg.points
	local count = math.floor(#flat / 2)
	local xs: { number } = table.create(count)
	local zs: { number } = table.create(count)
	local cum: { number } = table.create(count)
	local total = 0
	for i = 1, count do
		local x, z = flat[i * 2 - 1], flat[i * 2]
		if i > 1 then
			local dx, dz = x - xs[i - 1], z - zs[i - 1]
			total += math.sqrt(dx * dx + dz * dz)
		end
		xs[i], zs[i], cum[i] = x, z, total
	end
	entry.xs, entry.zs, entry.cum, entry.total = xs, zs, cum, total
	entry.drive = leg.kind == "drive" and count >= 2 and (leg.speed or 0) > 0
	entry.seg = 1
	entry.startTime = leg.startTime or 0
	entry.speed = leg.speed or 0
	entry.nextFar = 0
	entry.stale = true

	-- durakta/parkta: ilk noktada, ikinciye bakarak
	if not entry.drive and count >= 1 then
		entry.rawX, entry.rawZ = xs[1], zs[1]
		entry.dirX, entry.dirZ = 0, 0
		if count >= 2 then
			local dx, dz = xs[2] - xs[1], zs[2] - zs[1]
			local length = math.sqrt(dx * dx + dz * dz)
			if length > 1e-3 then
				entry.dirX, entry.dirZ = dx / length, dz / length
				entry.targetYaw = yawOf(dx, dz)
			end
		end
	end

	local label = entry.label
	if label then
		label.Text = `{Text.Icons.people} {leg.passengers or 0}/{leg.capacity or 0}`
	end
end

-- Yoldaki aracın konumu ve yönü (parça önbellekli arama: kare başına ayırma yok)
local function sampleDrive(entry: Entry, now: number)
	local xs, zs, cum = entry.xs, entry.zs, entry.cum
	local count = #xs
	local distance = math.clamp((now - entry.startTime) * entry.speed, 0, entry.total)
	local seg = entry.seg
	if seg >= count or distance < cum[seg] then
		seg = 1 -- saat geriye kaydıysa baştan ara
	end
	while seg < count - 1 and distance > cum[seg + 1] do
		seg += 1
	end
	entry.seg = seg
	local length = cum[seg + 1] - cum[seg]
	local t = if length > 1e-6 then (distance - cum[seg]) / length else 1
	local x0, z0 = xs[seg], zs[seg]
	local dx, dz = xs[seg + 1] - x0, zs[seg + 1] - z0
	entry.rawX = x0 + dx * t
	entry.rawZ = z0 + dz * t
	if length > 1e-6 then
		entry.dirX, entry.dirZ = dx / length, dz / length
		entry.targetYaw = yawOf(dx, dz)
	end
end

-- Aracı hattının şeridine oturtur (kendi aracı kendi şeridine, başkasınınki sahibinin soluk şeridine): sunucunun
-- verdiği konum şeritteki en yakın noktaya çekilir, yönü şeride döner. Çekme yumuşaktır: araç şeridin erişiminden
-- uzaklaştıkça (garajdan çıkış, hattan ayrılış) ve gidiş yönü şeritten saptıkça (şeridi çapraz kesen yol) azalır,
-- erişimin iki katında biter. Hattın şeridi bu istemcide yoksa (hatsız araç, çizim sınırı dışında kalan başka
-- oyuncu hattı) araç sunucunun yolunda kalır.
local function follow(entry: Entry, geometry: number)
	entry.geometry = geometry
	local x, z = entry.rawX, entry.rawZ
	local ux, uz = entry.dirX, entry.dirZ
	entry.x, entry.z = x, z
	local ribbonKey = entry.ribbonKey
	if not ribbonKey then
		return
	end
	local found, sx, sz, dx, dz, seg, distance, reach = LineRenderer.snap(ribbonKey, x, z, entry.snapSeg)
	if not found then
		return
	end
	entry.snapSeg = seg
	local pull = math.clamp(2 - distance / math.max(reach, 1e-3), 0, 1)
	local moving = ux * ux + uz * uz > 0.25
	local along = ux * dx + uz * dz
	if moving then
		pull *= math.clamp((math.abs(along) - ALIGN_MIN) / (ALIGN_FULL - ALIGN_MIN), 0, 1)
	end
	if pull <= 0 then
		return
	end
	entry.x, entry.z = x + (sx - x) * pull, z + (sz - z) * pull
	if moving and dx * dx + dz * dz > 0.25 then
		local sign = if along < 0 then -1 else 1
		local hx, hz = ux + (dx * sign - ux) * pull, uz + (dz * sign - uz) * pull
		if hx * hx + hz * hz > 1e-6 then
			entry.targetYaw = yawOf(hx, hz)
		end
	end
end

local function place(entry: Entry, dt: number, smooth: boolean)
	if smooth and entry.placed then
		local alpha = 1 - math.exp(-TURN_RATE * dt)
		entry.yaw += wrapAngle(entry.targetYaw - entry.yaw) * alpha
	else
		entry.yaw = entry.targetYaw
	end
	entry.placed = true
	entry.stale = false
	-- Y ekseni etrafında dönüş matrisi elle (kare başına tek CFrame); ön yüz (-sin, 0, -cos)
	local c, s = math.cos(entry.yaw), math.sin(entry.yaw)
	entry.model:PivotTo(CFrame.new(entry.x, ROAD_Y, entry.z, c, 0, s, 0, 1, 0, -s, 0, c))
end

local function onLeg(raw: any)
	if typeof(raw) ~= "table" or typeof(raw.key) ~= "string" or typeof(raw.points) ~= "table" then
		return
	end
	local leg = raw :: Types.BusLeg
	local parent = folder
	if not parent then
		return
	end
	local modelId = if typeof(leg.model) == "string" then leg.model else ""
	-- sunucu ayağa hat kimliği eklerse başkalarının araçları da hat renginde görünür (yoksa arduvaz)
	local legLine: string? = nil
	if typeof(raw.line) == "string" and raw.line ~= "" then
		legLine = raw.line
	end
	local existing: Entry? = entries[leg.key]
	local entry: Entry? = nil
	if existing then
		if existing.modelId == modelId then
			entry = existing
		else
			destroyEntry(existing) -- model değişti: yeniden kur
		end
	end
	if not entry then
		local model = ModelKit.bus(modelId)
		model.Name = leg.key
		local own = leg.owner == LocalPlayer.UserId
		local body, shaded, roof = restyle(model, own)
		local _, size = model:GetBoundingBox()
		local created: Entry = {
			key = leg.key,
			busId = string.match(leg.key, ":(.+)$") or leg.key,
			modelId = modelId,
			model = model,
			own = own,
			owner = if typeof(leg.owner) == "number" then leg.owner else 0,
			body = body,
			shaded = shaded,
			roof = roof,
			lineId = nil,
			ribbonKey = nil,
			legLine = legLine,
			billboard = nil,
			label = nil,
			height = size.Y,
			step = 0,
			drive = false,
			xs = {},
			zs = {},
			cum = {},
			total = 0,
			seg = 1,
			startTime = 0,
			speed = 0,
			rawX = 0,
			rawZ = 0,
			dirX = 0,
			dirZ = 0,
			snapSeg = 0,
			geometry = -1,
			x = 0,
			z = 0,
			yaw = 0,
			targetYaw = 0,
			placed = false,
			stale = true,
			nextFar = 0,
		}
		if own then
			makeLabel(created)
		end
		applyColor(created, lineOf(created))
		applyScale(created, zoomStep)
		applyLeg(created, leg)
		if created.drive then
			sampleDrive(created, workspace:GetServerTimeNow())
		end
		follow(created, LineRenderer.version())
		place(created, 0, false)
		model.Parent = parent
		entries[leg.key] = created
	else
		entry.legLine = legLine
		refreshColor(entry)
		applyLeg(entry, leg)
	end
end

-- Hat atamaları değişmiş olabilir: kendi araçlarını yeniden boyar
local function onState(_state: Types.PlayerState)
	for _, entry in entries do
		if entry.own then
			refreshColor(entry)
		end
	end
end

local function onRemoved(key: any)
	if typeof(key) ~= "string" then
		return
	end
	local entry = entries[key]
	if entry then
		destroyEntry(entry)
	end
end

local function onRender(dt: number)
	refreshZoomStep()
	local step = zoomStep
	local budget = RESCALE_BUDGET
	local fx, fz = Camera.focus()
	local now = workspace:GetServerTimeNow()
	local clock = os.clock()
	local nearSquared = NEAR_DISTANCE * NEAR_DISTANCE
	local geometry = LineRenderer.version()
	for _, entry in entries do
		if entry.step ~= step and budget > 0 then
			budget -= 1
			applyScale(entry, step)
		end
		local ex, ez = entry.x - fx, entry.z - fz
		local near = ex * ex + ez * ez <= nearSquared
		if near or clock >= entry.nextFar then
			if not near then
				entry.nextFar = clock + FAR_INTERVAL
			end
			if entry.drive then
				sampleDrive(entry, now)
				follow(entry, geometry)
			elseif entry.stale or entry.geometry ~= geometry then
				follow(entry, geometry) -- duran araç: yeni ayak, hat ya da şerit değişti
				entry.stale = true
			end
			-- duran araç yerine konmuş ve yönü oturmuşsa dokunma
			if
				entry.drive
				or entry.stale
				or math.abs(wrapAngle(entry.targetYaw - entry.yaw)) > 1e-3
				or not entry.placed
			then
				place(entry, dt, near)
			end
		end
	end
end

--- Aracın istemcide çizilen son konumu (anahtarla), yoksa nil. Efektler için.
function BusRenderer.position(key: string): Vector3?
	local entry = entries[key]
	if not entry then
		return nil
	end
	return Vector3.new(entry.x, ROAD_Y, entry.z)
end

function BusRenderer.init()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	created.Parent = workspace
	folder = created
end

function BusRenderer.start()
	refreshZoomStep()
	storeConnection = Store.changed.connect(onState)
	table.insert(connections, Net.event("BusLeg").OnClientEvent:Connect(onLeg))
	table.insert(connections, Net.event("BusRemoved").OnClientEvent:Connect(onRemoved))
	table.insert(connections, RunService.RenderStepped:Connect(onRender))
end

function BusRenderer.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local store = storeConnection
	if store then
		store.disconnect()
	end
	storeConnection = nil
	for _, entry in entries do
		entry.model:Destroy()
	end
	table.clear(entries)
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
end

return BusRenderer
