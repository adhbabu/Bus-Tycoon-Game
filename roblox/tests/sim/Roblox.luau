--!nocheck
-- Sahte Roblox (deneme için): oyun kodunu Roblox olmadan, düz Luau ile çalıştırmaya yetecek kadar API taklidi.
-- Kapsam: örnek ağacı, özellikler, olaylar, nitelik ve etiketler, zamanlayıcı (task), sık kullanılan servisler,
-- sunucu/istemci ayrımı (aynı sanal makinede iki "taraf") ve arazi dolgusunun ızgara kaydı. Görüntü üretmez.
-- Bilinmeyen bir yöntem çağrılırsa "nil çağrıldı" hatası verir: eksik taklit buraya eklenir.

local Types = require("./Types")

local typeof = Types.typeof
local vec3, vec2, cframe, color3 = Types.vec3, Types.vec2, Types.cframe, Types.color3
local Enum = Types.Enum
local CFrame = Types.CFrame

local Sim = {}

Sim.errors = {} :: { string }
Sim.warnings = {} :: { string }
Sim.kicked = {} :: { [any]: string }
Sim.violations = {} :: { string }
Sim.remoteCounts = {} :: { [string]: number }
Sim.prompts = {} :: { any }
Sim.ownedPasses = {} :: { [number]: { [number]: boolean } }
Sim.joinData = {} :: { [number]: any } -- UserId → Player:GetJoinData() (ör. { TeleportData = { cityId = "paris" } })
Sim.groups = {} :: { [number]: { [number]: boolean } } -- UserId → üye olduğu grup numaraları (IsInGroup, GetGroupsAsync)
Sim.groupQueries = 0 -- GroupService:GetGroupsAsync çağrı sayısı
Sim.groupPrompts = {} :: { any } -- GroupService:PromptJoinAsync çağrıları (grup numarası)
Sim.friends = {} :: { [string]: boolean } -- "küçükId:büyükId" → arkadaşlar (Player:IsFriendsWithAsync)
Sim.friendQueries = 0 -- Player:IsFriendsWithAsync çağrı sayısı
Sim.friendFailures = {} :: { [string]: number } -- "küçükId:büyükId" → bu kadar sorgu hata verir (geçici hata)
Sim.badgesOwned = {} :: { [number]: { [number]: boolean } } -- UserId → sahip olunan rozetler
Sim.badgeAwards = {} :: { any } -- AwardBadge başarılı çağrıları: { userId, badgeId }
Sim.badgeFailures = 0 -- doluysa sıradaki AwardBadge çağrıları hata verir (her biri birini tüketir)
Sim.updateFaults = {} :: { [string]: { string } } -- anahtar → sıradaki UpdateAsync hataları: "before" (dönüşümden
-- önce reddedilir), "after" (dönüşüm çalışır, yazılmaz), "commit" (yazılır, yanıt kaybolur); her çağrı birini tüketir
Sim.canInvite = false -- SocialService:CanSendGameInviteAsync yanıtı
Sim.invitePrompts = {} :: { any } -- SocialService:PromptGameInvite çağrıları (oyuncu)
Sim.teleports = {} :: { any } -- TeleportAsync çağrıları: { placeId, players, code, data }
Sim.reservations = {} :: { any } -- ReserveServer çağrıları: { placeId, code, privateId }
Sim.teleportError = nil :: string? -- doluysa TeleportAsync bu iletiyle hata verir (başarısız ışınlanma denemesi)
Sim.secrets = {} :: { [string]: string } -- HttpService:GetSecret: ad → değer (yoksa hata)
Sim.httpRequests = {} :: { any } -- HttpService:RequestAsync çağrıları: { Url, Method, Headers, Body, secret }
Sim.httpStatus = 200 -- RequestAsync yanıt kodu
Sim.httpError = nil :: string? -- doluysa RequestAsync bu iletiyle hata verir (HTTP istekleri kapalı gibi)
Sim.canOptIn = true -- ExperienceNotificationService:CanPromptOptInAsync yanıtı
Sim.optInChecks = 0 -- CanPromptOptInAsync çağrı sayısı
Sim.optInPrompts = 0 -- PromptOptIn çağrı sayısı
Sim.localPlayer = nil :: any
Sim.game = nil :: any

-- ---------------------------------------------------------------- zamanlayıcı
local now = 0
local clockOffset = 0 -- duvar saatinin (os.time, tick) sanal zamana eklenen kayması: Sim.shiftClock
local frame = 0
local sequence = 0
local timers = {}
local deferred = {}
local cancelled = setmetatable({}, { __mode = "k" })
local realmOf = setmetatable({}, { __mode = "k" })
local currentRealm = "server"
local closers = {}
local mainThread = nil -- deneme betiğinin kendi iş parçacığı: bekleyemez, zamanı ilerletir

--- Deneme betiği kendi iş parçacığını bildirir (luau CLI betiği de bir eşyordamda çalıştırır).
function Sim.setMainThread(co)
	mainThread = co
end

local function isMain(co)
	return co == mainThread or not coroutine.isyieldable()
end

local function resume(co, ...)
	if coroutine.status(co) ~= "suspended" then
		return false
	end
	local previous = currentRealm
	currentRealm = realmOf[co] or previous
	local ok, message = coroutine.resume(co, ...)
	currentRealm = previous
	if not ok then
		local text = debug.traceback(co, tostring(message))
		table.insert(Sim.errors, text)
		print("[HATA] " .. text)
	end
	return ok
end

local function threadOf(fn)
	local co = if type(fn) == "thread" then fn else coroutine.create(fn)
	if realmOf[co] == nil then
		realmOf[co] = currentRealm
	end
	return co
end

local task = {}

function task.spawn(fn, ...)
	local co = threadOf(fn)
	resume(co, ...)
	return co
end

function task.defer(fn, ...)
	local co = threadOf(fn)
	table.insert(deferred, { co = co, args = table.pack(...) })
	return co
end

function task.delay(duration, fn, ...)
	local co = threadOf(fn)
	sequence += 1
	table.insert(timers, {
		at = now + math.max(duration or 0, 0),
		seq = sequence,
		frame = frame,
		co = co,
		args = table.pack(...),
	})
	return co
end

function task.wait(duration)
	local seconds = math.max(duration or 0, 0)
	local co = coroutine.running()
	if isMain(co) then
		-- ana iş parçacığı: beklemek yerine sanal zamanı ilerlet
		Sim.advance(seconds)
		return seconds
	end
	if realmOf[co] == nil then
		realmOf[co] = currentRealm
	end
	sequence += 1
	local started = now
	table.insert(timers, { at = now + seconds, seq = sequence, frame = frame, co = co })
	coroutine.yield()
	return now - started
end

function task.cancel(co)
	cancelled[co] = true
	if coroutine.status(co) == "suspended" then
		pcall(coroutine.close, co)
	end
end

function task.synchronize() end
function task.desynchronize() end

local function flushDeferred()
	local guard = 0
	while #deferred > 0 do
		guard += 1
		if guard > 2000 then
			print("[UYARI] ertelenmiş işler bitmiyor (2000 tur)")
			break
		end
		local batch = deferred
		deferred = {}
		for _, item in batch do
			if not cancelled[item.co] then
				resume(item.co, table.unpack(item.args, 1, item.args.n))
			end
		end
	end
end

local function runTimers()
	local due, keep = {}, {}
	for _, timer in timers do
		if timer.at <= now and timer.frame < frame then
			table.insert(due, timer)
		else
			table.insert(keep, timer)
		end
	end
	timers = keep
	if #due == 0 then
		return
	end
	table.sort(due, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return a.seq < b.seq
	end)
	for _, timer in due do
		if not cancelled[timer.co] then
			if timer.args then
				resume(timer.co, table.unpack(timer.args, 1, timer.args.n))
			else
				resume(timer.co)
			end
		end
	end
end

-- ---------------------------------------------------------------- olaylar
local SignalMeta = { __type = "RBXScriptSignal" }
SignalMeta.__index = SignalMeta
local ConnectionMeta = { __type = "RBXScriptConnection" }
ConnectionMeta.__index = ConnectionMeta

local function newSignal(name)
	return setmetatable({ _name = name, _handlers = {}, _waiting = {} }, SignalMeta)
end

function ConnectionMeta.Disconnect(self)
	if not self.Connected then
		return
	end
	self.Connected = false
	local handlers = self._signal._handlers
	local index = table.find(handlers, self)
	if index then
		table.remove(handlers, index)
	end
end
ConnectionMeta.disconnect = ConnectionMeta.Disconnect

function SignalMeta.Connect(self, handler)
	if type(handler) ~= "function" then
		error("Connect: işlev bekleniyordu, gelen " .. typeof(handler), 2)
	end
	local connection = setmetatable({
		Connected = true,
		_signal = self,
		_handler = handler,
		_realm = currentRealm,
	}, ConnectionMeta)
	table.insert(self._handlers, connection)
	return connection
end
SignalMeta.connect = SignalMeta.Connect
SignalMeta.ConnectParallel = SignalMeta.Connect

function SignalMeta.Once(self, handler)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		handler(...)
	end)
	return connection
end

function SignalMeta.Wait(self)
	local co = coroutine.running()
	if isMain(co) then
		error("Wait: ana iş parçacığı bekleyemez (" .. self._name .. ")", 2)
	end
	if realmOf[co] == nil then
		realmOf[co] = currentRealm
	end
	table.insert(self._waiting, co)
	return coroutine.yield()
end
SignalMeta.wait = SignalMeta.Wait

local function fire(signal, ...)
	if #signal._handlers > 0 then
		for _, connection in table.clone(signal._handlers) do
			if connection.Connected then
				local co = coroutine.create(connection._handler)
				realmOf[co] = connection._realm
				resume(co, ...)
			end
		end
	end
	if #signal._waiting > 0 then
		local waiting = signal._waiting
		signal._waiting = {}
		for _, co in waiting do
			if not cancelled[co] then
				resume(co, ...)
			end
		end
	end
end

local function disconnectAll(signal)
	for _, connection in signal._handlers do
		connection.Connected = false
	end
	signal._handlers = {}
	signal._waiting = {}
end

local SIGNAL_NAMES = {}
for _, name in
	{
		"Event",
		"Heartbeat",
		"Stepped",
		"RenderStepped",
		"PreRender",
		"PreAnimation",
		"PreSimulation",
		"PostSimulation",
		"Touched",
		"Destroying",
		"Chatted",
		"Idled",
		"Died",
		"Seated",
		"Played",
		"Stopped",
		"Loaded",
		"DidLoop",
		"Focused",
		"FocusLost",
		"MouseEnter",
		"MouseLeave",
		"MouseMoved",
		"MouseWheelForward",
		"MouseWheelBackward",
		"MouseButton1Down",
		"MouseButton1Up",
		"MouseButton2Down",
		"MouseButton2Up",
		"Button1Down",
		"Button1Up",
		"Button2Down",
		"Button2Up",
		"Move",
		"WheelForward",
		"WheelBackward",
		"KeyDown",
		"KeyUp",
		"TouchTap",
		"TouchPan",
		"TouchPinch",
		"TouchRotate",
		"TouchLongPress",
		"TouchSwipe",
		"TouchStarted",
		"TouchMoved",
		"TouchTapInWorld",
		"WindowFocused",
		"WindowFocusReleased",
		"JumpRequest",
		"MessageOut",
		"Close",
		"MenuOpened",
		"MenuClosed",
		"PromptShown",
		"PromptHidden",
		"PromptButtonHoldBegan",
		"PromptButtonHoldEnded",
		"SelectionGained",
		"SelectionLost",
		"ReturnPressedFromOnScreenKeyboard",
		"CharacterAppearanceLoaded",
		"OnTeleport",
		"TeleportInitFailed",
		"Error",
	}
do
	SIGNAL_NAMES[name] = true
end
local SIGNAL_SUFFIXES = {
	"Changed",
	"Added",
	"Removed",
	"Removing",
	"Began",
	"Ended",
	"Finished",
	"Completed",
	"Click",
	"Triggered",
	"Activated",
	"Event",
}
local signalNameCache = {}

local function isSignalName(key)
	local known = signalNameCache[key]
	if known ~= nil then
		return known
	end
	known = SIGNAL_NAMES[key] == true
	if not known and string.match(key, "^%u") then
		for _, suffix in SIGNAL_SUFFIXES do
			if #key >= #suffix and string.sub(key, -#suffix) == suffix then
				known = true
				break
			end
		end
	end
	signalNameCache[key] = known
	return known
end

-- ---------------------------------------------------------------- sınıflar
local PARENT = {
	Part = "FormFactorPart",
	FormFactorPart = "BasePart",
	WedgePart = "FormFactorPart",
	CornerWedgePart = "BasePart",
	TrussPart = "BasePart",
	MeshPart = "TriangleMeshPart",
	UnionOperation = "TriangleMeshPart",
	TriangleMeshPart = "BasePart",
	SpawnLocation = "Part",
	Seat = "Part",
	VehicleSeat = "BasePart",
	Terrain = "BasePart",
	BasePart = "PVInstance",
	Model = "PVInstance",
	WorldRoot = "Model",
	Workspace = "WorldRoot",
	WorldModel = "WorldRoot",
	Camera = "PVInstance",
	Script = "BaseScript",
	LocalScript = "Script",
	BaseScript = "LuaSourceContainer",
	ModuleScript = "LuaSourceContainer",
	GuiBase2d = "GuiBase",
	GuiObject = "GuiBase2d",
	LayerCollector = "GuiBase2d",
	ScreenGui = "LayerCollector",
	BillboardGui = "LayerCollector",
	SurfaceGui = "LayerCollector",
	Frame = "GuiObject",
	ScrollingFrame = "GuiObject",
	CanvasGroup = "GuiObject",
	ViewportFrame = "GuiObject",
	VideoFrame = "GuiObject",
	GuiLabel = "GuiObject",
	GuiButton = "GuiObject",
	TextLabel = "GuiLabel",
	ImageLabel = "GuiLabel",
	TextButton = "GuiButton",
	ImageButton = "GuiButton",
	TextBox = "GuiObject",
	UIBase = "Instance",
	UIComponent = "UIBase",
	UIConstraint = "UIComponent",
	UILayout = "UIComponent",
	UIGridStyleLayout = "UILayout",
	UIListLayout = "UIGridStyleLayout",
	UIGridLayout = "UIGridStyleLayout",
	UIPageLayout = "UIGridStyleLayout",
	UITableLayout = "UIGridStyleLayout",
	UICorner = "UIComponent",
	UIStroke = "UIComponent",
	UIGradient = "UIComponent",
	UIPadding = "UIComponent",
	UIScale = "UIComponent",
	UIFlexItem = "UIComponent",
	UIAspectRatioConstraint = "UIConstraint",
	UISizeConstraint = "UIConstraint",
	UITextSizeConstraint = "UIConstraint",
	Light = "Instance",
	PointLight = "Light",
	SpotLight = "Light",
	SurfaceLight = "Light",
	ValueBase = "Instance",
	IntValue = "ValueBase",
	NumberValue = "ValueBase",
	StringValue = "ValueBase",
	BoolValue = "ValueBase",
	ObjectValue = "ValueBase",
	Vector3Value = "ValueBase",
	CFrameValue = "ValueBase",
	Color3Value = "ValueBase",
	RemoteEvent = "BaseRemoteEvent",
	UnreliableRemoteEvent = "BaseRemoteEvent",
	DataModelMesh = "Instance",
	SpecialMesh = "FileMesh",
	FileMesh = "DataModelMesh",
	BlockMesh = "BevelMesh",
	CylinderMesh = "BevelMesh",
	BevelMesh = "DataModelMesh",
	PostEffect = "Instance",
	BloomEffect = "PostEffect",
	BlurEffect = "PostEffect",
	ColorCorrectionEffect = "PostEffect",
	SunRaysEffect = "PostEffect",
	DepthOfFieldEffect = "PostEffect",
	ColorGradingEffect = "PostEffect",
	TweenBase = "Instance",
	Tween = "TweenBase",
	GlobalDataStore = "Instance",
	DataStore = "GlobalDataStore",
	OrderedDataStore = "GlobalDataStore",
	Decal = "FaceInstance",
	Texture = "Decal",
	FaceInstance = "Instance",
	Clouds = "Instance",
	Sky = "Instance",
	Atmosphere = "Instance",
}

local function isA(className, target)
	local class = className
	while class do
		if class == target then
			return true
		end
		class = PARENT[class]
	end
	return target == "Instance"
end

-- kalıtımla birleştirilmiş tablo (sınıf → üyeler); tanımlar dosya yüklenirken biter, sonra önbelleklenir
local function inherited(source)
	local cache = {}
	return function(className)
		local merged = cache[className]
		if merged then
			return merged
		end
		merged = {}
		local chain = { "Instance" }
		local class = className
		while class do
			table.insert(chain, 2, class)
			class = PARENT[class]
		end
		-- zincir: Instance, en temel … en türemiş; türemiş olan temeldekini ezer
		for _, name in chain do
			local members = source[name]
			if members then
				for key, value in members do
					merged[key] = value
				end
			end
		end
		cache[className] = merged
		return merged
	end
end

local Methods = { Instance = {} }
local Getters = {}
local Setters = {}
local Defaults = {}
local methodsOf = inherited(Methods)
local gettersOf = inherited(Getters)
local settersOf = inherited(Setters)
local defaultsOf = inherited(Defaults)

local VALUE_CLASS = {
	IntValue = true,
	NumberValue = true,
	StringValue = true,
	BoolValue = true,
	ObjectValue = true,
	Vector3Value = true,
	CFrameValue = true,
	Color3Value = true,
}

-- ---------------------------------------------------------------- örnekler
local InstanceMeta = { __type = "Instance" }

local function isInstance(value)
	return type(value) == "table" and getmetatable(value) == InstanceMeta
end

local function signalOf(self, name)
	local signals = rawget(self, "_signals")
	if not signals then
		signals = {}
		rawset(self, "_signals", signals)
	end
	local signal = signals[name]
	if not signal then
		signal = newSignal(name)
		signals[name] = signal
	end
	return signal
end

local function fireNamed(self, name, ...)
	local signals = rawget(self, "_signals")
	if signals then
		local signal = signals[name]
		if signal then
			fire(signal, ...)
		end
	end
end

-- etiket kaydı (CollectionService)
local tagged = {} -- etiket → { [örnek] = true }
local tagAdded = {} -- etiket → olay
local tagRemoved = {}

local function setInGame(self, inGame)
	rawset(self, "_inGame", inGame or nil)
	local tags = rawget(self, "_tags")
	if tags then
		for tag in tags do
			local signal = if inGame then tagAdded[tag] else tagRemoved[tag]
			if signal then
				fire(signal, self)
			end
		end
	end
	for _, child in self._children do
		setInGame(child, inGame)
	end
end

local function setParent(self, parent)
	local old = rawget(self, "_parent")
	if old == parent then
		return
	end
	if parent ~= nil then
		if not isInstance(parent) then
			error("Parent bir örnek olmalı, gelen " .. typeof(parent), 3)
		end
		if rawget(self, "_destroyed") then
			error("Yok edilmiş örneğe Parent verilemez: " .. tostring(self._p.Name), 3)
		end
		local ancestor = parent
		while ancestor do
			if ancestor == self then
				error("Bir örnek kendi altına taşınamaz: " .. tostring(self._p.Name), 3)
			end
			ancestor = rawget(ancestor, "_parent")
		end
	end
	if old then
		local list = old._children
		local index = table.find(list, self)
		if index then
			table.remove(list, index)
		end
	end
	rawset(self, "_parent", parent)
	if parent then
		table.insert(parent._children, self)
	end
	local wasIn = rawget(self, "_inGame") == true
	local isIn = parent ~= nil and rawget(parent, "_inGame") == true
	if wasIn ~= isIn then
		setInGame(self, isIn)
	end
	if old then
		fireNamed(old, "ChildRemoved", self)
		local ancestor = old
		while ancestor do
			fireNamed(ancestor, "DescendantRemoving", self)
			ancestor = rawget(ancestor, "_parent")
		end
	end
	if parent then
		fireNamed(parent, "ChildAdded", self)
		-- DescendantAdded: dinleyen bir ata varsa alt ağaçtaki herkes için
		local listening = false
		local ancestor = parent
		while ancestor do
			local signals = rawget(ancestor, "_signals")
			if signals and signals.DescendantAdded then
				listening = true
				break
			end
			ancestor = rawget(ancestor, "_parent")
		end
		if listening then
			local added = { self }
			local index = 1
			while index <= #added do
				for _, child in added[index]._children do
					table.insert(added, child)
				end
				index += 1
			end
			ancestor = parent
			while ancestor do
				local signals = rawget(ancestor, "_signals")
				if signals and signals.DescendantAdded then
					for _, instance in added do
						fire(signals.DescendantAdded, instance)
					end
				end
				ancestor = rawget(ancestor, "_parent")
			end
		end
	end
	fireNamed(self, "AncestryChanged", self, parent)
	fireNamed(self, "@Parent")
	fireNamed(self, "Changed", "Parent")
end

InstanceMeta.__index = function(self, key)
	local value = self._p[key]
	if value ~= nil then
		return value
	end
	local class = self.ClassName
	local method = methodsOf(class)[key]
	if method ~= nil then
		return method
	end
	if key == "Parent" then
		return rawget(self, "_parent")
	end
	local getter = gettersOf(class)[key]
	if getter then
		return getter(self)
	end
	local default = defaultsOf(class)[key]
	if default ~= nil then
		return default
	end
	if type(key) == "string" then
		-- çocuk adı olay adından önce gelir (ör. "Close" adlı düğme)
		for _, child in self._children do
			if child._p.Name == key then
				return child
			end
		end
		if isSignalName(key) then
			return signalOf(self, key)
		end
	end
	return nil
end

InstanceMeta.__newindex = function(self, key, value)
	if key == "Parent" then
		setParent(self, value)
		return
	end
	local setter = settersOf(self.ClassName)[key]
	if setter then
		setter(self, value)
		return
	end
	local props = self._p
	if props[key] == value then
		return
	end
	props[key] = value
	local signals = rawget(self, "_signals")
	if signals then
		local specific = signals["@" .. key]
		if specific then
			fire(specific)
		end
		local changed = signals.Changed
		if changed then
			if VALUE_CLASS[self.ClassName] then
				if key == "Value" then
					fire(changed, value)
				end
			else
				fire(changed, key)
			end
		end
	end
end

InstanceMeta.__tostring = function(self)
	return tostring(self._p.Name)
end

local function newInstance(className)
	return setmetatable({ ClassName = className, _p = { Name = className }, _children = {} }, InstanceMeta)
end

local Instance = {}
function Instance.new(className, parent)
	if type(className) ~= "string" then
		error("Instance.new: sınıf adı bekleniyordu", 2)
	end
	local instance = newInstance(className)
	if parent then
		setParent(instance, parent)
	end
	return instance
end

-- ---------------------------------------------------------------- genel yöntemler
local M = Methods.Instance

function M.GetChildren(self)
	return table.clone(self._children)
end

function M.GetDescendants(self)
	local list = {}
	local function visit(instance)
		for _, child in instance._children do
			table.insert(list, child)
			visit(child)
		end
	end
	visit(self)
	return list
end

function M.FindFirstChild(self, name, recursive)
	for _, child in self._children do
		if child._p.Name == name then
			return child
		end
	end
	if recursive then
		for _, child in self._children do
			local found = M.FindFirstChild(child, name, true)
			if found then
				return found
			end
		end
	end
	return nil
end

function M.FindFirstChildOfClass(self, className)
	for _, child in self._children do
		if child.ClassName == className then
			return child
		end
	end
	return nil
end

function M.FindFirstChildWhichIsA(self, className, recursive)
	for _, child in self._children do
		if isA(child.ClassName, className) then
			return child
		end
	end
	if recursive then
		for _, child in self._children do
			local found = M.FindFirstChildWhichIsA(child, className, true)
			if found then
				return found
			end
		end
	end
	return nil
end

function M.FindFirstAncestor(self, name)
	local ancestor = rawget(self, "_parent")
	while ancestor do
		if ancestor._p.Name == name then
			return ancestor
		end
		ancestor = rawget(ancestor, "_parent")
	end
	return nil
end

function M.FindFirstAncestorOfClass(self, className)
	local ancestor = rawget(self, "_parent")
	while ancestor do
		if ancestor.ClassName == className then
			return ancestor
		end
		ancestor = rawget(ancestor, "_parent")
	end
	return nil
end

function M.FindFirstAncestorWhichIsA(self, className)
	local ancestor = rawget(self, "_parent")
	while ancestor do
		if isA(ancestor.ClassName, className) then
			return ancestor
		end
		ancestor = rawget(ancestor, "_parent")
	end
	return nil
end

function M.GetFullName(self)
	local names = {}
	local instance = self
	while instance and instance.ClassName ~= "DataModel" do
		table.insert(names, 1, tostring(instance._p.Name))
		instance = rawget(instance, "_parent")
	end
	return table.concat(names, ".")
end

function M.WaitForChild(self, name, timeout)
	local found = M.FindFirstChild(self, name)
	if found then
		return found
	end
	if isMain(coroutine.running()) then
		error(`WaitForChild("{name}"): ana iş parçacığı bekleyemez ({M.GetFullName(self)})`, 2)
	end
	local deadline = now + (timeout or 30)
	while now < deadline do
		task.wait()
		found = M.FindFirstChild(self, name)
		if found then
			return found
		end
	end
	if timeout then
		return nil
	end
	error(`Sonsuz bekleme: {M.GetFullName(self)}:WaitForChild("{name}")`, 2)
end

function M.IsA(self, className)
	return isA(self.ClassName, className)
end

function M.IsDescendantOf(self, ancestor)
	local instance = rawget(self, "_parent")
	while instance do
		if instance == ancestor then
			return true
		end
		instance = rawget(instance, "_parent")
	end
	return false
end

function M.IsAncestorOf(self, descendant)
	return M.IsDescendantOf(descendant, self)
end

function M.ClearAllChildren(self)
	for _, child in table.clone(self._children) do
		child:Destroy()
	end
end

function M.Destroy(self)
	if rawget(self, "_destroyed") then
		return
	end
	fireNamed(self, "Destroying")
	setParent(self, nil)
	rawset(self, "_destroyed", true)
	for _, child in table.clone(self._children) do
		child:Destroy()
	end
	local tags = rawget(self, "_tags")
	if tags then
		for tag in tags do
			local set = tagged[tag]
			if set then
				set[self] = nil
			end
		end
	end
	local signals = rawget(self, "_signals")
	if signals then
		for _, signal in signals do
			disconnectAll(signal)
		end
	end
end
M.Remove = M.Destroy

function M.Clone(self)
	if self._p.Archivable == false then
		return nil
	end
	local map = {}
	local function copy(instance)
		local clone = newInstance(instance.ClassName)
		for key, value in instance._p do
			clone._p[key] = value
		end
		local attributes = rawget(instance, "_attributes")
		if attributes then
			rawset(clone, "_attributes", table.clone(attributes))
		end
		local tags = rawget(instance, "_tags")
		if tags then
			rawset(clone, "_tags", table.clone(tags))
			for tag in tags do
				tagged[tag][clone] = true
			end
		end
		for _, key in { "_src", "_path", "_scale" } do
			local extra = rawget(instance, key)
			if extra ~= nil then
				rawset(clone, key, extra)
			end
		end
		map[instance] = clone
		for _, child in instance._children do
			local childClone = copy(child)
			rawset(childClone, "_parent", clone)
			table.insert(clone._children, childClone)
		end
		return clone
	end
	local root = copy(self)
	-- kopyanın içini gösteren özellikler (PrimaryPart, Adornee…) yeni ağaca çevrilir
	for _, clone in map do
		for key, value in clone._p do
			if type(value) == "table" then
				local mapped = map[value]
				if mapped then
					clone._p[key] = mapped
				end
			end
		end
	end
	return root
end

function M.GetAttribute(self, name)
	local attributes = rawget(self, "_attributes")
	return if attributes then attributes[name] else nil
end

function M.GetAttributes(self)
	local attributes = rawget(self, "_attributes")
	return if attributes then table.clone(attributes) else {}
end

function M.SetAttribute(self, name, value)
	local attributes = rawget(self, "_attributes")
	if not attributes then
		attributes = {}
		rawset(self, "_attributes", attributes)
	end
	if attributes[name] == value then
		return
	end
	attributes[name] = value
	fireNamed(self, "#" .. name)
	fireNamed(self, "AttributeChanged", name)
end

function M.GetAttributeChangedSignal(self, name)
	return signalOf(self, "#" .. name)
end

function M.GetPropertyChangedSignal(self, name)
	return signalOf(self, "@" .. name)
end

function M.AddTag(self, tag)
	local tags = rawget(self, "_tags")
	if not tags then
		tags = {}
		rawset(self, "_tags", tags)
	end
	if tags[tag] then
		return
	end
	tags[tag] = true
	local set = tagged[tag]
	if not set then
		set = {}
		tagged[tag] = set
	end
	set[self] = true
	if rawget(self, "_inGame") and tagAdded[tag] then
		fire(tagAdded[tag], self)
	end
end

function M.RemoveTag(self, tag)
	local tags = rawget(self, "_tags")
	if not tags or not tags[tag] then
		return
	end
	tags[tag] = nil
	tagged[tag][self] = nil
	if rawget(self, "_inGame") and tagRemoved[tag] then
		fire(tagRemoved[tag], self)
	end
end

function M.HasTag(self, tag)
	local tags = rawget(self, "_tags")
	return tags ~= nil and tags[tag] == true
end

function M.GetTags(self)
	local list = {}
	local tags = rawget(self, "_tags")
	if tags then
		for tag in tags do
			table.insert(list, tag)
		end
		table.sort(list)
	end
	return list
end

-- ---------------------------------------------------------------- parçalar ve modeller
Defaults.BasePart = {
	CFrame = CFrame.identity,
	Size = vec3(4, 1, 2),
	Color = color3(0.639, 0.635, 0.647),
	Transparency = 0,
	Reflectance = 0,
	Anchored = false,
	CanCollide = true,
	CanQuery = true,
	CanTouch = true,
	CastShadow = true,
	Massless = false,
	Locked = false,
	Material = Enum.Material.Plastic,
	PivotOffset = CFrame.identity,
	AssemblyLinearVelocity = vec3(0, 0, 0),
	AssemblyAngularVelocity = vec3(0, 0, 0),
	CollisionGroup = "Default",
}
Defaults.Part = { Shape = Enum.PartType.Block }
Defaults.Model = { ModelStreamingMode = Enum.ModelStreamingMode.Default }

Getters.BasePart = {
	Position = function(self)
		return self.CFrame.Position
	end,
	Orientation = function(self)
		local x, y, z = self.CFrame:ToOrientation()
		return vec3(math.deg(x), math.deg(y), math.deg(z))
	end,
	Rotation = function(self)
		local x, y, z = self.CFrame:ToEulerAnglesXYZ()
		return vec3(math.deg(x), math.deg(y), math.deg(z))
	end,
	Mass = function(self)
		local size = self.Size
		return size.X * size.Y * size.Z * 0.7
	end,
}

Setters.BasePart = {
	Position = function(self, value)
		local cf = self.CFrame
		self.CFrame =
			cframe(value.X, value.Y, value.Z, cf.r00, cf.r01, cf.r02, cf.r10, cf.r11, cf.r12, cf.r20, cf.r21, cf.r22)
	end,
	Orientation = function(self, value)
		local position = self.CFrame.Position
		self.CFrame = CFrame.fromOrientation(math.rad(value.X), math.rad(value.Y), math.rad(value.Z)) + position
	end,
	Rotation = function(self, value)
		local position = self.CFrame.Position
		self.CFrame = CFrame.Angles(math.rad(value.X), math.rad(value.Y), math.rad(value.Z)) + position
	end,
	BrickColor = function(self, value)
		self._p.BrickColor = value
		self.Color = value.Color
	end,
}

Methods.BasePart = {
	GetPivot = function(self)
		return self.CFrame * self.PivotOffset
	end,
	PivotTo = function(self, target)
		self.CFrame = (target * self.PivotOffset:Inverse()):Orthonormalize()
	end,
	GetMass = function(self)
		return self.Mass
	end,
	SetNetworkOwner = function() end,
	GetTouchingParts = function()
		return {}
	end,
	ApplyImpulse = function() end,
}

local function partsOf(model)
	local parts = {}
	local function visit(instance)
		for _, child in instance._children do
			if isA(child.ClassName, "BasePart") then
				table.insert(parts, child)
			end
			visit(child)
		end
	end
	visit(model)
	return parts
end
Sim.partsOf = partsOf

-- frame'in eksenlerinde hizalı sınır kutusu: merkez (dünya) ve boyut
local function boundsIn(frameCF, parts)
	local minX, minY, minZ = math.huge, math.huge, math.huge
	local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
	local inverse = frameCF:Inverse()
	for _, part in parts do
		local relative = inverse * part.CFrame
		local size = part.Size
		local hx = (math.abs(relative.r00) * size.X + math.abs(relative.r01) * size.Y + math.abs(relative.r02) * size.Z)
			/ 2
		local hy = (math.abs(relative.r10) * size.X + math.abs(relative.r11) * size.Y + math.abs(relative.r12) * size.Z)
			/ 2
		local hz = (math.abs(relative.r20) * size.X + math.abs(relative.r21) * size.Y + math.abs(relative.r22) * size.Z)
			/ 2
		minX, maxX = math.min(minX, relative.X - hx), math.max(maxX, relative.X + hx)
		minY, maxY = math.min(minY, relative.Y - hy), math.max(maxY, relative.Y + hy)
		minZ, maxZ = math.min(minZ, relative.Z - hz), math.max(maxZ, relative.Z + hz)
	end
	if minX == math.huge then
		return frameCF, vec3(0, 0, 0)
	end
	local centre = frameCF * vec3((minX + maxX) / 2, (minY + maxY) / 2, (minZ + maxZ) / 2)
	return frameCF.Rotation + centre, vec3(maxX - minX, maxY - minY, maxZ - minZ)
end

local function modelPivot(self)
	local primary = self._p.PrimaryPart
	if primary then
		return primary:GetPivot()
	end
	local stored = self._p.WorldPivot
	if stored then
		return stored
	end
	local centre = boundsIn(CFrame.identity, partsOf(self))
	return centre
end

local function moveModel(self, delta)
	for _, part in partsOf(self) do
		part.CFrame = (delta * part.CFrame):Orthonormalize() -- motor gibi: dönüş hatası birikmesin
	end
	local function visit(instance)
		for _, child in instance._children do
			if isA(child.ClassName, "Model") and child._p.WorldPivot then
				child._p.WorldPivot = delta * child._p.WorldPivot
			end
			visit(child)
		end
	end
	visit(self)
end

Methods.Model = {
	GetPivot = modelPivot,
	PivotTo = function(self, target)
		local pivot = modelPivot(self)
		moveModel(self, target * pivot:Inverse())
		if not self._p.PrimaryPart then
			self._p.WorldPivot = target
		end
	end,
	GetBoundingBox = function(self)
		local primary = self._p.PrimaryPart
		local frameCF = if primary then primary.CFrame else (self._p.WorldPivot or CFrame.identity)
		return boundsIn(frameCF, partsOf(self))
	end,
	GetExtentsSize = function(self)
		local _, size = Methods.Model.GetBoundingBox(self)
		return size
	end,
	GetPrimaryPartCFrame = function(self)
		local primary = self._p.PrimaryPart
		if not primary then
			error("GetPrimaryPartCFrame: PrimaryPart yok", 2)
		end
		return primary.CFrame
	end,
	SetPrimaryPartCFrame = function(self, target)
		local primary = self._p.PrimaryPart
		if not primary then
			error("SetPrimaryPartCFrame: PrimaryPart yok", 2)
		end
		moveModel(self, target * primary.CFrame:Inverse())
	end,
	MoveTo = function(self, position)
		local pivot = modelPivot(self)
		moveModel(self, CFrame.new(position - pivot.Position))
		if not self._p.PrimaryPart then
			self._p.WorldPivot = pivot + (position - pivot.Position)
		end
	end,
	TranslateBy = function(self, delta)
		moveModel(self, CFrame.new(delta))
		if self._p.WorldPivot then
			self._p.WorldPivot = self._p.WorldPivot + delta
		end
	end,
	ScaleTo = function(self, scale)
		local current = rawget(self, "_scale") or 1
		local factor = scale / current
		rawset(self, "_scale", scale)
		if factor == 1 then
			return
		end
		local pivot = modelPivot(self)
		for _, part in partsOf(self) do
			local relative = pivot:ToObjectSpace(part.CFrame)
			local position = relative.Position * factor
			part.Size = part.Size * factor
			part.CFrame = pivot * (relative.Rotation + position)
		end
	end,
	GetScale = function(self)
		return rawget(self, "_scale") or 1
	end,
}

-- ---------------------------------------------------------------- arazi (ızgara kaydı)
-- Her 4 birimlik sütun için en üstteki dolgunun malzemesi ve yüksekliği tutulur (kuş bakışı resim ve denetim için).
local terrain = {
	minX = -2520,
	minZ = -1256,
	cols = 1260,
	rows = 627,
	cell = 4,
	material = nil :: buffer?,
	height = nil :: buffer?,
	names = {} :: { string },
	ids = {} :: { [string]: number },
	calls = {} :: { [string]: number },
	colors = {} :: { [string]: any },
}
Sim.terrain = terrain

function Sim.terrainGrid(minX, minZ, cols, rows, cell)
	terrain.minX, terrain.minZ, terrain.cols, terrain.rows, terrain.cell = minX, minZ, cols, rows, cell
	terrain.material = buffer.create(cols * rows)
	terrain.height = buffer.create(cols * rows * 4)
	for index = 0, cols * rows - 1 do
		buffer.writef32(terrain.height, index * 4, -1e9)
	end
end

local function materialId(material)
	local name = if type(material) == "table" then material.Name else tostring(material)
	local id = terrain.ids[name]
	if not id then
		table.insert(terrain.names, name)
		id = #terrain.names
		terrain.ids[name] = id
	end
	return id, name
end

local function terrainCall(name)
	terrain.calls[name] = (terrain.calls[name] or 0) + 1
end

local function fillBox(minX, minY, minZ, maxX, maxY, maxZ, material)
	if not terrain.material then
		Sim.terrainGrid(terrain.minX, terrain.minZ, terrain.cols, terrain.rows, terrain.cell)
	end
	local id, name = materialId(material)
	local cell = terrain.cell
	local c0 = math.max(0, math.ceil((minX - terrain.minX) / cell - 0.5))
	local c1 = math.min(terrain.cols - 1, math.floor((maxX - terrain.minX) / cell - 0.5))
	local r0 = math.max(0, math.ceil((minZ - terrain.minZ) / cell - 0.5))
	local r1 = math.min(terrain.rows - 1, math.floor((maxZ - terrain.minZ) / cell - 0.5))
	local materials, heights = terrain.material, terrain.height
	local air = name == "Air"
	for row = r0, r1 do
		local base = row * terrain.cols
		for col = c0, c1 do
			local index = base + col
			local top = buffer.readf32(heights, index * 4)
			if air then
				if top > minY and top <= maxY then
					buffer.writeu8(materials, index, 0)
					buffer.writef32(heights, index * 4, minY)
				end
			elseif maxY >= top then
				buffer.writeu8(materials, index, id)
				buffer.writef32(heights, index * 4, maxY)
			end
		end
	end
end

local function boxOf(cf, size)
	local hx = (math.abs(cf.r00) * size.X + math.abs(cf.r01) * size.Y + math.abs(cf.r02) * size.Z) / 2
	local hy = (math.abs(cf.r10) * size.X + math.abs(cf.r11) * size.Y + math.abs(cf.r12) * size.Z) / 2
	local hz = (math.abs(cf.r20) * size.X + math.abs(cf.r21) * size.Y + math.abs(cf.r22) * size.Z) / 2
	return cf.X - hx, cf.Y - hy, cf.Z - hz, cf.X + hx, cf.Y + hy, cf.Z + hz
end

Defaults.Terrain = {
	WaterColor = color3(0.05, 0.33, 0.36),
	WaterTransparency = 0.3,
	WaterReflectance = 1,
	WaterWaveSize = 0.15,
	WaterWaveSpeed = 10,
	Decoration = false,
	GrassLength = 0.7,
	MaxExtents = nil,
}

Methods.Terrain = {
	FillBlock = function(_, cf, size, material)
		terrainCall("FillBlock")
		local x0, y0, z0, x1, y1, z1 = boxOf(cf, size)
		fillBox(x0, y0, z0, x1, y1, z1, material)
	end,
	FillRegion = function(_, region, _resolution, material)
		terrainCall("FillRegion")
		local x0, y0, z0, x1, y1, z1 = boxOf(region.CFrame, region.Size)
		fillBox(x0, y0, z0, x1, y1, z1, material)
	end,
	FillBall = function(_, centre, radius, material)
		terrainCall("FillBall")
		fillBox(
			centre.X - radius,
			centre.Y - radius,
			centre.Z - radius,
			centre.X + radius,
			centre.Y + radius,
			centre.Z + radius,
			material
		)
	end,
	FillCylinder = function(_, cf, height, radius, material)
		terrainCall("FillCylinder")
		local x0, y0, z0, x1, y1, z1 = boxOf(cf, vec3(radius * 2, height, radius * 2))
		fillBox(x0, y0, z0, x1, y1, z1, material)
	end,
	FillWedge = function(_, cf, size, material)
		terrainCall("FillWedge")
		local x0, y0, z0, x1, y1, z1 = boxOf(cf, size)
		fillBox(x0, y0, z0, x1, y1, z1, material)
	end,
	WriteVoxels = function(_, region, resolution, materials, occupancy)
		terrainCall("WriteVoxels")
		local x0, y0, z0 = boxOf(region.CFrame, region.Size)
		for xi, plane in materials do
			for yi, line in plane do
				for zi, material in line do
					local filled = occupancy[xi][yi][zi]
					if filled > 0 and material ~= Enum.Material.Air then
						local bx = x0 + (xi - 1) * resolution
						local bz = z0 + (zi - 1) * resolution
						local top = y0 + (yi - 1 + filled) * resolution
						fillBox(bx, y0 + (yi - 1) * resolution, bz, bx + resolution, top, bz + resolution, material)
					end
				end
			end
		end
	end,
	ReadVoxels = function()
		error("Terrain:ReadVoxels sahte Roblox'ta yok", 2)
	end,
	Clear = function()
		terrainCall("Clear")
		if terrain.material then
			Sim.terrainGrid(terrain.minX, terrain.minZ, terrain.cols, terrain.rows, terrain.cell)
		end
	end,
	SetMaterialColor = function(_, material, color)
		terrain.colors[material.Name] = color
	end,
	GetMaterialColor = function(_, material)
		return terrain.colors[material.Name] or color3(0.5, 0.5, 0.5)
	end,
	CellCenterToWorld = function(_, x, y, z)
		return vec3(x * 4 + 2, y * 4 + 2, z * 4 + 2)
	end,
	WorldToCell = function(_, position)
		return vec3(math.floor(position.X / 4), math.floor(position.Y / 4), math.floor(position.Z / 4))
	end,
}

-- ---------------------------------------------------------------- arayüz varsayılanları
Defaults.GuiObject = {
	AbsoluteSize = vec2(200, 50),
	AbsolutePosition = vec2(0, 0),
	AbsoluteRotation = 0,
	Size = Types.UDim2.new(0, 0, 0, 0),
	Position = Types.UDim2.new(0, 0, 0, 0),
	AnchorPoint = vec2(0, 0),
	Visible = true,
	Active = false,
	Rotation = 0,
	ZIndex = 1,
	LayoutOrder = 0,
	BackgroundTransparency = 0,
	BackgroundColor3 = color3(1, 1, 1),
	Transparency = 0,
	Text = "",
	TextBounds = vec2(80, 16),
	TextSize = 14,
	TextTransparency = 0,
	TextColor3 = color3(0, 0, 0),
	TextFits = true,
	ContentText = "",
	Image = "",
	ImageTransparency = 0,
	ImageColor3 = color3(1, 1, 1),
	CanvasPosition = vec2(0, 0),
	CanvasSize = Types.UDim2.new(0, 0, 0, 0),
	AbsoluteCanvasSize = vec2(200, 50),
	AbsoluteWindowSize = vec2(200, 50),
	GroupTransparency = 0,
	AutomaticSize = Enum.AutomaticSize.None,
	ClipsDescendants = false,
	Interactable = true,
	GuiState = Enum.GuiState.Idle,
}
Defaults.LayerCollector = { AbsoluteSize = vec2(1920, 1080), AbsolutePosition = vec2(0, 0), Enabled = true }
Defaults.ScreenGui = { DisplayOrder = 0, IgnoreGuiInset = false, ResetOnSpawn = true }
Defaults.UIGridStyleLayout = { AbsoluteContentSize = vec2(0, 0) }
Defaults.UIScale = { Scale = 1 }
Defaults.Light = { Enabled = true, Brightness = 1, Color = color3(1, 1, 1), Shadows = false }
Defaults.IntValue = { Value = 0 }
Defaults.NumberValue = { Value = 0 }
Defaults.StringValue = { Value = "" }
Defaults.BoolValue = { Value = false }
Defaults.Sound = {
	Volume = 0.5,
	IsPlaying = false,
	IsPaused = false,
	Playing = false,
	IsLoaded = true,
	PlaybackSpeed = 1,
	TimePosition = 0,
	Looped = false,
	SoundId = "",
	PlaybackRegionsEnabled = false,
	PlaybackRegion = Types.NumberRange.new(0, 60000),
	LoopRegion = Types.NumberRange.new(0, 60000),
}
Defaults.SoundGroup = { Volume = 0.5 }
Defaults.Highlight = { Enabled = true, FillTransparency = 0.5, OutlineTransparency = 0 }

local function applyNow(self, properties)
	for key, value in properties do
		self[key] = value
	end
end

Methods.GuiObject = {
	TweenPosition = function(self, position, _direction, _style, _time, _override, callback)
		self.Position = position
		if callback then
			task.defer(callback, Enum.TweenStatus.Completed)
		end
		return true
	end,
	TweenSize = function(self, size, _direction, _style, _time, _override, callback)
		self.Size = size
		if callback then
			task.defer(callback, Enum.TweenStatus.Completed)
		end
		return true
	end,
	TweenSizeAndPosition = function(self, size, position, _direction, _style, _time, _override, callback)
		applyNow(self, { Size = size, Position = position })
		if callback then
			task.defer(callback, Enum.TweenStatus.Completed)
		end
		return true
	end,
}
Methods.TextBox = {
	CaptureFocus = function() end,
	ReleaseFocus = function() end,
	IsFocused = function()
		return false
	end,
}
-- Ses: gerçek dosya çalınmaz; çalma süresi ve sonu (Ended) zamanlayıcıyla taklit edilir. Dosyanın uzunluğu
-- (TimeLength) Sim.audioLengths[SoundId] ile verilir (bilinmiyorsa 1 sn). PlaybackRegionsEnabled açıkken çalma
-- PlaybackRegion.Min'den (ya da betiğin verdiği daha ileri TimePosition'dan) başlar, Max'ta (en çok TimeLength) biter.
-- Play betiğin son verdiği TimePosition'dan başlar, Stop konumu sıfırlar, Pause/Resume kaldığı yerden sürdürür.
-- Her Play Sim.soundLog'a yazılır (deneme hangi parçanın, hangi sesle çaldığını okur).
Sim.audioLengths = {} :: { [string]: number }
Sim.soundLog = {} :: { any }
Sim.bulkMoves = 0 -- workspace:BulkMoveTo çağrısı (deneme kare başına en çok bir çağrı bekler)

local function soundBounds(self)
	local length = Sim.audioLengths[self._p.SoundId or ""] or 1
	local first, last = 0, length
	if self.PlaybackRegionsEnabled then
		local region = self.PlaybackRegion
		first = math.clamp(region.Min, 0, length)
		last = math.clamp(region.Max, first, length)
	end
	return first, last
end

local function soundRun(self, from)
	rawset(self, "_run", (rawget(self, "_run") or 0) + 1)
	local run = rawget(self, "_run")
	local first, last = soundBounds(self)
	local position = math.clamp(from, first, last)
	rawset(self, "_startPos", position)
	rawset(self, "_startAt", now)
	self._p.IsPlaying = true
	self._p.IsPaused = false
	self._p.Playing = true
	if self.Looped then
		return position, last
	end
	local speed = math.max(self.PlaybackSpeed or 1, 1e-3)
	task.delay((last - position) / speed, function()
		if rawget(self, "_run") ~= run or rawget(self, "_destroyed") then
			return
		end
		self._p.IsPlaying = false
		self._p.Playing = false
		self._p.TimePosition = 0
		fireNamed(self, "Ended", self._p.SoundId)
	end)
	return position, last
end

local function soundHalt(self)
	rawset(self, "_run", (rawget(self, "_run") or 0) + 1)
	self._p.IsPlaying = false
	self._p.Playing = false
end

Methods.Sound = {
	Play = function(self)
		local start, stop = soundRun(self, self.TimePosition or 0)
		table.insert(Sim.soundLog, {
			sound = self,
			id = self._p.SoundId,
			start = start,
			stop = stop,
			volume = self.Volume,
			speed = self.PlaybackSpeed or 1,
			looped = self.Looped == true,
			at = now,
		})
		fireNamed(self, "Played", self._p.SoundId)
	end,
	Stop = function(self)
		soundHalt(self)
		self._p.IsPaused = false
		self._p.TimePosition = 0
		fireNamed(self, "Stopped", self._p.SoundId)
	end,
	Pause = function(self)
		if not self._p.IsPlaying then
			return
		end
		local speed = math.max(self.PlaybackSpeed or 1, 1e-3)
		local elapsed = (now - (rawget(self, "_startAt") or now)) * speed
		self._p.TimePosition = (rawget(self, "_startPos") or 0) + elapsed
		soundHalt(self)
		self._p.IsPaused = true
		fireNamed(self, "Paused", self._p.SoundId)
	end,
	Resume = function(self)
		if self._p.IsPlaying then
			return
		end
		soundRun(self, self.TimePosition or 0)
		fireNamed(self, "Resumed", self._p.SoundId)
	end,
}
Getters.Sound = {
	TimeLength = function(self)
		return Sim.audioLengths[self._p.SoundId or ""] or 1
	end,
}
Methods.ParticleEmitter = { Emit = function() end, Clear = function() end }
Methods.Trail = { Clear = function() end }

-- ---------------------------------------------------------------- kamera
Defaults.Camera = {
	CFrame = CFrame.new(vec3(0, 60, 60), vec3(0, 0, 0)),
	Focus = CFrame.identity,
	FieldOfView = 70,
	ViewportSize = vec2(1920, 1080),
	CameraType = Enum.CameraType.Custom,
	NearPlaneZ = -0.1,
	HeadLocked = true,
}

local function cameraBasis(self)
	local viewport = self.ViewportSize
	local tanY = math.tan(math.rad(self.FieldOfView) / 2)
	return self.CFrame, viewport, tanY, tanY * viewport.X / viewport.Y
end

local function viewportRay(self, x, y, depth)
	local cf, viewport, tanY, tanX = cameraBasis(self)
	local nx = (2 * x / viewport.X - 1) * tanX
	local ny = (1 - 2 * y / viewport.Y) * tanY
	local direction = (cf.RightVector * nx + cf.UpVector * ny + cf.LookVector).Unit
	return Types.Ray.new(cf.Position + direction * (depth or 0), direction)
end

local function worldToViewport(self, position)
	local cf, viewport, tanY, tanX = cameraBasis(self)
	local relative = cf:PointToObjectSpace(position)
	local depth = -relative.Z
	if math.abs(depth) < 1e-6 then
		depth = 1e-6
	end
	local x = (relative.X / (depth * tanX) + 1) / 2 * viewport.X
	local y = (1 - relative.Y / (depth * tanY)) / 2 * viewport.Y
	local visible = depth > 0 and x >= 0 and x <= viewport.X and y >= 0 and y <= viewport.Y
	return vec3(x, y, depth), visible
end

Methods.Camera = {
	ViewportPointToRay = viewportRay,
	ScreenPointToRay = viewportRay,
	WorldToViewportPoint = worldToViewport,
	WorldToScreenPoint = worldToViewport,
	GetPivot = function(self)
		return self.CFrame
	end,
	PivotTo = function(self, target)
		self.CFrame = target
	end,
	GetRenderCFrame = function(self)
		return self.CFrame
	end,
}

-- ---------------------------------------------------------------- servisler
Defaults.DataModel = {
	PlaceId = 134999638558618,
	GameId = 10783787394,
	JobId = "sim-job-1",
	CreatorId = 1,
	PlaceVersion = 1,
	PrivateServerId = "",
	PrivateServerOwnerId = 0,
}

Methods.DataModel = {
	GetService = function(self, name)
		for _, child in self._children do
			if child.ClassName == name then
				return child
			end
		end
		local service = newInstance(name)
		service._p.Name = name
		setParent(service, self)
		return service
	end,
	FindService = function(self, name)
		for _, child in self._children do
			if child.ClassName == name then
				return child
			end
		end
		return nil
	end,
	BindToClose = function(_, callback)
		table.insert(closers, { fn = callback, realm = currentRealm })
	end,
	IsLoaded = function()
		return true
	end,
}

Defaults.Workspace =
	{ Gravity = 196.2, DistributedGameTime = 0, StreamingEnabled = false, FallenPartsDestroyHeight = -500 }

local function groundHit(origin, direction)
	-- yalnız zemin düzlemi (Y = 0) sınanır
	if direction.Y >= -1e-9 or origin.Y <= 0 then
		return nil
	end
	local t = -origin.Y / direction.Y
	if t > 1 then
		return nil
	end
	local position = origin + direction * t
	return setmetatable({
		Position = position,
		Normal = vec3(0, 1, 0),
		Distance = (direction * t).Magnitude,
		Material = Enum.Material.Grass,
		Instance = Sim.game and Sim.game:GetService("Workspace"):FindFirstChildOfClass("Terrain"),
	}, { __type = "RaycastResult" })
end

Methods.Workspace = {
	GetServerTimeNow = function()
		return 1700000000 + now
	end,
	Raycast = function(_, origin, direction)
		return groundHit(origin, direction)
	end,
	Blockcast = function()
		return nil
	end,
	Spherecast = function()
		return nil
	end,
	GetPartBoundsInBox = function()
		return {}
	end,
	GetPartBoundsInRadius = function()
		return {}
	end,
	GetPartsInPart = function()
		return {}
	end,
	-- toplu taşıma: her parçaya kendi CFrame'i (istemcinin yol arabaları kare başına kullanır)
	BulkMoveTo = function(_, parts, cframes)
		if type(parts) ~= "table" or type(cframes) ~= "table" then
			error("BulkMoveTo: parça ve CFrame listesi bekleniyordu", 2)
		end
		Sim.bulkMoves += 1
		for index, part in parts do
			local frame = cframes[index]
			if frame == nil then
				error("BulkMoveTo: CFrame listesi parça listesinden kısa", 2)
			end
			part.CFrame = frame
		end
	end,
	FindPartOnRayWithIgnoreList = function()
		return nil
	end,
	GetRealPhysicsFPS = function()
		return 60
	end,
}

Getters.Players = {
	LocalPlayer = function()
		return if currentRealm == "client" then Sim.localPlayer else nil
	end,
}
Defaults.Players = { MaxPlayers = 16, RespawnTime = 5, CharacterAutoLoads = true }
Methods.Players = {
	GetPlayers = function(self)
		local list = {}
		for _, child in self._children do
			if child.ClassName == "Player" then
				table.insert(list, child)
			end
		end
		return list
	end,
	GetPlayerByUserId = function(self, userId)
		for _, child in self._children do
			if child.ClassName == "Player" and child.UserId == userId then
				return child
			end
		end
		return nil
	end,
	GetPlayerFromCharacter = function()
		return nil
	end,
	GetUserThumbnailAsync = function(_, userId)
		return `rbxthumb://type=AvatarHeadShot&id={userId}&w=150&h=150`, true
	end,
	GetNameFromUserIdAsync = function(_, userId)
		return "Oyuncu" .. tostring(userId)
	end,
	GetUserIdFromNameAsync = function()
		return 1
	end,
}

Defaults.Player = {
	AccountAge = 400,
	MembershipType = Enum.MembershipType.None,
	FollowUserId = 0,
	Team = nil,
	Neutral = true,
}
Methods.Player = {
	Kick = function(self, message)
		Sim.kicked[self] = message or ""
		print(`[sim] {self.Name} atıldı: {message or ""}`)
		task.defer(function()
			Sim.removePlayer(self)
		end)
	end,
	LoadCharacter = function(self)
		table.insert(Sim.violations, `LoadCharacter çağrıldı ({self.Name}): bu oyunda karakter olmamalı`)
	end,
	LoadCharacterAsync = function(self)
		table.insert(Sim.violations, `LoadCharacterAsync çağrıldı ({self.Name}): bu oyunda karakter olmamalı`)
	end,
	GetMouse = function(self)
		local mouse = rawget(self, "_mouse")
		if not mouse then
			mouse = newInstance("Mouse")
			applyNow(mouse._p, { X = 960, Y = 540, ViewSizeX = 1920, ViewSizeY = 1080, Hit = CFrame.identity })
			rawset(self, "_mouse", mouse)
		end
		return mouse
	end,
	IsInGroup = function(self, groupId)
		local groups = Sim.groups[self.UserId]
		return groups ~= nil and groups[groupId] == true
	end,
	IsInGroupAsync = function(self, groupId)
		local groups = Sim.groups[self.UserId]
		return groups ~= nil and groups[groupId] == true
	end,
	GetRankInGroup = function()
		return 0
	end,
	GetRoleInGroup = function()
		return "Guest"
	end,
	IsFriendsWithAsync = function(self, userId)
		Sim.friendQueries += 1
		local a, b = math.min(self.UserId, userId), math.max(self.UserId, userId)
		local failures = Sim.friendFailures[`{a}:{b}`] or 0
		if failures > 0 then
			Sim.friendFailures[`{a}:{b}`] = failures - 1
			error("HTTP 429 (Too Many Requests)")
		end
		return Sim.friends[`{a}:{b}`] == true
	end,
	GetJoinData = function(self)
		local data = Sim.joinData[self.UserId]
		return if data then table.clone(data) else {}
	end,
	RequestStreamAroundAsync = function() end,
	SetAccountAge = function() end,
}

Methods.RunService = {
	IsServer = function()
		return currentRealm == "server"
	end,
	IsClient = function()
		return currentRealm == "client"
	end,
	IsStudio = function()
		return false
	end,
	IsRunning = function()
		return true
	end,
	IsRunMode = function()
		return false
	end,
	IsEdit = function()
		return false
	end,
	BindToRenderStep = function(self, name, priority, callback)
		local steps = rawget(self, "_renderSteps")
		if not steps then
			steps = {}
			rawset(self, "_renderSteps", steps)
		end
		table.insert(steps, { name = name, priority = priority, callback = callback })
		table.sort(steps, function(a, b)
			return a.priority < b.priority
		end)
	end,
	UnbindFromRenderStep = function(self, name)
		local steps = rawget(self, "_renderSteps")
		if steps then
			for index = #steps, 1, -1 do
				if steps[index].name == name then
					table.remove(steps, index)
				end
			end
		end
	end,
}

-- uzak olaylar: tablo ve buffer argümanları kopyalanır (gerçekte ağdan geçer), işlevler ve metatablolar düşer
local function copyValue(value, depth)
	if type(value) == "function" or type(value) == "thread" then
		return nil
	end
	if type(value) == "buffer" then
		local copy = buffer.create(buffer.len(value))
		buffer.copy(copy, 0, value)
		return copy
	end
	if type(value) ~= "table" or getmetatable(value) ~= nil then
		return value
	end
	if depth > 40 then
		error("uzak olay argümanı çok derin (döngü olabilir)")
	end
	local copy = {}
	for key, item in value do
		copy[copyValue(key, depth + 1)] = copyValue(item, depth + 1)
	end
	return copy
end

local function copyArgs(...)
	local args = table.pack(...)
	for index = 1, args.n do
		args[index] = copyValue(args[index], 0)
	end
	return args
end

local function countRemote(self, direction)
	local key = direction .. " " .. tostring(self._p.Name)
	Sim.remoteCounts[key] = (Sim.remoteCounts[key] or 0) + 1
end

local function deferFire(signal, ...)
	local args = table.pack(...)
	table.insert(deferred, {
		co = threadOf(function()
			fire(signal, table.unpack(args, 1, args.n))
		end),
		args = table.pack(),
	})
end

Methods.BaseRemoteEvent = {
	FireServer = function(self, ...)
		countRemote(self, "→sunucu")
		local args = copyArgs(...)
		deferFire(signalOf(self, "OnServerEvent"), Sim.localPlayer, table.unpack(args, 1, args.n))
	end,
	FireClient = function(self, player, ...)
		if not isInstance(player) or player.ClassName ~= "Player" then
			error("FireClient: ilk argüman oyuncu olmalı, gelen " .. typeof(player), 2)
		end
		countRemote(self, "→istemci")
		if player == Sim.localPlayer then
			local args = copyArgs(...)
			deferFire(signalOf(self, "OnClientEvent"), table.unpack(args, 1, args.n))
		else
			copyArgs(...)
		end
	end,
	FireAllClients = function(self, ...)
		countRemote(self, "→herkes")
		local args = copyArgs(...)
		if Sim.localPlayer then
			deferFire(signalOf(self, "OnClientEvent"), table.unpack(args, 1, args.n))
		end
	end,
}

Methods.RemoteFunction = {
	InvokeServer = function(self, ...)
		countRemote(self, "→sunucu (çağrı)")
		local handler = self._p.OnServerInvoke
		if not handler then
			error("InvokeServer: OnServerInvoke atanmadı (" .. tostring(self._p.Name) .. ")", 2)
		end
		local args = copyArgs(...)
		local previous = currentRealm
		currentRealm = "server"
		local results = table.pack(handler(Sim.localPlayer, table.unpack(args, 1, args.n)))
		currentRealm = previous
		return table.unpack(results, 1, results.n)
	end,
	InvokeClient = function(self, _player, ...)
		local handler = self._p.OnClientInvoke
		if not handler then
			error("InvokeClient: OnClientInvoke atanmadı", 2)
		end
		return handler(...)
	end,
}

Methods.BindableEvent = {
	Fire = function(self, ...)
		fire(signalOf(self, "Event"), ...)
	end,
}
Methods.BindableFunction = {
	Invoke = function(self, ...)
		return self._p.OnInvoke(...)
	end,
}

Methods.CollectionService = {
	AddTag = function(_, instance, tag)
		M.AddTag(instance, tag)
	end,
	RemoveTag = function(_, instance, tag)
		M.RemoveTag(instance, tag)
	end,
	HasTag = function(_, instance, tag)
		return M.HasTag(instance, tag)
	end,
	GetTags = function(_, instance)
		return M.GetTags(instance)
	end,
	GetTagged = function(_, tag)
		local list = {}
		local set = tagged[tag]
		if set then
			for instance in set do
				if rawget(instance, "_inGame") then
					table.insert(list, instance)
				end
			end
		end
		return list
	end,
	GetInstanceAddedSignal = function(_, tag)
		local signal = tagAdded[tag]
		if not signal then
			signal = newSignal("TagAdded:" .. tag)
			tagAdded[tag] = signal
		end
		return signal
	end,
	GetInstanceRemovedSignal = function(_, tag)
		local signal = tagRemoved[tag]
		if not signal then
			signal = newSignal("TagRemoved:" .. tag)
			tagRemoved[tag] = signal
		end
		return signal
	end,
}

Defaults.Tween = { PlaybackState = Enum.PlaybackState.Begin }
Methods.Tween = {
	Play = function(self)
		local info = self._p.TweenInfo
		rawset(self, "_run", (rawget(self, "_run") or 0) + 1)
		local run = rawget(self, "_run")
		self.PlaybackState = Enum.PlaybackState.Playing
		task.delay((info.DelayTime or 0) + (info.Time or 0), function()
			if rawget(self, "_run") ~= run or self.PlaybackState ~= Enum.PlaybackState.Playing then
				return
			end
			local target = self._p.Instance
			if target and not rawget(target, "_destroyed") then
				applyNow(target, rawget(self, "_goals"))
			end
			self.PlaybackState = Enum.PlaybackState.Completed
			fireNamed(self, "Completed", Enum.PlaybackState.Completed)
		end)
	end,
	Cancel = function(self)
		rawset(self, "_run", (rawget(self, "_run") or 0) + 1)
		self.PlaybackState = Enum.PlaybackState.Cancelled
		fireNamed(self, "Completed", Enum.PlaybackState.Cancelled)
	end,
	Pause = function(self)
		rawset(self, "_run", (rawget(self, "_run") or 0) + 1)
		self.PlaybackState = Enum.PlaybackState.Paused
	end,
}
Methods.TweenService = {
	Create = function(_, instance, info, goals)
		if not isInstance(instance) then
			error("TweenService:Create: örnek bekleniyordu, gelen " .. typeof(instance), 2)
		end
		if typeof(info) ~= "TweenInfo" then
			error("TweenService:Create: TweenInfo bekleniyordu, gelen " .. typeof(info), 2)
		end
		local tween = newInstance("Tween")
		applyNow(tween._p, { Instance = instance, TweenInfo = info })
		rawset(tween, "_goals", goals)
		return tween
	end,
	GetValue = function(_, alpha)
		return alpha
	end,
}

-- veri depoları (bellekte)
local function deepCopy(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in value do
		copy[key] = deepCopy(item)
	end
	return copy
end

local stores = {}
Sim.stores = stores

local function storeData(self)
	local name = rawget(self, "_store")
	local data = stores[name]
	if not data then
		data = {}
		stores[name] = data
	end
	return data
end

local KeyInfoMeta = { __type = "DataStoreKeyInfo" }
KeyInfoMeta.__index = {
	GetUserIds = function()
		return {}
	end,
	GetMetadata = function()
		return {}
	end,
}
local function keyInfo()
	return setmetatable({ CreatedTime = 0, UpdatedTime = math.floor(now * 1000), Version = "1" }, KeyInfoMeta)
end

Methods.GlobalDataStore = {
	GetAsync = function(self, key)
		return deepCopy(storeData(self)[key]), keyInfo()
	end,
	SetAsync = function(self, key, value)
		storeData(self)[key] = deepCopy(value)
		return "1"
	end,
	UpdateAsync = function(self, key, transform)
		local faults = Sim.updateFaults[key]
		local fault = if faults then table.remove(faults, 1) else nil
		if fault == "before" then
			error("sim: UpdateAsync isteği reddedildi", 2)
		end
		local data = storeData(self)
		local result = transform(deepCopy(data[key]), keyInfo())
		if fault == "after" then
			error("sim: UpdateAsync yazılamadı", 2)
		end
		if result ~= nil then
			data[key] = deepCopy(result)
		end
		if fault == "commit" then
			error("sim: UpdateAsync yanıtı kayboldu", 2)
		end
		return deepCopy(result), keyInfo()
	end,
	RemoveAsync = function(self, key)
		local data = storeData(self)
		local old = data[key]
		data[key] = nil
		return old, keyInfo()
	end,
	IncrementAsync = function(self, key, delta)
		local data = storeData(self)
		data[key] = (data[key] or 0) + (delta or 1)
		return data[key]
	end,
}
Methods.OrderedDataStore = {
	GetSortedAsync = function(self, ascending, pageSize)
		local entries = {}
		for key, value in storeData(self) do
			table.insert(entries, { key = key, value = value })
		end
		table.sort(entries, function(a, b)
			if ascending then
				return a.value < b.value
			end
			return a.value > b.value
		end)
		local page = {}
		for index = 1, math.min(pageSize or 50, #entries) do
			page[index] = entries[index]
		end
		return setmetatable({ IsFinished = true }, {
			__type = "DataStorePages",
			__index = {
				GetCurrentPage = function()
					return page
				end,
				AdvanceToNextPageAsync = function() end,
			},
		})
	end,
}

local function getStore(className)
	return function(_, name, scope)
		local key = className .. ":" .. tostring(name) .. ":" .. tostring(scope or "global")
		local store = newInstance(className)
		store._p.Name = tostring(name)
		rawset(store, "_store", key)
		return store
	end
end
Methods.DataStoreService = {
	GetDataStore = getStore("DataStore"),
	GetGlobalDataStore = function(self)
		return getStore("DataStore")(self, "__global")
	end,
	GetOrderedDataStore = getStore("OrderedDataStore"),
	GetRequestBudgetForRequestType = function()
		return 100
	end,
}

-- Görünen adlar: Sim.displayNames[numara] varsa o, yoksa "Gorunen<numara>" (sunucuda olmayan oyuncular için)
Sim.displayNames = {}
Methods.UserService = {
	GetUserInfosByUserIdsAsync = function(_, userIds)
		local infos = {}
		for _, userId in userIds do
			table.insert(infos, {
				Id = userId,
				Username = "Oyuncu" .. tostring(userId),
				DisplayName = Sim.displayNames[userId] or ("Gorunen" .. tostring(userId)),
				HasVerifiedBadge = false,
			})
		end
		return infos
	end,
}

Methods.MarketplaceService = {
	UserOwnsGamePassAsync = function(_, userId, passId)
		local owned = Sim.ownedPasses[userId]
		return owned ~= nil and owned[passId] == true
	end,
	PlayerOwnsAsset = function()
		return false
	end,
	PromptGamePassPurchase = function(_, player, passId)
		table.insert(Sim.prompts, { kind = "GamePass", player = player, id = passId })
	end,
	PromptProductPurchase = function(_, player, productId)
		table.insert(Sim.prompts, { kind = "Product", player = player, id = productId })
	end,
	PromptPurchase = function(_, player, assetId)
		table.insert(Sim.prompts, { kind = "Asset", player = player, id = assetId })
	end,
	GetProductInfo = function(_, id)
		return {
			Name = "Ürün " .. tostring(id),
			Description = "",
			PriceInRobux = 99,
			ProductId = id,
			AssetId = id,
			IsForSale = true,
			IconImageAssetId = 0,
		}
	end,
}

local guid = 0
Methods.HttpService = {
	GenerateGUID = function(_, wrap)
		guid += 1
		local text = string.format("00000000-0000-4000-8000-%012d", guid)
		return if wrap == false then text else "{" .. text .. "}"
	end,
	-- en küçük JSON yazıcısı (bildirim isteği gövdesi): tablo (dizi ya da nesne), yazı, sayı, boolean
	JSONEncode = function(_, value)
		local function encode(item)
			local kind = type(item)
			if kind == "string" then
				return '"'
					.. item:gsub('[%c"\\]', function(ch)
						return string.format("\\u%04x", string.byte(ch))
					end)
					.. '"'
			elseif kind == "number" then
				if item ~= item or item == math.huge or item == -math.huge then
					error("JSONEncode: sonlu olmayan sayı", 3)
				end
				return if item == math.floor(item) then string.format("%d", item) else tostring(item)
			elseif kind == "boolean" then
				return tostring(item)
			elseif kind == "table" then
				if #item > 0 then
					local parts = {}
					for _, child in ipairs(item) do
						table.insert(parts, encode(child))
					end
					return "[" .. table.concat(parts, ",") .. "]"
				end
				local keys = {}
				for key in item do
					table.insert(keys, tostring(key))
				end
				table.sort(keys)
				local parts = {}
				for _, key in keys do
					table.insert(parts, encode(key) .. ":" .. encode(item[key]))
				end
				return "{" .. table.concat(parts, ",") .. "}"
			end
			error("JSONEncode: desteklenmeyen tür " .. kind, 3)
		end
		return encode(value)
	end,
	-- gizli değer: gerçekte Secret nesnesi; burada yalnız adını taşıyan tablo (değer RequestAsync kaydına geçer)
	GetSecret = function(_, name)
		local value = Sim.secrets[name]
		if value == nil then
			error("Can't find secret with given key", 2)
		end
		return { __secret = name }
	end,
	RequestAsync = function(_, options)
		if Sim.httpError then
			error(Sim.httpError, 2)
		end
		local headers = {}
		local secret = nil
		for key, value in options.Headers or {} do
			if type(value) == "table" and value.__secret then
				secret = Sim.secrets[value.__secret]
				headers[key] = "<secret>"
			else
				headers[key] = value
			end
		end
		table.insert(Sim.httpRequests, {
			Url = options.Url,
			Method = options.Method,
			Headers = headers,
			Body = options.Body,
			secret = secret,
		})
		local status = Sim.httpStatus
		return {
			Success = status >= 200 and status < 300,
			StatusCode = status,
			StatusMessage = "",
			Headers = {},
			Body = "{}",
		}
	end,
	JSONDecode = function()
		error("HttpService:JSONDecode sahte Roblox'ta yok", 2)
	end,
	UrlEncode = function(_, text)
		return text
	end,
}

Defaults.UserInputService = {
	TouchEnabled = false,
	KeyboardEnabled = true,
	MouseEnabled = true,
	GamepadEnabled = false,
	VREnabled = false,
	MouseBehavior = Enum.MouseBehavior.Default,
	MouseIconEnabled = true,
	MouseDeltaSensitivity = 1,
	OnScreenKeyboardVisible = false,
}
Methods.UserInputService = {
	GetMouseLocation = function()
		return vec2(960, 540)
	end,
	GetMouseDelta = function()
		return vec2(0, 0)
	end,
	IsKeyDown = function()
		return false
	end,
	IsMouseButtonPressed = function()
		return false
	end,
	GetKeysPressed = function()
		return {}
	end,
	GetMouseButtonsPressed = function()
		return {}
	end,
	GetFocusedTextBox = function()
		return nil
	end,
	GetLastInputType = function()
		return Enum.UserInputType.MouseMovement
	end,
	GetConnectedGamepads = function()
		return {}
	end,
	GetGamepadConnected = function()
		return false
	end,
	GetStringForKeyCode = function(_, keyCode)
		return keyCode.Name
	end,
}

Methods.ContextActionService = {
	BindAction = function(self, name, callback)
		local actions = rawget(self, "_actions")
		if not actions then
			actions = {}
			rawset(self, "_actions", actions)
		end
		actions[name] = callback
	end,
	BindActionAtPriority = function(self, name, callback)
		Methods.ContextActionService.BindAction(self, name, callback)
	end,
	UnbindAction = function(self, name)
		local actions = rawget(self, "_actions")
		if actions then
			actions[name] = nil
		end
	end,
	SetTitle = function() end,
	SetPosition = function() end,
	SetImage = function() end,
	GetButton = function()
		return nil
	end,
}

Defaults.GuiService = { TopbarInset = Types.Rect.new(0, 0, 1920, 36), MenuIsOpen = false, AutoSelectGuiEnabled = true }
Methods.GuiService = {
	GetGuiInset = function()
		return vec2(0, 36), vec2(0, 0)
	end,
	IsTenFootInterface = function()
		return false
	end,
	GetScreenResolution = function()
		return vec2(1920, 1080)
	end,
}

Methods.StarterGui = {
	SetCoreGuiEnabled = function() end,
	GetCoreGuiEnabled = function()
		return false
	end,
	SetCore = function() end,
	GetCore = function()
		return nil
	end,
}

Defaults.LocalizationService = { RobloxLocaleId = "tr-tr", SystemLocaleId = "tr-tr" }
Methods.LocalizationService = {
	GetCountryRegionForPlayerAsync = function()
		return "TR"
	end,
	GetTranslatorForPlayerAsync = function()
		error("çevirmen yok (sahte Roblox)", 2)
	end,
}

Methods.TextService = {
	GetTextSize = function(_, text, fontSize)
		return vec2(math.ceil(#text * fontSize * 0.5), fontSize)
	end,
	GetTextBoundsAsync = function()
		return vec2(100, 16)
	end,
	FilterStringAsync = function(_, text)
		return setmetatable({}, {
			__index = {
				GetNonChatStringForBroadcastAsync = function()
					return text
				end,
				GetNonChatStringForUserAsync = function()
					return text
				end,
				GetChatForUserAsync = function()
					return text
				end,
			},
		})
	end,
}

Defaults.Lighting = {
	Ambient = color3(0.27, 0.27, 0.27),
	OutdoorAmbient = color3(0.27, 0.27, 0.27),
	Brightness = 3,
	ClockTime = 14,
	TimeOfDay = "14:00:00",
	ColorShift_Top = color3(0, 0, 0),
	ColorShift_Bottom = color3(0, 0, 0),
	EnvironmentDiffuseScale = 1,
	EnvironmentSpecularScale = 1,
	ExposureCompensation = 0,
	FogColor = color3(0.75, 0.75, 0.75),
	FogStart = 0,
	FogEnd = 100000,
	GeographicLatitude = 41.7,
	GlobalShadows = true,
	ShadowSoftness = 0.2,
}
Methods.Lighting = {
	GetMinutesAfterMidnight = function(self)
		return self.ClockTime * 60
	end,
	SetMinutesAfterMidnight = function(self, minutes)
		self.ClockTime = minutes / 60
	end,
	GetSunDirection = function()
		return vec3(0.3, 0.8, 0.5).Unit
	end,
	GetMoonDirection = function()
		return vec3(-0.3, -0.8, -0.5).Unit
	end,
}

Methods.Debris = {
	AddItem = function(_, instance, lifetime)
		task.delay(lifetime or 10, function()
			if isInstance(instance) then
				instance:Destroy()
			end
		end)
	end,
}

Methods.PolicyService = {
	GetPolicyInfoForPlayerAsync = function()
		return {
			ArePaidRandomItemsRestricted = false,
			AllowedExternalLinkReferences = {},
			IsPaidItemTradingAllowed = true,
			IsSubjectToChinaPolicies = false,
		}
	end,
}
Methods.BadgeService = {
	UserHasBadgeAsync = function(_, userId, badgeId)
		local owned = Sim.badgesOwned[userId]
		return owned ~= nil and owned[badgeId] == true
	end,
	AwardBadge = function(_, userId, badgeId)
		if Sim.badgeFailures > 0 then
			Sim.badgeFailures -= 1
			error("BadgeService:AwardBadge: geçici hata (deneme)", 2)
		end
		local owned = Sim.badgesOwned[userId] or {}
		Sim.badgesOwned[userId] = owned
		owned[badgeId] = true
		table.insert(Sim.badgeAwards, { userId = userId, badgeId = badgeId })
		return true
	end,
}
Methods.ContentProvider = { PreloadAsync = function() end }
Methods.PhysicsService = {
	RegisterCollisionGroup = function() end,
	CollisionGroupSetCollidable = function() end,
	IsCollisionGroupRegistered = function()
		return true
	end,
}
Methods.MessagingService = {
	PublishAsync = function() end,
	SubscribeAsync = function()
		return newSignal("Messaging"):Connect(function() end)
	end,
}
Methods.SoundService = { PlayLocalSound = function() end }
Methods.AnalyticsService = {
	LogOnboardingFunnelStepEvent = function() end,
	LogFunnelStepEvent = function() end,
	LogEconomyEvent = function() end,
	LogCustomEvent = function() end,
	LogProgressionEvent = function() end,
}
Methods.TeleportService = {
	Teleport = function() end,
	-- ışınlanma kaydedilir (gerçekte oyuncu bir süre sonra sunucudan çıkar; denemede kalır)
	TeleportAsync = function(_, placeId, players, options)
		if Sim.teleportError then
			error(Sim.teleportError, 0)
		end
		local list = {}
		for _, player in players do
			table.insert(list, player)
		end
		table.insert(Sim.teleports, {
			placeId = placeId,
			players = list,
			code = if options then options.ReservedServerAccessCode else nil,
			data = if options then deepCopy(rawget(options, "_teleportData")) else nil,
		})
		return newInstance("TeleportAsyncResult")
	end,
	ReserveServer = function(_, placeId)
		local index = #Sim.reservations + 1
		local entry = { placeId = placeId, code = `sim-code-{index}`, privateId = `sim-ps-{index}` }
		table.insert(Sim.reservations, entry)
		return entry.code, entry.privateId
	end,
	GetLocalPlayerTeleportData = function()
		return nil
	end,
}
Methods.TeleportOptions = {
	SetTeleportData = function(self, data)
		rawset(self, "_teleportData", deepCopy(data))
	end,
	GetTeleportData = function(self)
		return deepCopy(rawget(self, "_teleportData"))
	end,
}

-- MemoryStore sıralı haritaları (bellekte; süre sanal zamanla dolar): Sim.memory[ad][anahtar] = { value, expires }
local memory = {}
Sim.memory = memory

local function liveEntries(self)
	local name = rawget(self, "_map")
	local data = memory[name]
	if not data then
		data = {}
		memory[name] = data
	end
	for key, entry in data do
		if entry.expires < now then
			data[key] = nil
		end
	end
	return data
end

local function expiry(seconds)
	if type(seconds) ~= "number" or seconds <= 0 or seconds > 3888000 then
		error("MemoryStore: geçersiz süre", 3)
	end
	return now + seconds
end

Methods.MemoryStoreService = {
	GetSortedMap = function(_, name)
		local map = newInstance("MemoryStoreSortedMap")
		map._p.Name = tostring(name)
		rawset(map, "_map", tostring(name))
		return map
	end,
}
Methods.MemoryStoreSortedMap = {
	GetAsync = function(self, key)
		local entry = liveEntries(self)[key]
		return if entry then deepCopy(entry.value) else nil
	end,
	SetAsync = function(self, key, value, seconds, sortKey)
		liveEntries(self)[key] = { value = deepCopy(value), expires = expiry(seconds), sortKey = sortKey }
		return true
	end,
	-- dönüşüm (değer, sıralama anahtarı) döndürür; nil değer yazmaz
	UpdateAsync = function(self, key, transform, seconds)
		local data = liveEntries(self)
		local entry = data[key]
		local result, sortKey =
			transform(if entry then deepCopy(entry.value) else nil, if entry then entry.sortKey else nil)
		if result ~= nil then
			data[key] = { value = deepCopy(result), expires = expiry(seconds), sortKey = sortKey }
		end
		return deepCopy(result)
	end,
	RemoveAsync = function(self, key)
		liveEntries(self)[key] = nil
	end,
	-- sıra: sıralama anahtarı olanlar önce (anahtara göre artan), sonra anahtar. Sınırlar dışlayıcı:
	-- { sortKey = s } ve/veya { key = k } (yalnız sıralama anahtarı sayısal kayıtlar için)
	GetRangeAsync = function(self, direction, count, lower, upper)
		local data = liveEntries(self)
		local keys = {}
		for key in data do
			table.insert(keys, key)
		end
		local function before(a, b)
			local sa, sb = data[a].sortKey, data[b].sortKey
			if sa ~= nil and sb ~= nil and sa ~= sb then
				return sa < sb
			elseif (sa == nil) ~= (sb == nil) then
				return sa ~= nil
			end
			return a < b
		end
		local function inside(key)
			local sortKey = data[key].sortKey
			if lower and lower.sortKey ~= nil and (sortKey == nil or sortKey <= lower.sortKey) then
				return false
			end
			if upper and upper.sortKey ~= nil and (sortKey == nil or sortKey >= upper.sortKey) then
				return false
			end
			if lower and lower.key ~= nil and lower.sortKey == nil and key <= lower.key then
				return false
			end
			if upper and upper.key ~= nil and upper.sortKey == nil and key >= upper.key then
				return false
			end
			return true
		end
		local descending = string.find(tostring(direction), "Descending", 1, true) ~= nil
		table.sort(keys, function(a, b)
			if descending then
				return before(b, a)
			end
			return before(a, b)
		end)
		local list = {}
		for _, key in keys do
			if #list >= math.min(count or 1, 200) then
				break
			end
			if inside(key) then
				table.insert(list, { key = key, value = deepCopy(data[key].value), sortKey = data[key].sortKey })
			end
		end
		return list
	end,
}
Methods.GroupService = {
	GetGroupsAsync = function(_, userId)
		Sim.groupQueries += 1
		local list = {}
		for groupId in Sim.groups[userId] or {} do
			table.insert(list, { Id = groupId, Name = "Grup", Rank = 1, Role = "Member", IsPrimary = false })
		end
		return list
	end,
	PromptJoinAsync = function(_, groupId)
		table.insert(Sim.groupPrompts, groupId)
		return nil
	end,
}
Methods.ExperienceNotificationService = {
	CanPromptOptInAsync = function()
		Sim.optInChecks += 1
		return Sim.canOptIn == true
	end,
	PromptOptIn = function()
		Sim.optInPrompts += 1
	end,
}
Methods.SocialService = {
	CanSendGameInviteAsync = function()
		return Sim.canInvite == true
	end,
	PromptGameInvite = function(_, player)
		table.insert(Sim.invitePrompts, player)
	end,
}

-- ---------------------------------------------------------------- oyun kodunun gördüğü ortam
local function warn(...)
	local parts = table.pack(...)
	for index = 1, parts.n do
		parts[index] = tostring(parts[index])
	end
	local text = table.concat(parts, " ")
	table.insert(Sim.warnings, text)
	print("[UYARI] " .. text)
end

local environment = nil

--- Modül başlıklarının (gen/*.luau) okuduğu tablo: Roblox'un genel adları.
function Sim.env()
	if environment then
		return environment
	end
	environment = {
		game = Sim.game,
		workspace = Sim.game:GetService("Workspace"),
		Instance = Instance,
		Vector3 = Types.Vector3,
		Vector2 = Types.Vector2,
		CFrame = Types.CFrame,
		Color3 = Types.Color3,
		UDim = Types.UDim,
		UDim2 = Types.UDim2,
		Enum = Enum,
		Random = Types.Random,
		TweenInfo = Types.TweenInfo,
		NumberRange = Types.NumberRange,
		NumberSequence = Types.NumberSequence,
		NumberSequenceKeypoint = Types.NumberSequenceKeypoint,
		ColorSequence = Types.ColorSequence,
		ColorSequenceKeypoint = Types.ColorSequenceKeypoint,
		Rect = Types.Rect,
		Region3 = Types.Region3,
		Ray = Types.Ray,
		RaycastParams = Types.RaycastParams,
		OverlapParams = Types.OverlapParams,
		Font = Types.Font,
		BrickColor = Types.BrickColor,
		PhysicalProperties = Types.PhysicalProperties,
		DateTime = Types.DateTime,
		task = task,
		typeof = typeof,
		warn = warn,
		tick = function()
			return 1700000000 + clockOffset + now
		end,
		time = function()
			return now
		end,
		elapsedTime = function()
			return now
		end,
		wait = function(duration)
			return task.wait(duration), now
		end,
		spawn = function(fn)
			task.defer(fn)
		end,
		delay = function(duration, fn)
			task.delay(duration, fn)
		end,
		shared = {},
		-- saat sanal zamana bağlı: hız sınırları ve süre hesapları ilerletilen zamanı görür
		os = {
			clock = function()
				return now
			end,
			time = function(value)
				if value then
					return os.time(value)
				end
				return 1700000000 + clockOffset + math.floor(now)
			end,
			date = os.date,
			difftime = os.difftime,
		},
	}
	return environment
end

-- ---------------------------------------------------------------- modüller ve betikler
local moduleCache = { server = {}, client = {} }

local function requireFor(realm)
	local cache = moduleCache[realm]
	local function requireModule(module)
		if not isInstance(module) then
			error("require: ModuleScript bekleniyordu, gelen " .. typeof(module), 2)
		end
		if module.ClassName ~= "ModuleScript" then
			error("require: " .. M.GetFullName(module) .. " bir ModuleScript değil (" .. module.ClassName .. ")", 2)
		end
		local entry = cache[module]
		if entry then
			while entry.state == "loading" do
				if entry.co == coroutine.running() then
					error("Modül kendini dolaylı olarak çağırıyor (döngü): " .. M.GetFullName(module), 2)
				end
				task.wait()
			end
			if entry.state == "error" then
				error("Modül yüklenirken hata vermişti: " .. M.GetFullName(module), 2)
			end
			return entry.value
		end
		local source = rawget(module, "_src")
		if not source then
			error("Modülün kaynağı yok: " .. M.GetFullName(module), 2)
		end
		entry = { state = "loading", co = coroutine.running() }
		cache[module] = entry
		local results = table.pack(xpcall(source, function(message)
			return debug.traceback(tostring(message), 2)
		end, module, requireModule, Sim.env()))
		if not results[1] then
			entry.state = "error"
			error(`{M.GetFullName(module)} yüklenemedi: {results[2]}`, 0)
		end
		if results.n ~= 2 then
			entry.state = "error"
			error(`Modül tam bir değer döndürmeli: {M.GetFullName(module)} ({results.n - 1} değer döndü)`, 0)
		end
		entry.state = "ready"
		entry.value = results[2]
		return entry.value
	end
	return requireModule
end

--- Belirtilen tarafta bir ModuleScript yükler (deneme senaryoları için).
function Sim.require(realm, module)
	local previous = currentRealm
	currentRealm = realm
	local ok, result = pcall(requireFor(realm), module)
	currentRealm = previous
	if not ok then
		error(result, 0)
	end
	return result
end

--- Bir betiği (Script / LocalScript) kendi iş parçacığında çalıştırır; iş parçacığını döndürür.
function Sim.runScript(scriptInstance, realm)
	local source = rawget(scriptInstance, "_src")
	if not source then
		error("Betiğin kaynağı yok: " .. M.GetFullName(scriptInstance))
	end
	local co = coroutine.create(function()
		source(scriptInstance, requireFor(realm), Sim.env())
	end)
	realmOf[co] = realm
	resume(co)
	return co
end

--- Belirtilen tarafta bir işlevi yeni iş parçacığında çalıştırır.
function Sim.run(realm, fn, ...)
	local co = coroutine.create(fn)
	realmOf[co] = realm
	resume(co, ...)
	return co
end

-- ---------------------------------------------------------------- kurulum
--- Proje ağacından (gen/tree.luau) oyun ağacını kurar.
function Sim.build(tree)
	local game = newInstance("DataModel")
	game._p.Name = "Game"
	rawset(game, "_inGame", true)
	Sim.game = game

	local function make(node, parent)
		local instance = newInstance(node.class)
		instance._p.Name = node.name
		if node.props then
			for key, value in node.props do
				instance._p[key] = value
			end
		end
		if node.src then
			rawset(instance, "_src", node.src)
			rawset(instance, "_path", node.path)
		end
		setParent(instance, parent)
		for _, child in node.children or {} do
			make(child, instance)
		end
		return instance
	end
	for _, child in tree.children or {} do
		make(child, game)
	end

	local workspace = game:GetService("Workspace")
	local terrainInstance = newInstance("Terrain")
	terrainInstance._p.Name = "Terrain"
	terrainInstance._p.Anchored = true
	setParent(terrainInstance, workspace)
	local camera = newInstance("Camera")
	camera._p.Name = "Camera"
	setParent(camera, workspace)
	workspace._p.CurrentCamera = camera
	for _, name in
		{
			"Players",
			"ReplicatedStorage",
			"ServerScriptService",
			"ServerStorage",
			"StarterGui",
			"StarterPlayer",
			"Lighting",
			"RunService",
			"SoundService",
		}
	do
		game:GetService(name)
	end
	local starterPlayer = game:GetService("StarterPlayer")
	if not starterPlayer:FindFirstChild("StarterPlayerScripts") then
		local scripts = newInstance("StarterPlayerScripts")
		scripts._p.Name = "StarterPlayerScripts"
		setParent(scripts, starterPlayer)
	end
	return game
end

--- Sunucu betiklerini başlatır; iş parçacıklarını döndürür.
function Sim.startServer()
	local threads = {}
	for _, service in { "ServerScriptService", "Workspace" } do
		for _, instance in Sim.game:GetService(service):GetDescendants() do
			if instance.ClassName == "Script" and instance._p.Disabled ~= true and instance._p.Enabled ~= false then
				table.insert(threads, { script = instance, co = Sim.runScript(instance, "server") })
			end
		end
	end
	flushDeferred()
	return threads
end

--- Oyuncu ekler (PlayerAdded tetiklenir).
function Sim.addPlayer(name, userId, locale)
	local players = Sim.game:GetService("Players")
	local player = newInstance("Player")
	applyNow(player._p, {
		Name = name,
		DisplayName = name,
		UserId = userId,
		LocaleId = locale or "tr-tr",
	})
	for _, childClass in { "PlayerGui", "PlayerScripts", "Backpack" } do
		local child = newInstance(childClass)
		child._p.Name = childClass
		setParent(child, player)
	end
	setParent(player, players)
	fireNamed(players, "PlayerAdded", player)
	flushDeferred()
	return player
end

--- Başka bir oyuncunun istemcisi sunucuya uzak olay yollar (gerçekte her oyuncunun kendi istemcisi FireServer
--- çağırır; sunucu olayı o oyuncuyla alır). Denemede yalnız bir istemci çalışır, öbür oyuncular bununla istek yollar.
--- O oyuncuya giden yanıtlar (FireClient) yerel istemciye ulaşmaz.
function Sim.fireServerAs(player, remote, ...)
	if not isInstance(player) or player.ClassName ~= "Player" then
		error("fireServerAs: ilk argüman oyuncu olmalı", 2)
	end
	if not isInstance(remote) or remote.ClassName ~= "RemoteEvent" then
		error("fireServerAs: ikinci argüman RemoteEvent olmalı", 2)
	end
	countRemote(remote, "→sunucu")
	local args = copyArgs(...)
	deferFire(signalOf(remote, "OnServerEvent"), player, table.unpack(args, 1, args.n))
end

--- Oyuncuyu çıkarır (PlayerRemoving tetiklenir).
function Sim.removePlayer(player)
	if rawget(player, "_destroyed") or rawget(player, "_parent") == nil then
		return
	end
	local players = Sim.game:GetService("Players")
	fireNamed(players, "PlayerRemoving", player)
	flushDeferred()
	if Sim.localPlayer == player then
		Sim.localPlayer = nil
	end
	player:Destroy()
end

--- Verilen oyuncu için istemciyi başlatır: StarterPlayerScripts ve StarterGui kopyalanır, LocalScript'ler çalışır.
function Sim.startClient(player)
	Sim.localPlayer = player
	local threads = {}
	local playerScripts = player:FindFirstChild("PlayerScripts")
	local playerGui = player:FindFirstChild("PlayerGui")
	local starterScripts = Sim.game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
	local copies = {}
	if starterScripts then
		for _, child in starterScripts:GetChildren() do
			local copy = child:Clone()
			setParent(copy, playerScripts)
			table.insert(copies, copy)
		end
	end
	for _, child in Sim.game:GetService("StarterGui"):GetChildren() do
		local copy = child:Clone()
		setParent(copy, playerGui)
		table.insert(copies, copy)
	end
	for _, copy in copies do
		local scripts = copy:GetDescendants()
		table.insert(scripts, 1, copy)
		for _, instance in scripts do
			if
				instance.ClassName == "LocalScript"
				and instance._p.Disabled ~= true
				and instance._p.Enabled ~= false
			then
				table.insert(threads, { script = instance, co = Sim.runScript(instance, "client") })
			end
		end
	end
	flushDeferred()
	return threads
end

-- ---------------------------------------------------------------- zamanı ilerletme
--- Bir kare ilerler: ertelenmişler, süresi gelen beklemeler, kare olayları.
function Sim.step(dt)
	local delta = dt or 1 / 30
	frame += 1
	now += delta
	flushDeferred()
	runTimers()
	flushDeferred()
	local runService = Sim.game:GetService("RunService")
	fireNamed(runService, "PreSimulation", delta)
	fireNamed(runService, "Stepped", now, delta)
	fireNamed(runService, "PostSimulation", delta)
	fireNamed(runService, "Heartbeat", delta)
	if Sim.localPlayer then
		local steps = rawget(runService, "_renderSteps")
		if steps then
			for _, step in table.clone(steps) do
				local co = coroutine.create(step.callback)
				realmOf[co] = "client"
				resume(co, delta)
			end
		end
		fireNamed(runService, "PreRender", delta)
		fireNamed(runService, "RenderStepped", delta)
	end
	flushDeferred()
end

--- Sanal zamanı saniye kadar ilerletir.
function Sim.advance(seconds, dt)
	local delta = dt or 1 / 30
	local steps = math.max(1, math.ceil(seconds / delta - 1e-9))
	for _ = 1, steps do
		Sim.step(delta)
	end
end

--- İş parçacıkları bitene kadar (ya da kare sınırına kadar) ilerler; bittiyse true.
function Sim.settle(threads, maxFrames, dt)
	local frames = 0
	local function running()
		for _, entry in threads do
			if coroutine.status(entry.co) ~= "dead" then
				return true
			end
		end
		return false
	end
	while running() and frames < maxFrames do
		Sim.step(dt)
		frames += 1
	end
	return not running(), frames
end

--- Kapanış: BindToClose geri çağrıları.
function Sim.close()
	for _, closer in closers do
		local co = coroutine.create(closer.fn)
		realmOf[co] = closer.realm
		resume(co, Enum.CloseReason.Unknown)
	end
	Sim.advance(5)
end

function Sim.now()
	return now
end

--- Oyunun gördüğü duvar saati (os.time: başlangıç + Sim.shiftClock kayması + sanal zaman). Deneme betiğinin kendi
--- os.time'ı gerçek saattir; sunucunun gününü ve haftasını hesaplarken bu kullanılır.
function Sim.osTime()
	return 1700000000 + clockOffset + math.floor(now)
end

--- Duvar saatini (os.time, tick) ileri alır; sanal zaman (os.clock, time, zamanlayıcılar) değişmez. Gerçekte de
--- sunucunun duvar saati oyun döngüsünden bağımsızdır: günlük ödül gibi takvim günü denemeleri için.
function Sim.shiftClock(seconds)
	clockOffset += math.floor(seconds)
end

Sim.flush = flushDeferred
Sim.fire = fireNamed
Sim.signalOf = signalOf
Sim.isInstance = isInstance
Sim.isA = isA
Sim.Types = Types
Sim.task = task
Sim.Instance = Instance

return Sim
