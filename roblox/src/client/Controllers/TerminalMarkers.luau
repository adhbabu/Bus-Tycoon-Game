--!strict
-- Haritadaki terminal işaretleri (şehirde ve dünya haritasında): her terminalin (Controllers/TerminalView.models)
-- üstünde ekranda hep aynı boyda kalan küçük rozet. Beyaz yuvarlak rozetin içinde terminal simgesi (Ui/TerminalGlyph),
-- çevresinde sahibin renginde halka:
--   kendi terminalin : 44 px, 4 px halka (seçtiğin ya da otomatik renk), altında "Terminalim" yazısı
--   başka şirketin   : 38 px, 3 px halka (sahibin rengi)
--   boş terminal     : 34 px, soluk gri ince halka, dokunulmaz
-- Dokunma alanı en az 48 px. Kendi rozetine dokunmak yakın bakışı ve Terminalim panelini açar, başkasınınkine
-- dokunmak aynı yakın bakışı yalnız okunur kartla (TerminalView.enter).
-- Rozetler her şeyin üstünde çizilir (AlwaysOnTop), ışıktan etkilenmez; kamera yakınken (HIDE_DISTANCE; bina zaten
-- görünür), yakın bakışta, hat seçimi sürerken ve oyuncu kendi şehrinde oynamıyorken gizlidir. Yakındaki durak
-- simgesini (üstündeki adıyla ve sağındaki bekleyen noktalarıyla) örtmesin diye rozet ekranda kenara kayar.
-- Etkileşimli BillboardGui'ler PlayerGui'dedir ("TerminalIsareti<n>"); yerleri istemcinin görünmez çapa parçalarıdır
-- (workspace.TerminalCapalari): modelin PrimaryPart'ı sonradan değişse de SYNC aralığıyla izlenir.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local Components = require(Ui.Components)
local LinePicker = require(Ui.LinePicker)
local Sfx = require(Ui.Sfx)
local Signal = require(Ui.Signal)
local TerminalGlyph = require(Ui.TerminalGlyph)
local Text = require(Ui.Text)
local Theme = require(Ui.Theme)

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)
local TerminalView = require(script.Parent.TerminalView)

type Kind = "own" | "other" | "empty"

type Marker = {
	index: number,
	anchor: Part,
	gui: BillboardGui,
	button: TextButton,
	badge: Frame,
	ring: UIStroke,
	glyph: Frame,
	caption: TextButton,
	kind: Kind?,
	near: { Vector3 }, -- yakındaki durakların yeri (rozet bunları örtmez)
}

local TerminalMarkers = {}

local WORLD = City.IS_WORLD
local FOLDER = "TerminalCapalari"
local PREFIX = "TerminalIsareti"
local OWN_SIZE, OTHER_SIZE, EMPTY_SIZE = 44, 38, 34
local OWN_RING, OTHER_RING, EMPTY_RING = 4, 3, 2
local TOUCH = 48 -- dokunma alanı (px)
local CAPTION_WIDTH, CAPTION_HEIGHT, CAPTION_GAP = 100, 24, 3
local CANVAS = Vector2.new(CAPTION_WIDTH, TOUCH + CAPTION_GAP + CAPTION_HEIGHT) -- rozetin tuvali (px)
-- tuvalin ortası çapada olsun diye değil, rozetin ortası çapada olsun diye tuval aşağı kayar
local BASE_OFFSET = Vector2.new(0, -(CANVAS.Y / 2 - TOUCH / 2) / CANVAS.Y)
local HIDE_DISTANCE = if WORLD then 700 else 260 -- kamera bundan yakınsa rozetler gizli (stud)
local NEAR_RADIUS = if WORLD then 4000 else 400 -- rozetin kaçındığı duraklar bu yarıçapta aranır (stud)
local NEAR_COUNT = 6
local LABEL_ABOVE = 36 -- durak adının durak simgesinin üstünde kapladığı yükseklik (px)
local DOTS_RIGHT = 44 -- bekleyen yolcu noktalarının simgenin sağında kapladığı genişlik (px)
local CLEAR = 4 -- rozet ile durak arasında en az boşluk (px)
local MAX_SHIFT = 90 -- rozet en çok bu kadar kayar (px)
local SYNC = 0.5 -- terminal listesi ve sahipler bu aralıkla okunur (sn)
local AVOID = 0.1 -- durak kaçınması bu aralıkla hesaplanır (sn)
local EMPTY_COLOR = Theme.Colors.strokeStrong

local markers: { [number]: Marker } = {}
local folder: Folder? = nil
local playerGui: Instance? = nil
local connections: { RBXScriptConnection } = {}
local subscriptions: { Signal.Connection } = {}
local syncClock = 0
local avoidClock = 0

-- ---------------------------------------------------------------- rozet

local function nearStops(position: Vector3): { Vector3 }
	local list: { { position: Vector3, distance: number } } = {}
	for _, stop in Store.stops do
		local dx, dz = stop.x - position.X, stop.z - position.Z
		local distance = dx * dx + dz * dz
		if distance <= NEAR_RADIUS * NEAR_RADIUS then
			table.insert(list, { position = Vector3.new(stop.x, City.ROAD_Y, stop.z), distance = distance })
		end
	end
	table.sort(list, function(a, b)
		return a.distance < b.distance
	end)
	local result: { Vector3 } = {}
	for index = 1, math.min(NEAR_COUNT, #list) do
		table.insert(result, list[index].position)
	end
	return result
end

local function build(index: number, position: Vector3): Marker
	local root = folder :: Folder
	local anchor = Instance.new("Part")
	anchor.Name = `Terminal{index}`
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.Position = position
	anchor.Parent = root

	local gui = Instance.new("BillboardGui")
	gui.Name = `{PREFIX}{index}`
	gui.Adornee = anchor
	gui.Size = UDim2.fromOffset(CANVAS.X, CANVAS.Y)
	gui.SizeOffset = BASE_OFFSET
	gui.AlwaysOnTop = true -- binalar ve yazılar rozeti örtmesin
	gui.LightInfluence = 0
	gui.MaxDistance = 1e7
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Active = true
	gui.Enabled = false

	-- dokunma alanı (rozetten büyük, en az 48 px); boş terminalde dokunulmaz
	local button = Instance.new("TextButton")
	button.Name = "Rozet"
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.BorderSizePixel = 0
	button.Text = ""
	button.AnchorPoint = Vector2.new(0.5, 0)
	button.Position = UDim2.fromScale(0.5, 0)
	button.Size = UDim2.fromOffset(TOUCH, TOUCH)
	button.Parent = gui

	local badge = Instance.new("Frame")
	badge.Name = "Daire"
	badge.BackgroundColor3 = Theme.Colors.cream
	badge.BorderSizePixel = 0
	badge.AnchorPoint = Vector2.new(0.5, 0.5)
	badge.Position = UDim2.fromScale(0.5, 0.5)
	badge.Size = UDim2.fromOffset(OTHER_SIZE, OTHER_SIZE)
	Components.corner(badge, UDim.new(1, 0))
	local ring = Components.stroke(badge, OTHER_RING, Theme.Colors.textSoft)
	badge.Parent = button
	local glyph = TerminalGlyph.new(Theme.Colors.text, Theme.Colors.cream)
	glyph.Size = UDim2.fromScale(0.6, 0.6)
	glyph.Parent = badge

	-- "Terminalim" yazısı (yalnız kendi terminalinde)
	local caption = Instance.new("TextButton")
	caption.Name = "Yazi"
	caption.AutoButtonColor = false
	caption.BackgroundColor3 = Theme.Colors.cream
	caption.BorderSizePixel = 0
	caption.AnchorPoint = Vector2.new(0.5, 0)
	caption.Position = UDim2.new(0.5, 0, 0, TOUCH + CAPTION_GAP)
	caption.Size = UDim2.fromOffset(CAPTION_WIDTH - 8, CAPTION_HEIGHT)
	caption.Font = Theme.Fonts.bold
	caption.TextSize = 13
	caption.TextColor3 = Theme.Colors.text
	caption.Text = Text.Terminal.marker
	caption.Visible = false
	Components.corner(caption, UDim.new(1, 0))
	Components.stroke(caption)
	caption.Parent = gui

	local function open()
		Sfx.play("tap")
		TerminalView.enter(index)
	end
	button.Activated:Connect(open)
	caption.Activated:Connect(open)

	gui.Parent = playerGui
	return {
		index = index,
		anchor = anchor,
		gui = gui,
		button = button,
		badge = badge,
		ring = ring,
		glyph = glyph,
		caption = caption,
		kind = nil,
		near = nearStops(position),
	}
end

local function discard(marker: Marker)
	marker.gui:Destroy()
	marker.anchor:Destroy()
end

-- Rozeti terminalin sahibine göre boyar (kendi / başka / boş)
local function paint(marker: Marker, kind: Kind, color: Color3?)
	marker.kind = kind
	local size = if kind == "own" then OWN_SIZE elseif kind == "other" then OTHER_SIZE else EMPTY_SIZE
	marker.badge.Size = UDim2.fromOffset(size, size)
	marker.caption.Visible = kind == "own"
	marker.button.Active = kind ~= "empty"
	if kind == "empty" then
		marker.badge.BackgroundTransparency = 0.25
		marker.ring.Color = EMPTY_COLOR
		marker.ring.Thickness = EMPTY_RING
		marker.ring.Transparency = 0.2
		Components.paintGlyph(marker.glyph, Theme.Colors.textSoft, Theme.Colors.cream)
	else
		marker.badge.BackgroundTransparency = 0
		marker.ring.Color = color or Theme.Colors.textSoft
		marker.ring.Thickness = if kind == "own" then OWN_RING else OTHER_RING
		marker.ring.Transparency = 0
		Components.paintGlyph(marker.glyph, Theme.Colors.text, Theme.Colors.cream)
	end
end

-- ---------------------------------------------------------------- eşitleme

-- Terminal listesini ve sahipleri okur: yeni terminale rozet, kalkana silme, sahip ve renk değişimi
local function sync()
	if not folder then
		return
	end
	local seen: { [number]: boolean } = {}
	for index, model in TerminalView.models() do
		seen[index] = true
		local info = TerminalView.describe(index, model)
		local marker = markers[index]
		if not marker then
			marker = build(index, info.position)
			markers[index] = marker
		elseif (marker.anchor.Position - info.position).Magnitude > 0.5 then
			marker.anchor.Position = info.position
			marker.near = nearStops(info.position)
		end
		local kind: Kind = if info.own then "own" elseif info.owned then "other" else "empty"
		paint(marker, kind, info.color)
	end
	for index, marker in markers do
		if not seen[index] then
			discard(marker)
			markers[index] = nil
		end
	end
end

-- Rozetler görünsün mü (hepsi birlikte)
local function shown(): boolean
	return Store.playing(Store.get())
		and not TerminalView.isActive()
		and not LinePicker.isActive()
		and Camera.distance() >= HIDE_DISTANCE
end

-- Rozet yakındaki durak simgesini (adı üstünde, bekleyen noktaları sağında) örtüyorsa ekranda kenara kayar: aşağı,
-- sola, sağa ya da yukarı; en kısa kayma seçilir (yukarı ve sağ biraz daha az tercih edilir: ad ve noktalar orada)
local function avoid(marker: Marker, camera: Camera)
	local centre, onScreen = camera:WorldToViewportPoint(marker.anchor.Position)
	if not onScreen or #marker.near == 0 then
		marker.gui.SizeOffset = BASE_OFFSET
		return
	end
	local height = camera.ViewportSize.Y
	local perPixel = 2 * Camera.distance() * math.tan(math.rad(camera.FieldOfView) / 2) / math.max(height, 1)
	local radius = Style.stopSize(Camera.distance(), WORLD) / 2 / math.max(perPixel, 1e-3)
	local half = (if marker.kind == "own" then OWN_SIZE else OTHER_SIZE) / 2 + CLEAR
	local below = if marker.kind == "own" then CAPTION_GAP + CAPTION_HEIGHT else 0
	local shiftX, shiftY = 0, 0
	for _, stop in marker.near do
		local point, visible = camera:WorldToViewportPoint(stop)
		if visible then
			local x, y = centre.X + shiftX, centre.Y + shiftY
			local left, right = point.X - radius - CLEAR, point.X + radius + DOTS_RIGHT
			local top, bottom = point.Y - radius - LABEL_ABOVE, point.Y + radius + CLEAR
			local overlaps = x + half > left and x - half < right and y + half + below > top and y - half < bottom
			if overlaps then
				local options = {
					{ dx = 0, dy = bottom - (y - half), weight = 1 }, -- aşağı
					{ dx = left - (x + half), dy = 0, weight = 1 }, -- sola
					{ dx = right - (x - half), dy = 0, weight = 1.3 }, -- sağa
					{ dx = 0, dy = top - (y + half + below), weight = 1.5 }, -- yukarı
				}
				local best = options[1]
				local bestCost = math.huge
				for _, option in options do
					local cost = (math.abs(option.dx) + math.abs(option.dy)) * option.weight
					if cost < bestCost then
						best, bestCost = option, cost
					end
				end
				shiftX += best.dx
				shiftY += best.dy
			end
		end
	end
	shiftX = math.clamp(shiftX, -MAX_SHIFT, MAX_SHIFT)
	shiftY = math.clamp(shiftY, -MAX_SHIFT, MAX_SHIFT)
	-- SizeOffset tuval boyu biriminde; y yukarı artı (ekranda aşağı kayma eksi)
	marker.gui.SizeOffset = BASE_OFFSET + Vector2.new(shiftX / CANVAS.X, -shiftY / CANVAS.Y)
end

local function onHeartbeat(dt: number)
	syncClock += dt
	if syncClock >= SYNC then
		syncClock = 0
		sync()
	end
	local visible = shown()
	for _, marker in markers do
		if marker.gui.Enabled ~= visible then
			marker.gui.Enabled = visible
		end
	end
	avoidClock += dt
	if visible and avoidClock >= AVOID then
		avoidClock = 0
		local camera = Workspace.CurrentCamera
		if camera then
			for _, marker in markers do
				avoid(marker, camera)
			end
		end
	end
end

--- Numaralı terminalin rozeti (BillboardGui; yoksa nil). Denemeler ve Ui okur.
function TerminalMarkers.marker(index: number): BillboardGui?
	local marker = markers[index]
	return if marker then marker.gui else nil
end

--- Rozetin türü: "own" | "other" | "empty" (rozet yoksa nil).
function TerminalMarkers.kind(index: number): string?
	local marker = markers[index]
	return if marker then marker.kind else nil
end

--- Rozetleri hemen yeniden okur (sahip ya da renk değişince beklemeden).
function TerminalMarkers.refresh()
	sync()
	onHeartbeat(0)
end

function TerminalMarkers.init()
	local old = Workspace:FindFirstChild(FOLDER)
	if old then
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = FOLDER
	root.Parent = Workspace
	folder = root
	playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function TerminalMarkers.start()
	sync()
	table.insert(
		subscriptions,
		Store.changed.connect(function(_state: Types.PlayerState)
			sync() -- kendi rengin ya da garajın değişti
		end)
	)
	table.insert(
		subscriptions,
		TerminalView.changed.connect(function(_active: boolean)
			onHeartbeat(0)
		end)
	)
	table.insert(connections, RunService.Heartbeat:Connect(onHeartbeat))
end

function TerminalMarkers.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, subscription in subscriptions do
		subscription.disconnect()
	end
	table.clear(subscriptions)
	for _, marker in markers do
		discard(marker)
	end
	table.clear(markers)
	local root = folder
	if root then
		root:Destroy()
	end
	folder = nil
end

return TerminalMarkers
