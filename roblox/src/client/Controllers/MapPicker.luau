--!strict
-- Harita seçici: açıkken (setEnabled) haritadaki bir durağa tıklamayı/dokunmayı yakalar, picked(stopId) yayar.
-- Tıklama = işaretçi bastığı yerden en çok ~8 piksel oynayıp ~0,35 sn içinde bırakıldıysa (harita sürükleme, iki
-- parmak hareketi ve arayüzün yuttuğu basış sayılmaz). İşaretçiden geçen ışın zemine (Y = 0) indirilir; o noktaya
-- en yakın durak seçim yarıçapının içindeyse seçilir. Yarıçap ekran pikseliyle ölçülür (görüş açısı ve kamera
-- uzaklığından stud'a çevrilir), durak simgesinden de küçük olmaz: her yakınlıkta aynı kolaylıkla seçilir.
-- setSelection(a, b): seçilen durakların çevresinde hat renginde, sakince nabız atan halka ve "A"/"B" rozeti
-- (workspace.ClientMap; yalnız bu istemcide). Açıkken masaüstünde imlecin altındaki durağın çevresinde ince koyu
-- bir halka belirir (StopVisuals o durağın simgesini de biraz büyütür: MapPicker.hovered).
-- Kapalıyken (hat seçimi sürmüyorken) aynı tıklama inspected(stopId) yayar: durak bilgi kartı (Ui/StopCard) açılır;
-- durak dışında boş haritaya tıklama inspected(nil) yayar (kart kapanır). Hat seçimi sürerken dokunuşlar yalnız
-- picked'e gider. setFocus(stopId): kartı açık durağın çevresinde ince koyu halka.
-- Kapalıyken durak dışına dokunuş ayrıca emptyTapped(x, y) yayar (Terminalim: binaya dokunmak terminale götürür).
-- setSuspended(true): bütün dokunuşlar yok sayılır (Terminalim yakın bakışında harita yalnız döner).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)

local Signal = require(script.Parent.Parent.Ui.Signal)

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
local PICK_PIXELS = 22 -- seçim yarıçapı (ekran pikseli)
local PICK_SYMBOL = 0.75 -- yarıçap en az durak simgesi çapının bu katı
local PICK_MIN = 1.5 -- (stud)
local RING_SCALE = 1.8 -- seçim halkası çapı / durak simgesi çapı
local RING_PIXELS = 256 -- halkanın çizildiği tuvalin kenarı
local RING_Y = City.ROAD_Y + 1 -- şeritlerin üstünde (halka yine de her şeyin üstünde çizilir)
local HOVER_SCALE = 0.82 -- imleç halkası seçim halkasının bu katı (simgeden biraz büyük)
local BADGE_SIZE = 22
local COLOR_A = Style.lines[2]
local COLOR_B = Style.lines[1]
local PULSE = TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

local picked: Signal.Signal<string> = Signal.new()
--- Açıkken bir durağa tıklanınca/dokunulunca o durağın kimliğiyle ateşlenir.
MapPicker.picked = picked

local inspected: Signal.Signal<string?> = Signal.new()
--- Kapalıyken haritaya tıklanınca/dokunulunca: durağın kimliği, durak dışındaysa nil (durak kartı).
MapPicker.inspected = inspected

local emptyTapped: Signal.Signal<number, number> = Signal.new()
--- Kapalıyken durak dışında haritaya dokunulunca: dokunuşun ekran konumu (InputObject.Position).
MapPicker.emptyTapped = emptyTapped

local active = false
local suspended = false
local root: Folder? = nil
local connections: { RBXScriptConnection } = {}

local markerA: Marker? = nil
local markerB: Marker? = nil
local hoverMarker: Marker? = nil
local focusMarker: Marker? = nil
local focusId: string? = nil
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
-- letter verilirse seçim halkasıdır: kalın, sakince nabız atar, altında harf rozeti olur; yoksa ince imleç halkası.
local function makeMarker(name: string, color: Color3, letter: string?, scale: number): Marker
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	local side = Style.STOP_SIZE_MIN * RING_SCALE * scale
	part.Size = Vector3.new(side, 0.1, side)

	local surface = Instance.new("SurfaceGui")
	surface.Name = "Halka"
	surface.Face = Enum.NormalId.Top
	surface.CanvasSize = Vector2.new(RING_PIXELS, RING_PIXELS)
	surface.AlwaysOnTop = true
	surface.LightInfluence = 0
	surface.Brightness = 1
	surface.ResetOnSpawn = false

	local ring = Instance.new("Frame")
	ring.Name = "Cember"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(0.86, 0.86)
	ring.BackgroundColor3 = color
	ring.BackgroundTransparency = if letter then 0.9 else 1
	ring.BorderSizePixel = 0
	round(ring)
	local stroke = outline(ring, color, if letter then 14 else 7)
	stroke.Transparency = if letter then 0 else 0.35
	ring.Parent = surface
	surface.Parent = part

	local pulse: Tween? = nil
	if letter then
		pulse = TweenService:Create(stroke, PULSE, { Transparency = 0.5 })

		local billboard = Instance.new("BillboardGui")
		billboard.Name = "Rozet"
		billboard.Adornee = part
		billboard.Size = UDim2.fromOffset(BADGE_SIZE, BADGE_SIZE)
		billboard.SizeOffset = Vector2.new(0, -1) -- durağın altında: adının üstünü örtmez
		billboard.AlwaysOnTop = true
		billboard.LightInfluence = 0
		billboard.ResetOnSpawn = false

		local label = Instance.new("TextLabel")
		label.Name = "Harf"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = color
		label.BorderSizePixel = 0
		label.Font = Enum.Font.BuilderSansBold
		label.TextSize = 14
		label.TextColor3 = Style.map.stop
		label.Text = letter
		round(label)
		outline(label, Style.map.stop, 2)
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

-- Durak simgesinin çapı (StopVisuals ile aynı ölçü)
local function symbolSize(): number
	return Style.stopSize(Camera.distance(), City.IS_WORLD)
end

-- Seçim yarıçapı (stud): PICK_PIXELS kadar ekran pikseli, en az simgenin kendisi
local function pickRadius(): number
	local distance = Camera.distance()
	local radius = symbolSize() * PICK_SYMBOL
	local camera = workspace.CurrentCamera
	if camera then
		local height = camera.ViewportSize.Y
		if height > 0 then
			-- odak uzaklığında bir pikselin yerdeki karşılığı
			local perPixel = 2 * distance * math.tan(math.rad(camera.FieldOfView) / 2) / height
			radius = math.max(radius, PICK_PIXELS * perPixel)
		end
	end
	return math.max(radius, PICK_MIN)
end

-- Ekran noktasının (InputObject.Position) altındaki durak: zemindeki noktaya en yakın, yarıçap içindeki
local function stopAt(screenX: number, screenY: number): string?
	local ground = Camera.groundAt(screenX, screenY)
	if not ground then
		return nil
	end
	local radius = pickRadius()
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
	if processed then
		press = nil -- arayüzün yuttuğu basış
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
	local x, y = input.Position.X, input.Position.Y
	local dx, dy = x - current.x, y - current.y
	if dx * dx + dy * dy > CLICK_PIXELS * CLICK_PIXELS or os.clock() - current.at > CLICK_SECONDS then
		return -- sürükleme ya da uzun basış
	end
	if suspended then
		return -- Terminalim yakın bakışı: dokunuş durak kartı açmaz
	end
	local stopId = stopAt(x, y)
	if active then
		if stopId then
			picked.fire(stopId)
		end
	else
		inspected.fire(stopId) -- durak kartı (nil: boş haritaya dokunuldu, kart kapanır)
		if not stopId then
			emptyTapped.fire(x, y)
		end
	end
end

local function onRender()
	-- halkalar durak simgesiyle birlikte uzaklaştıkça büyür (ekranda aşağı yukarı aynı boyda kalır)
	local wanted = symbolSize() * RING_SCALE
	if math.abs(wanted - ringSize) > ringSize * 0.08 then
		ringSize = wanted
		resize(markerA, wanted)
		resize(markerB, wanted)
		resize(hoverMarker, wanted)
		resize(focusMarker, wanted)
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

--- Dokunuşları bekletir (true) ya da yeniden dinler (false): Terminalim yakın bakışında durak kartı açılmaz.
function MapPicker.setSuspended(value: boolean)
	suspended = value
	press = nil
end

function MapPicker.isEnabled(): boolean
	return active
end

--- Açıkken imlecin altındaki durak (seçili olanlar hariç), yoksa nil.
function MapPicker.hovered(): string?
	return hoverId
end

--- Bilgi kartı açık durağın çevresinde ince koyu halka (nil kaldırır).
function MapPicker.setFocus(stopId: string?)
	if stopId == focusId then
		return
	end
	focusId = stopId
	show(focusMarker, stopId)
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
	hoverMarker = makeMarker("Imlec", Style.map.ink, nil, HOVER_SCALE)
	focusMarker = makeMarker("Odak", Style.map.ink, nil, HOVER_SCALE)
	focusId = nil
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
	discard(focusMarker)
	markerA, markerB, hoverMarker, focusMarker = nil, nil, nil, nil
	focusId = nil
	local folder = root
	if folder then
		folder:Destroy()
	end
	root = nil
end

return MapPicker
