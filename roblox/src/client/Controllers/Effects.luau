--!strict
-- Kazanç efektleri: Earned gelince seferin bittiği yerde yükselip kaybolan "+X" yazısı (1,4 sn). Kendi
-- araçların: altın ve büyük. Başkalarınınki: küçük beyaz, yalnız kameranın baktığı yere yakınsa ve harita çok
-- uzaktan görülmüyorsa. Yazılar ekranda hep aynı boydadır (piksel ölçülü BillboardGui); başlangıç yüksekliği
-- ve yükselme kamera uzaklığıyla ölçeklenir ki her yakınlıkta aynı görünsün. Yazılar havuzdan gelir (görünmez
-- sabit parça + BillboardGui); aynı anda en çok 24 tane. Para kartındaki "pıt"ı Hud kendi dinler.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Net = require(Shared:WaitForChild("Net"))

local Ui = script.Parent.Parent.Ui
local Theme = require(Ui.Theme)

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)

local Effects = {}

type Floater = {
	part: Part,
	billboard: BillboardGui,
	label: TextLabel,
	busy: boolean,
	token: number,
}

local FOLDER_NAME = "ClientEffects"
local POOL_LIMIT = 24
local LIFETIME = 1.4
local LIFT_RATIO = 0.02 -- başlangıç yüksekliği = kamera uzaklığı × bu
local LIFT_MIN = 2.5
local RISE_RATIO = 0.05 -- yükselme = kamera uzaklığı × bu (ekranda hep aynı yol)
local RISE_MIN = 3
local LABEL_DISTANCE = 6000 -- en uzak görünümde de çizilsin
local OTHER_ZOOM = 800 -- kamera bundan uzaksa başkalarının kazancı gösterilmez
local OTHER_RATIO = 0.6 -- başkalarının kazancı: bakılan noktaya kamera uzaklığı × bu kadar yakınsa
local OTHER_MIN = 150
local OWN_SIZE = UDim2.fromOffset(170, 38)
local OTHER_SIZE = UDim2.fromOffset(110, 24)

local RISE_INFO = TweenInfo.new(LIFETIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FADE_INFO = TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, LIFETIME - 0.55)

local pool: { Floater } = {}
local connections: { RBXScriptConnection } = {}
local folder: Folder? = nil
local counter = 0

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
	label.Font = Theme.Fonts.title
	label.TextScaled = true
	label.TextColor3 = Theme.Colors.gold
	label.TextStrokeColor3 = Theme.Colors.ink
	label.TextStrokeTransparency = 0.1
	label.Parent = billboard
	billboard.Parent = part

	part.Parent = parent
	return { part = part, billboard = billboard, label = label, busy = false, token = 0 }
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

local function show(amount: number, x: number, z: number, own: boolean)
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
	floater.part.CFrame = CFrame.new(x, City.ROAD_Y + lift, z)

	local billboard, label = floater.billboard, floater.label
	billboard.Size = if own then OWN_SIZE else OTHER_SIZE
	billboard.StudsOffsetWorldSpace = Vector3.zero
	label.Text = `+{Format.compact(amount)}`
	label.TextColor3 = if own then Theme.Colors.gold else Theme.Colors.white
	label.TextTransparency = 0
	label.TextStrokeTransparency = if own then 0.1 else 0.4
	billboard.Enabled = true

	TweenService:Create(billboard, RISE_INFO, { StudsOffsetWorldSpace = Vector3.new(0, rise, 0) }):Play()
	TweenService:Create(label, FADE_INFO, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(LIFETIME, function()
		if floater.token == token then
			floater.billboard.Enabled = false
			floater.busy = false
		end
	end)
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
		show(amount, x, z, true)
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
		show(amount, x, z, false)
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
end

function Effects.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	table.clear(pool)
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
end

return Effects
