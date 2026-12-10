--!strict
-- Ana arayüz (kuş bakışı haritanın üstünde; karakter yok): sol üstte para kartı, altta beş düğmeli çubuk ve ipucu
-- balonu, sağ kenarda yuvarlak harita düğmeleri (garaj, yakınlaş, uzaklaş), tek seferde tek açık panel ve haritada
-- yeni hat seçimi (Ui/LinePicker). Paneller (Ui/*Panel) ilk açılışta kurulur; açıkken her yeni durumda yenilenir.
-- Esc / gamepad B / karartıya dokunmak paneli kapatır; hat seçimi sürüyorsa onu bırakır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Net = require(Shared:WaitForChild("Net"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local CheatPanel = require(Ui.CheatPanel)
local Components = require(Ui.Components)
local FleetPanel = require(Ui.FleetPanel)
local GalleryPanel = require(Ui.GalleryPanel)
local GaragePanel = require(Ui.GaragePanel)
local LinePicker = require(Ui.LinePicker)
local LinesPanel = require(Ui.LinesPanel)
local PassesPanel = require(Ui.PassesPanel)
local Router = require(Ui.Router)
local Text = require(Ui.Text)
local Theme = require(Ui.Theme)

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)

local Hud = {}

type Entry = {
	panel: Router.Panel,
	content: Frame,
	built: boolean,
}

type BarButton = {
	button: TextButton,
	scale: UIScale,
}

local BAR_ORDER = { "gallery", "lines", "fleet", "garage", "passes" }
local BAR_SHOWN = UDim2.new(0.5, 0, 1, -10)
local BAR_HIDDEN = UDim2.new(0.5, 0, 1, 160)
local HINT_MAX_WIDTH = 520
local ZOOM_IN = 0.7 -- yakınlaş: kamera uzaklığı bu oranla çarpılır
local ZOOM_OUT = 1.4
local POP_GAP = 0.15 -- para kartı "pıt"ları arasında en az bu kadar saniye

local LocalPlayer = Players.LocalPlayer

local connections: { RBXScriptConnection } = {}
local storeConnection: { disconnect: () -> () }? = nil
local pickerConnection: { disconnect: () -> () }? = nil
local entries: { [string]: Entry } = {}
local barButtons: { [string]: BarButton } = {}

local screen: ScreenGui? = nil
local moneyScale: UIScale? = nil
local moneyLabel: TextLabel? = nil
local companyLabel: TextLabel? = nil
local moneyValue: NumberValue? = nil
local bar: Frame? = nil
local hintButton: TextButton? = nil
local backdrop: TextButton? = nil
local shell: Frame? = nil
local shellScale: UIScale? = nil
local titleLabel: TextLabel? = nil
local pillLabel: TextLabel? = nil
local body: Frame? = nil

local openId: string? = nil
local closeToken = 0
local hasMoney = false
local lastPop = -1
local hintTarget: string? = nil -- ipucunun önerdiği panel (balona dokununca açılır)
local hintArg: string? = nil

-- Panel kodundaki bir hata bütün arayüzü düşürmesin: yakala, uyar, devam et
local function try(label: string, callback: () -> ()): boolean
	local ok, err = pcall(function(): any
		callback()
		return nil
	end)
	if not ok then
		warn(`[Hud] {label}: {err}`)
	end
	return ok
end

-- ---------------------------------------------------------------- para kartı

local function companyText(state: Types.PlayerState?): string
	local name = LocalPlayer.DisplayName
	if state and state.garageIndex > 0 then
		local text = Text.fill(Text.CompanyGarage, { name = name, garage = state.garageIndex })
		return if state.multiplier > 1 then `{text} · {Text.DoubleIncome}` else text
	end
	return Text.fill(Text.Company, { name = name })
end

local function renderMoney(state: Types.PlayerState?)
	local label, value, company = moneyLabel, moneyValue, companyLabel
	if not label or not value or not company then
		return
	end
	company.Text = companyText(state)
	if not state then
		label.Text = Text.Loading
		return
	end
	if not hasMoney then
		-- ilk durum: sayma animasyonu olmadan yaz
		hasMoney = true
		value.Value = state.money
		label.Text = Format.money(state.money)
	elseif math.abs(value.Value - state.money) >= 0.5 then
		Components.tween(value, Theme.Tween.count, { Value = state.money })
	end
	local pill = pillLabel
	if pill then
		pill.Text = `{Text.Icons.money} {Format.money(state.money)}`
	end
end

--- Para kartına küçük bir "pıt" (kendi aracın kazanç getirdiğinde). Art arda gelen çağrılar tek "pıt" olur.
function Hud.pop()
	local scale = moneyScale
	local now = os.clock()
	if scale and now - lastPop >= POP_GAP then
		lastPop = now
		Components.pop(scale, 1.1)
	end
end

local function buildMoneyCard(parent: ScreenGui)
	local card = Components.card("ParaKarti")
	card.AnchorPoint = Vector2.new(0, 0)
	card.Position = UDim2.fromOffset(10, 10)
	card.Size = UDim2.fromScale(0.27, 0.16)
	card.Active = true -- karta dokunmak arkadaki haritaya geçmesin
	local aspect = Components.aspect(card, 3.3)
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(170, 52)
	limit.MaxSize = Vector2.new(320, 97)
	limit.Parent = card
	local scale = Instance.new("UIScale")
	scale.Parent = card

	local icon = Components.scaledLabel(Text.Icons.money, Theme.Fonts.title, 14, 48)
	icon.TextXAlignment = Enum.TextXAlignment.Center
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.fromScale(0.04, 0.5)
	icon.Size = UDim2.fromScale(0.22, 0.72)
	icon.Parent = card

	local money = Components.scaledLabel(Text.Loading, Theme.Fonts.title, 14, 34)
	money.Name = "Para"
	money.TextColor3 = Theme.Colors.money
	money.Position = UDim2.fromScale(0.28, 0.1)
	money.Size = UDim2.fromScale(0.68, 0.5)
	money.Parent = card

	local company = Components.scaledLabel("", Theme.Fonts.bold, 9, 17)
	company.Name = "Sirket"
	company.TextColor3 = Theme.Colors.textSoft
	company.Position = UDim2.fromScale(0.28, 0.6)
	company.Size = UDim2.fromScale(0.68, 0.3)
	company.Parent = card

	local value = Instance.new("NumberValue")
	value.Name = "GosterilenPara"
	value.Parent = card
	table.insert(
		connections,
		value:GetPropertyChangedSignal("Value"):Connect(function()
			if hasMoney then
				money.Text = Format.money(math.floor(value.Value + 0.5))
			end
		end)
	)

	card.Parent = parent
	moneyScale = scale
	moneyLabel = money
	companyLabel = company
	moneyValue = value
end

-- ---------------------------------------------------------------- alt çubuk ve ipucu

-- Yeni oyuncuya sıradaki adım: (yazı, açılacak panel, panel argümanı)
local function hintFor(state: Types.PlayerState?): (string?, string?, string?)
	if not state then
		return nil, nil, nil
	end
	if #state.buses == 0 then
		return Text.Hints.buyFirst, "gallery", nil
	end
	if #state.lines == 0 then
		return Text.Hints.openLine, "lines", "new"
	end
	for _, bus in state.buses do
		if bus.line ~= nil and bus.line ~= "" then
			return nil, nil, nil
		end
	end
	return Text.Hints.assignBus, "lines", nil
end

local function renderHint(state: Types.PlayerState?)
	local hint = hintButton
	if not hint then
		return
	end
	local text, target, arg = hintFor(state)
	hintTarget, hintArg = target, arg
	hint.Visible = text ~= nil and openId == nil and not LinePicker.isActive()
	if text then
		hint.Text = text
	end
	for id, entry in barButtons do
		entry.button.BackgroundColor3 = if id == target then Theme.Colors.gold else Theme.Colors.cream
	end
end

local function buildBar(parent: ScreenGui)
	local frame = Instance.new("Frame")
	frame.Name = "AltCubuk"
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = BAR_SHOWN
	frame.Size = UDim2.fromScale(0.7, 0.17)
	local aspect = Components.aspect(frame, 5.6)
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(280, 50)
	limit.MaxSize = Vector2.new(600, 107)
	limit.Parent = frame
	-- düğmeler ayrı bir satırda: UIListLayout çubuğun bütün çocuklarını dizer, ipucu balonu da dizilmesin
	local row = Instance.new("Frame")
	row.Name = "Dugmeler"
	row.BackgroundTransparency = 1
	row.Size = UDim2.fromScale(1, 1)
	row.Parent = frame
	local layout = Components.listLayout(row, Enum.FillDirection.Horizontal, 0)
	layout.Padding = UDim.new(0.015, 0)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center

	for index, id in BAR_ORDER do
		local button = Instance.new("TextButton")
		button.Name = id
		button.AutoButtonColor = false
		button.Text = ""
		button.BackgroundColor3 = Theme.Colors.cream
		button.BorderSizePixel = 0
		button.Size = UDim2.fromScale(0.188, 1)
		button.LayoutOrder = index
		Components.corner(button)
		Components.stroke(button)
		local scale = Instance.new("UIScale")
		scale.Parent = button

		local icon = Components.scaledLabel((Text.Icons :: any)[id] or "", Theme.Fonts.title, 12, 36)
		icon.TextXAlignment = Enum.TextXAlignment.Center
		icon.Position = UDim2.fromScale(0, 0.06)
		icon.Size = UDim2.fromScale(1, 0.52)
		icon.Parent = button

		local caption = Components.scaledLabel((Text.Bar :: any)[id] or id, Theme.Fonts.bold, 9, 19)
		caption.TextXAlignment = Enum.TextXAlignment.Center
		caption.Position = UDim2.fromScale(0.04, 0.58)
		caption.Size = UDim2.fromScale(0.92, 0.34)
		caption.Parent = button

		button.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
				Components.tween(scale, Theme.Tween.fast, { Scale = 0.92 })
			end
		end)
		button.InputEnded:Connect(function()
			Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
		end)
		button.Activated:Connect(function()
			Router.open(id)
		end)
		button.Parent = row
		barButtons[id] = { button = button, scale = scale }
	end

	-- ipucu balonu: çubuğun hemen üstünde, çubukla birlikte kayar; dokununca önerdiği yeri açar. Uzun yazı
	-- ekrana sığmazsa alt satıra kayar (genişlik sınırı ekran genişliğine göre güncellenir)
	local hint = Instance.new("TextButton")
	hint.Name = "Ipucu"
	hint.AutoButtonColor = false
	hint.BorderSizePixel = 0
	hint.BackgroundColor3 = Theme.Colors.paper
	hint.Text = ""
	hint.Font = Theme.Fonts.bold
	hint.TextSize = 16
	hint.TextColor3 = Theme.Colors.text
	hint.TextWrapped = true
	hint.AnchorPoint = Vector2.new(0.5, 1)
	hint.Position = UDim2.new(0.5, 0, 0, -8)
	hint.Size = UDim2.fromOffset(0, 0)
	hint.AutomaticSize = Enum.AutomaticSize.XY
	hint.Visible = false
	Components.corner(hint, UDim.new(0, 16))
	Components.stroke(hint)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 14)
	padding.PaddingRight = UDim.new(0, 14)
	padding.PaddingTop = UDim.new(0, 7)
	padding.PaddingBottom = UDim.new(0, 7)
	padding.Parent = hint
	local hintLimit = Instance.new("UISizeConstraint")
	hintLimit.MinSize = Vector2.new(0, 44) -- dokunmaya rahat yükseklik
	hintLimit.MaxSize = Vector2.new(HINT_MAX_WIDTH, math.huge)
	hintLimit.Parent = hint
	hint.Activated:Connect(function()
		local target = hintTarget
		if target then
			Router.open(target, hintArg)
		end
	end)
	hint.Parent = frame

	local function fitHint()
		local width = math.clamp(parent.AbsoluteSize.X - 24, 200, HINT_MAX_WIDTH)
		hintLimit.MaxSize = Vector2.new(width, math.huge)
	end
	table.insert(connections, parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitHint))
	fitHint()

	frame.Parent = parent
	bar = frame
	hintButton = hint
end

-- ---------------------------------------------------------------- harita düğmeleri

local function zoom(factor: number)
	local x, z = Camera.focus()
	Camera.focusOn(x, z, Camera.distance() * factor)
end

-- Sağ kenarda, ekranın ortası hizasında üç yuvarlak düğme: garaja dön, yakınlaş, uzaklaş
local function buildMapButtons(parent: ScreenGui)
	local stack = Instance.new("Frame")
	stack.Name = "HaritaDugmeleri"
	stack.BackgroundTransparency = 1
	stack.AnchorPoint = Vector2.new(1, 0.5)
	stack.Position = UDim2.new(1, -10, 0.5, 0)
	stack.Size = UDim2.fromScale(0.07, 0.5)
	local aspect = Components.aspect(stack, 0.31)
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(46, 150)
	limit.MaxSize = Vector2.new(58, 188)
	limit.Parent = stack
	local layout = Components.listLayout(stack, Enum.FillDirection.Vertical, 0)
	layout.Padding = UDim.new(0.04, 0)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center

	local function add(name: string, icon: string, order: number, onClick: () -> ())
		local button = Components.roundButton(icon, onClick)
		button.Name = name
		button.Size = UDim2.fromScale(1, 0.3)
		button.LayoutOrder = order
		Components.aspect(button, 1)
		button.Parent = stack
	end
	add("Garaj", Text.Icons.home, 1, function()
		Camera.home()
	end)
	add("Yakinlas", Text.Icons.zoomIn, 2, function()
		zoom(ZOOM_IN)
	end)
	add("Uzaklas", Text.Icons.zoomOut, 3, function()
		zoom(ZOOM_OUT)
	end)

	stack.Parent = parent
end

-- ---------------------------------------------------------------- panel kabuğu

local function setTitle(title: string)
	local label = titleLabel
	if label then
		label.Text = title
	end
end

local function buildShell(parent: ScreenGui)
	local dim = Instance.new("TextButton")
	dim.Name = "Karartma"
	dim.AutoButtonColor = false
	dim.Text = ""
	dim.BackgroundColor3 = Theme.Colors.shadow
	dim.BackgroundTransparency = 1
	dim.BorderSizePixel = 0
	dim.Size = UDim2.fromScale(1, 1)
	dim.ZIndex = 5
	dim.Visible = false
	dim.Activated:Connect(function()
		Router.close()
	end)
	dim.Parent = parent

	local frame = Components.card("Panel")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(0.94, 0.92)
	frame.ZIndex = 6
	frame.Visible = false
	frame.Active = true -- arkadaki karartmaya tıklama geçmesin
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(880, 640)
	limit.Parent = frame
	local scale = Instance.new("UIScale")
	scale.Parent = frame

	local header = Instance.new("Frame")
	header.Name = "Baslik"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, 52)
	header.Parent = frame

	-- başlık dar ekranda kesilmesin: kutuya sığacak kadar küçülür
	local title = Components.scaledLabel("", Theme.Fonts.title, 13, 24)
	title.Name = "Yazi"
	title.Position = UDim2.fromOffset(16, 8)
	title.Size = UDim2.new(1, -230, 1, -16)
	title.Parent = header

	local pill = Components.label("", Theme.Fonts.title, 17, Theme.Colors.money)
	pill.Name = "Para"
	pill.BackgroundTransparency = 0
	pill.BackgroundColor3 = Theme.Colors.moneyLight
	pill.TextXAlignment = Enum.TextXAlignment.Center
	pill.AnchorPoint = Vector2.new(1, 0.5)
	pill.Position = UDim2.new(1, -62, 0.5, 0)
	pill.Size = UDim2.fromOffset(0, 32)
	pill.AutomaticSize = Enum.AutomaticSize.X
	Components.corner(pill, UDim.new(1, 0))
	local pillPadding = Instance.new("UIPadding")
	pillPadding.PaddingLeft = UDim.new(0, 12)
	pillPadding.PaddingRight = UDim.new(0, 12)
	pillPadding.Parent = pill
	pill.Parent = header

	local close = Components.button(Text.Close, "ghost", function()
		Router.close()
	end)
	close.instance.Name = "Kapat"
	close.instance.AnchorPoint = Vector2.new(1, 0.5)
	close.instance.Position = UDim2.new(1, -8, 0.5, 0)
	close.instance.Size = UDim2.fromOffset(46, 44)
	close.instance.Parent = header

	local divider = Instance.new("Frame")
	divider.Name = "Cizgi"
	divider.BackgroundColor3 = Theme.Colors.creamDark
	divider.BorderSizePixel = 0
	divider.Position = UDim2.fromOffset(12, 53)
	divider.Size = UDim2.new(1, -24, 0, 2)
	divider.Parent = frame

	local content = Instance.new("Frame")
	content.Name = "Govde"
	content.BackgroundTransparency = 1
	content.Position = UDim2.fromOffset(12, 60)
	content.Size = UDim2.new(1, -24, 1, -70)
	content.ClipsDescendants = true
	content.Parent = frame

	frame.Parent = parent
	backdrop = dim
	shell = frame
	shellScale = scale
	titleLabel = title
	pillLabel = pill
	body = content
end

local function register(panel: Router.Panel)
	local container = body
	assert(container, "Hud.register: panel gövdesi kurulmadı")
	local content = Instance.new("Frame")
	content.Name = panel.id
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 1)
	content.Visible = false
	content.Parent = container
	entries[panel.id] = { panel = panel, content = content, built = false }
end

local function ensureBuilt(entry: Entry): boolean
	if entry.built then
		return true
	end
	local ok = try(`{entry.panel.id} paneli kurulamadı`, function()
		entry.panel.build(entry.content)
	end)
	entry.built = ok
	return ok
end

local function slideBar(shown: boolean)
	local frame = bar
	if frame then
		Components.tween(frame, Theme.Tween.slide, { Position = if shown then BAR_SHOWN else BAR_HIDDEN })
	end
end

local function closePanel()
	local id = openId
	if not id then
		return
	end
	openId = nil
	Router.setCurrent(nil)
	local entry = entries[id]
	if entry then
		try(`{id} kapanışta hata`, entry.panel.onClose)
	end
	closeToken += 1
	local token = closeToken
	local frame, scale, dim = shell, shellScale, backdrop
	if scale then
		Components.tween(scale, Theme.Tween.close, { Scale = 0.85 })
	end
	if dim then
		Components.tween(dim, Theme.Tween.fade, { BackgroundTransparency = 1 })
	end
	task.delay(Theme.Tween.close.Time, function()
		-- bu arada yeniden açıldıysa dokunma
		if token ~= closeToken or openId ~= nil then
			return
		end
		if frame then
			frame.Visible = false
		end
		if dim then
			dim.Visible = false
		end
		if entry then
			entry.content.Visible = false
		end
	end)
	slideBar(true)
	renderHint(Store.get())
end

local function openPanel(id: string, arg: string?)
	if id == "lines" and arg == "new" then
		-- yeni hat panelde değil haritada seçilir: panel kapanır, seçim kartı açılır
		closePanel()
		LinePicker.start()
		return
	end
	local entry = entries[id]
	if not entry then
		return
	end
	if LinePicker.isActive() then
		LinePicker.cancel() -- bir panel açılırken haritadaki hat seçimi bırakılır
	end
	if openId == id then
		if arg then
			-- açık panelde yeni adım
			entry.panel.onOpen(arg)
			entry.panel.refresh(Store.get())
		else
			closePanel()
		end
		return
	end
	if not ensureBuilt(entry) then
		return
	end
	local previous = if openId then entries[openId] else nil
	if previous then
		try("önceki panel kapanışı", previous.panel.onClose)
		previous.content.Visible = false
	end
	local wasOpen = openId ~= nil
	openId = id
	closeToken += 1
	Router.setCurrent(id)

	for _, other in entries do
		if other ~= entry then
			other.content.Visible = false
		end
	end
	setTitle(`{entry.panel.icon} {entry.panel.title}`)
	entry.content.Visible = true
	try(`{id} açılışta hata`, function()
		entry.panel.onOpen(arg)
		entry.panel.refresh(Store.get())
	end)

	local frame, scale, dim = shell, shellScale, backdrop
	if frame and scale then
		frame.Visible = true
		if wasOpen then
			Components.pop(scale, 1.03)
		else
			scale.Scale = 0.85
			Components.tween(scale, Theme.Tween.open, { Scale = 1 })
		end
	end
	if dim then
		dim.Visible = true
		Components.tween(dim, Theme.Tween.fade, { BackgroundTransparency = 0.55 })
	end
	slideBar(false)
	local hint = hintButton
	if hint then
		hint.Visible = false
	end
end

local function onState(state: Types.PlayerState)
	renderMoney(state)
	renderHint(state)
	local id = openId
	if id then
		local entry = entries[id]
		if entry and entry.built then
			try(`{id} yenilenemedi`, function()
				entry.panel.refresh(state)
			end)
		end
	end
end

-- Hat seçimi başladı ya da bitti: ipucu balonu seçim kartıyla aynı yerde durur, seçim sürerken gizlenir
local function onPickerChanged(_picking: boolean)
	renderHint(Store.get())
end

-- ---------------------------------------------------------------- yaşam döngüsü

function Hud.isOpen(): boolean
	return openId ~= nil
end

--- Haritada yeni hat için durak seçimi sürüyor mu?
function Hud.isPicking(): boolean
	return LinePicker.isActive()
end

function Hud.init()
	-- karakter yok: çanta, can çubuğu ve hareket menüsü gereksiz (oyuncu listesi ile sohbet kalır)
	for _, kind in { Enum.CoreGuiType.Backpack, Enum.CoreGuiType.Health, Enum.CoreGuiType.EmotesMenu } do
		try("çekirdek arayüz kapatılamadı", function()
			StarterGui:SetCoreGuiEnabled(kind, false)
		end)
	end

	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "OtobusHud"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	buildMoneyCard(gui)
	buildBar(gui)
	buildMapButtons(gui)
	buildShell(gui)

	-- hat seçim kartı çubuğun üstüne oturur (çubukla birlikte kayar)
	local barFrame = bar
	if barFrame then
		LinePicker.mount(barFrame, gui)
	end
	pickerConnection = LinePicker.changed.connect(onPickerChanged)

	register(GalleryPanel)
	register(LinesPanel)
	register(FleetPanel)
	register(GaragePanel)
	register(PassesPanel)
	if RunService:IsStudio() then
		register(CheatPanel)
		local qa = Components.button(`{Text.Icons.qa} {Text.Bar.qa}`, "secondary", function()
			Router.open(CheatPanel.id)
		end)
		qa.instance.Name = "QA"
		qa.instance.AnchorPoint = Vector2.new(1, 0)
		qa.instance.Position = UDim2.new(1, -10, 0, 10)
		qa.instance.Size = UDim2.fromOffset(84, 44)
		qa.instance.Parent = gui
	end

	Router.bind(openPanel, closePanel, setTitle)
	renderMoney(nil)

	gui.Parent = playerGui
	screen = gui
end

local SHORTCUTS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.One] = "gallery",
	[Enum.KeyCode.Two] = "lines",
	[Enum.KeyCode.Three] = "fleet",
	[Enum.KeyCode.Four] = "garage",
	[Enum.KeyCode.Five] = "passes",
}

function Hud.start()
	storeConnection = Store.changed.connect(onState)
	local state = Store.get()
	if state then
		onState(state)
	end

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if UserInputService:GetFocusedTextBox() then
				return
			end
			local key = input.KeyCode
			if key == Enum.KeyCode.Escape or key == Enum.KeyCode.ButtonB then
				if LinePicker.isActive() then
					LinePicker.cancel()
				elseif openId then
					Router.close()
				end
				return
			end
			if processed then
				return
			end
			local target = SHORTCUTS[key]
			if target then
				Router.open(target)
			end
		end)
	)

	-- kendi aracın sefer geliri getirdi: para kartı küçük bir "pıt" yapar
	table.insert(
		connections,
		Net.event("Earned").OnClientEvent:Connect(function(raw: any)
			if typeof(raw) == "table" and typeof(raw.key) == "string" and Store.isOwnKey(raw.key) then
				Hud.pop()
			end
		end)
	)
end

function Hud.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local subscription = storeConnection
	if subscription then
		subscription.disconnect()
	end
	storeConnection = nil
	local pickerSubscription = pickerConnection
	if pickerSubscription then
		pickerSubscription.disconnect()
	end
	pickerConnection = nil
	LinePicker.destroy()
	local gui = screen
	if gui then
		gui:Destroy()
	end
	screen = nil
	openId = nil
	Router.setCurrent(nil)
	table.clear(entries)
	table.clear(barButtons)
end

return Hud
