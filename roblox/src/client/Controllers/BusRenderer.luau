--!strict
-- Araç çizici: sunucunun BusLeg ayaklarından her aracı istemcide çizer (workspace.ClientBuses, yalnız bu
-- istemcide). Yolda: konum = çizgi üzerinde (sunucuSaati - startTime) × speed, sona kırpılır; yön yumuşak döner.
-- Durakta/parkta: points[1]'de, points[2]'ye bakar. Tek RenderStepped bağlantısı; araç başına iş parçacığı yok.
-- Kameraya ~600 stud'dan uzak araçlar seyrek (0,5 sn'de bir) güncellenir.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CityLayout = require(Shared:WaitForChild("CityLayout"))
local Net = require(Shared:WaitForChild("Net"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local Components = require(Ui.Components)
local ModelKit = require(Ui.ModelKit)
local Text = require(Ui.Text)
local Theme = require(Ui.Theme)

local BusRenderer = {}

type Entry = {
	key: string,
	modelId: string,
	model: Model,
	own: boolean,
	label: TextLabel?,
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
	x: number,
	z: number,
	yaw: number,
	targetYaw: number,
	placed: boolean,
	stale: boolean, -- yeni ayak geldi, konum henüz uygulanmadı (duran araç da bir kez taşınsın)
	nextFar: number, -- uzak araçta bir sonraki güncelleme zamanı
}

local NEAR_DISTANCE = 600
local FAR_INTERVAL = 0.5
local TURN_RATE = 9 -- yön yumuşatma (büyük: daha hızlı döner)
local LABEL_DISTANCE = 150

local LocalPlayer = Players.LocalPlayer
local ROAD_Y = CityLayout.ROAD_Y

local entries: { [string]: Entry } = {}
local connections: { RBXScriptConnection } = {}
local folder: Folder? = nil

-- radyan farkını [-π, π] aralığına çeker
local function wrapAngle(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

-- (dx, dz) yönüne bakan dönüş açısı: CFrame.Angles(0, yaw, 0) ön yüzü -Z → (-sin yaw, -cos yaw)
local function yawOf(dx: number, dz: number): number
	return math.atan2(-dx, -dz)
end

local function makeLabel(model: Model): TextLabel?
	local root = model.PrimaryPart
	if not root then
		return nil
	end
	local _, size = model:GetBoundingBox()
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Yolcular"
	billboard.Adornee = root
	billboard.Size = UDim2.fromOffset(78, 26)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, size.Y + 2.5, 0)
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.LightInfluence = 0
	billboard.ResetOnSpawn = false

	local label = Components.label("", Theme.Fonts.bold, 15, Theme.Colors.text)
	label.BackgroundTransparency = 0
	label.BackgroundColor3 = Theme.Colors.cream
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.Size = UDim2.fromScale(1, 1)
	Components.corner(label, UDim.new(1, 0))
	Components.stroke(label, 1.5)
	label.Parent = billboard
	billboard.Parent = root
	return label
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
		entry.x, entry.z = xs[1], zs[1]
		if count >= 2 then
			local dx, dz = xs[2] - xs[1], zs[2] - zs[1]
			if dx * dx + dz * dz > 1e-6 then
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
	entry.x = x0 + dx * t
	entry.z = z0 + dz * t
	if length > 1e-6 then
		entry.targetYaw = yawOf(dx, dz)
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
	local root = folder
	if not root then
		return
	end
	local modelId = if typeof(leg.model) == "string" then leg.model else ""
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
		local created: Entry = {
			key = leg.key,
			modelId = modelId,
			model = model,
			own = own,
			label = nil,
			drive = false,
			xs = {},
			zs = {},
			cum = {},
			total = 0,
			seg = 1,
			startTime = 0,
			speed = 0,
			x = 0,
			z = 0,
			yaw = 0,
			targetYaw = 0,
			placed = false,
			stale = true,
			nextFar = 0,
		}
		if own then
			created.label = makeLabel(model)
		end
		applyLeg(created, leg)
		if created.drive then
			sampleDrive(created, workspace:GetServerTimeNow())
		end
		place(created, 0, false)
		model.Parent = root
		entries[leg.key] = created
	else
		applyLeg(entry, leg)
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
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local cameraPosition = camera.CFrame.Position
	local cx, cz = cameraPosition.X, cameraPosition.Z
	local now = workspace:GetServerTimeNow()
	local clock = os.clock()
	local nearSquared = NEAR_DISTANCE * NEAR_DISTANCE
	for _, entry in entries do
		local ex, ez = entry.x - cx, entry.z - cz
		local near = ex * ex + ez * ez <= nearSquared
		if near or clock >= entry.nextFar then
			if not near then
				entry.nextFar = clock + FAR_INTERVAL
			end
			if entry.drive then
				sampleDrive(entry, now)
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
	local existing = workspace:FindFirstChild("ClientBuses")
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = "ClientBuses"
	created.Parent = workspace
	folder = created
end

function BusRenderer.start()
	table.insert(connections, Net.event("BusLeg").OnClientEvent:Connect(onLeg))
	table.insert(connections, Net.event("BusRemoved").OnClientEvent:Connect(onRemoved))
	table.insert(connections, RunService.RenderStepped:Connect(onRender))
end

function BusRenderer.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, entry in entries do
		entry.model:Destroy()
	end
	table.clear(entries)
	local root = folder
	if root then
		root:Destroy()
	end
	folder = nil
end

return BusRenderer
