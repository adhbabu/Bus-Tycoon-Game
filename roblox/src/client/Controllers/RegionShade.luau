--!strict
-- Dünya haritasında kilitli bölgeler (yalnız bu istemcide; şehir sunucularında hiçbir şey yapmaz). Oyuncunun henüz
-- açmadığı bölgenin karası (WorldMap/Land, "Region" niteliği) daha koyu lacivert, şehir lekeleri (Stops/<şehir>/Urban)
-- sönük griye boyanır (neon ışığı söner); bölgenin şehirlerinin ortasında ekranda hep aynı boyda duran bir kilit
-- tabelası: "🔒 Çin · Rebirth ile açılır". Tabela yakın görünümde (bir bölgenin içine bakarken) şehir yazılarını
-- örtmesin diye ~1 400 stud'dan yakında gizlenir. Yalnız açık bölgeler değişince boyar (her kare iş yok); sonradan gelen kara parçaları da boyanır.
-- Durak simgelerinin soluk hâlini StopVisuals çizer, hattın kilitli bölgeye açılamadığını LinePicker yazar.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cities = require(Shared:WaitForChild("Cities"))
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)

local Ui = script.Parent.Parent.Ui
local Signal = require(Ui.Signal)
local Text = require(Ui.Text)

local RegionShade = {}

type Sign = { anchor: Part, billboard: BillboardGui }

local FOLDER = "ClientRegionLocks"
local SIGN_SIZE = UDim2.fromOffset(200, 48)
local SIGN_HEIGHT = 6 -- tabelanın tutturma parçası yerden bu kadar yukarıda
local SIGN_NEAR = 1400 -- kamera bundan yakınsa tabelalar gizli
local CHECK_INTERVAL = 0.25
local FIND_TRIES = 40 -- dünya geç kurulursa (Studio) kara klasörü bu kadar saniye aranır

local signs: { [string]: Sign } = {}
local locked: { [string]: boolean } = {} -- bölge → kilitli mi (son boyanan)
local painted = "" -- son boyanan açık bölgeler ("europe,china"); değişmedikçe yeniden boyanmaz
local landFolder: Instance? = nil
local connections: { RBXScriptConnection } = {}
local storeConnection: Signal.Connection? = nil
local folder: Folder? = nil
local signsShown = true
local elapsed = 0

local function paintLand(part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	local region = part:GetAttribute("Region")
	if typeof(region) ~= "string" or region == "" then
		return -- bölgelerin dışındaki kara (gri) olduğu gibi kalır
	end
	part.Color = if locked[region] then Style.world.locked else Style.world.land
end

local function paintCity(stop: City.Stop)
	local city = workspace:FindFirstChild("City")
	local stops = city and city:FindFirstChild("Stops")
	local model = stops and stops:FindFirstChild(stop.id)
	local urban = model and model:FindFirstChild("Urban")
	if urban and urban:IsA("BasePart") then
		-- kilitli bölgenin şehir ışığı söner (düz malzeme, koyu), açık bölgede kehribar neon
		local dim = locked[stop.region or ""] == true
		urban.Color = if dim then Style.world.lockedUrban else Style.world.urban
		urban.Material = if dim then Enum.Material.SmoothPlastic else Enum.Material.Neon
	end
end

local function findLand(): Instance?
	local city = workspace:FindFirstChild("City")
	local map = city and city:FindFirstChild("WorldMap")
	return map and map:FindFirstChild("Land")
end

-- Bölgenin şehirlerinin ortası (tabelanın yeri; sınır kutusunun ortası denize düşebilir)
local function centreOf(regionId: string): (number, number, number)
	local sx, sz, count = 0, 0, 0
	for _, stop in City.STOPS do
		if stop.region == regionId then
			sx += stop.x
			sz += stop.z
			count += 1
		end
	end
	return sx / math.max(count, 1), sz / math.max(count, 1), count
end

local function makeSign(regionId: string, parent: Folder): Sign?
	local x, z, count = centreOf(regionId)
	if count == 0 then
		return nil
	end
	local anchor = Instance.new("Part")
	anchor.Name = `Kilit_{regionId}`
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.CFrame = CFrame.new(x, SIGN_HEIGHT, z)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "KilitTabelasi"
	billboard.Adornee = anchor
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = 40000
	billboard.Size = SIGN_SIZE
	billboard.Enabled = false

	local pill = Instance.new("Frame")
	pill.Name = "Hap"
	pill.AnchorPoint = Vector2.new(0.5, 0.5)
	pill.Position = UDim2.fromScale(0.5, 0.5)
	pill.Size = UDim2.fromScale(1, 1)
	pill.BackgroundColor3 = Color3.new(1, 1, 1)
	pill.BackgroundTransparency = 0.12
	pill.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = pill
	local stroke = Instance.new("UIStroke")
	stroke.Color = Style.world.regionEdge
	stroke.Thickness = 1
	stroke.Parent = pill

	local title = Instance.new("TextLabel")
	title.Name = "Baslik"
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.BuilderSansBold
	title.TextSize = 16
	title.TextColor3 = Style.map.ink
	title.Text = Text.fill(Text.World.lockTitle, { region = Cities.regionName(regionId, Text.lang) })
	title.Position = UDim2.fromOffset(0, 5)
	title.Size = UDim2.new(1, 0, 0, 20)
	title.Parent = pill
	local hint = Instance.new("TextLabel")
	hint.Name = "Ipucu"
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.BuilderSans
	hint.TextSize = 13
	hint.TextColor3 = Style.map.ink:Lerp(Style.world.locked, 0.4)
	hint.Text = Text.World.lockHint
	hint.Position = UDim2.fromOffset(0, 25)
	hint.Size = UDim2.new(1, 0, 0, 17)
	hint.Parent = pill
	pill.Parent = billboard
	billboard.Parent = anchor
	anchor.Parent = parent
	return { anchor = anchor, billboard = billboard }
end

local function refreshSigns()
	for regionId, sign in signs do
		sign.billboard.Enabled = signsShown and locked[regionId] == true
	end
end

local function apply(state: Types.PlayerState)
	local key = table.concat(state.rebirth.regions, ",")
	if key == painted then
		return
	end
	painted = key
	for _, region in Cities.REGIONS do
		locked[region.id] = table.find(state.rebirth.regions, region.id) == nil
	end
	local land = landFolder or findLand()
	landFolder = land
	if land then
		for _, part in land:GetChildren() do
			paintLand(part)
		end
	end
	for _, stop in City.STOPS do
		paintCity(stop)
	end
	refreshSigns()
end

local function watchLand(land: Instance)
	table.insert(connections, land.ChildAdded:Connect(paintLand))
end

--- Bölge kilitli mi (bu oyuncu için; denemeler ve kartlar okur). Şehir sunucusunda hep false.
function RegionShade.isLocked(regionId: string): boolean
	return City.IS_WORLD and locked[regionId] == true
end

function RegionShade.init()
	if not City.IS_WORLD then
		return
	end
	local old = workspace:FindFirstChild(FOLDER)
	if old then
		old:Destroy()
	end
	local parent = Instance.new("Folder")
	parent.Name = FOLDER
	parent.Parent = workspace
	folder = parent
	for _, region in Cities.REGIONS do
		locked[region.id] = true -- durum gelene dek hepsi kilitli sayılır (tabelalar durumla açılır)
		local sign = makeSign(region.id, parent)
		if sign then
			signs[region.id] = sign
		end
	end
	painted = "-" -- ilk durum her hâlde boyasın
end

function RegionShade.start()
	if not City.IS_WORLD then
		return
	end
	storeConnection = Store.changed.connect(apply)
	local state = Store.get()
	if state then
		apply(state)
	end
	task.spawn(function()
		for _ = 1, FIND_TRIES do
			local land = findLand()
			if land then
				landFolder = land
				watchLand(land)
				local current = Store.get()
				if current then
					painted = "-"
					apply(current)
				end
				return
			end
			task.wait(1)
		end
	end)
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(dt: number)
			elapsed += dt
			if elapsed < CHECK_INTERVAL then
				return
			end
			elapsed = 0
			local shown = Camera.distance() >= SIGN_NEAR
			if shown ~= signsShown then
				signsShown = shown
				refreshSigns()
			end
		end)
	)
end

function RegionShade.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local subscription = storeConnection
	if subscription then
		subscription.disconnect()
	end
	storeConnection = nil
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
	table.clear(signs)
	table.clear(locked)
	painted = ""
	landFolder = nil
end

return RegionShade
