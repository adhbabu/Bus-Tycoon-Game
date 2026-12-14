--!strict
-- Hatlar paneli: her hat için duraklar, uzunluk (km), bilet, araç sayısı ve oturum geliri. "Göster" kamerayı hatta
-- götürür; "Araç ekle" garajdaki ilk boş aracı atar (yoksa galeriyi açar); "Kapat" ikinci dokunuşla onaylanır.
-- "+ Yeni hat" paneli kapatır ve haritada durak seçimini başlatır (Hud → Ui/LinePicker). Bilet tahmini
-- istemcide hesaplanır; asıl hesabı sunucu yapar. Her satırın solunda hattın kendi renginde kısa bir şerit ve iki
-- ucunda durak simgeleri durur (haritadaki şerit ve otobüslerle aynı renk: Style.lineColorFor).
-- Satırın altında "Otobüsleri ayarla" şeridi: solda hattın yolcu talebine göre önerilen otobüs sayısı ve değişim
-- ("Önerilen: 4 otobüs (+2, $18.000)"; plan Controllers/AutoFleet), sağda düğme. İlk dokunuş sunucudan planı ister ve
-- ayrıntısını yazar, ikinci dokunuş (birkaç saniye içinde) onaylar; yapılacak bir şey yoksa kısa bir bildirim çıkar.
-- Satırın sağ üstünde hat seviyesi düğmesi ("Normal ↑"; Util/LineLevel): ilk dokunuş bedeli gösterir ("$11.400 ↑") ve
-- satırın gelir yazısının yerine ne kazandıracağını yazar, ikinci dokunuş (birkaç saniye içinde) yükseltir
-- (UpgradeLine). En üst seviyede "Süper Ekspres ✓". Bedeli ve kararı sunucu verir (LineInfo.upgradeCost).
-- Panelin üstünde (hat varsa) "Hepsini ayarla" düğmesi ve "Otomatik" anahtarı: geniş listede başlık satırında
-- ("+ Yeni hat"ın solunda), dar ekranda başlığın altında ayrı bir satırda (liste aşağı kayar). "Hepsini ayarla"
-- bütün hatların planını birden uygular: ilk dokunuş planı bildirimle yazar ve düğme "Onayla · $18.000" olur, ikinci
-- dokunuş (birkaç saniye içinde) onaylar (AutoFleetAll; bedeli sunucu yeniden hesaplar, gösterilenden fazla
-- harcamaz). "Otomatik" ses menüsündeki satırlarla aynı anahtar: açıkken sunucu birkaç dakikada bir boştaki
-- otobüsleri kalabalık hatlara taşır (Systems/Dispatch; para harcamaz). Seçim kayda yazılır (settings.auto).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Settings = require(Shared:WaitForChild("Util"):WaitForChild("Settings"))
local City = require(Shared:WaitForChild("City"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Util"):WaitForChild("Economy"))
local FleetPlanner = require(Shared:WaitForChild("Util"):WaitForChild("FleetPlanner"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local LineLevel = require(Shared:WaitForChild("Util"):WaitForChild("LineLevel"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Router = require(script.Parent.Router)
local Sfx = require(script.Parent.Sfx)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local AutoFleet = require(script.Parent.Parent.Controllers.AutoFleet)
local Camera = require(script.Parent.Parent.Controllers.Camera)
local Notifications = require(script.Parent.Parent.Controllers.Notifications)
local SoundController = require(script.Parent.Parent.Controllers.SoundController)
local Store = require(script.Parent.Parent.Controllers.Store)

type LineRow = {
	frame: Frame,
	ribbon: Frame,
	info: Frame,
	actions: Frame,
	title: TextLabel,
	details: TextLabel,
	stats: TextLabel,
	add: Components.Button,
	close: Components.Button,
	level: Components.Button,
	autoBar: Frame,
	autoLabel: TextLabel,
	auto: Components.Button,
}

type Switch = {
	button: TextButton,
	state: TextLabel,
	track: Frame,
	knob: Frame,
}

type CachedPlan = {
	key: string, -- planın paradan başka girdileri (planKey)
	money: number,
	at: number, -- os.clock()
	plan: FleetPlanner.Plan?,
}

local CONFIRM_SECONDS = 3
-- Hat planları önbellekte: durum saniyede 5 kez gelebilir (her bilette para değişir), 12 hattın planı her seferinde
-- yeniden hesaplanmaz. Araç, hat, park yeri, geçiş ya da durak değişince hepsi yenilenir; yalnız para değiştiyse bir
-- plan en çok PLAN_STALE saniyede bir ve bir çizimde en çok PLAN_REFRESH plan yenilenir.
local PLAN_STALE = 1
local PLAN_REFRESH = 3
local AUTO_CONFIRM_SECONDS = 5 -- "Otobüsleri ayarla": planı okuyup onaylamaya süre
local AUTO_BAR = 52 -- satırın altındaki "Otobüsleri ayarla" şeridi (piksel, 8 boşluk dahil: düğme 44 piksel)
local ROW_WIDE = 88 + AUTO_BAR
local ROW_NARROW = 134 + AUTO_BAR
local RIBBON_WIDTH = 6 -- satırın solundaki hat şeridi (piksel)
local RIBBON_STOP = 14 -- şeridin uçlarındaki durak simgesinin çapı
local INFO_LEFT = 40 -- bilgi yazılarının soldan başladığı yer (şeride yer)
local WIDE_WIDTH = 600 -- liste bundan genişse düğmeler bilginin sağında, darsa altında durur
local LEVEL_WIDTH = 104 -- hat seviyesi düğmesi (sağ üst; 44 piksel yüksek)
local LEVEL_CONFIRM_SECONDS = 4
local LEVELS: LineLevel.Rules = Config :: any
local LIST_TOP = 54 -- başlık satırının altı (liste burada başlar)
local NEW_WIDTH = 164 -- "+ Yeni hat"
local TOOLBAR_HEIGHT = 44
local TOOLBAR_GAP = 6 -- dar ekranda toplu satır ile liste arası
local ALL_WIDTH = 160 -- "Hepsini ayarla" (başlık satırında)
local SWITCH_WIDTH = 190 -- "Otomatik" anahtarı (ses menüsü satırıyla aynı yapı)
local SWITCH_STATE = 56
local SWITCH_TRACK = 40
local SWITCH_TRACK_HEIGHT = 24
local SWITCH_KNOB = 18
local HEADER_TOOLBAR = 700 -- liste bundan genişse toplu düğmeler başlık satırında, darsa altında
local FOCUS_MIN = 140 -- "Göster" kamera uzaklığı sınırları (stud)
local FOCUS_MAX = 1600

local rows: { [string]: LineRow } = {}
local confirmUntil: { [string]: number } = {}
local autoUntil: { [string]: number } = {} -- "Otobüsleri ayarla" onay bekliyor
local levelUntil: { [string]: number } = {} -- hat seviyesi onay bekliyor
local plans: { [string]: CachedPlan } = {} -- hat → son hesaplanan plan
local planRefreshQueued = false
local wide = false

local listScroll: ScrollingFrame? = nil
local countLabel: TextLabel? = nil
local emptyView: Frame? = nil
local newButton: Components.Button? = nil
local toolbar: Frame? = nil
local allButton: Components.Button? = nil
local autoSwitch: Switch? = nil
local allUntil = 0 -- "Hepsini ayarla" onay bekliyor (os.clock)
local allCost = 0 -- onaylanacak planın gösterilen bedeli
local hasLines = false
local switchShown: boolean? = nil -- anahtarın son boyandığı değer

local render: (state: Types.PlayerState?) -> ()

-- panel açıksa son durumla yeniden çiz (onay süresi dolunca)
local function rerender()
	if Router.current() == "lines" then
		render(Store.get())
	end
end

-- Yeni hat: Hud paneli kapatır ve haritada durak seçimini başlatır
local function startNew()
	Router.open("lines", "new")
end

local function onShow(lineId: string)
	local state = Store.get()
	local line = if state then Store.findLine(state, lineId) else nil
	if not line then
		return
	end
	local a, b = City.stopById(line.a), City.stopById(line.b)
	if not a or not b then
		return
	end
	-- iki durak da görünsün: orta noktaya, aradaki uzaklığa göre yükseklikten bak
	local span = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
	local distance = math.clamp(span * 1.4 + 80, FOCUS_MIN, FOCUS_MAX)
	Router.close()
	Camera.focusOn((a.x + b.x) / 2, (a.z + b.z) / 2, distance)
end

local function onAdd(lineId: string)
	local state = Store.get()
	if not state then
		return
	end
	local bus = Store.idleBus(state)
	if bus then
		Store.send("AssignBus", bus.id, lineId)
	else
		Router.open("gallery")
	end
end

local function onDelete(lineId: string)
	local now = os.clock()
	local deadline = confirmUntil[lineId]
	if deadline and now <= deadline then
		confirmUntil[lineId] = nil
		Store.send("DeleteLine", lineId)
	else
		confirmUntil[lineId] = now + CONFIRM_SECONDS
		task.delay(CONFIRM_SECONDS + 0.05, rerender)
	end
	rerender()
end

-- Hat seviyesi: ilk dokunuş bedeli gösterir (para yetmiyorsa yalnız bildirim), ikinci dokunuş yükseltir
local function onLevel(lineId: string)
	local state = Store.get()
	local line = if state then Store.findLine(state, lineId) else nil
	local cost = if line then line.upgradeCost else nil
	if not state or not line or not cost then
		return
	end
	local now = os.clock()
	local deadline = levelUntil[lineId]
	if deadline and now <= deadline then
		levelUntil[lineId] = nil
		Store.send("UpgradeLine", lineId, LineLevel.clamp(LEVELS, line.level) + 1)
	elseif state.money < cost then
		Notifications.show(Text.Lines.noMoney, "error")
		return
	else
		levelUntil[lineId] = now + LEVEL_CONFIRM_SECONDS
		task.delay(LEVEL_CONFIRM_SECONDS + 0.05, rerender)
	end
	rerender()
end

-- "Otobüsleri ayarla": ilk dokunuş planı sunucudan ister ve onay bekler, ikinci dokunuş onaylar. Yapılacak bir şey
-- yoksa (yeterli ya da para/park yeri yetmiyor) yalnız kısa bir bildirim.
local function onAuto(lineId: string)
	local state = Store.get()
	if not state then
		return
	end
	local now = os.clock()
	local deadline = autoUntil[lineId]
	if deadline and now <= deadline then
		autoUntil[lineId] = nil
		-- onay, oyuncunun gördüğü planın bedeliyle (sunucunun önizlemesi geldiyse o)
		local shown = AutoFleet.serverPlan(lineId) or AutoFleet.planFor(state, lineId)
		if shown then
			AutoFleet.confirm(lineId, shown.cost)
		end
	else
		local plan = AutoFleet.planFor(state, lineId)
		if not plan then
			return
		end
		if not AutoFleet.hasChanges(plan) then
			Notifications.show(AutoFleet.summary(plan), "info")
			return
		end
		autoUntil[lineId] = now + AUTO_CONFIRM_SECONDS
		AutoFleet.preview(lineId)
		task.delay(AUTO_CONFIRM_SECONDS + 0.05, rerender)
	end
	rerender()
end

-- "Hepsini ayarla": ilk dokunuş bütün hatların planını hesaplar ve bildirimle yazar (düğme bedeli gösterir), ikinci
-- dokunuş onaylar. Yapılacak bir şey yoksa yalnız kısa bir bildirim.
local function onAll()
	local state = Store.get()
	if not state or #state.lines == 0 then
		return
	end
	local now = os.clock()
	if now <= allUntil then
		allUntil = 0
		AutoFleet.confirmAll(allCost)
	else
		local steps, summary = AutoFleet.planAll(state)
		if #steps == 0 then
			Notifications.show(Text.Lines.allNothing, "info")
			return
		end
		allUntil = now + AUTO_CONFIRM_SECONDS
		allCost = summary.cost
		local lines = Text.fill(
			if summary.lines == 1 then Text.Lines.allLineOne else Text.Lines.allLineMany,
			{ n = summary.lines }
		)
		Notifications.show(
			Text.fill(Text.Lines.allPlan, { lines = lines, change = AutoFleet.allChange(summary) }),
			"info"
		)
		task.delay(AUTO_CONFIRM_SECONDS + 0.05, rerender)
	end
	rerender()
end

local function autoOn(): boolean
	return Settings.get(SoundController.settings(), "auto")
end

local function paintSwitch()
	local switch = autoSwitch
	local on = autoOn()
	if not switch or switchShown == on then
		return
	end
	switchShown = on
	switch.state.Text = if on then Text.Sound.on else Text.Sound.off
	switch.state.TextColor3 = if on then Theme.Colors.money else Theme.Colors.textSoft
	switch.track.BackgroundColor3 = if on then Theme.Colors.money else Theme.Colors.disabled
	local x = if on then SWITCH_TRACK - SWITCH_KNOB - 3 else 3
	Components.tween(switch.knob, Theme.Tween.fast, { Position = UDim2.new(0, x, 0.5, 0) })
end

local function onSwitch()
	Sfx.play("tap")
	local value = not autoOn()
	SoundController.set("auto", value)
	if value then
		Notifications.show(Text.Lines.autoOnHint, "info")
	end
	paintSwitch()
end

-- "Otomatik" anahtarı: ses menüsündeki satırla aynı yapı (açık/kapalı yazısı, yeşil/gri anahtar)
local function makeSwitch(parent: Frame): Switch
	local button = Instance.new("TextButton")
	button.Name = "Otomatik"
	button.AutoButtonColor = false
	button.Text = ""
	button.BackgroundColor3 = Theme.Colors.creamDark
	button.BorderSizePixel = 0
	button.AnchorPoint = Vector2.new(1, 0)
	button.Position = UDim2.fromScale(1, 0)
	button.Size = UDim2.new(0, SWITCH_WIDTH, 1, 0)
	Components.corner(button, Theme.RADIUS_SMALL)

	local name = Components.label(Text.Lines.autoSwitch, Theme.Fonts.bold, 15, Theme.Colors.text)
	name.Name = "Ad"
	name.Position = UDim2.fromOffset(12, 0)
	name.Size = UDim2.new(1, -(12 + SWITCH_STATE + SWITCH_TRACK + 18), 1, 0)
	name.Parent = button

	local state = Components.label("", Theme.Fonts.bold, 13, Theme.Colors.textSoft)
	state.Name = "Durum"
	state.TextXAlignment = Enum.TextXAlignment.Right
	state.AnchorPoint = Vector2.new(1, 0)
	state.Position = UDim2.new(1, -(SWITCH_TRACK + 18), 0, 0)
	state.Size = UDim2.new(0, SWITCH_STATE, 1, 0)
	state.Parent = button

	local track = Instance.new("Frame")
	track.Name = "Anahtar"
	track.AnchorPoint = Vector2.new(1, 0.5)
	track.Position = UDim2.new(1, -10, 0.5, 0)
	track.Size = UDim2.fromOffset(SWITCH_TRACK, SWITCH_TRACK_HEIGHT)
	track.BackgroundColor3 = Theme.Colors.disabled
	track.BorderSizePixel = 0
	Components.corner(track, UDim.new(1, 0))
	track.Parent = button

	local knob = Components.dot(Theme.Colors.white, SWITCH_KNOB)
	knob.Name = "Topuz"
	knob.AnchorPoint = Vector2.new(0, 0.5)
	knob.Position = UDim2.new(0, 3, 0.5, 0)
	knob.Parent = track

	button.MouseEnter:Connect(function()
		button.BackgroundColor3 = Components.shade(Theme.Colors.creamDark, 0.04)
	end)
	button.MouseLeave:Connect(function()
		button.BackgroundColor3 = Theme.Colors.creamDark
	end)
	button.Activated:Connect(onSwitch)
	button.Parent = parent
	return { button = button, state = state, track = track, knob = knob }
end

-- Toplu satırın yeri: geniş listede başlık satırında ("+ Yeni hat"ın solunda), dar ekranda başlığın altında (liste
-- aşağı kayar). Hat yoksa gizli.
local function placeToolbar()
	local bar, scroll, count, all, switch = toolbar, listScroll, countLabel, allButton, autoSwitch
	if not bar or not scroll or not count or not all or not switch then
		return
	end
	bar.Visible = hasLines
	local inHeader = scroll.AbsoluteSize.X >= HEADER_TOOLBAR
	local top = LIST_TOP
	if inHeader then
		bar.AnchorPoint = Vector2.new(1, 0.5)
		bar.Position = UDim2.new(1, -(4 + NEW_WIDTH + 8), 0, 24)
		bar.Size = UDim2.fromOffset(ALL_WIDTH + 8 + SWITCH_WIDTH, TOOLBAR_HEIGHT)
		all.instance.Size = UDim2.fromOffset(ALL_WIDTH, TOOLBAR_HEIGHT)
		local reserve = if hasLines then ALL_WIDTH + 8 + SWITCH_WIDTH + 8 else 0
		count.Size = UDim2.new(1, -(180 + reserve), 1, 0)
	else
		bar.AnchorPoint = Vector2.new(0, 0)
		bar.Position = UDim2.fromOffset(0, LIST_TOP)
		bar.Size = UDim2.new(1, 0, 0, TOOLBAR_HEIGHT)
		all.instance.Size = UDim2.new(1, -(SWITCH_WIDTH + 8), 1, 0)
		count.Size = UDim2.new(1, -180, 1, 0)
		if hasLines then
			top = LIST_TOP + TOOLBAR_HEIGHT + TOOLBAR_GAP
		end
	end
	switch.button.Size = UDim2.new(0, SWITCH_WIDTH, 1, 0)
	if scroll.Position.Y.Offset ~= top then
		scroll.Position = UDim2.fromOffset(0, top)
		scroll.Size = UDim2.new(1, 0, 1, -top)
	end
end

local function updateToolbar()
	local all = allButton
	if all then
		if os.clock() <= allUntil then
			all.setText(
				if allCost > 0
					then Text.fill(Text.Lines.allConfirm, { cost = Format.money(allCost) })
					else Text.Lines.allConfirmFree
			)
			all.setStyle("primary")
		else
			all.setText(Text.Lines.allButton)
			all.setStyle("secondary")
		end
	end
	paintSwitch()
end

-- Geniş listede düğmeler bilginin sağında; dar ekranda (telefon) altında, tam genişlikte. "Otobüsleri ayarla"
-- şeridi ikisinde de en altta.
local function layoutRow(row: LineRow)
	if wide then
		row.frame.Size = UDim2.new(1, -8, 0, ROW_WIDE)
		row.info.Size = UDim2.new(0.5, -(INFO_LEFT + LEVEL_WIDTH + 12), 0, 66)
		row.level.instance.Position = UDim2.new(0.5, -6, 0, 8)
		row.actions.AnchorPoint = Vector2.new(1, 0.5)
		row.actions.Position = UDim2.new(1, -10, 0, (ROW_WIDE - AUTO_BAR) / 2)
		row.actions.Size = UDim2.new(0.5, -14, 0, 46)
	else
		row.frame.Size = UDim2.new(1, -8, 0, ROW_NARROW)
		row.info.Size = UDim2.new(1, -(INFO_LEFT + LEVEL_WIDTH + 22), 0, 66)
		row.level.instance.Position = UDim2.new(1, -10, 0, 8)
		row.actions.AnchorPoint = Vector2.new(0.5, 1)
		row.actions.Position = UDim2.new(0.5, 0, 1, -8 - AUTO_BAR)
		row.actions.Size = UDim2.new(1, -20, 0, 46)
	end
end

local function relayout()
	local scroll = listScroll
	if not scroll then
		return
	end
	local isWide = scroll.AbsoluteSize.X >= WIDE_WIDTH
	if isWide == wide then
		return
	end
	wide = isWide
	for _, row in rows do
		layoutRow(row)
	end
end

local function onResize()
	relayout()
	placeToolbar()
end

local function infoLabel(font: Enum.Font, minSize: number, maxSize: number, color: Color3, order: number): TextLabel
	local label = Components.scaledLabel("", font, minSize, maxSize)
	label.TextColor3 = color
	label.Size = UDim2.new(1, 0, 0, maxSize + 5)
	label.LayoutOrder = order
	return label
end

-- Hattın renginde dikey şerit; iki ucunda haritadaki gibi beyaz durak simgesi (koyu halka)
local function makeRibbon(parent: Frame): Frame
	local ribbon = Instance.new("Frame")
	ribbon.Name = "Serit"
	ribbon.BorderSizePixel = 0
	ribbon.Position = UDim2.fromOffset(16 + (RIBBON_STOP - RIBBON_WIDTH) / 2, 16)
	ribbon.Size = UDim2.fromOffset(RIBBON_WIDTH, 50)
	Components.corner(ribbon, UDim.new(1, 0))
	for _, y in { 0, 1 } do
		local stop = Components.dot(Theme.Colors.cream, RIBBON_STOP)
		stop.Name = "Durak"
		stop.AnchorPoint = Vector2.new(0.5, 0.5)
		stop.Position = UDim2.fromScale(0.5, y)
		stop.ZIndex = 2
		Components.stroke(stop, 2.5, Theme.Colors.text)
		stop.Parent = ribbon
	end
	ribbon.Parent = parent
	return ribbon
end

-- Satırın altındaki şerit: solda öneri yazısı, sağda düğme
local function makeAutoBar(lineId: string, parent: Frame): (Frame, TextLabel, Components.Button)
	local bar = Instance.new("Frame")
	bar.Name = "OtoFilo"
	bar.BackgroundTransparency = 1
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -8)
	bar.Size = UDim2.new(1, -20, 0, AUTO_BAR - 8)
	bar.Parent = parent

	local label = Components.scaledLabel("", Theme.Fonts.bold, 10, 14)
	label.Name = "Oneri"
	label.TextWrapped = true
	label.Position = UDim2.fromOffset(INFO_LEFT - 10, 0)
	label.Size = UDim2.new(0.58, -(INFO_LEFT - 10 + 8), 1, 0)
	label.Parent = bar

	local button = Components.button(Text.Lines.autoButton, "secondary", function()
		onAuto(lineId)
	end)
	button.instance.Name = "OtobusAyarla"
	button.instance.AnchorPoint = Vector2.new(1, 0)
	button.instance.Position = UDim2.fromScale(1, 0)
	button.instance.Size = UDim2.fromScale(0.42, 1)
	button.instance.Parent = bar
	return bar, label, button
end

local function makeRow(lineId: string, parent: ScrollingFrame): LineRow
	local frame = Components.card("Hat", Theme.Colors.paper)
	frame:SetAttribute("LineId", lineId)
	local ribbon = makeRibbon(frame)

	local info = Instance.new("Frame")
	info.Name = "Bilgi"
	info.BackgroundTransparency = 1
	info.Position = UDim2.fromOffset(INFO_LEFT, 8)
	Components.listLayout(info, Enum.FillDirection.Vertical, 2)
	info.Parent = frame

	local title = infoLabel(Theme.Fonts.title, 12, 19, Theme.Colors.text, 1)
	title.Parent = info
	local details = infoLabel(Theme.Fonts.body, 10, 14, Theme.Colors.textSoft, 2)
	details.Parent = info
	local stats = infoLabel(Theme.Fonts.bold, 10, 14, Theme.Colors.money, 3)
	stats.Parent = info

	local actions = Instance.new("Frame")
	actions.Name = "Islemler"
	actions.BackgroundTransparency = 1
	local layout = Components.listLayout(actions, Enum.FillDirection.Horizontal, 6)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	actions.Parent = frame

	local show = Components.button(Text.Lines.show, "ghost", function()
		onShow(lineId)
	end)
	show.instance.Name = "Goster"
	show.instance.Size = UDim2.new(0.26, -4, 0, 44)
	show.instance.LayoutOrder = 1
	show.instance.Parent = actions

	local add = Components.button(Text.Lines.addBus, "primary", function()
		onAdd(lineId)
	end)
	add.instance.Name = "AracEkle"
	add.instance.Size = UDim2.new(0.4, -4, 0, 44)
	add.instance.LayoutOrder = 2
	add.instance.Parent = actions

	local close = Components.button(Text.Lines.close, "secondary", function()
		onDelete(lineId)
	end)
	close.instance.Name = "HattiKapat"
	close.instance.Size = UDim2.new(0.34, -4, 0, 44)
	close.instance.LayoutOrder = 3
	close.instance.Parent = actions

	local level = Components.button("", "secondary", function()
		onLevel(lineId)
	end)
	level.instance.Name = "HatSeviyesi"
	level.instance.AnchorPoint = Vector2.new(1, 0)
	level.instance.Size = UDim2.fromOffset(LEVEL_WIDTH, 44)
	level.instance.Parent = frame

	local autoBar, autoLabel, auto = makeAutoBar(lineId, frame)

	local row: LineRow = {
		frame = frame,
		ribbon = ribbon,
		info = info,
		actions = actions,
		title = title,
		details = details,
		stats = stats,
		add = add,
		close = close,
		level = level,
		autoBar = autoBar,
		autoLabel = autoLabel,
		auto = auto,
	}
	layoutRow(row)
	frame.Parent = parent
	return row
end

-- "Otobüsleri ayarla" şeridi: öneri ya da (onay beklerken) planın ayrıntısı; sunucunun planı geldiyse o yazılır
local function updateAuto(row: LineRow, lineId: string, plan: FleetPlanner.Plan?)
	local deadline = autoUntil[lineId]
	if deadline and os.clock() <= deadline then
		local shown = AutoFleet.serverPlan(lineId) or plan
		row.autoLabel.Text = if shown then AutoFleet.details(shown) else ""
		row.autoLabel.TextColor3 = Theme.Colors.text
		row.auto.setText(Text.Lines.autoConfirm)
		row.auto.setStyle("primary")
		return
	end
	if not plan then
		row.autoLabel.Text = ""
		row.auto.setText(Text.Lines.autoButton)
		row.auto.setStyle("secondary")
		return
	end
	local changes = AutoFleet.hasChanges(plan)
	row.autoLabel.Text = AutoFleet.summary(plan)
	if changes then
		row.autoLabel.TextColor3 = Theme.Colors.text
	elseif plan.limit then
		row.autoLabel.TextColor3 = Theme.Colors.textSoft
	else
		row.autoLabel.TextColor3 = Theme.Colors.money
	end
	row.auto.setText(Text.Lines.autoButton)
	row.auto.setStyle(if changes then "success" else "secondary")
end

local function updateRow(row: LineRow, line: Types.LineInfo, order: number, hasIdle: boolean, plan: FleetPlanner.Plan?)
	local length = line.length or 0
	local level = LineLevel.clamp(LEVELS, line.level)
	local fare = Economy.fare(Store.RULES, length) * LineLevel.factor(LEVELS, level)
	local km = Text.decimal(length * City.METERS_PER_STUD / 1000)
	row.frame.LayoutOrder = order
	row.ribbon.BackgroundColor3 = Style.lineColorFor(line.id)
	row.title.Text = Text.fill(Text.Lines.route, { a = Store.stopName(line.a), b = Store.stopName(line.b) })
	if level > 0 then
		local name = LineLevel.name(LEVELS, level, Text.lang)
		row.details.Text = Text.fill(Text.Lines.levelDetails, { km = km, fare = Format.money(fare), level = name })
	else
		row.details.Text = Text.fill(Text.Lines.details, { km = km, fare = Format.money(fare) })
	end
	row.stats.Text = Text.fill(Text.Lines.stats, { buses = line.buses or 0, earned = Format.money(line.earned or 0) })
	row.stats.TextColor3 = Theme.Colors.money
	local cost = line.upgradeCost
	local levelDeadline = levelUntil[line.id]
	if not cost then
		levelUntil[line.id] = nil
		row.level.setText(Text.fill(Text.Lines.levelMax, { level = LineLevel.name(LEVELS, level, Text.lang) }))
		row.level.setStyle("success")
	elseif levelDeadline and os.clock() <= levelDeadline then
		row.level.setText(Text.fill(Text.Lines.levelConfirm, { cost = Format.compact(cost) }))
		row.level.setStyle("primary")
		local upcoming = level + 1
		row.stats.Text = Text.fill(Text.Lines.levelHint, {
			next = LineLevel.name(LEVELS, upcoming, Text.lang),
			p = math.floor(LineLevel.bonus(LEVELS, upcoming) * 100 + 0.5),
		})
		row.stats.TextColor3 = Theme.Colors.text
	else
		row.level.setText(Text.fill(Text.Lines.levelChip, { level = LineLevel.short(LEVELS, level, Text.lang) }))
		row.level.setStyle("secondary")
	end
	if hasIdle then
		row.add.setText(Text.Lines.addBus)
		row.add.setStyle("primary")
	else
		row.add.setText(Text.Lines.buyBus)
		row.add.setStyle("secondary")
	end
	local deadline = confirmUntil[line.id]
	if deadline and os.clock() <= deadline then
		row.close.setText(Text.Confirm)
		row.close.setStyle("danger")
	else
		row.close.setText(Text.Lines.close)
		row.close.setStyle("secondary")
	end
	updateAuto(row, line.id, plan)
end

-- Planın paradan başka bütün girdileri tek yazıda (değişirse önbellekteki planlar geçersiz)
local function planKey(state: Types.PlayerState, snapshot: FleetPlanner.Snapshot): string
	local parts: { string } = { `{snapshot.slots}/{snapshot.garageLevel}` }
	for _, bus in snapshot.buses do
		table.insert(parts, `{bus.id}:{bus.model}:{bus.line or ""}`)
	end
	for _, line in snapshot.lines do
		table.insert(parts, `{line.id}:{line.a}:{line.b}:{line.length}:{line.othersA or 0}:{line.othersB or 0}`)
	end
	local extra: { string } = {}
	for pass, owned in snapshot.passes do
		if owned then
			table.insert(extra, `p:{pass}`)
		end
	end
	for stopId, level in state.stopLevels do
		table.insert(extra, `s:{stopId}={level}`)
	end
	table.sort(extra) -- sözlük sırası durumdan duruma değişebilir
	table.insert(parts, table.concat(extra, ","))
	return table.concat(parts, "|")
end

-- Bekleyen (yalnız parası eski) planlar için bir sonraki çizim
local function queuePlanRefresh()
	if planRefreshQueued then
		return
	end
	planRefreshQueued = true
	task.delay(PLAN_STALE, function()
		planRefreshQueued = false
		rerender()
	end)
end

render = function(state: Types.PlayerState?)
	local scroll, count, empty, create = listScroll, countLabel, emptyView, newButton
	if not scroll or not count or not empty or not create then
		return
	end
	if not state then
		count.Text = Text.Loading
		empty.Visible = false
		return
	end
	count.Text = Text.fill(Text.Lines.count, { n = #state.lines, max = Config.MAX_LINES })
	empty.Visible = #state.lines == 0
	if hasLines ~= (#state.lines > 0) then
		hasLines = #state.lines > 0
		placeToolbar()
	end
	updateToolbar()
	-- hat sınırı dolduysa "Yeni hat" kapanır ve nedenini yazar
	local full = #state.lines >= Config.MAX_LINES
	create.setText(if full then Text.fill(Text.Lines.tooMany, { max = Config.MAX_LINES }) else Text.Lines.newLine)
	create.setEnabled(not full)

	local hasIdle = Store.idleBus(state) ~= nil
	local snapshot = AutoFleet.snapshot(state) -- bütün hatların planı aynı girdiden
	local key = planKey(state, snapshot)
	local now = os.clock()
	local refreshed, waiting = 0, false
	local seen: { [string]: boolean } = {}
	for index, line in state.lines do
		seen[line.id] = true
		local row = rows[line.id] or makeRow(line.id, scroll)
		rows[line.id] = row
		local cached = plans[line.id]
		local reuse = cached ~= nil and cached.key == key and cached.money == snapshot.money
		if cached and cached.key == key and not reuse then
			-- yalnız para değişti: plan sık yenilenmez, bir çizimde birkaç tane
			if now - cached.at < PLAN_STALE or refreshed >= PLAN_REFRESH then
				reuse, waiting = true, true
			else
				refreshed += 1
			end
		end
		local plan: FleetPlanner.Plan?
		if reuse and cached then
			plan = cached.plan
		else
			plan = AutoFleet.planFor(state, line.id, snapshot)
			plans[line.id] = { key = key, money = snapshot.money, at = now, plan = plan }
		end
		updateRow(row, line, index, hasIdle, plan)
	end
	if waiting then
		queuePlanRefresh()
	end
	for id, row in rows do
		if not seen[id] then
			row.frame:Destroy()
			rows[id] = nil
			confirmUntil[id] = nil
			autoUntil[id] = nil
			plans[id] = nil
		end
	end
end

local function build(content: Frame)
	local header = Instance.new("Frame")
	header.Name = "Ust"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, 48)
	header.Parent = content

	local count = Components.label("", Theme.Fonts.bold, 17, Theme.Colors.textSoft)
	count.Position = UDim2.fromOffset(4, 0)
	count.Size = UDim2.new(1, -180, 1, 0)
	count.Parent = header

	local create = Components.button(Text.Lines.newLine, "primary", startNew)
	create.instance.Name = "YeniHat"
	create.instance.AnchorPoint = Vector2.new(1, 0.5)
	create.instance.Position = UDim2.new(1, -4, 0.5, 0)
	create.instance.Size = UDim2.fromOffset(NEW_WIDTH, 44)
	create.instance.Parent = header

	-- toplu satır: "Hepsini ayarla" ve "Otomatik" (yeri placeToolbar)
	local bar = Instance.new("Frame")
	bar.Name = "Toplu"
	bar.BackgroundTransparency = 1
	bar.Visible = false
	bar.Parent = content
	local all = Components.button(Text.Lines.allButton, "secondary", onAll)
	all.instance.Name = "HepsiniAyarla"
	all.instance.Parent = bar
	local switch = makeSwitch(bar)

	local scroll = Components.scroll(8)
	scroll.Position = UDim2.fromOffset(0, LIST_TOP)
	scroll.Size = UDim2.new(1, 0, 1, -LIST_TOP)
	scroll.Parent = content

	local empty = Components.emptyState(Text.Lines.empty, Text.Lines.newLine, startNew)
	empty.Position = UDim2.fromOffset(0, 54)
	empty.Size = UDim2.new(1, 0, 1, -54)
	empty.Visible = false
	empty.Parent = content

	listScroll = scroll
	countLabel = count
	emptyView = empty
	newButton = create
	toolbar = bar
	allButton = all
	autoSwitch = switch
	switchShown = nil

	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(onResize)
	onResize()
	paintSwitch()
	SoundController.changed.connect(paintSwitch)
	AutoFleet.planned.connect(function(_lineId: string)
		rerender() -- sunucunun planı geldi: onay bekleyen satır onu yazsın
	end)
end

local function onOpen(_arg: string?)
	table.clear(plans) -- açılışta planlar taze
end

local function onClose()
	table.clear(confirmUntil)
	table.clear(autoUntil)
	table.clear(levelUntil)
	table.clear(plans)
	allUntil = 0
end

local panel: Router.Panel = {
	id = "lines",
	title = Text.Lines.title,
	icon = Text.Icons.lines,
	build = build,
	refresh = function(state: Types.PlayerState?)
		render(state)
	end,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
