--!strict
-- Harita seçici: açıkken (setEnabled) haritadaki bir durağa tıklamayı/dokunmayı yakalar, picked(stopId) yayar.
-- Tıklama = işaretçi bastığı yerden en çok ~8 piksel oynayıp ~0,35 sn içinde bırakıldıysa (harita sürükleme, iki
-- parmak hareketi ve arayüzün yuttuğu basış sayılmaz). İşaretçiden geçen ışın zemine (Y = 0) indirilir; o noktaya
-- en yakın durak, uzaklaştıkça büyüyen seçim yarıçapının içindeyse seçilir (durak adının üstüne basmak da tutar).
-- setSelection(a, b): seçilen durakların üstünde parlayan halka ve "A"/"B" rozeti (workspace.ClientMap; yalnız bu
-- istemcide). Açıkken masaüstünde imlecin altındaki durakta yumuşak bir halka belirir.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)

local Ui = script.Parent.Parent.Ui
local Signal = require(Ui.Signal)
local Theme = require(Ui.Theme)

local MapPicker = {}

type Marker = {
	part: Part,
	scale: number, -- halka çapının çarpanı
	pulse: Tween?, -- seçili halkanın nabzı
}

type Press = {
	input: InputObject,
	touch: boolean,
	x: number,
	y: number,
	at: number,
}

local InputType = Enum.UserInputType

local FOLDER_NAME = "ClientMap"
local CLICK_PIXELS = 8
local CLICK_SECONDS = 0.35
local PICK_MIN = 8 -- seçim yarıçapı (stud): en az bu kadar; uzaklaştıkça uzaklığın PICK_RATIO katı
local PICK_RATIO = 0.04
local RING_MIN = 16 -- halka çapı (stud): uzaklaştıkça büyür, ekranda hep seçilir
local RING_MAX = 110
local RING_RATIO = 0.06
local RING_PIXELS = 256 -- halkanın çizildiği tuvalin kenarı
local RING_Y = City.ROAD_Y + 0.3
local HOVER_SCALE = 0.8
local BADGE_SIZE = 28
local COLOR_A = Theme.Colors.money
local COLOR_B = Theme.Colors.danger
local PULSE = TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

local picked: Signal.Signal<string> = Signal.new()
--- Açıkken bir durağa tıklanınca/dokunulunca o durağın kimliğiyle ateşlenir.
MapPicker.picked = picked

local active = false
local root: Folder? = nil
local connections: { RBXScriptConnection } = {}

local markerA: Marker? = nil
local markerB: Marker? = nil
local hoverMarker: Marker? = nil
local selectedA: string? = nil
local selectedB: string? = nil
local hoverId: string? = nil
local ringSize = 0 -- uygulanan halka çapı

local press: Press? = nil -- bırakılınca tıklama olabilecek basış
local fingers: { [InputObject]: boolean } = {}
local fingerCount = 0
local pointerX, pointerY = 0, 0 -- farenin son konumu
local pointerOnMap = false -- fare haritanın üstünde mi (arayüzün üstünde değil)

local function round(parent: GuiObject)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = parent
end

local function outline(parent: GuiObject, color: Color3, thickness: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Parent = parent
	return stroke
end

-- Halka: görünmez yassı parçanın üst yüzünde yuvarlak çerçeve (tek parça, tam daire, her şeyin üstünde çizilir).
-- letter verilirse seçim halkasıdır: kalın, nabız atar, altında harf rozeti olur; yoksa imleç halkasıdır.
local function makeMarker(name: string, color: Color3, letter: string?, scale: number): Marker
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(RING_MIN * scale, 0.1, RING_MIN * scale)

	local surface = Instance.new("SurfaceGui")
	surface.Name = "Halka"
	surface.Face = Enum.NormalId.Top
	surface.CanvasSize = Vector2.new(RING_PIXELS, RING_PIXELS)
	surface.AlwaysOnTop = true
	surface.LightInfluence = 0
	surface.Brightness = 1.5
	surface.ResetOnSpawn = false

	local ring = Instance.new("Frame")
	ring.Name = "Cember"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(0.84, 0.84)
	ring.BackgroundColor3 = color
	ring.BackgroundTransparency = if letter then 0.78 else 0.88
	ring.BorderSizePixel = 0
	round(ring)
	local stroke = outline(ring, color, if letter then 16 else 9)
	stroke.Transparency = if letter then 0 else 0.25
	ring.Parent = surface
	surface.Parent = part

	local pulse: Tween? = nil
	if letter then
		pulse = TweenService:Create(stroke, PULSE, { Transparency = 0.55 })

		local billboard = Instance.new("BillboardGui")
		billboard.Name = "Rozet"
		billboard.Adornee = part
		billboard.Size = UDim2.fromOffset(BADGE_SIZE, BADGE_SIZE)
		billboard.SizeOffset = Vector2.new(0, -0.75) -- durağın hemen altında: adının üstünü örtmez
		billboard.AlwaysOnTop = true
		billboard.LightInfluence = 0
		billboard.ResetOnSpawn = false

		local label = Instance.new("TextLabel")
		label.Name = "Harf"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = color
		label.BorderSizePixel = 0
		label.Font = Theme.Fonts.title
		label.TextSize = 18
		label.TextColor3 = Theme.Colors.white
		label.Text = letter
		round(label)
		outline(label, Theme.Colors.ink, Theme.STROKE)
		label.Parent = billboard
		billboard.Parent = part
	end
	return { part = part, scale = scale, pulse = pulse }
end

-- Halkayı durağın üstüne koyar; stopId yoksa (ya da durak bilinmiyorsa) gizler
local function show(marker: Marker?, stopId: string?)
	if not marker then
		return
	end
	local stop = if stopId then City.stopById(stopId) else nil
	local parent = root
	if not stop or not parent then
		marker.part.Parent = nil
		return
	end
	marker.part.CFrame = CFrame.new(stop.x, RING_Y, stop.z)
	marker.part.Parent = parent
	local pulse = marker.pulse
	if pulse then
		pulse:Play()
	end
end

local function resize(marker: Marker?, size: number)
	if marker then
		local side = size * marker.scale
		marker.part.Size = Vector3.new(side, 0.1, side)
	end
end

local function discard(marker: Marker?)
	if marker then
		marker.part:Destroy()
	end
end

-- Ekran noktasının (InputObject.Position) altındaki durak: zemindeki noktaya en yakın, yarıçap içindeki
local function stopAt(screenX: number, screenY: number): string?
	local ground = Camera.groundAt(screenX, screenY)
	if not ground then
		return nil
	end
	local radius = math.max(PICK_MIN, Camera.distance() * PICK_RATIO)
	local best: string? = nil
	local bestSquared = radius * radius
	for _, stop in Store.stops do
		local dx, dz = stop.x - ground.X, stop.z - ground.Z
		local squared = dx * dx + dz * dz
		if squared <= bestSquared then
			best, bestSquared = stop.id, squared
		end
	end
	return best
end

-- Bitişi kaçmış dokunuşları düşürür (hayalet parmak sonraki dokunuşları "iki parmak" saydırmasın)
local function pruneFingers()
	local stale: { InputObject } = {}
	for object in fingers do
		local state = object.UserInputState
		if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			table.insert(stale, object)
		end
	end
	for _, object in stale do
		fingers[object] = nil
		fingerCount -= 1
	end
end

local function onInputBegan(input: InputObject, processed: boolean)
	local kind = input.UserInputType
	local touch = kind == InputType.Touch
	if touch then
		pruneFingers()
		local others = fingerCount
		if not fingers[input] then
			fingers[input] = true
			fingerCount += 1
		end
		if others > 0 then
			press = nil -- ikinci parmak: yakınlaştırma/döndürme, dokunma değil
			return
		end
	elseif kind ~= InputType.MouseButton1 then
		return
	end
	if processed or not active then
		press = nil
		return
	end
	press = { input = input, touch = touch, x = input.Position.X, y = input.Position.Y, at = os.clock() }
end

local function onInputChanged(input: InputObject, processed: boolean)
	if input.UserInputType == InputType.MouseMovement then
		pointerX, pointerY = input.Position.X, input.Position.Y
		pointerOnMap = not processed
	end
end

local function onInputEnded(input: InputObject, _processed: boolean)
	local kind = input.UserInputType
	if kind == InputType.Touch then
		if fingers[input] then
			fingers[input] = nil
			fingerCount -= 1
		end
	elseif kind ~= InputType.MouseButton1 then
		return
	end
	local current = press
	if not current then
		return
	end
	if current.touch then
		if current.input ~= input then
			return -- başka bir parmak kalktı
		end
	elseif kind ~= InputType.MouseButton1 then
		return
	end
	press = nil
	if not active then
		return
	end
	local x, y = input.Position.X, input.Position.Y
	local dx, dy = x - current.x, y - current.y
	if dx * dx + dy * dy > CLICK_PIXELS * CLICK_PIXELS or os.clock() - current.at > CLICK_SECONDS then
		return -- sürükleme ya da uzun basış
	end
	local stopId = stopAt(x, y)
	if stopId then
		picked.fire(stopId)
	end
end

local function onRender()
	-- halkalar uzaklaştıkça büyür (ekranda aşağı yukarı aynı boyda kalır)
	local wanted = math.clamp(Camera.distance() * RING_RATIO, RING_MIN, RING_MAX)
	if math.abs(wanted - ringSize) > ringSize * 0.08 then
		ringSize = wanted
		resize(markerA, wanted)
		resize(markerB, wanted)
		resize(hoverMarker, wanted)
	end

	-- imlecin altındaki durak (seçili olanlar zaten halkalı)
	local id: string? = nil
	if active and pointerOnMap then
		id = stopAt(pointerX, pointerY)
		if id == selectedA or id == selectedB then
			id = nil
		end
	end
	if id ~= hoverId then
		hoverId = id
		show(hoverMarker, id)
	end
end

--- Durak seçmeyi açar/kapatır. Kapalıyken tıklamalar yok sayılır, imleç halkası gizlenir.
function MapPicker.setEnabled(enabled: boolean)
	active = enabled
	if not enabled then
		press = nil
	end
end

function MapPicker.isEnabled(): boolean
	return active
end

--- Seçilen durakları işaretler (A: kalkış, B: varış); nil o işareti kaldırır.
function MapPicker.setSelection(a: string?, b: string?)
	selectedA, selectedB = a, b
	show(markerA, a)
	show(markerB, b)
end

function MapPicker.init()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	created.Parent = workspace
	root = created
	markerA = makeMarker("SecimA", COLOR_A, "A", 1)
	markerB = makeMarker("SecimB", COLOR_B, "B", 1)
	hoverMarker = makeMarker("Imlec", Theme.Colors.white, nil, HOVER_SCALE)
	ringSize = 0
end

function MapPicker.start()
	table.insert(connections, UserInputService.InputBegan:Connect(onInputBegan))
	table.insert(connections, UserInputService.InputChanged:Connect(onInputChanged))
	table.insert(connections, UserInputService.InputEnded:Connect(onInputEnded))
	table.insert(connections, RunService.RenderStepped:Connect(onRender))
end

function MapPicker.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	active = false
	press = nil
	table.clear(fingers)
	fingerCount = 0
	selectedA, selectedB, hoverId = nil, nil, nil
	discard(markerA)
	discard(markerB)
	discard(hoverMarker)
	markerA, markerB, hoverMarker = nil, nil, nil
	local folder = root
	if folder then
		folder:Destroy()
	end
	root = nil
end

return MapPicker
