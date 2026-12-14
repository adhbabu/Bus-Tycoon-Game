--!strict
-- Kamera: kuş bakışı 3B harita kamerası (oyuncunun karakteri yok). Dar görüş açısı ve dik eğim: harita bir
-- çizim gibi düz görünür. Durum: yerdeki odak noktası (x, z), dönüş (yaw), eğim (pitch, 50°–89°) ve uzaklık
-- (120–6800 stud; açı ve uzaklıklar Shared.Style'dan); hepsi hedefe üstel yumuşatmayla yaklaşır (RenderStepped).
-- Yakınlaştırma çarpanla (üstel) çalışır: geniş uzaklık aralığında her adım ekranda aynı oranda büyütür.
-- Masaüstü: WASD/ok tuşları kaydırır, tekerlek imlecin altına yakınlaşır, sağ tuşla sürükleme döndürür ve eğer,
-- sol tuşla sürükleme haritayı tutup çeker (imlecin altındaki yer imleçle gelir), Q/E döndürür, +/− yakınlaştırır.
-- Dokunmatik: tek parmak haritayı sürükler; iki parmak yakınlaştırır, döndürür ve kaydırır.
-- Oyun kolu: sol çubuk kaydırır, sağ çubuk döndürür/eğer, tetikler yakınlaştırır.
-- Arayüzün yuttuğu girdi (gameProcessed) sayılmaz; yazı kutusu odaktayken tuşlar haritayı oynatmaz.
-- İlk garajlı State'te kamera oyuncunun garajına atlar (süzülmeden); ondan önce şehir merkezine (Boğaz) bakar.
-- Kenar: odak harita sınırına, ekranda görünen yarı genişliğin (yakınlık, eğim, dönüş ve ekran oranına göre)
-- EDGE_VIEW_SHARE katı kadar yaklaşabilir; uzaklaştıkça odak merkeze çekilir. Ekranın kenar dışına taşan küçük
-- payı istemcinin kenar halkası (Controllers/Backdrop) doldurur: haritanın ham köşesi hiçbir görünümde çıkmaz.
-- Alan derinliği (bulanıklık) yok: düz harita her yakınlıkta keskin kalır; eski sürümden kalan efekt silinir.
-- Yakın bakış (Camera.orbit; Terminalim): kamera ORBIT_SECONDS içinde yumuşak (girişi ve çıkışı yavaş) bir geçişle
-- bir yapının çevresine iner: eğim ORBIT_PITCH, uzaklık yapı görünen alana sığacak kadar (ORBIT_MIN..ORBIT_MAX).
-- Görünen alan, paneli bırakan ekran parçasıdır: yapı o parçanın ortasında durur (dönüşte de). Yakın bakışta tek
-- parmak / sol tuş sürüklemesi yapının çevresinde döndürür ve eğer, iki parmak ve tekerlek yakınlaştırır (yapının
-- sığdığı uzaklığın 0,6–2 katı), kaydırma yapının ORBIT_SLACK yakınında kalır. Camera.leaveOrbit önceki görünüme aynı
-- geçişle döner; yakın bakışta focusOn/home çağrılırsa yakın bakış biter (orbitEnded ateşlenir).

local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Signal = require(script.Parent.Parent.Ui.Signal)
local Store = require(script.Parent.Store)

local Camera = {}

type View = { x: number, z: number, yaw: number, pitch: number, distance: number }
type Touch = { x: number, y: number }

local Key = Enum.KeyCode
local InputType = Enum.UserInputType

local FIELD_OF_VIEW = Style.CAMERA_FOV
local MIN_PITCH = math.rad(Style.CAMERA_PITCH_MIN)
local MAX_PITCH = math.rad(Style.CAMERA_PITCH_MAX)
local DEFAULT_PITCH = math.rad(Style.CAMERA_PITCH)
-- dünya haritası (şehirlerarası) çok daha geniş: uzaklıklar ayrı
local WORLD = City.IS_WORLD
local MIN_DISTANCE = if WORLD then Style.WORLD_CAMERA_DISTANCE_MIN else Style.CAMERA_DISTANCE_MIN
local MAX_DISTANCE = if WORLD then Style.WORLD_CAMERA_DISTANCE_MAX else Style.CAMERA_DISTANCE_MAX
local DEFAULT_DISTANCE = if WORLD then Style.WORLD_CAMERA_DISTANCE_DEFAULT else Style.CAMERA_DISTANCE_DEFAULT
local HOME_DISTANCE = if WORLD then Style.WORLD_CAMERA_DISTANCE_HOME else Style.CAMERA_DISTANCE_HOME -- garaja bakarken
local EDGE_MARGIN = 40 -- odak, harita kenarına bundan çok yaklaşmaz (en yakın görünümde de)
local EDGE_VIEW_SHARE = 0.8 -- … ve görünen yarı genişliğin bu katından çok (ekranın en çok %10'u harita dışı)
local HALF_VIEW = math.tan(math.rad(Style.CAMERA_FOV / 2))
local DEFAULT_ASPECT = 16 / 9
local SMOOTHING = 10 -- üstel yumuşatma hızı (1/sn)
local PAN_SPEED = 0.42 -- tuşla kaydırma: saniyede uzaklığın bu katı (dar açıda ≈ saniyede bir ekran boyu)
local TURN_SPEED = 1.6 -- Q/E ve sağ çubuk: radyan/sn
local TILT_SPEED = 0.9 -- sağ çubuk: radyan/sn
local KEY_ZOOM_SPEED = 1.6 -- +/− ve tetikler: saniyede üstel yakınlaşma (bütün aralık ~2,5 sn)
local WHEEL_STEP = 0.82 -- tekerlek çentiği başına uzaklık çarpanı (bütün aralık ~20 çentik)
local ROTATE_SENSITIVITY = 0.006 -- sağ tuş: piksel başına radyan
local TILT_SENSITIVITY = 0.004
local DRAG_START = 6 -- sol tuş bu kadar piksel oynamadan harita çekilmez (tıklama haritayı kaydırmasın)
local MAX_GRAB = 0.6 -- tek olayda en çok uzaklığın bu katı kadar çekilir (ufka yakın tutuş sıçratmasın)
local PINCH_MIN = 8 -- iki parmak arası bundan kısaysa (piksel) açı ve oran güvenilmez
local STICK_DEADZONE = 0.18
local ORBIT_SECONDS = 0.7 -- yakın bakışa giriş ve çıkış geçişi
local ORBIT_PITCH = math.rad(40)
local ORBIT_MIN_PITCH = math.rad(25)
local ORBIT_MAX_PITCH = math.rad(65)
local ORBIT_MIN = if WORLD then 120 else 70 -- yakın bakış uzaklığının mutlak sınırları (stud)
local ORBIT_MAX = if WORLD then 700 else 420
local ORBIT_ZOOM_IN = 0.6 -- oyuncu yapının sığdığı uzaklığın bu katına dek yaklaşabilir…
local ORBIT_ZOOM_OUT = 2 -- … ve bu katına dek uzaklaşabilir
local ORBIT_SLACK = if WORLD then 60 else 25 -- kaydırma yapının en çok bu kadar yanına gider (stud)
local OLD_BLUR = "MapTiltShift" -- eski sürümün alan derinliği efekti (varsa silinir)

-- hedef (girdi bunu değiştirir) ve görünen (her kare hedefe yaklaşır) durum
local goal: View = { x = 0, z = 0, yaw = 0, pitch = DEFAULT_PITCH, distance = DEFAULT_DISTANCE }
local view: View = table.clone(goal)

-- Yakın bakış (Camera.orbit): yapının yeri, görünen alanın ekran ortasına göre kayması (ekran oranı), oyuncunun
-- kaydırması ve yakınlaşma sınırları
type Orbit = {
	x: number,
	z: number,
	offset: () -> (number, number), -- görünen alanın ortası − ekran ortası (genişlik ve yükseklik oranı; sağ/aşağı +)
	panX: number,
	panZ: number,
	minDistance: number,
	maxDistance: number,
}
-- Zamanlı geçiş: görünen durum `from`dan hedefe ORBIT_SECONDS içinde yumuşakça gider (sonra olağan yumuşatma)
type Transition = { from: View, elapsed: number, duration: number }
local orbit: Orbit? = nil
local saved: View? = nil -- yakın bakıştan önceki hedef görünüm (dönüşte geri gelir)
local transition: Transition? = nil

--- Yakın bakış dışarıdan bitti (focusOn / home çağrıldı): Controllers/TerminalView paneli kapatır.
local orbitEnded: Signal.Signal<()> = Signal.new()
Camera.orbitEnded = orbitEnded

local connections: { RBXScriptConnection } = {}
local storeConnection: Signal.Connection? = nil
local homed = false -- garaja ilk atlayış yapıldı mı

local held: { [Enum.KeyCode]: boolean } = {}
local panning = false -- sol tuş harita üstünde basıldı
local panMoved = false -- eşik aşıldı: harita çekiliyor
local panStartX, panStartY = 0, 0
local panLastX, panLastY = 0, 0
local rotating = false -- sağ tuş basılı
local mouseX, mouseY = 0, 0 -- son fare konumu (kilitli değilken fark buradan hesaplanır)

local touches: { [InputObject]: Touch } = {}
local touchCount = 0

local stickX, stickY, stickTurn, stickTilt = 0, 0, 0, 0
local triggerIn, triggerOut = 0, 0

-- radyan farkını [-π, π) aralığına çeker
local function wrapAngle(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

-- Hedef görünümde odağın harita kenarına en çok yaklaşabileceği pay (x, z): ekranın yerde kapladığı yarı genişlik
-- (yatay: uzaklık × tan(FOV/2) × oran; dikey: eğimle uzar) dönüşe göre eksenlere dağıtılır.
local function edgeMargins(): (number, number)
	local camera = workspace.CurrentCamera
	local aspect = DEFAULT_ASPECT
	if camera then
		local size = camera.ViewportSize
		if size.X > 0 and size.Y > 0 then
			aspect = math.clamp(size.X / size.Y, 0.5, 2.6)
		end
	end
	local across = goal.distance * HALF_VIEW * aspect
	local along = goal.distance * HALF_VIEW / math.max(math.sin(goal.pitch), 0.2)
	local cosYaw, sinYaw = math.abs(math.cos(goal.yaw)), math.abs(math.sin(goal.yaw))
	local marginX = math.max(EDGE_MARGIN, EDGE_VIEW_SHARE * (cosYaw * across + sinYaw * along))
	local marginZ = math.max(EDGE_MARGIN, EDGE_VIEW_SHARE * (sinYaw * across + cosYaw * along))
	return marginX, marginZ
end

local function clampAxis(value: number, low: number, high: number, margin: number): number
	local first, last = low + margin, high - margin
	if first > last then
		return (low + high) / 2 -- görünüm haritadan geniş: o eksende ortada kalır
	end
	return math.clamp(value, first, last)
end

local function clampFocus(x: number, z: number): (number, number)
	if orbit then
		return x, z -- yakın bakışta odak yapıya bağlı (orbitFocus); harita kenarı payı uygulanmaz
	end
	local marginX, marginZ = edgeMargins()
	return clampAxis(x, City.MIN_X, City.MAX_X, marginX), clampAxis(z, City.MIN_Z, City.MAX_Z, marginZ)
end

-- Görüntü noktasından (inset dahil koordinat) geçen ışının zemine (Y = 0) değdiği yer
local function groundAtViewport(viewportX: number, viewportY: number): Vector3?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local ray = camera:ViewportPointToRay(viewportX, viewportY)
	local origin, direction = ray.Origin, ray.Direction
	if direction.Y > -0.02 then
		return nil -- ufka ya da göğe bakıyor
	end
	local t = (City.GROUND_Y - origin.Y) / direction.Y
	if t <= 0 then
		return nil
	end
	return Vector3.new(origin.X + direction.X * t, City.GROUND_Y, origin.Z + direction.Z * t)
end

-- Girdi nesnesinin konumu (InputObject.Position: üst çubuk payı düşülmüş) → zemindeki nokta
local function groundAtScreen(screenX: number, screenY: number): Vector3?
	local inset = GuiService:GetGuiInset()
	return groundAtViewport(screenX + inset.X, screenY + inset.Y)
end

-- Yakın bakışta kaydırma: yapının çevresinde ORBIT_SLACK yarıçaplı daire içinde kalır
local function orbitPan(state: Orbit, dx: number, dz: number)
	local x, z = state.panX + dx, state.panZ + dz
	local length = math.sqrt(x * x + z * z)
	if length > ORBIT_SLACK then
		x, z = x / length * ORBIT_SLACK, z / length * ORBIT_SLACK
	end
	state.panX, state.panZ = x, z
end

-- Odağı (hedef ve görünen birlikte) kaydırır: sürükleme gecikmesiz olsun
local function shift(dx: number, dz: number)
	local state = orbit
	if state then
		orbitPan(state, dx, dz)
		return
	end
	local x, z = clampFocus(goal.x + dx, goal.z + dz)
	view.x += x - goal.x
	view.z += z - goal.z
	goal.x, goal.z = x, z
end

-- Haritayı tutup çeker: (fromX, fromY) ekran noktasının altındaki yer (toX, toY) noktasının altına gelir.
-- İki ışın da aynı kamera karesinden hesaplanır; fark kameranın ötelenmesinden bağımsızdır.
local function grab(fromX: number, fromY: number, toX: number, toY: number)
	local from = groundAtScreen(fromX, fromY)
	local to = groundAtScreen(toX, toY)
	if not from or not to then
		return
	end
	local dx, dz = from.X - to.X, from.Z - to.Z
	local length = math.sqrt(dx * dx + dz * dz)
	local limit = view.distance * MAX_GRAB
	if length > limit then
		dx, dz = dx / length * limit, dz / length * limit
	end
	shift(dx, dz)
end

-- Uzaklığı çarpar; anchor verilirse o yer noktası ekranda yerinde kalır (imlecin altına yakınlaşma)
local function zoomAt(factor: number, anchor: Vector3?)
	local before = goal.distance
	local state = orbit
	local low = if state then state.minDistance else MIN_DISTANCE
	local high = if state then state.maxDistance else MAX_DISTANCE
	local after = math.clamp(before * factor, low, high)
	if after == before then
		return
	end
	goal.distance = after
	if anchor and not state then -- yakın bakışta yapı ortada kalır
		local ratio = after / before
		local x = anchor.X + (goal.x - anchor.X) * ratio
		local z = anchor.Z + (goal.z - anchor.Z) * ratio
		goal.x, goal.z = clampFocus(x, z)
	end
end

-- Görünen durumu kameraya yazar. yaw = 0: kamera odağın güneyinde, kuzeye bakar (kuzey ekranın üstü).
local function apply(camera: Camera)
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	if camera.FieldOfView ~= FIELD_OF_VIEW then
		camera.FieldOfView = FIELD_OF_VIEW
	end
	local flat = math.cos(view.pitch) * view.distance
	local height = math.sin(view.pitch) * view.distance
	local target = Vector3.new(view.x, City.GROUND_Y, view.z)
	local eye = target + Vector3.new(math.sin(view.yaw) * flat, height, math.cos(view.yaw) * flat)
	camera.CFrame = CFrame.lookAt(eye, target)
	camera.Focus = CFrame.new(target)
end

local function snap()
	view.x, view.z = goal.x, goal.z
	view.yaw, view.pitch, view.distance = goal.yaw, goal.pitch, goal.distance
end

-- Kamera örneği değişirse (ya da ilk kez) betikle yönetilen kameraya çevirir
local function bindCamera()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = FIELD_OF_VIEW
	apply(camera)
end

local function pressed(first: Enum.KeyCode, second: Enum.KeyCode): number
	return if held[first] or held[second] then 1 else 0
end

local function deadzone(value: number): number
	return if math.abs(value) < STICK_DEADZONE then 0 else value
end

local function releaseAll()
	table.clear(held)
	table.clear(touches)
	touchCount = 0
	panning, panMoved = false, false
	stickX, stickY, stickTurn, stickTilt = 0, 0, 0, 0
	triggerIn, triggerOut = 0, 0
	if rotating then
		rotating = false
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
end

-- Bitişi kaçmış dokunuşları düşürür (ör. pencere arkaya alınınca): hayalet parmak sürüklemeyi bozmasın
local function pruneTouches()
	local stale: { InputObject } = {}
	for object in touches do
		local state = object.UserInputState
		if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			table.insert(stale, object)
		end
	end
	for _, object in stale do
		touches[object] = nil
		touchCount -= 1
	end
end

local function otherTouch(input: InputObject): Touch?
	for object, touch in touches do
		if object ~= input then
			return touch
		end
	end
	return nil
end

-- Eğim sınırları (yakın bakışta daha dar)
local function pitchLimits(): (number, number)
	if orbit then
		return ORBIT_MIN_PITCH, ORBIT_MAX_PITCH
	end
	return MIN_PITCH, MAX_PITCH
end

-- Sürükleme farkıyla döndürür ve eğer (piksel)
local function dragTurn(dx: number, dy: number)
	local low, high = pitchLimits()
	goal.yaw -= dx * ROTATE_SENSITIVITY
	goal.pitch = math.clamp(goal.pitch + dy * TILT_SENSITIVITY, low, high)
end

local function onMouseMoved(input: InputObject)
	local x, y = input.Position.X, input.Position.Y
	if rotating then
		-- fare kilitliyken konum değişmez, fark Delta'dan gelir; kilit tutmadıysa konum farkı kullanılır
		local dx, dy = input.Delta.X, input.Delta.Y
		if dx == 0 and dy == 0 then
			dx, dy = x - mouseX, y - mouseY
		end
		dragTurn(dx, dy)
	elseif panning then
		if not panMoved then
			local movedX, movedY = x - panStartX, y - panStartY
			panMoved = movedX * movedX + movedY * movedY >= DRAG_START * DRAG_START
		end
		if panMoved then
			if orbit then
				dragTurn(x - panLastX, y - panLastY) -- yakın bakışta sürükleme yapının çevresinde döndürür
			else
				grab(panLastX, panLastY, x, y)
			end
			panLastX, panLastY = x, y
		end
	end
	mouseX, mouseY = x, y
end

local function onTouchMoved(input: InputObject)
	local touch = touches[input]
	if not touch then
		return
	end
	local x, y = input.Position.X, input.Position.Y
	local oldX, oldY = touch.x, touch.y
	touch.x, touch.y = x, y
	local other = if touchCount >= 2 then otherTouch(input) else nil
	if not other then
		if orbit then
			dragTurn(x - oldX, y - oldY) -- yakın bakışta tek parmak yapının çevresinde döndürür
		else
			grab(oldX, oldY, x, y)
		end
		return
	end
	-- iki parmak: orta nokta haritayı çeker, açıklık yakınlaştırır, burulma döndürür
	local beforeX, beforeY = oldX - other.x, oldY - other.y
	local afterX, afterY = x - other.x, y - other.y
	local beforeLength = math.sqrt(beforeX * beforeX + beforeY * beforeY)
	local afterLength = math.sqrt(afterX * afterX + afterY * afterY)
	local centreX, centreY = (x + other.x) / 2, (y + other.y) / 2
	if beforeLength > PINCH_MIN and afterLength > PINCH_MIN then
		zoomAt(beforeLength / afterLength, groundAtScreen(centreX, centreY))
		goal.yaw += wrapAngle(math.atan2(afterY, afterX) - math.atan2(beforeY, beforeX))
	end
	grab((oldX + other.x) / 2, (oldY + other.y) / 2, centreX, centreY)
end

local function onGamepad(input: InputObject, active: boolean)
	local code = input.KeyCode
	local position = input.Position
	if code == Key.Thumbstick1 then
		stickX = if active then deadzone(position.X) else 0
		stickY = if active then deadzone(position.Y) else 0
	elseif code == Key.Thumbstick2 then
		stickTurn = if active then deadzone(position.X) else 0
		stickTilt = if active then deadzone(position.Y) else 0
	elseif code == Key.ButtonR2 then
		triggerIn = if active then position.Z else 0
	elseif code == Key.ButtonL2 then
		triggerOut = if active then position.Z else 0
	end
end

local function onInputBegan(input: InputObject, processed: boolean)
	local kind = input.UserInputType
	if kind == InputType.Keyboard then
		if not processed and not UserInputService:GetFocusedTextBox() then
			held[input.KeyCode] = true
		end
	elseif kind == InputType.MouseButton1 then
		if not processed then
			panning, panMoved = true, false
			panStartX, panStartY = input.Position.X, input.Position.Y
			panLastX, panLastY = panStartX, panStartY
		end
	elseif kind == InputType.MouseButton2 then
		if not processed then
			rotating = true
			mouseX, mouseY = input.Position.X, input.Position.Y
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
		end
	elseif kind == InputType.Touch then
		pruneTouches()
		if not processed and not touches[input] then
			touches[input] = { x = input.Position.X, y = input.Position.Y }
			touchCount += 1
		end
	end
end

local function onInputChanged(input: InputObject, processed: boolean)
	local kind = input.UserInputType
	if kind == InputType.MouseWheel then
		if not processed then
			local mouse = UserInputService:GetMouseLocation()
			zoomAt(WHEEL_STEP ^ input.Position.Z, groundAtViewport(mouse.X, mouse.Y))
		end
	elseif kind == InputType.MouseMovement then
		onMouseMoved(input)
	elseif kind == InputType.Touch then
		onTouchMoved(input)
	elseif kind == InputType.Gamepad1 then
		onGamepad(input, true)
	end
end

-- Bırakma olayları arayüz yutsa da işlenir (tuş ya da parmak takılı kalmasın)
local function onInputEnded(input: InputObject, _processed: boolean)
	local kind = input.UserInputType
	if kind == InputType.Keyboard then
		held[input.KeyCode] = nil
	elseif kind == InputType.MouseButton1 then
		panning, panMoved = false, false
	elseif kind == InputType.MouseButton2 then
		if rotating then
			rotating = false
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	elseif kind == InputType.Touch then
		if touches[input] then
			touches[input] = nil
			touchCount -= 1
		end
	elseif kind == InputType.Gamepad1 then
		onGamepad(input, false)
	end
end

-- Ekran oranı (genişlik / yükseklik)
local function aspectRatio(): number
	local camera = workspace.CurrentCamera
	if camera then
		local size = camera.ViewportSize
		if size.X > 0 and size.Y > 0 then
			return size.X / size.Y
		end
	end
	return DEFAULT_ASPECT
end

-- Yakın bakışta odak: yapı (A) görünen alanın ortasına düşsün. Ekranda sağa sx, aşağı sy kayma (odak düzleminde
-- stud) yerde sağ × sx ve geri (kameraya doğru) × sy / sin(eğim) demektir: F = A − sağ × sx + ileri × sy / sin(eğim).
local function orbitFocus(state: Orbit): (number, number)
	local fx, fy = 0, 0
	local ok, a, b = pcall(state.offset)
	if ok and typeof(a) == "number" and typeof(b) == "number" and a == a and b == b then
		fx, fy = math.clamp(a, -0.5, 0.5), math.clamp(b, -0.5, 0.5)
	end
	local height = 2 * goal.distance * HALF_VIEW -- odak düzleminde ekranın yüksekliği (stud)
	local sx = fx * height * aspectRatio()
	local sy = fy * height / math.max(math.sin(goal.pitch), 0.2)
	local sinYaw, cosYaw = math.sin(goal.yaw), math.cos(goal.yaw)
	local x = state.x + state.panX - cosYaw * sx - sinYaw * sy
	local z = state.z + state.panZ + sinYaw * sx - cosYaw * sy
	return x, z
end

local function onRender(dt: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local step = math.min(dt, 0.1)
	if UserInputService:GetFocusedTextBox() then
		table.clear(held) -- yazı yazılırken harita oynamaz
	end

	-- ileri (−sin yaw, −cos yaw), sağ (cos yaw, −sin yaw)
	local forward = pressed(Key.W, Key.Up) - pressed(Key.S, Key.Down) + stickY
	local strafe = pressed(Key.D, Key.Right) - pressed(Key.A, Key.Left) + stickX
	if forward ~= 0 or strafe ~= 0 then
		local speed = goal.distance * PAN_SPEED * step
		local sinYaw, cosYaw = math.sin(view.yaw), math.cos(view.yaw)
		local dx = (cosYaw * strafe - sinYaw * forward) * speed
		local dz = (-sinYaw * strafe - cosYaw * forward) * speed
		local state = orbit
		if state then
			orbitPan(state, dx, dz)
		else
			goal.x, goal.z = clampFocus(goal.x + dx, goal.z + dz)
		end
	end
	local turn = pressed(Key.E, Key.E) - pressed(Key.Q, Key.Q) + stickTurn
	if turn ~= 0 then
		goal.yaw -= turn * TURN_SPEED * step
	end
	if stickTilt ~= 0 then
		local low, high = pitchLimits()
		goal.pitch = math.clamp(goal.pitch + stickTilt * TILT_SPEED * step, low, high)
	end
	local zoom = pressed(Key.Equals, Key.KeypadPlus) - pressed(Key.Minus, Key.KeypadMinus) + triggerIn - triggerOut
	if zoom ~= 0 then
		zoomAt(math.exp(-zoom * KEY_ZOOM_SPEED * step), nil)
	end
	local state = orbit
	if state then
		-- yakın bakış: odak, yapı görünen alanın ortasında kalacak yerde (dönüş ve uzaklıkla değişir)
		goal.x, goal.z = orbitFocus(state)
	else
		-- uzaklaşma, eğme ya da dönüş görünen alanı büyüttüyse odak içeri süzülür (kenar dışı ekranı doldurmasın)
		goal.x, goal.z = clampFocus(goal.x, goal.z)
	end

	local moving = transition
	if moving then
		-- zamanlı geçiş (yakın bakışa giriş ve çıkış): yavaş başlar, yavaş biter; uzaklık oranla değişir
		moving.elapsed += step
		local t = math.clamp(moving.elapsed / moving.duration, 0, 1)
		local e = if t < 0.5 then 2 * t * t else 1 - (-2 * t + 2) ^ 2 / 2
		local from = moving.from
		view.x = from.x + (goal.x - from.x) * e
		view.z = from.z + (goal.z - from.z) * e
		view.yaw = from.yaw + (goal.yaw - from.yaw) * e
		view.pitch = from.pitch + (goal.pitch - from.pitch) * e
		view.distance = from.distance * (goal.distance / from.distance) ^ e
		if t >= 1 then
			transition = nil
		end
	else
		local alpha = 1 - math.exp(-SMOOTHING * step)
		view.x += (goal.x - view.x) * alpha
		view.z += (goal.z - view.z) * alpha
		view.yaw += (goal.yaw - view.yaw) * alpha
		view.pitch += (goal.pitch - view.pitch) * alpha
		view.distance += (goal.distance - view.distance) * alpha
	end
	apply(camera)
end

-- İlk garajlı durumda oyuncunun garajına atlar (bir kez)
local function onState(state: Types.PlayerState)
	if homed or state.garageIndex <= 0 then
		return
	end
	local depot = City.depot(state.garageIndex)
	if not depot then
		return
	end
	homed = true
	goal.distance = HOME_DISTANCE
	goal.x, goal.z = clampFocus(depot.plotX, depot.plotZ) -- kenardaki garajda odak içeride: garaj ekranda kalır
	snap()
	bindCamera()
end

-- Yakın bakışı bırakır: önceki görünümün eğimi ve dönüşü hedef olur (odak ve uzaklığı çağıran verir)
local function dropOrbit(): View?
	if not orbit then
		return nil
	end
	orbit = nil
	local back = saved
	saved = nil
	if back then
		goal.pitch = back.pitch
		goal.yaw = view.yaw + wrapAngle(back.yaw - view.yaw) -- kısa yoldan eski yöne
	end
	panning, panMoved = false, false
	return back
end

--- Yakın bakış: kamera yerdeki (x, z) yapısına ORBIT_SECONDS içinde yumuşakça iner. radius: yapının yarıçapı
--- (stud; görünen alana sığar), offset(): görünen alanın ortasının ekran ortasına göre kayması (genişlik ve
--- yükseklik oranı, sağ/aşağı +), visible(): görünen alanın genişlik ve yükseklik oranı (0..1). Zaten yakın bakıştaysa
--- yeni yapıya geçer (ilk görünüm saklı kalır).
function Camera.orbit(
	x: number,
	z: number,
	radius: number,
	offset: () -> (number, number),
	visible: () -> (number, number)
)
	if x ~= x or z ~= z or radius ~= radius then
		return
	end
	local fw, fh = 1, 1
	local ok, a, b = pcall(visible)
	if ok and typeof(a) == "number" and typeof(b) == "number" and a == a and b == b then
		fw, fh = math.clamp(a, 0.2, 1), math.clamp(b, 0.2, 1)
	end
	local fit = radius / (HALF_VIEW * math.min(fh, aspectRatio() * fw))
	local distance = math.clamp(fit, ORBIT_MIN, ORBIT_MAX)
	if not orbit then
		saved = table.clone(goal)
	end
	orbit = {
		x = x,
		z = z,
		offset = offset,
		panX = 0,
		panZ = 0,
		minDistance = math.max(ORBIT_MIN, math.min(distance, fit * ORBIT_ZOOM_IN)),
		maxDistance = math.min(ORBIT_MAX, math.max(distance, fit * ORBIT_ZOOM_OUT)),
	}
	panning, panMoved = false, false
	goal.distance = distance
	goal.pitch = ORBIT_PITCH
	transition = { from = table.clone(view), elapsed = 0, duration = ORBIT_SECONDS }
end

--- Yakın bakıştan önceki görünüme aynı yumuşak geçişle döner (yakın bakışta değilse bir şey yapmaz).
function Camera.leaveOrbit()
	if not orbit then
		return
	end
	local back = dropOrbit()
	if back then
		goal.distance = back.distance
		goal.x, goal.z = clampFocus(back.x, back.z)
	end
	transition = { from = table.clone(view), elapsed = 0, duration = ORBIT_SECONDS }
end

--- Kamera yakın bakışta mı (Camera.orbit)?
function Camera.isOrbiting(): boolean
	return orbit ~= nil
end

--- Görünümü yerdeki bir noktaya süzdürür; distance verilirse uzaklık da ona gider. Yakın bakıştaysa o biter.
function Camera.focusOn(x: number, z: number, distance: number?)
	if x ~= x or z ~= z then
		return
	end
	local back = dropOrbit()
	if back then
		goal.distance = back.distance
		transition = nil
		orbitEnded.fire()
	end
	if distance and distance == distance then
		goal.distance = math.clamp(distance, MIN_DISTANCE, MAX_DISTANCE)
	end
	goal.x, goal.z = clampFocus(x, z)
end

--- Eve dön: garaj atandıysa garaja, yoksa şehir merkezine; kuzey yukarı, varsayılan eğim.
function Camera.home()
	local state = Store.get()
	local depot = if state and state.garageIndex > 0 then City.depot(state.garageIndex) else nil
	if depot then
		Camera.focusOn(depot.plotX, depot.plotZ, HOME_DISTANCE)
	else
		Camera.focusOn(0, 0, DEFAULT_DISTANCE)
	end
	goal.yaw = view.yaw - wrapAngle(view.yaw) -- en yakın tam tura: kısa yoldan kuzeye döner
	goal.pitch = DEFAULT_PITCH
end

--- Şu anki yakınlaşma uzaklığı (stud): kameradan odak noktasına.
function Camera.distance(): number
	return view.distance
end

--- Kameranın baktığı yer noktası (x, z).
function Camera.focus(): (number, number)
	return view.x, view.z
end

--- Ekran noktasının (InputObject.Position koordinatı) altındaki yer noktası; ufka bakıyorsa nil.
function Camera.groundAt(screenX: number, screenY: number): Vector3?
	return groundAtScreen(screenX, screenY)
end

function Camera.init()
	-- eski sürümün alan derinliği efekti kaldıysa sil: düz harita keskin kalmalı
	local existing = Lighting:FindFirstChild(OLD_BLUR)
	if existing then
		existing:Destroy()
	end
	bindCamera()
end

function Camera.start()
	local current = Store.get()
	if current then
		onState(current)
	end
	storeConnection = Store.changed.connect(onState)
	table.insert(connections, workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera))
	table.insert(connections, UserInputService.InputBegan:Connect(onInputBegan))
	table.insert(connections, UserInputService.InputChanged:Connect(onInputChanged))
	table.insert(connections, UserInputService.InputEnded:Connect(onInputEnded))
	table.insert(connections, UserInputService.WindowFocusReleased:Connect(releaseAll))
	table.insert(connections, RunService.RenderStepped:Connect(onRender))
end

function Camera.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local store = storeConnection
	if store then
		store.disconnect()
	end
	storeConnection = nil
	releaseAll()
end

return Camera
