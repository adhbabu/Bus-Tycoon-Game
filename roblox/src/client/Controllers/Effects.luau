--!strict
-- Kazanç efektleri: Earned gelince seferin bittiği yerde yükselip kaybolan "+X TL" yazısı (1,4 sn). Kendi
-- araçların: altın ve büyük, para kartında küçük bir "pıt". Başkalarınınki: küçük beyaz, yalnız kameraya 200
-- stud'dan yakınsa. Yazılar havuzdan gelir (görünmez sabit parça + BillboardGui); aynı anda en çok 24 tane.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CityLayout = require(Shared:WaitForChild("CityLayout"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Net = require(Shared:WaitForChild("Net"))

local Ui = script.Parent.Parent.Ui
local Theme = require(Ui.Theme)

local Hud = require(script.Parent.Hud)
local Store = require(script.Parent.Store)

local Effects = {}

type Floater = {
	part: Part,
	billboard: BillboardGui,
	label: TextLabel,
	busy: boolean,
	token: number,
}

local POOL_LIMIT = 24
local LIFETIME = 1.4
local RISE = 8 -- yükselme (stud)
local HEIGHT = 10 -- yol üstünden başlangıç yüksekliği
local OTHER_DISTANCE = 200
local OWN_SIZE = UDim2.fromOffset(220, 48)
local OTHER_SIZE = UDim2.fromOffset(130, 28)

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
	billboard.MaxDistance = 1000
	billboard.Size = OWN_SIZE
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
	floater.part.CFrame = CFrame.new(x, CityLayout.ROAD_Y + HEIGHT, z)

	local billboard, label = floater.billboard, floater.label
	billboard.Size = if own then OWN_SIZE else OTHER_SIZE
	billboard.StudsOffsetWorldSpace = Vector3.zero
	label.Text = `+{Format.compact(amount)}`
	label.TextColor3 = if own then Theme.Colors.gold else Theme.Colors.white
	label.TextTransparency = 0
	label.TextStrokeTransparency = if own then 0.1 else 0.4
	billboard.Enabled = true

	TweenService:Create(billboard, RISE_INFO, { StudsOffsetWorldSpace = Vector3.new(0, RISE, 0) }):Play()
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
		Hud.pop()
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local position = camera.CFrame.Position
	local dx, dz = position.X - x, position.Z - z
	if dx * dx + dz * dz <= OTHER_DISTANCE * OTHER_DISTANCE then
		show(amount, x, z, false)
	end
end

function Effects.init()
	local existing = workspace:FindFirstChild("ClientEffects")
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = "ClientEffects"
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
	local root = folder
	if root then
		root:Destroy()
	end
	folder = nil
end

return Effects
