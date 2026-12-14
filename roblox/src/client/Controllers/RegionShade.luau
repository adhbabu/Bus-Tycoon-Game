--!strict
-- Dünya haritasında kilitli bölgeler (yalnız bu istemcide; şehir sunucularında hiçbir şey yapmaz). Oyuncunun henüz
-- açmadığı bölgenin parçaları soluklaşır: "RegionTint" etiketli her parça ("Region" niteliği: bölge, "BaseColor": asıl
-- renk; WorldMap'in karası, kıyı üçgenleri ve şehir lekeleri, başka kurucuların parçaları da) kilitliyken
-- Style.dimRegion(BaseColor) (doygunluğu gider, biraz kararır), açılınca asıl rengine döner. Sonradan gelen parçalar
-- (akışla yüklenen, geç kurulan) gelince boyanır. Bölgenin şehirlerinin ortasında ekranda hep aynı boyda duran bir kilit
-- tabelası: "🔒 Çin · Rebirth ile açılır". Tabela yakın görünümde (bir bölgenin içine bakarken) şehir yazılarını
-- örtmesin diye ~1 400 stud'dan yakında gizlenir. Yalnız açık bölgeler değişince boyar (her kare iş yok).
-- Durak simgelerinin soluk hâlini StopVisuals çizer, hattın kilitli bölgeye açılamadığını LinePicker yazar.

local CollectionService = game:GetService("CollectionService")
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

RegionShade.TAG = "RegionTint"

local FOLDER = "ClientRegionLocks"
local SIGN_SIZE = UDim2.fromOffset(200, 48)
local SIGN_HEIGHT = 6 -- tabelanın tutturma parçası yerden bu kadar yukarıda
local SIGN_NEAR = 1400 -- kamera bundan yakınsa tabelalar gizli
local CHECK_INTERVAL = 0.25

local signs: { [string]: Sign } = {}
local locked: { [string]: boolean } = {} -- bölge → kilitli mi (son boyanan)
local painted = "" -- son boyanan açık bölgeler ("europe,china"); değişmedikçe yeniden boyanmaz
local connections: { RBXScriptConnection } = {}
local storeConnection: Signal.Connection? = nil
local folder: Folder? = nil
local signsShown = true
local elapsed = 0
local ready = false -- oyuncunun durumu geldi mi (gelmeden parçalar asıl renginde kalır)

-- Etiketli parçayı bölgesinin durumuna göre boyar (asıl rengi BaseColor'da; niteliği eksikse dokunmaz)
local function paint(instance: Instance)
	if not ready then
		return
	end
	if not instance:IsA("BasePart") then
		return
	end
	local region = instance:GetAttribute("Region")
	local base = instance:GetAttribute("BaseColor")
	if typeof(region) ~= "string" or region == "" or typeof(base) ~= "Color3" then
		return
	end
	instance.Color = if locked[region] then Style.dimRegion(base) else base
end

local function paintAll()
	for _, instance in CollectionService:GetTagged(RegionShade.TAG) do
		paint(instance)
	end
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
	ready = true
	for _, region in Cities.REGIONS do
		locked[region.id] = table.find(state.rebirth.regions, region.id) == nil
	end
	paintAll()
	refreshSigns()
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
	-- sonradan gelen parçalar (geç kurulan dünya, akışla yüklenen kara) gelir gelmez boyanır
	table.insert(connections, CollectionService:GetInstanceAddedSignal(RegionShade.TAG):Connect(paint))
	local state = Store.get()
	if state then
		apply(state)
	end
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
	ready = false
end

return RegionShade
