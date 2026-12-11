--!strict
-- Ana arayüz (kuş bakışı haritanın üstünde; karakter yok), neon gece görünümünde: sol üstte büyük altın para hapı
-- (madeni para simgesi, sayarak artan tutar, yeşil "dakikalık gelir" çipi), altında koyu cam şirket ve şehir hapları;
-- altta her biri kendi renginde yuvarlak simgeli düğme çubuğu (yeşil galeri, camgöbeği hatlar, mavi filo, turuncu garaj,
-- altın hedefler, gökkuşağı kenarlı mağaza, mor rebirth) ve altın ipucu balonu; sağ kenarda parlayan kenarlı yuvarlak
-- harita düğmeleri (garaj, yakınlaş, uzaklaş, ses), tek seferde tek açık panel (renkli başlık şeridi, kırmızı kapat) ve
-- haritada yeni hat seçimi (Ui/LinePicker). Kazanç gelince para hapı yaylanarak "vurulur" (Components.moneyLanded da
-- vurur: uçan paralar için). Hedefler rozeti esneyerek belirir ve arada zıplar; rebirth hazırsa Rebirth düğmesi nefes
-- alır ve üstünden parıltı geçer. Dar ekranda (dikey telefon) düğme çubuğu ekrana sığacak kadar küçülür (düğmeler
-- yine ≥ 44 px).
-- Hoparlör düğmesi küçük ses menüsünü açar (Ui/SoundMenu: müzik ve efektler). Panel açılış ve kapanışında yumuşak
-- bir ses çalar (Ui/Sfx → Controllers/SoundController).
-- Yeni oyuncuda ipucu balonunun yerinde ilk dakika rehberi kartı durur (Ui/TutorialCard; ikisi aynı anda görünmez):
-- rehberin adımının istediği çubuk düğmesi vurgulanır ve çevresinde bir halka atar. Rehber bitince balon eskisi gibi.
-- Günlük ödül alınabiliyorsa günde bir kez ortada ödül kartı açılır (Ui/Rewards; açıkken ipucu balonu gizli, oyuncu
-- kartı kapatınca hemen geri gelir; Esc / oyun kolunda geri de kartı kapatır). Alınacak bir ödül varsa (günlük ödül
-- ya da tamamlanan hedef) çubuktaki Hedefler düğmesinin köşesinde küçük bir rozet yanar.
-- Şirket hapının altında bu sunucunun şehri ve (rebirth yapıldıysa) kalıcı gelir çarpanı durur; dokununca Rebirth
-- paneli açılır ("Dünya Haritası · ×2,0"; çarpan hep bir ondalıklı). Dünya haritasında altında küçük bir yol lejantı
-- durur (Ui/WorldLegend). Rebirth eşiği aşılınca çubuktaki Rebirth düğmesinde rozet yanar. Oyuncu kendi şehrinde değilse
-- (seçim kartı ya da yolculuk) ekranın ortasında şehir kartı açılır (Ui/CityScreen): o sırada panel kapanır,
-- rehber, ödül kartı ve ipucu balonu gizlenir.
-- Paneller (Ui/*Panel) ilk açılışta kurulur; açıkken her yeni durumda yenilenir.
-- Haritada bir durağa dokununca (hat seçimi sürmüyorken) durağın yanında bilgi kartı açılır (Ui/StopCard: bekleyenler,
-- yoğunluk, kendi hatların, durak yükseltmesi); bir panel açılınca ya da Esc ile kapanır.
-- Esc / gamepad B / örtüye dokunmak paneli kapatır; hat seçimi sürüyorsa onu bırakır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cities = require(Shared:WaitForChild("Cities"))
local City = require(Shared:WaitForChild("City"))
local Admin = require(Shared:WaitForChild("Util"):WaitForChild("Admin"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local TutorialFlow = require(Shared:WaitForChild("Util"):WaitForChild("TutorialFlow"))
local Net = require(Shared:WaitForChild("Net"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local CheatPanel = require(Ui.CheatPanel)
local CityScreen = require(Ui.CityScreen)
local Components = require(Ui.Components)
local FleetPanel = require(Ui.FleetPanel)
local GalleryPanel = require(Ui.GalleryPanel)
local GaragePanel = require(Ui.GaragePanel)
local GoalsPanel = require(Ui.GoalsPanel)
local LinePicker = require(Ui.LinePicker)
local LinesPanel = require(Ui.LinesPanel)
local PassesPanel = require(Ui.PassesPanel)
local RebirthPanel = require(Ui.RebirthPanel)
local Rewards = require(Ui.Rewards)
local Router = require(Ui.Router)
local Sfx = require(Ui.Sfx)
local SoundMenu = require(Ui.SoundMenu)
local StopCard = require(Ui.StopCard)
local Text = require(Ui.Text)
local Theme = require(Ui.Theme)
local TutorialCard = require(Ui.TutorialCard)
local WorldLegend = require(Ui.WorldLegend)

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)

local Hud = {}

type Entry = {
	panel: Router.Panel,
	content: Frame,
	built: boolean,
}

type BarButton = {
	id: string,
	button: TextButton,
	scale: UIScale,
	circle: Frame,
	breath: UIScale, -- dairenin nefes alması (hazır rebirth); basma ölçeğinden ayrı
	shine: Components.Shine, -- dairenin üstünden geçen parıltı (hazır rebirth)
	stroke: UIStroke,
	glyph: Frame,
	caption: TextLabel,
	ring: Frame, -- rehberin istediği düğmenin çevresinde atan halka
	ringStroke: UIStroke,
	badge: Frame, -- alınacak ödül varken dairenin köşesindeki rozet
	hovered: boolean,
}

type Earning = { at: number, amount: number }

local BAR_ORDER = { "gallery", "lines", "fleet", "garage", "goals", "passes", "rebirth" }
local BADGE_BUTTON = "goals" -- rozeti yanan düğme (alınacak ödül)
local REBIRTH_BUTTON = "rebirth" -- eşik aşılınca rozeti yanar
local BADGE_SIZE = 14
local BAR_ITEM_WIDTH = 62 -- bir düğmenin alanı: daire ve altındaki küçük yazı
local BAR_ITEM_HEIGHT = 56
local BAR_CIRCLE = 40
local BAR_PAD = 7
local BAR_GAP = 2
local BAR_WIDTH = BAR_PAD * 2 + #BAR_ORDER * BAR_ITEM_WIDTH + (#BAR_ORDER - 1) * BAR_GAP
local BAR_HEIGHT = BAR_PAD * 2 + BAR_ITEM_HEIGHT
local BAR_SHOWN = UDim2.new(0.5, 0, 1, -12)
local BAR_HIDDEN = UDim2.new(0.5, 0, 1, BAR_HEIGHT + 40)
local HINT_MAX_WIDTH = 460
local HINT_PAD_X = 32 -- ipucu balonunun iki yan dolgusu toplamı
local HINT_PAD_Y = 18
local HINT_MIN_HEIGHT = 40 -- dokunmaya rahat yükseklik
local MAP_BUTTON = 44 -- sağ kenardaki yuvarlak düğmelerin çapı (piksel)
local MAP_GAP = 8
local MAP_MARGIN = 12 -- harita düğmelerinin sağ kenardan uzaklığı
local HEADER_HEIGHT = 58 -- panel başlığı (renkli şerit)
local HOVER_TINT = 0.12
local ZOOM_IN = 0.7 -- yakınlaş: kamera uzaklığı bu oranla çarpılır
local ZOOM_OUT = 1.4
local POP_GAP = 0.15 -- bilgi hapı "pıt"ları arasında en az bu kadar saniye
local INCOME_WINDOW = 60 -- dakikalık gelir: son bu kadar saniyede kazanılanların toplamı
local INCOME_REFRESH = 1 -- gelir yazısı en çok bu kadar saniyede bir yenilenir (eski kazançlar düşsün)
local SHELL_SMALL = 0.9 -- panel bu ölçekten yaylanarak açılır, bu ölçeğe kapanır
local PULSE_PERIOD = 1.4 -- rehber halkasının bir atışı (sn)
local PULSE_GROW = 14 -- halka daireden bu kadar piksel büyüyerek söner
local PULSE_START = 0.15 -- halkanın başlangıç saydamlığı
local VEIL = Theme.VEIL -- panel açıkken haritanın üstündeki örtünün saydamlığı
local MONEY_HEIGHT = 46 -- para hapı
local COIN_SIZE = 36 -- para hapındaki madeni para
local MONEY_PUNCH = 1.1 -- kazançta para hapı bu ölçeğe vurulur
local BAR_SIDE = 8 -- dar ekranda çubuğun iki yanındaki boşluk

local LocalPlayer = Players.LocalPlayer

local connections: { RBXScriptConnection } = {}
local storeConnection: { disconnect: () -> () }? = nil
local landedConnection: { disconnect: () -> () }? = nil
local pickerConnection: { disconnect: () -> () }? = nil
local tutorialConnection: { disconnect: () -> () }? = nil
local rewardsConnection: { disconnect: () -> () }? = nil
local entries: { [string]: Entry } = {}
local barButtons: { [string]: BarButton } = {}
local earnings: { Earning } = {} -- kendi araçlarının son kazançları (en eski başta)

local screen: ScreenGui? = nil
local moneyScale: UIScale? = nil
local coinScale: UIScale? = nil
local moneyEdge: UIStroke? = nil
local moneyLabel: TextLabel? = nil
local incomeLabel: TextLabel? = nil
local companyLabel: TextLabel? = nil
local cityLabel: TextLabel? = nil
local lastRebirths = -1 -- rebirth sayısı arttı mı (kutlama sesi)
local moneyValue: NumberValue? = nil
local bar: Frame? = nil
local hintButton: TextButton? = nil
local hintShine: Components.Shine? = nil
local hintWidth = HINT_MAX_WIDTH -- ipucu balonunun en geniş eni (ekran daralınca küçülür)
local backdrop: TextButton? = nil
local shell: Frame? = nil
local shellScale: UIScale? = nil
local titleLabel: TextLabel? = nil
local titleIcon: Frame? = nil
local headerBar: Frame? = nil
local headerFill: Frame? = nil
local pillLabel: TextLabel? = nil
local body: Frame? = nil

local openId: string? = nil
local closeToken = 0
local hasMoney = false
local lastPop = -1
local hintTarget: string? = nil -- ipucunun önerdiği panel (balona dokununca açılır)
local hintArg: string? = nil
local pulseTarget: string? = nil -- rehberin istediği çubuk düğmesi (halka atar); rehber yoksa nil
local pulseShown: string? = nil -- halkası şu an görünen düğme
local incomeClock = 0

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

-- ---------------------------------------------------------------- bilgi hapı

local function companyText(state: Types.PlayerState?): string
	local name = LocalPlayer.DisplayName
	if state and state.garageIndex > 0 then
		local text = Text.fill(Text.CompanyGarage, { name = name, garage = state.garageIndex })
		return if Store.ownsPass(state, "doubleIncome") then `{text} · {Text.DoubleIncome}` else text
	end
	return Text.fill(Text.Company, { name = name })
end

-- Kalıcı çarpan hep bir ondalıkla: 2 → "2,0" (en: "2.0"), 1.5 → "1,5"
local function multiplierText(value: number): string
	local text = string.format("%.1f", math.floor(value * 10 + 0.5) / 10)
	return if Text.lang == "en" then text else (string.gsub(text, "%.", ","))
end

local function renderMoney(state: Types.PlayerState?)
	local label, value, company = moneyLabel, moneyValue, companyLabel
	if not label or not value or not company then
		return
	end
	company.Text = companyText(state)
	local city = cityLabel
	if city then
		local id = if state then state.city.server else ""
		local name = if id ~= "" then Cities.name(id, Text.lang) else Text.Loading
		local multiplier = if state then state.rebirth.multiplier else 1
		city.Text = if multiplier > 1
			then Text.fill(Text.City.pillMultiplier, { city = name, m = multiplierText(multiplier) })
			else Text.fill(Text.City.pill, { city = name })
	end
	if not state then
		label.Text = Text.Loading
		label.Font = Theme.numberFont(label.Text)
		return
	end
	if not hasMoney then
		-- ilk durum: sayma animasyonu olmadan yaz
		hasMoney = true
		value.Value = state.money
		label.Text = Format.money(state.money)
		label.Font = Theme.numberFont(label.Text)
	elseif math.abs(value.Value - state.money) >= 0.5 then
		Components.tween(value, Theme.Tween.count, { Value = state.money })
	end
	local pill = pillLabel
	if pill then
		pill.Text = Format.money(state.money)
		pill.Font = Theme.numberFont(pill.Text)
	end
end

-- Son bir dakikada kendi araçlarının getirdiği toplam (Earned olaylarından; yalnız gösterim)
local function renderIncome()
	local label = incomeLabel
	if not label then
		return
	end
	local now = os.clock()
	while #earnings > 0 and now - earnings[1].at > INCOME_WINDOW do
		table.remove(earnings, 1)
	end
	local total = 0
	for _, earning in earnings do
		total += earning.amount
	end
	label.Text = Text.fill(Text.PerMinute, { amount = Format.compact(total) })
	label.Font = Theme.numberFont(label.Text)
end

--- Para hapına "vuruş" (kendi aracın kazanç getirdiğinde ya da uçan paralar hapa varınca): hap yaylanarak büyür,
--- madeni para zıplar, kenar bir an beyaz parlar. Art arda gelen çağrılar tek vuruş olur.
function Hud.pop()
	local scale = moneyScale
	local now = os.clock()
	if scale and now - lastPop >= POP_GAP then
		lastPop = now
		Components.punch(scale, MONEY_PUNCH)
		local coin = coinScale
		if coin then
			Components.punch(coin, 1.3)
		end
		local edge = moneyEdge
		if edge then
			edge.Color = Theme.Colors.white
			Components.tween(edge, Theme.Tween.count, { Color = Theme.Colors.goldDark })
		end
	end
end

-- Sol üstte haplar: üstte büyük altın para hapı (madeni para, tutar, dakikalık gelir çipi), altında şirket adı
-- (garaj, 2x gelir) ve şehir
local function buildInfo(parent: ScreenGui): Frame
	local holder = Instance.new("Frame")
	holder.Name = "ParaKarti"
	holder.BackgroundTransparency = 1
	holder.Position = UDim2.fromOffset(12, 12)
	holder.Size = UDim2.fromOffset(0, 0)
	holder.AutomaticSize = Enum.AutomaticSize.XY
	local layout = Components.listLayout(holder, Enum.FillDirection.Vertical, 6)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Left

	-- büyük altın para hapı: madeni para, tutar, yeşil dakikalık gelir çipi
	local main = Instance.new("Frame")
	main.Name = "Bilgi"
	main.Active = true -- hapa dokunmak arkadaki haritaya geçmesin
	main.BackgroundColor3 = Theme.Colors.gold
	main.BorderSizePixel = 0
	main.Size = UDim2.fromOffset(0, MONEY_HEIGHT)
	main.AutomaticSize = Enum.AutomaticSize.X
	main.LayoutOrder = 1
	Components.corner(main, UDim.new(1, 0))
	local edge = Components.stroke(main, Theme.STROKE_BOLD, Theme.Colors.goldDark)
	Components.gloss(main)
	local scale = Instance.new("UIScale") -- kazanç vuruşu
	scale.Parent = main
	local mainLayout = Components.listLayout(main, Enum.FillDirection.Horizontal, 8)
	mainLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	local mainPad = Instance.new("UIPadding")
	mainPad.PaddingLeft = UDim.new(0, 5)
	mainPad.PaddingRight = UDim.new(0, 7)
	mainPad.Parent = main
	main.Parent = holder

	-- madeni para: açık altın daire, koyu altın halka, ortada "$" (yalnız arayüz şekilleri; yeni görsel yok)
	local coin = Instance.new("Frame")
	coin.Name = "MadeniPara"
	coin.BackgroundColor3 = Color3.fromHex("#FFE58A")
	coin.BorderSizePixel = 0
	coin.Size = UDim2.fromOffset(COIN_SIZE, COIN_SIZE)
	coin.LayoutOrder = 1
	Components.corner(coin, UDim.new(1, 0))
	Components.stroke(coin, 3, Color3.fromHex("#C98400"))
	Components.gloss(coin)
	local coinPunch = Instance.new("UIScale")
	coinPunch.Parent = coin
	local inner = Instance.new("Frame")
	inner.Name = "Ic"
	inner.AnchorPoint = Vector2.new(0.5, 0.5)
	inner.Position = UDim2.fromScale(0.5, 0.5)
	inner.Size = UDim2.fromScale(0.68, 0.68)
	inner.BackgroundTransparency = 1
	Components.corner(inner, UDim.new(1, 0))
	local innerRing = Components.stroke(inner, 1.5, Color3.fromHex("#E0A100"))
	innerRing.Transparency = 0.2
	inner.Parent = coin
	local symbol = Components.label("$", Theme.Fonts.number, 20, Color3.fromHex("#B36B00"))
	symbol.Name = "Simge"
	symbol.TextXAlignment = Enum.TextXAlignment.Center
	symbol.Size = UDim2.fromScale(1, 1)
	symbol.Parent = coin
	coin.Parent = main
	Components.setMoneyTarget(coin)

	local money = Components.inlineLabel(Text.Loading, Theme.numberFont(Text.Loading), 24, Theme.Colors.white)
	money.Name = "Para"
	money.LayoutOrder = 2
	Components.textStroke(money, 2, Color3.fromHex("#6A3F00"))
	money.Parent = main

	local chip = Instance.new("Frame")
	chip.Name = "GelirCipi"
	chip.BackgroundColor3 = Theme.Colors.buy
	chip.BorderSizePixel = 0
	chip.Size = UDim2.fromOffset(0, 28)
	chip.AutomaticSize = Enum.AutomaticSize.X
	chip.LayoutOrder = 3
	Components.corner(chip, UDim.new(1, 0))
	Components.stroke(chip, 2, Theme.Colors.primaryDark)
	Components.gloss(chip)
	local chipPad = Instance.new("UIPadding")
	chipPad.PaddingLeft = UDim.new(0, 9)
	chipPad.PaddingRight = UDim.new(0, 9)
	chipPad.Parent = chip
	chip.Parent = main

	local income = Components.inlineLabel("", Theme.Fonts.number, 15, Theme.Colors.white)
	income.Name = "Gelir"
	income.Size = UDim2.fromOffset(0, 28)
	Components.textStroke(income, 1.5, Color3.fromHex("#064A22"))
	income.Parent = chip

	local sub = Components.pill("Sirket", 28, 0)
	sub.Active = true
	sub.LayoutOrder = 2
	sub.Parent = holder

	local company = Components.inlineLabel("", Theme.Fonts.bold, 14, Theme.Colors.text)
	company.Name = "Sirket"
	company.Parent = sub

	-- şehir hapı: bu sunucunun şehri ve kalıcı çarpan; dokununca Rebirth paneli (hap düğme olarak kurulur)
	local cityPill = Instance.new("TextButton")
	cityPill.Name = "Sehir"
	cityPill.AutoButtonColor = false
	cityPill.Text = ""
	cityPill.BackgroundColor3 = Theme.Colors.cream
	cityPill.BackgroundTransparency = Theme.GLASS
	cityPill.BorderSizePixel = 0
	cityPill.Size = UDim2.fromOffset(0, 28)
	cityPill.AutomaticSize = Enum.AutomaticSize.X
	cityPill.LayoutOrder = 3
	Components.corner(cityPill, UDim.new(1, 0))
	local cityEdge = Components.stroke(cityPill, Theme.STROKE, Theme.Colors.rebirth)
	cityEdge.Transparency = 0.15
	Components.gloss(cityPill)
	local cityLayout = Components.listLayout(cityPill, Enum.FillDirection.Horizontal, 5)
	cityLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	local cityPad = Instance.new("UIPadding")
	cityPad.PaddingLeft = UDim.new(0, 9)
	cityPad.PaddingRight = UDim.new(0, 10)
	cityPad.Parent = cityPill
	local pin = Instance.new("Frame")
	pin.Name = "Igne"
	pin.BackgroundTransparency = 1
	pin.Size = UDim2.fromOffset(15, 15)
	pin.LayoutOrder = 1
	Components.glyph("city", Theme.Colors.accent, Theme.Colors.cream).Parent = pin
	pin.Parent = cityPill
	local cityText = Components.inlineLabel("", Theme.Fonts.bold, 14, Theme.Colors.text)
	cityText.Name = "SehirAdi"
	cityText.LayoutOrder = 2
	cityText.Parent = cityPill
	cityPill.Activated:Connect(function()
		Router.open(RebirthPanel.id)
	end)
	cityPill.Parent = holder
	cityLabel = cityText

	if City.IS_WORLD then
		local legend = WorldLegend.new()
		legend.LayoutOrder = 4
		legend.Parent = holder
	end

	local value = Instance.new("NumberValue")
	value.Name = "GosterilenPara"
	value.Parent = holder
	table.insert(
		connections,
		value:GetPropertyChangedSignal("Value"):Connect(function()
			if hasMoney then
				money.Text = Format.money(math.floor(value.Value + 0.5))
				money.Font = Theme.numberFont(money.Text)
			end
		end)
	)

	holder.Parent = parent
	moneyScale = scale
	coinScale = coinPunch
	moneyEdge = edge
	moneyLabel = money
	incomeLabel = income
	companyLabel = company
	moneyValue = value
	return holder
end

-- ---------------------------------------------------------------- alt çubuk ve ipucu

-- Yeni oyuncuya sıradaki adım: (yazı, açılacak panel, panel argümanı)
local function hintFor(state: Types.PlayerState?): (string?, string?, string?)
	if not state then
		return nil, nil, nil
	end
	if #state.buses == 0 then
		return if City.IS_WORLD then Text.Hints.buyFirstWorld else Text.Hints.buyFirst, "gallery", nil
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

-- Çubuk düğmesinin rengi: her düğme kendi renginde dolu daire, beyaz simge; ipucunun önerdiği düğmenin kenarı beyaz
-- ve kalın, yazısı altın; üstüne gelinen biraz açılır
local function paintBarButton(entry: BarButton, highlighted: boolean)
	local color = Theme.Accents[entry.id] or Theme.Colors.info
	local background = if entry.hovered then Components.tint(color, HOVER_TINT) else color
	entry.circle.BackgroundColor3 = background
	if entry.id ~= "passes" then -- mağazanın kenarı gökkuşağı (renk geçişi beyazı boyar)
		entry.stroke.Color = if highlighted then Theme.Colors.white else Components.shade(color, 0.5)
	end
	entry.stroke.Thickness = if highlighted then 3.5 else 2.5
	Components.paintGlyph(entry.glyph, Theme.Colors.white, background)
	entry.caption.TextColor3 = if highlighted then Theme.Colors.money else Theme.Colors.text
end

local function renderHint(state: Types.PlayerState?)
	local hint = hintButton
	if not hint then
		return
	end
	-- ilk dakika rehberi sürüyorsa balon yerine rehber kartı: panel ya da hat seçimi açıkken o da gizlenir; şehir
	-- kartı (seçim ya da yolculuk) açıkken hepsi gizli
	local cityShown = CityScreen.update(state)
	local free = openId == nil and not LinePicker.isActive() and not cityShown
	local step = TutorialCard.update(state, free)
	local rewardShown = Rewards.update(state, free) -- günlük ödül kartı (rehber sürerken açılmaz)
	local text: string?, target: string?, arg: string? = nil, nil, nil
	if step > 0 then
		target, arg = TutorialFlow.target(step)
	else
		text, target, arg = hintFor(state)
	end
	hintTarget, hintArg = target, arg
	pulseTarget = if step > 0 and free then target else nil
	hint.Visible = text ~= nil and free and not rewardShown
	local sweep = hintShine
	if sweep then
		sweep.set(hint.Visible)
	end
	if text then
		hint.Text = text
		Components.fitText(hint, hintWidth, HINT_PAD_X, HINT_PAD_Y, HINT_MIN_HEIGHT)
	end
	for id, entry in barButtons do
		paintBarButton(entry, id == target)
	end
	local badged = barButtons[BADGE_BUTTON]
	if badged then
		Components.badge(badged.badge, Rewards.pending(state) > 0) -- esneyerek belirir, açıkken arada zıplar
	end
	local rebirthButton = barButtons[REBIRTH_BUTTON]
	if rebirthButton then
		local ready = state ~= nil and state.rebirth.ready and Store.playing(state)
		Components.badge(rebirthButton.badge, ready)
		rebirthButton.shine.set(ready) -- hazırken daire nefes alır, üstünden parıltı geçer
		Components.pulse(rebirthButton.breath, ready, 0.08)
	end
end

-- Rehberin istediği düğmenin halkası: daireden büyüyerek söner, sonra baştan (her karede; yalnız rehber sürerken)
local function renderPulse()
	local target = pulseTarget
	if target ~= pulseShown then
		for id, entry in barButtons do
			entry.ring.Visible = id == target
		end
		pulseShown = target
	end
	local entry = if target then barButtons[target] else nil
	if not entry then
		return
	end
	local phase = (os.clock() % PULSE_PERIOD) / PULSE_PERIOD
	local size = BAR_CIRCLE + PULSE_GROW * phase
	entry.ring.Size = UDim2.fromOffset(size, size)
	entry.ringStroke.Transparency = PULSE_START + (1 - PULSE_START) * phase
end

local function buildBarButton(id: string, order: number, parent: Frame)
	local button = Instance.new("TextButton")
	button.Name = id
	button.AutoButtonColor = false
	button.Text = ""
	button.BackgroundTransparency = 1
	button.BorderSizePixel = 0
	button.Size = UDim2.fromOffset(BAR_ITEM_WIDTH, BAR_ITEM_HEIGHT)
	button.LayoutOrder = order
	local scale = Instance.new("UIScale")
	scale.Parent = button

	-- rehber halkası: dairenin merkezinde, yalnız rehberin istediği düğmede görünür (renderPulse)
	local ring = Instance.new("Frame")
	ring.Name = "Halka"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.new(0.5, 0, 0, BAR_CIRCLE / 2)
	ring.Size = UDim2.fromOffset(BAR_CIRCLE, BAR_CIRCLE)
	ring.BackgroundTransparency = 1
	ring.BorderSizePixel = 0
	ring.Visible = false
	Components.corner(ring, UDim.new(1, 0))
	local ringStroke = Components.stroke(ring, 3, Theme.Colors.money)
	ring.Parent = button

	local circle = Instance.new("Frame")
	circle.Name = "Daire"
	circle.AnchorPoint = Vector2.new(0.5, 0)
	circle.Position = UDim2.fromScale(0.5, 0)
	circle.Size = UDim2.fromOffset(BAR_CIRCLE, BAR_CIRCLE)
	circle.BackgroundColor3 = Theme.Accents[id] or Theme.Colors.info
	circle.BorderSizePixel = 0
	Components.corner(circle, UDim.new(1, 0))
	local stroke = Components.stroke(circle, 2.5)
	if id == "passes" then
		stroke.Color = Theme.Colors.white
		Components.rainbow(stroke) -- mağaza: dönen gökkuşağı kenar
	end
	Components.gloss(circle)
	Components.padding(circle, 8)
	local breath = Instance.new("UIScale")
	breath.Parent = circle
	local glyph = Components.glyph(id)
	glyph.Parent = circle
	local shine = Components.shine(circle, UDim.new(1, 0), 1.8)
	circle.Parent = button

	local caption = Components.scaledLabel((Text.Bar :: any)[id] or id, Theme.Fonts.title, 9, 12)
	caption.TextXAlignment = Enum.TextXAlignment.Center
	caption.TextColor3 = Theme.Colors.text
	Components.textStroke(caption, 1)
	caption.Position = UDim2.fromOffset(0, BAR_CIRCLE + 2)
	caption.Size = UDim2.new(1, 0, 0, BAR_ITEM_HEIGHT - BAR_CIRCLE - 2)
	caption.Parent = button

	-- rozet: dairenin sağ üst köşesinde kırmızı nokta (beyaz çizgi daireden ayırır); renderHint yakar, esneyerek belirir
	local badge = Components.dot(Theme.Colors.danger, BADGE_SIZE)
	badge.Name = "Rozet"
	badge.AnchorPoint = Vector2.new(0.5, 0.5)
	badge.Position = UDim2.new(0.5, BAR_CIRCLE / 2 - 4, 0, 4)
	badge.ZIndex = 2
	badge.Visible = false
	Components.stroke(badge, 2, Theme.Colors.white)
	badge.Parent = button

	local entry: BarButton = {
		id = id,
		button = button,
		scale = scale,
		circle = circle,
		breath = breath,
		shine = shine,
		stroke = stroke,
		glyph = glyph,
		caption = caption,
		ring = ring,
		ringStroke = ringStroke,
		badge = badge,
		hovered = false,
	}
	button.MouseEnter:Connect(function()
		entry.hovered = true
		paintBarButton(entry, id == hintTarget)
	end)
	button.MouseLeave:Connect(function()
		entry.hovered = false
		paintBarButton(entry, id == hintTarget)
	end)
	button.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			Components.tween(scale, Theme.Tween.fast, { Scale = 0.88 })
		end
	end)
	button.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			entry.hovered = false -- dokunmatikte "üstünde" durumu kalmasın
			paintBarButton(entry, id == hintTarget)
		end
		Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
	end)
	button.Activated:Connect(function()
		Router.open(id)
	end)
	button.Parent = parent
	barButtons[id] = entry
	paintBarButton(entry, false)
end

local function buildBar(parent: ScreenGui)
	local frame = Instance.new("Frame")
	frame.Name = "AltCubuk"
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = BAR_SHOWN
	frame.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)

	-- düğmeler ayrı bir kutuda: UIListLayout kutunun bütün çocuklarını dizer, ipucu balonu da dizilmesin
	local tray = Instance.new("Frame")
	tray.Name = "Dugmeler"
	tray.BackgroundColor3 = Theme.Colors.cream
	tray.BackgroundTransparency = Theme.GLASS
	tray.BorderSizePixel = 0
	tray.AnchorPoint = Vector2.new(0.5, 1) -- dar ekranda alt ortaya doğru küçülür
	tray.Position = UDim2.fromScale(0.5, 1)
	tray.Size = UDim2.fromScale(1, 1)
	tray.Active = true -- düğmelerin arasına dokunmak arkadaki haritaya geçmesin
	Components.corner(tray, UDim.new(0, 24))
	local trayEdge = Components.stroke(tray, Theme.STROKE, Theme.Colors.glow)
	trayEdge.Transparency = 0.4
	Components.gloss(tray)
	Components.padding(tray, BAR_PAD)
	local fit = Instance.new("UIScale") -- dar ekranda çubuk sığsın (yalnız düğmeler; üstteki kartlar küçülmez)
	fit.Parent = tray
	local layout = Components.listLayout(tray, Enum.FillDirection.Horizontal, BAR_GAP)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	tray.Parent = frame

	for index, id in BAR_ORDER do
		buildBarButton(id, index, tray)
	end

	-- ipucu balonu: çubuğun hemen üstünde, çubukla birlikte kayar; dokununca önerdiği yeri açar. Uzun yazı
	-- ekrana sığmazsa alt satıra kayar (genişlik sınırı ekran genişliğine göre güncellenir)
	local hint = Instance.new("TextButton")
	hint.Name = "Ipucu"
	hint.AutoButtonColor = false
	hint.BorderSizePixel = 0
	hint.BackgroundColor3 = Theme.Colors.gold
	hint.Text = ""
	hint.Font = Theme.Fonts.title
	hint.TextSize = 15
	hint.TextColor3 = Theme.Colors.inkDark
	hint.TextWrapped = true
	hint.AnchorPoint = Vector2.new(0.5, 1)
	hint.Position = UDim2.new(0.5, 0, 0, -10)
	hint.Size = UDim2.fromOffset(0, HINT_MIN_HEIGHT) -- yazı gelince Components.fitText boyutlar
	hint.Visible = false
	Components.corner(hint, UDim.new(0, 18))
	Components.stroke(hint, Theme.STROKE_BOLD, Theme.Colors.goldDark)
	Components.gloss(hint)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, HINT_PAD_X / 2)
	padding.PaddingRight = UDim.new(0, HINT_PAD_X / 2)
	padding.PaddingTop = UDim.new(0, HINT_PAD_Y / 2)
	padding.PaddingBottom = UDim.new(0, HINT_PAD_Y / 2)
	padding.Parent = hint
	hint.MouseEnter:Connect(function()
		hint.BackgroundColor3 = Components.tint(Theme.Colors.gold, HOVER_TINT)
	end)
	hint.MouseLeave:Connect(function()
		hint.BackgroundColor3 = Theme.Colors.gold
	end)
	hint.Activated:Connect(function()
		local target = hintTarget
		if target then
			Router.open(target, hintArg)
		end
	end)
	hint.Parent = frame

	local function fitHint()
		local width = parent.AbsoluteSize.X
		hintWidth = math.clamp(width - 24, 200, HINT_MAX_WIDTH)
		Components.fitText(hint, hintWidth, HINT_PAD_X, HINT_PAD_Y, HINT_MIN_HEIGHT)
		-- 390 px genişlikte ≈ 0.81: düğme alanı 50×45 px (dokunma hedefi ≥ 44 px kalır)
		fit.Scale = math.clamp((width - BAR_SIDE * 2) / BAR_WIDTH, 0.6, 1)
	end
	table.insert(connections, parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitHint))
	fitHint()

	frame.Parent = parent
	bar = frame
	hintButton = hint
	hintShine = Components.shine(hint, UDim.new(0, 18))
end

-- ---------------------------------------------------------------- harita düğmeleri

local function zoom(factor: number)
	local x, z = Camera.focus()
	Camera.focusOn(x, z, Camera.distance() * factor)
end

-- Sağ kenarda, ekranın ortası hizasında dört yuvarlak düğme: garaja dön, yakınlaş, uzaklaş, ses (menüsü düğmelerin
-- solunda açılır)
local function buildMapButtons(parent: ScreenGui): Frame
	local count = 4
	local stack = Instance.new("Frame")
	stack.Name = "HaritaDugmeleri"
	stack.BackgroundTransparency = 1
	stack.AnchorPoint = Vector2.new(1, 0.5)
	stack.Position = UDim2.new(1, -MAP_MARGIN, 0.5, 0)
	stack.Size = UDim2.fromOffset(MAP_BUTTON, MAP_BUTTON * count + MAP_GAP * (count - 1))
	local layout = Components.listLayout(stack, Enum.FillDirection.Vertical, MAP_GAP)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local function add(name: string, kind: string, order: number, onClick: () -> ())
		local button = Components.roundButton("", onClick)
		button.Name = name
		button.Size = UDim2.fromOffset(MAP_BUTTON, MAP_BUTTON)
		button.LayoutOrder = order
		local glyph = Components.glyph(kind)
		glyph.Parent = button
		button.Parent = stack
	end
	add("Garaj", "home", 1, function()
		Camera.home()
	end)
	add("Yakinlas", "zoomIn", 2, function()
		zoom(ZOOM_IN)
	end)
	add("Uzaklas", "zoomOut", 3, function()
		zoom(ZOOM_OUT)
	end)
	local speaker = SoundMenu.button(MAP_BUTTON)
	speaker.LayoutOrder = 4
	speaker.Parent = stack

	stack.Parent = parent
	SoundMenu.mount(parent, MAP_MARGIN + MAP_BUTTON)
	return stack
end

-- ---------------------------------------------------------------- panel kabuğu

local function setTitle(title: string)
	local label = titleLabel
	if label then
		label.Text = title
	end
end

-- Başlığın solundaki dairede açık panelin simgesi; başlık şeridi panelin renginde (galeri yeşil, hatlar camgöbeği…)
local function setPanelIcon(id: string)
	local color = Theme.Accents[id] or Theme.Colors.info
	local strip, fill = headerBar, headerFill
	if strip and fill then
		strip.BackgroundColor3 = color
		fill.BackgroundColor3 = Components.shade(color, 0.2)
	end
	local holder = titleIcon
	if not holder then
		return
	end
	local disc = Components.shade(color, 0.35)
	holder.BackgroundColor3 = disc
	for _, child in holder:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local glyph = Components.glyph(id, Theme.Colors.white, disc)
	glyph.Parent = holder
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
	frame.Active = true -- arkadaki örtüye tıklama geçmesin
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(880, 640)
	limit.Parent = frame
	local scale = Instance.new("UIScale")
	scale.Parent = frame

	-- renkli başlık şeridi (panelin renginde, üstten aydınlık; alt köşeleri düz: aynı renkte dolgu şerit)
	local header = Instance.new("Frame")
	header.Name = "Baslik"
	header.BackgroundColor3 = Theme.Colors.info
	header.BorderSizePixel = 0
	header.Size = UDim2.new(1, 0, 0, HEADER_HEIGHT)
	Components.corner(header)
	Components.gradient(
		header,
		ColorSequence.new({
			ColorSequenceKeypoint.new(0, Theme.Colors.white),
			ColorSequenceKeypoint.new(1, Color3.new(0.8, 0.8, 0.8)),
		})
	)
	header.Parent = frame
	local fill = Instance.new("Frame")
	fill.Name = "Dolgu"
	fill.BackgroundColor3 = Components.shade(Theme.Colors.info, 0.2)
	fill.BorderSizePixel = 0
	fill.AnchorPoint = Vector2.new(0, 1)
	fill.Position = UDim2.fromScale(0, 1)
	fill.Size = UDim2.new(1, 0, 0, 14)
	fill.Parent = header

	local icon = Instance.new("Frame")
	icon.Name = "PanelSimgesi"
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, 12, 0.5, 0)
	icon.Size = UDim2.fromOffset(40, 40)
	icon.BackgroundColor3 = Theme.Colors.creamDark
	icon.BorderSizePixel = 0
	icon.ZIndex = 2
	Components.corner(icon, UDim.new(1, 0))
	local iconEdge = Components.stroke(icon, 2, Theme.Colors.white)
	iconEdge.Transparency = 0.35
	Components.padding(icon, 8)
	icon.Parent = header

	-- başlık dar ekranda kesilmesin: kutuya sığacak kadar küçülür; renkli şeritte koyu yazı çizgisiyle okunur
	local title = Components.scaledLabel("", Theme.Fonts.title, 13, 24)
	title.Name = "Yazi"
	title.TextColor3 = Theme.Colors.white
	title.Position = UDim2.fromOffset(60, 11)
	title.Size = UDim2.new(1, -296, 1, -22)
	title.ZIndex = 2
	Components.textStroke(title, 2)
	title.Parent = header

	-- açık panelde de para görünsün: küçük altın hap (madeni para noktası ve tutar)
	local pill = Components.pill("Para", 34, 6)
	pill.BackgroundColor3 = Theme.Colors.gold
	pill.BackgroundTransparency = 0
	pill.AnchorPoint = Vector2.new(1, 0.5)
	pill.Position = UDim2.new(1, -64, 0.5, 0)
	pill.ZIndex = 2
	local pillEdge = pill:FindFirstChildOfClass("UIStroke")
	if pillEdge then
		local edge = pillEdge :: UIStroke
		edge.Color = Theme.Colors.goldDark
		edge.Transparency = 0
	end
	pill.Parent = header
	local dot = Components.dot(Color3.fromHex("#FFE58A"), 14)
	dot.LayoutOrder = 1
	Components.stroke(dot, 2, Color3.fromHex("#C98400"))
	dot.Parent = pill
	local amount = Components.inlineLabel("", Theme.Fonts.number, 18, Theme.Colors.white)
	amount.Name = "Tutar"
	amount.LayoutOrder = 2
	Components.textStroke(amount, 1.5, Color3.fromHex("#6A3F00"))
	amount.Parent = pill

	-- kapat: kırmızı yuvarlak düğme (44 px dokunma hedefi)
	local close = Components.roundButton("", function()
		Router.close()
	end, Theme.Colors.danger)
	close.Name = "Kapat"
	close.AnchorPoint = Vector2.new(1, 0.5)
	close.Position = UDim2.new(1, -10, 0.5, 0)
	close.Size = UDim2.fromOffset(44, 44)
	close.ZIndex = 2
	local cross = Components.glyph("close")
	cross.Parent = close
	close.Parent = header

	local divider = Instance.new("Frame")
	divider.Name = "Cizgi"
	divider.BackgroundColor3 = Theme.Colors.glow
	divider.BackgroundTransparency = 0.5
	divider.BorderSizePixel = 0
	divider.Position = UDim2.fromOffset(0, HEADER_HEIGHT)
	divider.Size = UDim2.new(1, 0, 0, 2)
	divider.Parent = frame

	local content = Instance.new("Frame")
	content.Name = "Govde"
	content.BackgroundTransparency = 1
	content.Position = UDim2.fromOffset(14, HEADER_HEIGHT + 12)
	content.Size = UDim2.new(1, -28, 1, -(HEADER_HEIGHT + 24))
	content.ClipsDescendants = true
	content.Parent = frame

	frame.Parent = parent
	backdrop = dim
	shell = frame
	shellScale = scale
	titleLabel = title
	titleIcon = icon
	headerBar = header
	headerFill = fill
	pillLabel = amount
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

-- quiet: kapanış sesi çalmasın (hemen ardından başka bir şey açılıyor)
local function closePanel(quiet: boolean?)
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
	if not quiet then
		Sfx.play("close")
	end
	local frame, scale, dim = shell, shellScale, backdrop
	if scale then
		Components.tween(scale, Theme.Tween.close, { Scale = SHELL_SMALL })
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
	if CityScreen.isShown() then
		return -- şehir kartı (seçim ya da yolculuk) açıkken panel açılmaz
	end
	SoundMenu.close(true) -- ses menüsü panelin altında kalmasın (panelin açılış sesi yeter)
	StopCard.close(true) -- durak kartı da
	if id == "lines" and arg == "new" then
		-- yeni hat panelde değil haritada seçilir: panel kapanır, seçim kartı açılır
		closePanel(true)
		LinePicker.start()
		Sfx.play("open")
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
	setTitle(entry.panel.title)
	setPanelIcon(id)
	entry.content.Visible = true
	try(`{id} açılışta hata`, function()
		entry.panel.onOpen(arg)
		entry.panel.refresh(Store.get())
	end)

	local frame, scale, dim = shell, shellScale, backdrop
	Sfx.play("open")
	if frame and scale then
		frame.Visible = true
		if wasOpen then
			Components.pop(scale, 1.015)
		else
			scale.Scale = SHELL_SMALL
			Components.tween(scale, Theme.Tween.open, { Scale = 1 })
		end
	end
	if dim then
		dim.Visible = true
		Components.tween(dim, Theme.Tween.fade, { BackgroundTransparency = VEIL })
	end
	slideBar(false)
	renderHint(Store.get()) -- ipucu balonu ve rehber kartı panel açıkken gizli
end

local function onState(state: Types.PlayerState)
	-- rebirth oldu: kutlama sesi (ardından şehir kartı açılır)
	if lastRebirths >= 0 and state.rebirth.count > lastRebirths then
		Sfx.play("fanfare")
	end
	lastRebirths = state.rebirth.count
	-- şehir kartı açılacaksa açık panel ve hat seçimi kapanır
	if not Store.playing(state) then
		if LinePicker.isActive() then
			LinePicker.cancel()
		end
		if openId then
			closePanel(true)
		end
	end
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

	local info: GuiObject = buildInfo(gui)
	buildBar(gui)
	local mapButtons: GuiObject = buildMapButtons(gui)
	buildShell(gui)

	-- hat seçim kartı çubuğun üstüne oturur (çubukla birlikte kayar)
	local barFrame = bar
	if barFrame then
		LinePicker.mount(barFrame, gui)
		TutorialCard.mount(barFrame, gui) -- ilk dakika rehberi: ipucu balonunun yerinde
	end
	Rewards.mount(gui) -- günlük ödül kartı: ekranın ortasında
	CityScreen.mount(gui) -- şehir seçimi ve yolculuk: her şeyin üstünde
	StopCard.mount(playerGui, { info, mapButtons }) -- durak bilgi kartı: kendi ekranında, Hud'un altında; para hapı
	-- ve harita düğmelerinin altına girmez
	pickerConnection = LinePicker.changed.connect(onPickerChanged)
	tutorialConnection = TutorialCard.changed.connect(function()
		renderHint(Store.get()) -- "Atla": kart kapandı, balon ve çubuk eski hâline döner
	end)
	rewardsConnection = Rewards.closed.connect(function()
		renderHint(Store.get()) -- günlük ödül kartı kapandı: gizlenen ipucu balonu yeni durumu beklemeden geri gelir
	end)

	register(GalleryPanel)
	register(LinesPanel)
	register(FleetPanel)
	register(GaragePanel)
	register(GoalsPanel)
	register(PassesPanel)
	register(RebirthPanel)
	-- yönetici düğmesi ve paneli yalnız Studio'da ya da oyunun sahibinde kurulur (başkasında hiç oluşmaz);
	-- bu yalnız görünüş: komutları her istekte sunucu denetler (Systems/Cheats)
	if Admin.allowed(LocalPlayer.UserId, Admin.place()) then
		register(CheatPanel)
		local admin = Components.button(Text.Bar.qa, "secondary", function()
			Router.open(CheatPanel.id)
		end)
		admin.instance.Name = "Yonetici"
		admin.instance.AnchorPoint = Vector2.new(1, 0)
		admin.instance.Position = UDim2.new(1, -12, 0, 12)
		admin.instance.Size = UDim2.fromOffset(84, 44) -- telefonda 44 px dokunma hedefi
		admin.instance.Parent = gui
	end

	Router.bind(openPanel, function()
		closePanel()
	end, setTitle)
	renderMoney(nil)
	renderIncome()

	gui.Parent = playerGui
	screen = gui
end

local SHORTCUTS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.One] = "gallery",
	[Enum.KeyCode.Two] = "lines",
	[Enum.KeyCode.Three] = "fleet",
	[Enum.KeyCode.Four] = "garage",
	[Enum.KeyCode.Five] = "goals",
	[Enum.KeyCode.Six] = "passes",
	[Enum.KeyCode.Seven] = "rebirth",
}

function Hud.start()
	storeConnection = Store.changed.connect(onState)
	-- uçan paralar (kazanç efekti) hapa varınca: hap vurulur
	landedConnection = Components.moneyLanded.connect(function(_amount: number)
		Hud.pop()
	end)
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
				if SoundMenu.isOpen() then
					SoundMenu.close()
				elseif StopCard.isOpen() then
					StopCard.close()
				elseif Rewards.isShown() then
					Rewards.dismiss()
				elseif LinePicker.isActive() then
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
			if target and not CityScreen.isShown() then
				Router.open(target)
			end
		end)
	)

	-- kendi aracın sefer geliri getirdi: bilgi hapı küçük bir "pıt" yapar, dakikalık gelir güncellenir
	table.insert(
		connections,
		Net.event("Earned").OnClientEvent:Connect(function(raw: any)
			if typeof(raw) == "table" and typeof(raw.key) == "string" and Store.isOwnKey(raw.key) then
				Hud.pop()
				local amount = raw.amount
				if typeof(amount) == "number" and amount == amount then
					table.insert(earnings, { at = os.clock(), amount = amount })
					renderIncome()
				end
			end
		end)
	)

	-- bir dakikadan eski kazançlar yazıdan düşsün
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(dt: number)
			incomeClock += dt
			if incomeClock >= INCOME_REFRESH then
				incomeClock = 0
				renderIncome()
			end
			if pulseTarget or pulseShown then
				renderPulse()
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
	local landedSubscription = landedConnection
	if landedSubscription then
		landedSubscription.disconnect()
	end
	landedConnection = nil
	Components.setMoneyTarget(nil)
	local pickerSubscription = pickerConnection
	if pickerSubscription then
		pickerSubscription.disconnect()
	end
	pickerConnection = nil
	local tutorialSubscription = tutorialConnection
	if tutorialSubscription then
		tutorialSubscription.disconnect()
	end
	tutorialConnection = nil
	local rewardsSubscription = rewardsConnection
	if rewardsSubscription then
		rewardsSubscription.disconnect()
	end
	rewardsConnection = nil
	LinePicker.destroy()
	TutorialCard.destroy()
	Rewards.destroy()
	CityScreen.destroy()
	SoundMenu.destroy()
	StopCard.destroy()
	pulseTarget = nil
	pulseShown = nil
	local gui = screen
	if gui then
		gui:Destroy()
	end
	screen = nil
	openId = nil
	Router.setCurrent(nil)
	table.clear(entries)
	table.clear(barButtons)
	table.clear(earnings)
	cityLabel = nil
	coinScale = nil
	moneyEdge = nil
	headerBar = nil
	headerFill = nil
	hintShine = nil
	lastRebirths = -1
end

return Hud
