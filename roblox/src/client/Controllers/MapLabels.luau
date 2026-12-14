--!strict
-- Dünya haritasının ülke ve deniz adları (yalnız dünya sunucusunda; şehirde hiçbir şey yapmaz). Yerleri sunucu hesaplar
-- (World/WorldLabels → workspace.City'nin "MapLabels" niteliği; Util/WorldPaint); yazılar bu istemcide, oyuncunun
-- dilinde (Text.lang) kurulur. Her yazı yere yatık, görünmez ince bir parçanın üst yüzünde SurfaceGui'dir (ışıktan
-- etkilenmez, renk olduğu gibi):
--   ülke : soluk koyu kahve, harfleri aralıklı büyük harf (Türkçede i → İ), boyu ülkenin alanıyla büyür; uzun ülkede
--          ana ekseni boyunca hafif eğik. Harita "üstüne yapıştırılmış" değil "içinde" durur
--   deniz: italik mavi, olağan yazım (Text.World.seas)
-- Yazılar 0,2 yükseklikte: sınırların ve şehir lekelerinin üstünde, yolların altında (yollar yazının üstünden geçer).
-- Kamera çok yakınken (bir şehrin içine bakarken) yazılar yavaşça söner ve gizlenir; kamera dönüp yazı ters görünecek
-- olursa yazı yerinde 180° çevrilir.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))
local WorldPaint = require(Shared:WaitForChild("Util"):WaitForChild("WorldPaint"))

local Camera = require(script.Parent.Camera)

local Ui = script.Parent.Parent.Ui
local Text = require(Ui.Text)

local MapLabels = {}

type Item = {
	part: Part,
	gui: SurfaceGui,
	text: TextLabel,
	label: WorldPaint.Label,
	base: number, -- yazının olağan saydamlığı
	flipped: boolean,
}

local FOLDER = "ClientMapLabels"
local LABEL_Y = 0.2
local THICK = 0.05
local CANVAS = 100 -- yazı yüzeyinin piksel boyu (TextScaled en çok 100 px)
local NEAR_HIDE = 600 -- kamera bundan yakınsa yazılar gizli
local NEAR_FULL = 1000 -- bundan uzakta tam görünür (arada yavaşça söner)
local CHECK_INTERVAL = 0.2
local FLIP_MARGIN = 0.15 -- yazının çevrilmesi için ekranın üstüyle açısının kosinüs payı (titreşmesin)
local FIND_TRIES = 40 -- dünya geç kurulursa (Studio) şehir klasörü bu kadar saniye aranır

local COUNTRY_FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Medium)
local SEA_FONT =
	Font.new("rbxasset://fonts/families/SourceSansPro.json", Enum.FontWeight.SemiBold, Enum.FontStyle.Italic)

-- Yatık yazının yönü: yerel −X doğuya (yazının okunduğu yön), yerel +Y kuzeye (yazının üstü), yerel −Z yukarı (Front
-- yüzü gökyüzüne bakar). Açı (derece) +X'ten +Z'ye döner.
local FLAT = CFrame.fromMatrix(Vector3.zero, Vector3.new(-1, 0, 0), Vector3.new(0, 0, -1), Vector3.new(0, -1, 0))

local items: { Item } = {}
local connections: { RBXScriptConnection } = {}
local folder: Folder? = nil
local source = "" -- son kurulan nitelik metni
local fade = -1 -- son uygulanan görünürlük (0 gizli … 1 tam)
local elapsed = 0

local function frameOf(label: WorldPaint.Label, flipped: boolean): CFrame
	local turn = -math.rad(label.angle) + (if flipped then math.pi else 0)
	return CFrame.new(label.x, LABEL_Y, label.z) * CFrame.Angles(0, turn, 0) * FLAT
end

local function textOf(label: WorldPaint.Label): string
	if label.kind == "country" then
		return WorldPaint.text(label, Text.lang)
	end
	local seas = (Text.World.seas :: any) :: { [string]: string }
	return seas[label.nameTr] or ""
end

local function makeItem(label: WorldPaint.Label, parent: Folder): Item?
	local text = textOf(label)
	if text == "" then
		return nil
	end
	local country = label.kind == "country"
	local part = Instance.new("Part")
	part.Name = if country then "Ulke" else "Deniz"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(label.width, label.height, THICK)
	part.CFrame = frameOf(label, false)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Yazi"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(math.max(1, math.floor(CANVAS * label.width / label.height + 0.5)), CANVAS)
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.MaxDistance = 100000
	gui.ResetOnSpawn = false

	local base = if country then Style.COUNTRY_LABEL_TRANSPARENCY else Style.SEA_LABEL_TRANSPARENCY
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = "Ad"
	textLabel.BackgroundTransparency = 1
	textLabel.Size = UDim2.fromScale(1, 1)
	textLabel.FontFace = if country then COUNTRY_FONT else SEA_FONT
	textLabel.Text = text
	textLabel.TextColor3 = if country then Style.world.countryLabel else Style.world.seaLabel
	textLabel.TextTransparency = base
	textLabel.TextScaled = true
	textLabel.TextWrapped = false
	textLabel.Parent = gui
	gui.Parent = part
	part.Parent = parent
	return { part = part, gui = gui, text = textLabel, label = label, base = base, flipped = false }
end

local function clear()
	for _, item in items do
		item.part:Destroy()
	end
	table.clear(items)
end

local function cityFolder(): Instance?
	return workspace:FindFirstChild("City")
end

local function rebuild()
	local city = cityFolder()
	local value = if city then city:GetAttribute(WorldPaint.ATTRIBUTE) else nil
	local text = if typeof(value) == "string" then value else ""
	local parent = folder
	if text == source or not parent then
		return
	end
	source = text
	clear()
	for _, label in WorldPaint.decode(text) do
		local item = makeItem(label, parent)
		if item then
			table.insert(items, item)
		end
	end
	fade = -1
end

-- Uzaklığa göre görünürlük ve kameranın yönüne göre çevirme
local function update()
	local distance = Camera.distance()
	local level = math.clamp((distance - NEAR_HIDE) / (NEAR_FULL - NEAR_HIDE), 0, 1)
	level = math.floor(level * 10 + 0.5) / 10
	if level ~= fade then
		fade = level
		for _, item in items do
			item.gui.Enabled = level > 0
			item.text.TextTransparency = item.base + (1 - item.base) * (1 - level)
		end
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local look = camera.CFrame.LookVector
	local lx, lz = look.X, look.Z
	local size = math.sqrt(lx * lx + lz * lz)
	if size < 1e-3 then
		return -- tam tepeden bakış: ekranın üstü belirsiz, olduğu gibi kalsın
	end
	lx, lz = lx / size, lz / size
	for _, item in items do
		-- yazının üstü (kuzeyin açı kadar dönmüşü) ekranın üstüne (kameranın yere izdüşen bakışına) ne kadar yakın
		local a = math.rad(item.label.angle)
		local dot = math.sin(a) * lx - math.cos(a) * lz
		local flip = if item.flipped then dot < FLIP_MARGIN else dot < -FLIP_MARGIN
		if flip ~= item.flipped then
			item.flipped = flip
			item.part.CFrame = frameOf(item.label, flip)
		end
	end
end

function MapLabels.init()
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
end

function MapLabels.start()
	if not City.IS_WORLD then
		return
	end
	task.spawn(function()
		for _ = 1, FIND_TRIES do
			local city = cityFolder()
			if city then
				table.insert(connections, city:GetAttributeChangedSignal(WorldPaint.ATTRIBUTE):Connect(rebuild))
				rebuild()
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
			update()
		end)
	)
end

--- Kurulu yazılar (denemeler okur): parça ve metin.
function MapLabels.items(): { { part: Part, text: string, kind: string } }
	local list: { { part: Part, text: string, kind: string } } = {}
	for _, item in items do
		table.insert(list, { part = item.part, text = item.text.Text, kind = item.label.kind })
	end
	return list
end

function MapLabels.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	clear()
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
	source = ""
	fade = -1
end

return MapLabels
