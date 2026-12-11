--!strict
-- Yeni hat seçici: hat, panelde değil doğrudan haritada iki durağa dokunarak açılır. Alt çubuğun hemen üstünde
-- küçük bir kart durur (haritanın ortasını kapatmaz): 1) kalkış durağı, 2) varış durağı, sonra sunucunun
-- önizlemesi (uzunluk, ruhsat, bilet, en ucuz araçla tahmini sefer geliri) ve "Hattı aç". Seçim sürerken
-- MapPicker açıktır, güzergâh şeridini LineRenderer çizer. Kartı Hud kurar (mount) ve yönetir (start / cancel).
-- Kart koyu lacivert cam (Components.card); solunda küçük bir güzergâh simgesi (iki durak noktası, haritadaki A/B renkleri)
-- seçilen durakları doldurarak adımı gösterir. Dünya haritasında duraklar şehirlerdir; kilitli bölgenin şehrine
-- hat açılamaz: düğme "<şehir> kilitli: rebirth ile açılır" yazar.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Util"):WaitForChild("Economy"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Signal = require(script.Parent.Signal)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Controllers = script.Parent.Parent.Controllers
local LineRenderer = require(Controllers.LineRenderer)
local MapPicker = require(Controllers.MapPicker)
local Store = require(Controllers.Store)

type Widgets = {
	card: Frame,
	scale: UIScale,
	title: TextLabel,
	sub: TextLabel,
	open: Components.Button,
	stopA: Frame,
	stopB: Frame,
}

local CARD_HEIGHT = 100
local MAX_WIDTH = 560
local RETRY_SECONDS = 2 -- yanıt gelmezse (sunucu hız sınırı) önizleme yeniden istenir
local RETRIES = 2
local SEPARATOR = "  ·  "
local ROUTE_WIDTH = 44 -- soldaki güzergâh simgesi
local TITLE_LEFT = ROUTE_WIDTH + 12
local TITLE_ALONE = UDim2.new(0.8, -(TITLE_LEFT + 8), 1, 0)
local TITLE_WITH_OPEN = UDim2.new(0.48, -(TITLE_LEFT + 14), 1, 0)
local COLOR_A = Style.lines[2] -- kalkış (MapPicker'ın A halkasıyla aynı)
local COLOR_B = Style.lines[1] -- varış (MapPicker'ın B halkasıyla aynı)

local LinePicker = {}

--- Seçim başlayınca true, bitince (iptal ya da hat açılınca) false ile ateşlenir.
local changed: Signal.Signal<boolean> = Signal.new()
LinePicker.changed = changed

local widgets: Widgets? = nil
local subscriptions: { Signal.Connection } = {}
local connections: { RBXScriptConnection } = {}
local active = false
local pickA: string? = nil
local pickB: string? = nil
local preview: Types.LinePreview? = nil -- yalnız şu anki (pickA, pickB) çifti için
local requestToken = 0

-- ---------------------------------------------------------------- hesaplar

-- Geçiş gerektirmeyen en ucuz araç (tahmini sefer geliri onunla gösterilir)
local function cheapestBus(): Config.BusModel?
	local best: Config.BusModel? = nil
	for _, model in Config.models(City.KIND) do
		if model.pass == nil and (best == nil or model.price < best.price) then
			best = model
		end
	end
	return best
end

local function lineExists(state: Types.PlayerState, a: string, b: string): boolean
	for _, line in state.lines do
		if (line.a == a and line.b == b) or (line.a == b and line.b == a) then
			return true
		end
	end
	return false
end

-- Hattın açılamama nedeni (düğmede yazar); açılabiliyorsa ya da önizleme bekleniyorsa nil
local function blockReason(state: Types.PlayerState?, a: string, b: string, current: Types.LinePreview?): string?
	if not state then
		return Text.Loading
	end
	if lineExists(state, a, b) then
		return Text.Lines.exists
	end
	if #state.lines >= Config.MAX_LINES then
		return Text.fill(Text.Lines.tooMany, { max = Config.MAX_LINES })
	end
	-- dünya haritası: iki uç da açık bölgelerde olmalı (sunucu da denetler)
	for _, id in { a, b } do
		local stop = City.stopById(id)
		local region = if stop then stop.region else nil
		if region and region ~= "" and table.find(state.rebirth.regions, region) == nil then
			return Text.fill(Text.Lines.locked, { city = Store.stopName(id) })
		end
	end
	if current then
		if not current.ok then
			return Text.Lines.noPath
		end
		if state.money < current.fee then
			return Text.Lines.noMoney
		end
		-- aracı yokken ruhsat ilk aracın parasını yemesin (sunucu da denetler)
		if Economy.strandsFleet(state.money, current.fee, #state.buses, Config.starterPrice(City.KIND)) then
			return Text.Lines.busFirst
		end
	end
	return nil
end

local function colored(text: string, color: Color3): string
	return `<font color="#{color:ToHex()}">{text}</font>`
end

-- "12,4 km · Ruhsat $3.400 · Bilet ≈ $51/yolcu · Dolmuş seferi ≈ $612" (RichText)
local function statsText(current: Types.LinePreview, state: Types.PlayerState?): string
	local km = current.length * City.METERS_PER_STUD / 1000
	local fee = Text.fill(Text.Picker.fee, { fee = Format.money(current.fee) })
	local parts = {
		Text.fill(Text.Picker.distance, { km = Text.decimal(km) }),
		colored(fee, Theme.Colors.danger),
		Text.fill(Text.Picker.fare, { fare = Format.money(current.fare) }),
	}
	local bus = cheapestBus()
	if bus then
		local multiplier = if state then state.multiplier else 1
		local amount = Economy.tripIncome(Store.RULES, current.length, bus.capacity, multiplier)
		local name = Config.busName(bus, Text.lang)
		local income = Text.fill(Text.Picker.income, { bus = name, income = Format.money(amount) })
		table.insert(parts, colored(income, Theme.Colors.money))
	end
	return table.concat(parts, SEPARATOR)
end

-- ---------------------------------------------------------------- kart

local function render()
	local w = widgets
	if not w or not active then
		return
	end
	local a, b = pickA, pickB
	local state = Store.get()
	-- seçilen durağın noktası dolar
	w.stopA.BackgroundColor3 = if a then COLOR_A else Theme.Colors.cream
	w.stopB.BackgroundColor3 = if b then COLOR_B else Theme.Colors.cream

	if not a or not b then
		-- 1. ve 2. adım: durak bekleniyor
		w.open.instance.Visible = false
		w.title.Size = TITLE_ALONE
		w.title.Text = if a then Text.Lines.pickB else Text.Lines.pickA
		w.sub.RichText = false
		if state and #state.lines >= Config.MAX_LINES then
			w.sub.Text = Text.fill(Text.Lines.tooMany, { max = Config.MAX_LINES })
			w.sub.TextColor3 = Theme.Colors.danger
		elseif a then
			w.sub.Text = Text.fill(Text.Picker.hintB, { a = Store.stopName(a) })
			w.sub.TextColor3 = Theme.Colors.textSoft
		else
			w.sub.Text = Text.Picker.hintA
			w.sub.TextColor3 = Theme.Colors.textSoft
		end
		return
	end

	-- iki durak seçili: önizleme ve "Hattı aç"
	local current = preview
	local reason = blockReason(state, a, b, current)
	w.open.instance.Visible = true
	w.title.Size = TITLE_WITH_OPEN
	w.title.Text = Text.fill(Text.Lines.route, { a = Store.stopName(a), b = Store.stopName(b) })
	w.open.setText(reason or Text.Lines.open)
	w.open.setEnabled(current ~= nil and reason == nil)
	if not current then
		w.sub.RichText = false
		w.sub.Text = Text.Picker.computing
		w.sub.TextColor3 = Theme.Colors.textSoft
	elseif not current.ok then
		w.sub.RichText = false
		w.sub.Text = Text.Picker.noPathHint
		w.sub.TextColor3 = Theme.Colors.danger
	else
		w.sub.RichText = true
		w.sub.Text = statsText(current, state)
		w.sub.TextColor3 = Theme.Colors.textSoft
	end
end

-- Seçili çift için sunucudan önizleme ister; yanıt gelmezse birkaç kez yeniden sorar
local function request()
	local a, b = pickA, pickB
	if not a or not b then
		return
	end
	local from: string, to: string = a, b
	requestToken += 1
	local token = requestToken
	Store.requestPreview(from, to)
	for attempt = 1, RETRIES do
		task.delay(RETRY_SECONDS * attempt, function()
			if active and token == requestToken and preview == nil then
				Store.requestPreview(from, to)
			end
		end)
	end
end

-- Seçim modundan çıkar: kart gizlenir, harita seçimi ve önizleme şeridi kalkar
local function leave()
	if not active then
		return
	end
	active = false
	pickA, pickB, preview = nil, nil, nil
	requestToken += 1
	local w = widgets
	if w then
		w.card.Visible = false
	end
	changed.fire(false)
	MapPicker.setEnabled(false)
	MapPicker.setSelection(nil, nil)
	LineRenderer.setPreview(nil)
end

-- ---------------------------------------------------------------- olaylar

-- Haritada bir durağa dokunuldu: aynı durağa yeniden dokunmak seçimi kaldırır
local function onPicked(stopId: string)
	if not active or City.stopById(stopId) == nil then
		return
	end
	if stopId == pickA then
		pickA, pickB = pickB, nil
	elseif stopId == pickB then
		pickB = nil
	elseif pickA == nil then
		pickA = stopId
	else
		pickB = stopId
	end
	preview = nil
	requestToken += 1
	render()
	MapPicker.setSelection(pickA, pickB)
	LineRenderer.setPreview(nil)
	request()
end

-- Sunucunun önizleme yanıtı: yalnız şu an seçili çift içinse kullanılır (eski seçimin yanıtı atılır)
local function onPreview(result: Types.LinePreview)
	local a, b = pickA, pickB
	if not active or not a or not b then
		return
	end
	local same = (result.a == a and result.b == b) or (result.a == b and result.b == a)
	if not same then
		return
	end
	preview = result
	render()
	LineRenderer.setPreview(if result.ok then result.points else nil)
end

local function onConfirm()
	local a, b = pickA, pickB
	local current = preview
	if not active or not a or not b or not current then
		return
	end
	if blockReason(Store.get(), a, b, current) ~= nil then
		render()
		return
	end
	Store.send("CreateLine", a, b)
	leave()
end

-- Para ya da hat sayısı değişince "Hattı aç" düğmesinin durumu da değişir
local function onState(_state: Types.PlayerState)
	render()
end

-- ---------------------------------------------------------------- dış kapı

function LinePicker.isActive(): boolean
	return active
end

--- Seçimi baştan başlatır (kart görünür, harita seçimi açılır). Kart kurulmadıysa hiçbir şey yapmaz.
function LinePicker.start()
	local w = widgets
	if not w then
		return
	end
	pickA, pickB, preview = nil, nil, nil
	requestToken += 1
	local wasActive = active
	active = true
	render()
	if not wasActive then
		w.card.Visible = true
		w.scale.Scale = 0.96
		Components.tween(w.scale, Theme.Tween.open, { Scale = 1 })
		changed.fire(true)
		MapPicker.setEnabled(true)
	end
	MapPicker.setSelection(nil, nil)
	LineRenderer.setPreview(nil)
end

--- Seçimi bırakır (İptal düğmesi, Esc / gamepad B, bir panel açılınca).
function LinePicker.cancel()
	leave()
end

--- Kartı kurar: `anchor`ın (alt çubuk) hemen üstünde, ortada durur; genişliği ekrana (`screen`) sığdırılır.
function LinePicker.mount(anchor: GuiObject, screen: ScreenGui)
	if widgets then
		return
	end
	local card = Components.card("HatSecici")
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.Position = UDim2.new(0.5, 0, 0, -10)
	card.Size = UDim2.fromOffset(MAX_WIDTH, CARD_HEIGHT) -- ekran darsa aşağıdaki sınır daraltır
	card.Active = true -- karta dokunmak arkadaki haritaya geçmesin
	card.Visible = false
	Components.padding(card, 12)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(MAX_WIDTH, math.huge)
	limit.Parent = card
	local scale = Instance.new("UIScale")
	scale.Parent = card
	Components.accentBar(card, Theme.Colors.buy) -- üst kenarda yeşil neon şerit (yeni hat)

	local top = Instance.new("Frame")
	top.Name = "Ust"
	top.BackgroundTransparency = 1
	top.Size = UDim2.new(1, 0, 0, 40)
	top.Parent = card

	-- güzergâh simgesi: iki durak noktası ve aralarında ince şerit (önizleme şeridinin rengi)
	local route = Instance.new("Frame")
	route.Name = "Rota"
	route.BackgroundTransparency = 1
	route.AnchorPoint = Vector2.new(0, 0.5)
	route.Position = UDim2.fromScale(0, 0.5)
	route.Size = UDim2.fromOffset(ROUTE_WIDTH, 16)
	route.Parent = top
	local ribbon = Instance.new("Frame")
	ribbon.Name = "Serit"
	ribbon.BackgroundColor3 = Theme.Colors.gold
	ribbon.BorderSizePixel = 0
	ribbon.AnchorPoint = Vector2.new(0.5, 0.5)
	ribbon.Position = UDim2.fromScale(0.5, 0.5)
	ribbon.Size = UDim2.new(1, -12, 0, 3)
	ribbon.Parent = route
	local function routeStop(xScale: number, xOffset: number, color: Color3): Frame
		local stop = Components.dot(Theme.Colors.cream, 12)
		stop.AnchorPoint = Vector2.new(0.5, 0.5)
		stop.Position = UDim2.new(xScale, xOffset, 0.5, 0)
		stop.ZIndex = 2
		Components.stroke(stop, 2, color)
		stop.Parent = route
		return stop
	end
	local stopA = routeStop(0, 6, COLOR_A)
	local stopB = routeStop(1, -6, COLOR_B)

	local title = Components.scaledLabel("", Theme.Fonts.title, 11, 19)
	title.Name = "Baslik"
	title.Position = UDim2.fromOffset(TITLE_LEFT, 0)
	title.Size = TITLE_ALONE
	title.Parent = top

	-- "İptal" hep sağ uçta; "Hattı aç" iki durak seçilince onun soluna gelir
	local cancel = Components.button(Text.Picker.cancel, "ghost", leave)
	cancel.instance.Name = "Iptal"
	cancel.instance.AnchorPoint = Vector2.new(1, 0)
	cancel.instance.Position = UDim2.fromScale(1, 0)
	cancel.instance.Size = UDim2.fromScale(0.2, 1)
	cancel.instance.Parent = top

	local open = Components.button(Text.Lines.open, "primary", onConfirm)
	open.instance.Name = "HattiAc"
	open.instance.AnchorPoint = Vector2.new(1, 0)
	open.instance.Position = UDim2.new(0.8, -6, 0, 0)
	open.instance.Size = UDim2.fromScale(0.32, 1)
	open.instance.Visible = false
	open.setEnabled(false)
	open.instance.Parent = top

	local sub = Components.scaledLabel("", Theme.Fonts.bold, 9, 15)
	sub.Name = "Bilgi"
	sub.TextColor3 = Theme.Colors.textSoft
	sub.Position = UDim2.fromOffset(0, 44)
	sub.Size = UDim2.new(1, 0, 0, 32)
	sub.Parent = card

	-- dar ekranda kart ekrandan taşmasın
	local function fit()
		local width = math.clamp(screen.AbsoluteSize.X - 16, 240, MAX_WIDTH)
		limit.MaxSize = Vector2.new(width, math.huge)
	end
	table.insert(connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit))
	fit()

	card.Parent = anchor
	widgets = { card = card, scale = scale, title = title, sub = sub, open = open, stopA = stopA, stopB = stopB }

	table.insert(subscriptions, MapPicker.picked.connect(onPicked))
	table.insert(subscriptions, Store.linePreview.connect(onPreview))
	table.insert(subscriptions, Store.changed.connect(onState))
end

--- Kartı kaldırır (test/yeniden kurulum için).
function LinePicker.destroy()
	leave()
	for _, subscription in subscriptions do
		subscription.disconnect()
	end
	table.clear(subscriptions)
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local w = widgets
	if w then
		w.card:Destroy()
	end
	widgets = nil
end

return LinePicker
