--!strict
-- Terminalim yakın bakışı: haritadaki terminal işaretine (Controllers/TerminalMarkers) ya da terminal binasına
-- dokununca kamera o terminale yakından iner (Camera.orbit) ve panel açılır (Ui/TerminalPanel): kendi terminalinde
-- düzenleme paneli, başka şirketinkinde yalnız okunur kart. "Haritaya dön", ✕ ya da Esc önceki görünüme döndürür.
-- Yakın bakışta harita düğmeleri, alt çubuk ve bilgi hapı gizlenir (Hud, TerminalView.changed'i dinler); haritaya
-- dokunuşlar durak kartı açmaz (MapPicker.setSuspended). Hat seçimi sürerken (Ui/LinePicker) terminale girilmez.
--
-- Terminaller (sunucunun garaj modelleri): CollectionService etiketi "Terminal" taşıyan modeller ve
-- workspace.City.Depots.Depot<n>; numara "DepotIndex" niteliğinden. Okunan nitelikler (yoksa yedek):
--   OwnerUserId (Systems/Garages; 0 = boş), OwnerName ("" = boş), OwnerColor (sahibin rengi), Level (yoksa binanın
--   ya da avlunun Level'i, kendi terminalinde durumdaki seviye), Style, Decor (virgülle ayrılmış süs anahtarları).
-- Terminalin yeri modelin PrimaryPart'ı (binanın ortası); yoksa modelin merkezi, o da yoksa şehir verisindeki arsa.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local TerminalCatalog = require(Shared:WaitForChild("TerminalCatalog"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local LinePicker = require(Ui.LinePicker)
local Signal = require(Ui.Signal)
local TerminalPanel = require(Ui.TerminalPanel)
local Text = require(Ui.Text)

local Camera = require(script.Parent.Camera)
local MapPicker = require(script.Parent.MapPicker)
local Store = require(script.Parent.Store)

export type Terminal = {
	index: number,
	model: Model?,
	position: Vector3, -- binanın ortası (yerde)
	own: boolean, -- oyuncunun kendi terminali
	owned: boolean, -- bir sahibi var (boş değil)
	name: string, -- tabeladaki ad ("" = bilinmiyor)
	color: Color3?, -- sahibin rengi (kendi terminalinde seçilen ya da otomatik renk)
	level: number,
	style: number,
	decor: { string },
}

local TerminalView = {}

local TAG = "Terminal"
local RADIUS = if City.IS_WORLD then 50 else 28 -- terminalin yarıçapı (stud): yakın bakışta görünen alana sığar
local HIT_MIN = if City.IS_WORLD then 30 else 14 -- binaya dokunma: avludan küçükse en az bu yarıçap (stud)
local REFRESH = 1 -- başka şirketin kartı bu aralıkla yenilenir (sn)
local REFIT_DELAY = 0.25 -- ekran boyu değişince (telefon döndü) kamera bu kadar sonra yeniden sığdırılır (sn)

local changed: Signal.Signal<boolean> = Signal.new()
--- Yakın bakış açıldı (true) ya da kapandı (false).
TerminalView.changed = changed

local LocalPlayer = Players.LocalPlayer
local activeIndex: number? = nil
local activeOwn = false
local mounted = false
local clock = 0
local refitIn: number? = nil -- yeniden sığdırmaya kalan süre (sn; nil = bekleyen yok)
local connections: { RBXScriptConnection } = {}
local subscriptions: { Signal.Connection } = {}

-- ---------------------------------------------------------------- terminalleri okuma

local function indexOf(instance: Instance): number?
	local value = instance:GetAttribute("DepotIndex")
	if typeof(value) == "number" and value == value and value >= 1 and value == math.floor(value) then
		return value
	end
	return nil
end

--- Haritadaki terminal modelleri: numara → model (etiketliler önce, sonra garaj klasörü).
function TerminalView.models(): { [number]: Model }
	local found: { [number]: Model } = {}
	for _, instance in CollectionService:GetTagged(TAG) do
		local index = indexOf(instance)
		if index and instance:IsA("Model") and not found[index] then
			found[index] = instance :: Model
		end
	end
	local city = Workspace:FindFirstChild("City")
	local folder = city and city:FindFirstChild("Depots")
	if folder then
		for _, child in folder:GetChildren() do
			local index = indexOf(child)
			if index and child:IsA("Model") and not found[index] then
				found[index] = child :: Model
			end
		end
	end
	return found
end

--- Numaralı terminalin modeli (yoksa nil).
function TerminalView.find(index: number): Model?
	return TerminalView.models()[index]
end

-- Modelin, PrimaryPart'ının ya da binasının sayı niteliği
local function numberAttribute(model: Model?, name: string): number?
	if not model then
		return nil
	end
	local candidates: { Instance? } = { model, model:FindFirstChild("Building"), model.PrimaryPart }
	for slot = 1, 3 do
		local instance = candidates[slot]
		if instance then
			local value = instance:GetAttribute(name)
			if typeof(value) == "number" and value == value then
				return value
			end
		end
	end
	return nil
end

local function unpackColor(value: number): Color3?
	if value <= 0 then
		return nil
	end
	local n = math.clamp(math.floor(value), 0, 0xFFFFFF)
	return Color3.fromRGB(math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end

--- Terminalin yeri: PrimaryPart (binanın ortası), modelin merkezi ya da şehir verisindeki arsa.
function TerminalView.position(index: number, model: Model?): Vector3
	if model then
		local primary = model.PrimaryPart
		if primary then
			return primary.Position
		end
		local ok, pivot = pcall(function(): CFrame
			return model:GetPivot()
		end)
		if ok and typeof(pivot) == "CFrame" then
			return pivot.Position
		end
	end
	local depot = City.depot(index)
	if depot then
		return Vector3.new(depot.plotX, City.GROUND_Y, depot.plotZ)
	end
	return Vector3.zero
end

--- Terminalin bilgisi (sahip, renk, seviye, stil, süsler): modelin niteliklerinden; kendi terminalinde durumdan.
function TerminalView.describe(index: number, model: Model?): Terminal
	local found = model or TerminalView.find(index)
	local state = Store.get()
	local userId = if found then found:GetAttribute("OwnerUserId") else nil
	local ownerName = if found then found:GetAttribute("OwnerName") else nil
	local ownerColor = if found then found:GetAttribute("OwnerColor") else nil
	local own = (state ~= nil and state.garageIndex == index)
		or (typeof(userId) == "number" and userId ~= 0 and userId == LocalPlayer.UserId)
	local name = if typeof(ownerName) == "string" then ownerName else ""
	local owned = own or (typeof(userId) == "number" and userId ~= 0) or name ~= ""
	local color: Color3? = if typeof(ownerColor) == "Color3" then ownerColor else nil
	local level = numberAttribute(found, "Level") or 1
	local styleValue = if found then found:GetAttribute("Style") else nil
	local style = TerminalCatalog.style(if typeof(styleValue) == "number" then styleValue else 1)
	local decor: { string } = {}
	local decorValue = if found then found:GetAttribute("Decor") else nil
	if typeof(decorValue) == "string" then
		for key in string.gmatch(decorValue, "[^,%s]+") do
			if TerminalCatalog.decor(key) and not table.find(decor, key) then
				table.insert(decor, key)
			end
		end
	end
	if own and state then
		-- kendi terminalin: durum güncel (sunucunun nitelikleri bir kare geriden gelebilir)
		color = TerminalCatalog.color(state.terminal.color) or unpackColor(state.terminal.auto) or color
		level = state.garageLevel
		style = state.terminal.style
		decor = table.clone(state.terminal.decor)
		if name == "" then
			name = Text.fill(Text.Company, { name = LocalPlayer.DisplayName })
		end
	end
	return {
		index = index,
		model = found,
		position = TerminalView.position(index, found),
		own = own,
		owned = owned,
		name = name,
		color = color,
		level = math.max(1, math.floor(level)),
		style = style,
		decor = decor,
	}
end

local function visitOf(info: Terminal): TerminalPanel.Visit
	return {
		index = info.index,
		name = info.name,
		level = info.level,
		style = info.style,
		decor = #info.decor,
		color = info.color,
	}
end

--- Ekran noktasının (InputObject.Position) altındaki sahipli terminal: avlunun (PrimaryPart) içinde ya da en az
--- HIT_MIN yakınında. Yoksa nil.
function TerminalView.hit(screenX: number, screenY: number): number?
	local ground = Camera.groundAt(screenX, screenY)
	if not ground then
		return nil
	end
	local best: number? = nil
	local bestDistance = math.huge
	for index, model in TerminalView.models() do
		local primary = model.PrimaryPart
		local position = TerminalView.position(index, model)
		local inside = false
		if primary then
			local relative = primary.CFrame:PointToObjectSpace(ground)
			local halfX = math.max(primary.Size.X / 2, HIT_MIN)
			local halfZ = math.max(primary.Size.Z / 2, HIT_MIN)
			inside = math.abs(relative.X) <= halfX and math.abs(relative.Z) <= halfZ
		else
			local dx, dz = position.X - ground.X, position.Z - ground.Z
			inside = dx * dx + dz * dz <= HIT_MIN * HIT_MIN
		end
		if inside then
			local dx, dz = position.X - ground.X, position.Z - ground.Z
			local distance = dx * dx + dz * dz
			if distance < bestDistance and TerminalView.describe(index, model).owned then
				best, bestDistance = index, distance
			end
		end
	end
	return best
end

-- ---------------------------------------------------------------- yakın bakış

local function ensureMounted()
	if mounted then
		return
	end
	mounted = true
	TerminalPanel.mount(LocalPlayer:WaitForChild("PlayerGui"))
end

-- Yakın bakış bitti: panel kapanır, harita dokunuşları geri gelir (kamerayı çağıran yönetir)
local function close()
	activeIndex = nil
	activeOwn = false
	refitIn = nil
	TerminalPanel.hide()
	MapPicker.setSuspended(false)
	changed.fire(false)
end

--- Terminale yakından bakar: kendi terminalinde panel, başkasınınkinde kart. Oyuncu kendi şehrinde oynamıyorsa,
--- hat seçimi sürüyorsa ya da terminal boşsa açılmaz (false).
function TerminalView.enter(index: number): boolean
	local state = Store.get()
	if not Store.playing(state) or LinePicker.isActive() then
		return false
	end
	local info = TerminalView.describe(index)
	if not info.owned then
		return false
	end
	if activeIndex == index then
		return true
	end
	ensureMounted()
	local wasActive = activeIndex ~= nil
	activeIndex = index
	activeOwn = info.own
	MapPicker.setSuspended(true)
	if info.own then
		TerminalPanel.showOwn(state)
	else
		TerminalPanel.showVisit(visitOf(info))
	end
	Camera.orbit(info.position.X, info.position.Z, RADIUS, TerminalPanel.offset, TerminalPanel.visible)
	if not wasActive then
		changed.fire(true)
	end
	return true
end

--- Kendi terminaline yakından bakar (garajı yoksa false).
function TerminalView.enterOwn(): boolean
	local state = Store.get()
	if not state or state.garageIndex <= 0 then
		return false
	end
	return TerminalView.enter(state.garageIndex)
end

--- Yakın bakıştan haritaya döner (kamera önceki görünüme süzülür).
function TerminalView.leave()
	if activeIndex == nil then
		return
	end
	close()
	Camera.leaveOrbit()
end

--- Yakın bakış açık mı?
function TerminalView.isActive(): boolean
	return activeIndex ~= nil
end

--- Yakından bakılan terminalin numarası (yoksa nil) ve kendi terminalin mi.
function TerminalView.current(): (number?, boolean)
	return activeIndex, activeOwn
end

local function onState(state: Types.PlayerState)
	local index = activeIndex
	if index == nil then
		return
	end
	if not Store.playing(state) or (activeOwn and state.garageIndex ~= index) then
		TerminalView.leave() -- şehir kartı açılıyor ya da garaj değişti
		return
	end
	TerminalPanel.refresh(state)
end

-- Ekranın boyu değişti (telefon döndü, pencere büyüdü): panel kendi yerleşimini yeniler, kamera terminali yeni
-- görünen alana yeniden sığdırır (uzaklık ve yakınlaşma sınırları da yeni alana göre)
local function refit()
	local index = activeIndex
	if index == nil then
		return
	end
	local info = TerminalView.describe(index)
	Camera.orbit(info.position.X, info.position.Z, RADIUS, TerminalPanel.offset, TerminalPanel.visible)
end

-- Bekleyen yeniden sığdırma; başka şirketin kartı: sahip çıktıysa kapanır, yoksa yeni bilgiyle yenilenir
local function onHeartbeat(dt: number)
	local index = activeIndex
	local remaining = refitIn
	if index ~= nil and remaining ~= nil then
		remaining -= dt
		if remaining <= 0 then
			refitIn = nil
			refit()
		else
			refitIn = remaining
		end
	end
	if index == nil or activeOwn then
		return
	end
	clock += dt
	if clock < REFRESH then
		return
	end
	clock = 0
	local info = TerminalView.describe(index)
	if not info.owned then
		TerminalView.leave()
	else
		TerminalPanel.updateVisit(visitOf(info))
	end
end

function TerminalView.init() end

function TerminalView.start()
	table.insert(subscriptions, Store.changed.connect(onState))
	table.insert(subscriptions, TerminalPanel.closed.connect(TerminalView.leave))
	-- kamera başka yere gönderildi (focusOn / home): kamera zaten gidiyor, yalnız panel kapanır
	table.insert(
		subscriptions,
		Camera.orbitEnded.connect(function()
			if activeIndex ~= nil then
				close()
			end
		end)
	)
	-- hat seçimi başladıysa yakın bakış biter
	table.insert(
		subscriptions,
		LinePicker.changed.connect(function(picking: boolean)
			if picking then
				TerminalView.leave()
			end
		end)
	)
	-- binaya dokunmak (durak dışında boş haritaya dokunuş) da terminale götürür
	table.insert(
		subscriptions,
		MapPicker.emptyTapped.connect(function(x: number, y: number)
			if activeIndex ~= nil then
				return
			end
			local index = TerminalView.hit(x, y)
			if index then
				TerminalView.enter(index)
			end
		end)
	)
	table.insert(connections, RunService.Heartbeat:Connect(onHeartbeat))
	local camera = Workspace.CurrentCamera
	if camera then
		table.insert(
			connections,
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
				if activeIndex ~= nil then
					refitIn = REFIT_DELAY
				end
			end)
		)
	end
end

function TerminalView.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, subscription in subscriptions do
		subscription.disconnect()
	end
	table.clear(subscriptions)
	if activeIndex ~= nil then
		close()
	end
	TerminalPanel.destroy()
	mounted = false
end

return TerminalView
