--!strict
-- Terminalim paneli ve başka şirketin terminal kartı (kendi ekranı "TerminalEkrani"; Controllers/TerminalView açar).
--
-- Kendi terminalin ("TerminalPaneli"): üstte simge, "Terminalim", şirket adı, kasa ve kapat (✕); altta "Haritaya dön";
-- arada kaydırmalı gövde (bu sırayla: görünüm önce, ilk açılışta renkler ve stil görünür):
--   Renk   : "Otomatik" (garajın sırasındaki renk) ve 12 renk dairesi (TerminalCatalog.COLORS); seçili olanın
--            çevresinde koyu halka ve ✓. Ücretsiz (TerminalSetColor).
--   Stil   : üç cephe stili (TerminalCatalog.STYLES); seçili olan dolu koyu düğme. Ücretsiz (TerminalSetStyle).
--   Süsler : altı süs (TerminalCatalog.DECOR): ad, bedel; alınmışsa "Alındı ✓", para yetmezse soluk düğme ve kalan
--            miktar (TerminalBuyDecor; bir kez alınır, rebirth'te kalır).
--   Seviye : binanın seviyesi ve adı, sonraki seviyenin park yeri (en üstte dolu/toplam park yeri) ve büyütme düğmesi
--            (UpgradeGarage; Garaj paneliyle aynı istek). Para yetmezse düğme soluk ve "Yetersiz bakiye · $X"; en
--            üstteyse "En üst seviye ✓".
-- Seçim dokunur dokunmaz gösterilir (PENDING_SECONDS içinde sunucunun durumu gelmezse kayıttaki seçime döner).
--
-- Başka şirketin terminali ("TerminalKarti", yalnız okunur): şirket adı, seviye, stil, süs sayısı ve "Haritaya dön".
--
-- Yerleşim (ekranın boyuna göre, her boyut değişiminde yeniden): yatay ekranda panel sağda (genişlik ekranın
-- %42'si, 320–400 px; kenarlardan 12 px), terminal solda kalan alanda görünür; dikey ekranda alt sayfa (yükseklik
-- ekranın %56'sı, 300–520 px), terminal üstte. Bütün dokunma hedefleri en az 44 px. Görünen alanın ortası ve oranı
-- (offset, visible) kameraya verilir: terminal o alanın ortasına iner (Controllers/Camera.orbit).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local TerminalCatalog = require(Shared:WaitForChild("TerminalCatalog"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Sfx = require(script.Parent.Sfx)
local Signal = require(script.Parent.Signal)
local TerminalGlyph = require(script.Parent.TerminalGlyph)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Store = require(script.Parent.Parent.Controllers.Store)

export type Mode = "own" | "visit"

-- Başka şirketin terminali (kartın içeriği; Controllers/TerminalView okur)
export type Visit = {
	index: number,
	name: string, -- tabeladaki ad ("" = bilinmiyor)
	level: number,
	style: number,
	decor: number, -- alınmış süs sayısı
	color: Color3?, -- sahibin rengi
}

type Rect = { x: number, y: number, w: number, h: number, wide: boolean }

type Swatch = { button: TextButton, ring: Frame, check: TextLabel }
type DecorRow = {
	key: string,
	card: Frame,
	name: TextLabel,
	sub: TextLabel,
	buy: Components.Button,
	owned: TextLabel,
}

type Own = {
	frame: Frame,
	iconRing: UIStroke,
	title: TextLabel,
	company: TextLabel,
	moneyPill: Frame,
	money: TextLabel,
	close: TextButton,
	topLine: Frame,
	body: ScrollingFrame,
	bottomLine: Frame,
	back: Components.Button,
	levelHeading: TextLabel,
	levelCard: Frame,
	levelLine: TextLabel,
	nextLine: TextLabel,
	upgrade: Components.Button,
	colorHeading: TextLabel,
	freeNote: TextLabel,
	auto: TextButton,
	autoDot: Frame,
	autoLabel: TextLabel,
	autoStroke: UIStroke,
	swatches: { Swatch },
	styleHeading: TextLabel,
	styles: { Components.Button },
	decorHeading: TextLabel,
	decorHint: TextLabel,
	decor: { DecorRow },
}

type VisitCard = {
	frame: Frame,
	iconRing: UIStroke,
	title: TextLabel,
	hint: TextLabel,
	close: TextButton,
	topLine: Frame,
	level: TextLabel,
	style: TextLabel,
	decor: TextLabel,
	bottomLine: Frame,
	back: Components.Button,
}

local TerminalPanel = {}

local MARGIN = 12 -- yatay ekranda panelin ekran kenarına uzaklığı
local SHEET_MARGIN = 8 -- dikey ekranda alt sayfanın kenar payı
local SIDE_SHARE, SIDE_MIN, SIDE_MAX = 0.42, 320, 400 -- yatay ekranda panel genişliği
local MAX_HEIGHT = 640
local SHEET_SHARE, SHEET_MIN, SHEET_MAX = 0.56, 300, 520 -- dikey ekranda alt sayfanın yüksekliği
local SHEET_MAX_WIDTH = 560
local VISIT_WIDTH = 320
local VISIT_HEIGHT = 236
local HEADER = 56
local FOOTER = 64
local PAD = 12
local GAP = 8
local SECTION_GAP = 18
local HEADING = 22
local BUTTON = 48
local SWATCH = 44
local SWATCH_DOT = 34
local AUTO_WIDTH = 150
local DECOR_ROW = 60
local LEVEL_CARD = 122 -- seviye kartı: iki satır yazı ve altında büyütme düğmesi (62 + BUTTON + 12)
local BUY_WIDTH = 112
local CLOSE = 44
local ICON = 40
local MONEY_WIDTH = 104
local SCROLL_BAR = 4
local PENDING_SECONDS = 1.5 -- dokunulan seçim sunucu onaylayana dek bu kadar gösterilir
local CIRCLE = UDim.new(1, 0)
local PANEL_RADIUS = UDim.new(0, 14)

local closed: Signal.Signal<()> = Signal.new()
--- "Haritaya dön" ya da ✕: Controllers/TerminalView yakın bakışı bitirir.
TerminalPanel.closed = closed

local gui: ScreenGui? = nil
local own: Own? = nil
local visitCard: VisitCard? = nil
local mode: Mode? = nil
local visitData: Visit? = nil
local connections: { RBXScriptConnection } = {}
local pendingColor: number? = nil
local pendingStyle: number? = nil
local pendingAt = 0

-- ---------------------------------------------------------------- yardımcılar

local function place(object: GuiObject, x: number, y: number, w: number, h: number)
	object.Position = UDim2.fromOffset(x, y)
	object.Size = UDim2.fromOffset(w, h)
end

local function unpackColor(value: number): Color3
	local n = math.clamp(math.floor(value), 0, 0xFFFFFF)
	return Color3.fromRGB(math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end

local function label(
	name: string,
	text: string,
	font: Enum.Font,
	size: number,
	color: Color3,
	parent: Instance
): TextLabel
	local object = Components.label(text, font, size, color)
	object.Name = name
	object.Parent = parent
	return object
end

local function line(name: string, parent: Instance): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = Theme.Colors.stroke
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function styleName(index: number): string
	local style = TerminalCatalog.STYLES[TerminalCatalog.style(index)]
	return if Text.lang == "tr" then style.nameTr else style.nameEn
end

local function decorName(item: TerminalCatalog.Decor): string
	return if Text.lang == "tr" then item.nameTr else item.nameEn
end

local function companyName(): string
	local player = Players.LocalPlayer
	return Text.fill(Text.Company, { name = if player then player.DisplayName else "" })
end

-- Ekranın boyu (ScreenGui; üst çubuk payı yok sayılır)
local function screenSize(): (number, number)
	local screen = gui
	if screen then
		local size = screen.AbsoluteSize
		if size.X > 0 and size.Y > 0 then
			return size.X, size.Y
		end
	end
	local camera = workspace.CurrentCamera
	if camera then
		return camera.ViewportSize.X, camera.ViewportSize.Y
	end
	return 1280, 720
end

-- Panelin ekrandaki yeri: yatayda sağda, dikeyde alt sayfa
local function frameRect(width: number, height: number, visit: boolean): Rect
	if width >= height then
		local w = if visit then VISIT_WIDTH else math.clamp(math.floor(width * SIDE_SHARE), SIDE_MIN, SIDE_MAX)
		w = math.max(1, math.min(w, width - 2 * MARGIN))
		local h = if visit then VISIT_HEIGHT else MAX_HEIGHT
		h = math.max(1, math.min(h, height - 2 * MARGIN))
		return { x = width - w - MARGIN, y = math.floor((height - h) / 2), w = w, h = h, wide = true }
	end
	local w = math.max(1, math.min(width - 2 * SHEET_MARGIN, SHEET_MAX_WIDTH))
	local h = if visit then VISIT_HEIGHT else math.clamp(math.floor(height * SHEET_SHARE), SHEET_MIN, SHEET_MAX)
	h = math.max(1, math.min(h, height - 2 * SHEET_MARGIN))
	return { x = math.floor((width - w) / 2), y = height - h - SHEET_MARGIN, w = w, h = h, wide = false }
end

-- Kartın başlığı (simge halkası, ad, alt yazı, kapat)
local function header(frame: Frame): (UIStroke, TextLabel, TextLabel, TextButton, Frame)
	local icon = Instance.new("Frame")
	icon.Name = "Simgesi"
	icon.BackgroundColor3 = Theme.Colors.creamDark
	icon.BorderSizePixel = 0
	place(icon, PAD, math.floor((HEADER - ICON) / 2), ICON, ICON)
	Components.corner(icon, CIRCLE)
	local ring = Components.stroke(icon, 2, Theme.Colors.stroke)
	local glyph = TerminalGlyph.new(Theme.Colors.text, Theme.Colors.creamDark)
	glyph.Size = UDim2.fromScale(0.6, 0.6)
	glyph.Parent = icon
	icon.Parent = frame

	-- başlık dar panelde (telefon) ve uzun şirket adında küçülür, kesilmez
	local title = label("Baslik", "", Theme.Fonts.title, 20, Theme.Colors.text, frame)
	title.TextScaled = true
	title.TextTruncate = Enum.TextTruncate.None
	Components.textLimit(title, 14, 20)
	local sub = label("AltYazi", "", Theme.Fonts.body, 13, Theme.Colors.textSoft, frame)
	local close = Components.roundButton("", function()
		closed.fire()
	end)
	close.Name = "Kapat"
	local glyphClose = Components.glyph("close")
	glyphClose.Size = UDim2.fromScale(0.42, 0.42)
	glyphClose.Parent = close
	close.Parent = frame
	local top = line("UstCizgi", frame)
	return ring, title, sub, close, top
end

local function backButton(frame: Frame): (Components.Button, Frame)
	local bottom = line("AltCizgi", frame)
	local back = Components.button(Text.Terminal.back, "secondary", function()
		closed.fire()
	end)
	back.instance.Name = "HaritayaDon"
	back.instance.Parent = frame
	return back, bottom
end

-- ---------------------------------------------------------------- kendi terminalin

local function heading(name: string, text: string, parent: Instance): TextLabel
	return label(name, text, Theme.Fonts.title, 16, Theme.Colors.text, parent)
end

local function buildOwn(screen: ScreenGui): Own
	local frame = Components.card("TerminalPaneli", Theme.Colors.cream)
	frame.Visible = false
	frame.Active = true -- panelin boşluklarına dokunmak haritaya geçmesin
	frame.ClipsDescendants = true
	local corner = frame:FindFirstChildOfClass("UICorner")
	if corner then
		corner.CornerRadius = PANEL_RADIUS
	end

	local iconRing, title, company, close, topLine = header(frame)
	title.Text = Text.Terminal.title

	local moneyPill = Instance.new("Frame")
	moneyPill.Name = "Kasa"
	moneyPill.BackgroundColor3 = Theme.Colors.moneyLight
	moneyPill.BorderSizePixel = 0
	Components.corner(moneyPill, CIRCLE)
	moneyPill.Parent = frame
	local money = label("Para", "", Theme.Fonts.bold, 15, Theme.Colors.money, moneyPill)
	money.TextXAlignment = Enum.TextXAlignment.Center
	money.TextScaled = true
	Components.textLimit(money, 10, 15)
	money.Position = UDim2.fromOffset(8, 0)
	money.Size = UDim2.new(1, -16, 1, 0)

	local body = Instance.new("ScrollingFrame")
	body.Name = "Govde"
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.ScrollingDirection = Enum.ScrollingDirection.Y
	body.AutomaticCanvasSize = Enum.AutomaticSize.None
	body.ScrollBarThickness = SCROLL_BAR
	body.ScrollBarImageColor3 = Theme.Colors.textSoft
	body.ScrollBarImageTransparency = 0.55
	body.Parent = frame

	local back, bottomLine = backButton(frame)

	-- Seviye
	local levelHeading = heading("SeviyeBasligi", Text.Terminal.levelTitle, body)
	local levelCard = Components.card("SeviyeKarti", Theme.Colors.paper)
	levelCard.Parent = body
	local levelLine = label("Seviye", "", Theme.Fonts.bold, 17, Theme.Colors.text, levelCard)
	local nextLine = label("Sonraki", "", Theme.Fonts.body, 14, Theme.Colors.textSoft, levelCard)
	local upgrade = Components.button("", "primary", function()
		Store.send("UpgradeGarage")
	end)
	upgrade.instance.Name = "TerminaliBuyut"
	upgrade.instance.Parent = levelCard

	-- Renk
	local colorHeading = heading("RenkBasligi", Text.Terminal.colorTitle, body)
	local freeNote = label("Ucretsiz", Text.Terminal.free, Theme.Fonts.body, 13, Theme.Colors.textSoft, body)
	freeNote.TextXAlignment = Enum.TextXAlignment.Right
	local function choose(color: number)
		pendingColor, pendingAt = color, os.clock()
		Sfx.play("tap")
		Store.send("TerminalSetColor", color)
		TerminalPanel.refresh(Store.get())
		task.delay(PENDING_SECONDS + 0.1, function()
			TerminalPanel.refresh(Store.get())
		end)
	end
	local auto = Instance.new("TextButton")
	auto.Name = "RenkOtomatik"
	auto.AutoButtonColor = false
	auto.BackgroundColor3 = Theme.Colors.cream
	auto.BorderSizePixel = 0
	auto.Text = ""
	Components.corner(auto, CIRCLE)
	local autoStroke = Components.stroke(auto)
	local autoDot = Components.dot(Theme.Colors.textSoft, 22)
	autoDot.Position = UDim2.fromOffset(12, 11)
	autoDot.Parent = auto
	local autoLabel = label("Yazi", Text.Terminal.auto, Theme.Fonts.bold, 15, Theme.Colors.text, auto)
	autoLabel.Position = UDim2.fromOffset(42, 0)
	autoLabel.Size = UDim2.new(1, -50, 1, 0)
	auto.Activated:Connect(function()
		choose(0)
	end)
	auto.Parent = body

	local swatches: { Swatch } = {}
	for index, color in TerminalCatalog.COLORS do
		local button = Instance.new("TextButton")
		button.Name = `Renk{index}`
		button.AutoButtonColor = false
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.Text = ""
		button.Size = UDim2.fromOffset(SWATCH, SWATCH)
		local ring = Instance.new("Frame")
		ring.Name = "Halka"
		ring.BackgroundTransparency = 1
		ring.BorderSizePixel = 0
		ring.Size = UDim2.fromScale(1, 1)
		Components.corner(ring, CIRCLE)
		Components.stroke(ring, 2.5, Theme.Colors.text)
		ring.Visible = false
		ring.Parent = button
		local dot = Components.dot(color, SWATCH_DOT)
		dot.Name = "Boya"
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.Parent = button
		local check = label("Isaret", "✓", Theme.Fonts.title, 18, Theme.Colors.white, dot)
		check.TextXAlignment = Enum.TextXAlignment.Center
		check.Size = UDim2.fromScale(1, 1)
		check.Visible = false
		button.Activated:Connect(function()
			choose(index)
		end)
		button.Parent = body
		table.insert(swatches, { button = button, ring = ring, check = check })
	end

	-- Stil
	local styleHeading = heading("StilBasligi", Text.Terminal.styleTitle, body)
	local styles: { Components.Button } = {}
	for index in TerminalCatalog.STYLES do
		local button = Components.button(styleName(index), "secondary", function()
			pendingStyle, pendingAt = index, os.clock()
			Store.send("TerminalSetStyle", index)
			TerminalPanel.refresh(Store.get())
			task.delay(PENDING_SECONDS + 0.1, function()
				TerminalPanel.refresh(Store.get())
			end)
		end)
		button.instance.Name = `Stil{index}`
		button.instance.Parent = body
		table.insert(styles, button)
	end

	-- Süsler
	local decorHeading = heading("SusBasligi", Text.Terminal.decorTitle, body)
	local decorHint = label("SusNotu", Text.Terminal.decorHint, Theme.Fonts.body, 13, Theme.Colors.textSoft, body)
	local decor: { DecorRow } = {}
	for _, item in TerminalCatalog.DECOR do
		local card = Components.card(`Sus_{item.key}`, Theme.Colors.paper)
		local name = label("Ad", decorName(item), Theme.Fonts.bold, 15, Theme.Colors.text, card)
		local sub = label("Bedel", "", Theme.Fonts.body, 13, Theme.Colors.textSoft, card)
		sub.TextScaled = true -- "bedel · kalan" satırı dar panelde küçülür
		sub.TextTruncate = Enum.TextTruncate.None
		Components.textLimit(sub, 10, 13)
		local key = item.key
		local buy = Components.button(Text.Terminal.buy, "primary", function()
			Store.send("TerminalBuyDecor", key)
		end)
		buy.instance.Name = "SatinAl"
		buy.instance.Parent = card
		local owned = label("Alindi", Text.Terminal.owned, Theme.Fonts.bold, 14, Theme.Colors.money, card)
		owned.TextXAlignment = Enum.TextXAlignment.Right
		owned.Visible = false
		card.Parent = body
		table.insert(decor, { key = key, card = card, name = name, sub = sub, buy = buy, owned = owned })
	end

	frame.Parent = screen
	return {
		frame = frame,
		iconRing = iconRing,
		title = title,
		company = company,
		moneyPill = moneyPill,
		money = money,
		close = close,
		topLine = topLine,
		body = body,
		bottomLine = bottomLine,
		back = back,
		levelHeading = levelHeading,
		levelCard = levelCard,
		levelLine = levelLine,
		nextLine = nextLine,
		upgrade = upgrade,
		colorHeading = colorHeading,
		freeNote = freeNote,
		auto = auto,
		autoDot = autoDot,
		autoLabel = autoLabel,
		autoStroke = autoStroke,
		swatches = swatches,
		styleHeading = styleHeading,
		styles = styles,
		decorHeading = decorHeading,
		decorHint = decorHint,
		decor = decor,
	}
end

-- Başlık ve alt çubuk (iki kartta ortak ölçüler)
local function layoutChrome(
	rect: Rect,
	title: TextLabel,
	sub: TextLabel,
	close: TextButton,
	top: Frame,
	bottom: Frame,
	back: Components.Button,
	rightReserve: number
)
	local textX = PAD + ICON + 10
	local textW = math.max(40, rect.w - textX - CLOSE - PAD - 6 - rightReserve)
	place(title, textX, 8, textW, 24)
	place(sub, textX, 31, textW, 18)
	place(close, rect.w - CLOSE - 6, math.floor((HEADER - CLOSE) / 2), CLOSE, CLOSE)
	place(top, 0, HEADER, rect.w, 1)
	place(bottom, 0, rect.h - FOOTER, rect.w, 1)
	place(back.instance, PAD, rect.h - FOOTER + math.floor((FOOTER - BUTTON) / 2), rect.w - 2 * PAD, BUTTON)
end

local function layoutOwn(w: Own, rect: Rect)
	place(w.frame, rect.x, rect.y, rect.w, rect.h)
	layoutChrome(rect, w.title, w.company, w.close, w.topLine, w.bottomLine, w.back, MONEY_WIDTH + 6)
	place(w.moneyPill, rect.w - CLOSE - 6 - 6 - MONEY_WIDTH, math.floor((HEADER - 30) / 2), MONEY_WIDTH, 30)
	place(w.body, 0, HEADER + 1, rect.w, math.max(0, rect.h - HEADER - 1 - FOOTER))

	local inner = rect.w - 2 * PAD - SCROLL_BAR
	local x = PAD
	local y = 12

	place(w.colorHeading, x, y, inner - 110, HEADING)
	place(w.freeNote, x + inner - 110, y, 110, HEADING)
	y += HEADING + 6
	place(w.auto, x, y, AUTO_WIDTH, SWATCH)
	y += SWATCH + 10
	local columns = math.max(1, math.floor((inner + GAP) / (SWATCH + GAP)))
	local rows = math.ceil(#w.swatches / columns)
	local gridWidth = columns * SWATCH + (columns - 1) * GAP
	local left = x + math.floor((inner - gridWidth) / 2)
	for index, swatch in w.swatches do
		local column = (index - 1) % columns
		local row = math.floor((index - 1) / columns)
		place(swatch.button, left + column * (SWATCH + GAP), y + row * (SWATCH + GAP), SWATCH, SWATCH)
	end
	y += rows * SWATCH + (rows - 1) * GAP + SECTION_GAP

	place(w.styleHeading, x, y, inner, HEADING)
	y += HEADING + 6
	local count = #w.styles
	local styleWidth = math.floor((inner - (count - 1) * GAP) / count)
	for index, button in w.styles do
		place(button.instance, x + (index - 1) * (styleWidth + GAP), y, styleWidth, BUTTON)
	end
	y += BUTTON + SECTION_GAP

	place(w.decorHeading, x, y, inner, HEADING)
	y += HEADING + 2
	place(w.decorHint, x, y, inner, 18)
	y += 18 + 8
	for _, row in w.decor do
		place(row.card, x, y, inner, DECOR_ROW)
		local textWidth = inner - 24 - BUY_WIDTH - 8
		place(row.name, 12, 9, textWidth, 20)
		place(row.sub, 12, 31, textWidth, 18)
		place(row.buy.instance, inner - 8 - BUY_WIDTH, math.floor((DECOR_ROW - 44) / 2), BUY_WIDTH, 44)
		place(row.owned, inner - 12 - BUY_WIDTH, math.floor((DECOR_ROW - 44) / 2), BUY_WIDTH, 44)
		y += DECOR_ROW + GAP
	end
	y += SECTION_GAP - GAP

	-- seviye en sonda: panelin asıl işi görünüm (renk ve stil ilk açılışta görünür); büyütme Garaj panelinde de var
	place(w.levelHeading, x, y, inner, HEADING)
	y += HEADING + 6
	place(w.levelCard, x, y, inner, LEVEL_CARD)
	place(w.levelLine, 12, 10, inner - 24, 22)
	place(w.nextLine, 12, 34, inner - 24, 18)
	place(w.upgrade.instance, 12, 62, inner - 24, BUTTON)
	y += LEVEL_CARD + 12
	w.body.CanvasSize = UDim2.fromOffset(0, y)
end

local function refreshOwn(w: Own, state: Types.PlayerState?)
	w.company.Text = companyName()
	if not state then
		w.money.Text = ""
		w.levelLine.Text = Text.Loading
		w.nextLine.Text = ""
		w.upgrade.setText(Text.Loading)
		w.upgrade.setEnabled(false)
		return
	end
	w.money.Text = Format.money(state.money)

	-- seviye (Garaj paneliyle aynı kural: Büyük Garaj geçişi park yerini artırır)
	local levelName = Config.garageLevelName(state.garageLevel, Text.lang)
	w.levelLine.Text = Text.fill(Text.Garage.level, { level = state.garageLevel, name = levelName })
	local nextDef = Config.GARAGE_LEVELS[state.garageLevel + 1]
	local cost = state.nextUpgradeCost
	if nextDef and cost then
		local bonus = if Store.ownsPass(state, "bigGarage") then Config.BIG_GARAGE_BONUS else 0
		local nextName = Config.garageLevelName(state.garageLevel + 1, Text.lang)
		w.nextLine.Text = Text.fill(Text.Garage.nextLevel, { name = nextName, slots = nextDef.slots + bonus })
		if state.money >= cost then
			w.upgrade.setText(Text.fill(Text.Terminal.upgrade, { cost = Format.money(cost) }))
			w.upgrade.setEnabled(true)
		else
			w.upgrade.setText(Text.fill(Text.Terminal.noMoney, { cost = Format.money(cost) }))
			w.upgrade.setEnabled(false)
		end
	else
		-- en üst seviyede satır boş kalmasın: dolu ve toplam park yeri (Garaj paneliyle aynı)
		w.nextLine.Text = Text.fill(Text.Garage.slots, { used = #state.buses, total = state.slots })
		w.upgrade.setText(Text.Garage.maxed)
		w.upgrade.setEnabled(false)
	end

	-- seçimler: dokunulan seçim kısa süre sunucudan önce gösterilir
	local fresh = os.clock() - pendingAt <= PENDING_SECONDS
	local color = state.terminal.color
	local pc = pendingColor
	if pc ~= nil then
		if fresh and pc ~= color then
			color = pc
		else
			pendingColor = nil
		end
	end
	local style = state.terminal.style
	local ps = pendingStyle
	if ps ~= nil then
		if fresh and ps ~= style then
			style = ps
		else
			pendingStyle = nil
		end
	end

	local autoColor = if state.terminal.auto > 0 then unpackColor(state.terminal.auto) else Theme.Colors.textSoft
	w.autoDot.BackgroundColor3 = autoColor
	local autoSelected = color == 0
	w.autoStroke.Color = if autoSelected then Theme.Colors.text else Theme.Colors.stroke
	w.autoStroke.Thickness = if autoSelected then 2 else 1
	w.autoLabel.Text = if autoSelected then `{Text.Terminal.auto} ✓` else Text.Terminal.auto
	for index, swatch in w.swatches do
		local selected = color == index
		swatch.ring.Visible = selected
		swatch.check.Visible = selected
	end
	local chosen = TerminalCatalog.color(color)
	w.iconRing.Color = chosen or autoColor

	for index, button in w.styles do
		button.setStyle(if index == style then "primary" else "secondary")
	end

	for _, row in w.decor do
		local item = TerminalCatalog.decor(row.key)
		local price = if item then item.cost else 0
		local has = table.find(state.terminal.decor, row.key) ~= nil
		row.owned.Visible = has
		row.buy.instance.Visible = not has
		if has then
			row.sub.Text = Format.money(price)
			row.sub.TextColor3 = Theme.Colors.textSoft
		elseif state.money >= price then
			row.sub.Text = Format.money(price)
			row.sub.TextColor3 = Theme.Colors.textSoft
			row.buy.setEnabled(true)
		else
			local left = Format.money(price - state.money)
			row.sub.Text = `{Format.money(price)} · {Text.fill(Text.Terminal.need, { left = left })}`
			row.sub.TextColor3 = Theme.Colors.danger
			row.buy.setEnabled(false)
		end
	end
end

-- ---------------------------------------------------------------- başka şirketin terminali

local function buildVisit(screen: ScreenGui): VisitCard
	local frame = Components.card("TerminalKarti", Theme.Colors.cream)
	frame.Visible = false
	frame.Active = true
	frame.ClipsDescendants = true
	local corner = frame:FindFirstChildOfClass("UICorner")
	if corner then
		corner.CornerRadius = PANEL_RADIUS
	end
	local iconRing, title, hint, close, topLine = header(frame)
	hint.Text = Text.Terminal.visitHint
	local level = label("Seviye", "", Theme.Fonts.bold, 16, Theme.Colors.text, frame)
	local style = label("Stil", "", Theme.Fonts.body, 15, Theme.Colors.text, frame)
	local decor = label("Susler", "", Theme.Fonts.body, 15, Theme.Colors.textSoft, frame)
	local back, bottomLine = backButton(frame)
	frame.Parent = screen
	return {
		frame = frame,
		iconRing = iconRing,
		title = title,
		hint = hint,
		close = close,
		topLine = topLine,
		level = level,
		style = style,
		decor = decor,
		bottomLine = bottomLine,
		back = back,
	}
end

local function layoutVisit(w: VisitCard, rect: Rect)
	place(w.frame, rect.x, rect.y, rect.w, rect.h)
	layoutChrome(rect, w.title, w.hint, w.close, w.topLine, w.bottomLine, w.back, 0)
	local y = HEADER + 14
	for _, row in { w.level, w.style, w.decor } do
		place(row, PAD + 4, y, rect.w - 2 * PAD - 8, 24)
		y += 30
	end
end

local function refreshVisit(w: VisitCard, data: Visit)
	w.title.Text = if data.name ~= "" then data.name else Text.Terminal.visitTitle
	local levelName = Config.garageLevelName(data.level, Text.lang)
	w.level.Text = Text.fill(Text.Garage.level, { level = data.level, name = levelName })
	w.style.Text = Text.fill(Text.Terminal.styleLine, { name = styleName(data.style) })
	w.decor.Text = Text.fill(Text.Terminal.decorLine, { n = data.decor, total = #TerminalCatalog.DECOR })
	w.iconRing.Color = data.color or Theme.Colors.stroke
end

-- ---------------------------------------------------------------- yerleşim

local function relayout()
	local width, height = screenSize()
	local w = own
	if w then
		layoutOwn(w, frameRect(width, height, false))
	end
	local v = visitCard
	if v then
		layoutVisit(v, frameRect(width, height, true))
	end
end

--- Görünen alanın (panelin bıraktığı ekran parçası) ortasının ekran ortasına göre kayması: (genişlik oranı,
--- yükseklik oranı); sağ ve aşağı artı. Panel kapalıyken (0, 0).
function TerminalPanel.offset(): (number, number)
	local current = mode
	if not current then
		return 0, 0
	end
	local width, height = screenSize()
	local rect = frameRect(width, height, current == "visit")
	if rect.wide then
		return (rect.x / 2 - width / 2) / width, 0
	end
	return 0, (rect.y / 2 - height / 2) / height
end

--- Görünen alanın ekrana oranı: (genişlik, yükseklik), 0..1.
function TerminalPanel.visible(): (number, number)
	local current = mode
	if not current then
		return 1, 1
	end
	local width, height = screenSize()
	local rect = frameRect(width, height, current == "visit")
	if rect.wide then
		return rect.x / width, 1
	end
	return 1, rect.y / height
end

--- Kendi terminalinin panelini açar (kart kapanır).
function TerminalPanel.showOwn(state: Types.PlayerState?)
	local screen = gui
	local w = own
	if not screen or not w then
		return
	end
	mode = "own"
	pendingColor, pendingStyle = nil, nil
	relayout()
	refreshOwn(w, state)
	w.body.CanvasPosition = Vector2.zero
	w.frame.Visible = true
	local v = visitCard
	if v then
		v.frame.Visible = false
	end
	screen.Enabled = true
end

--- Başka şirketin terminal kartını açar (yalnız okunur; panel kapanır).
function TerminalPanel.showVisit(data: Visit)
	local screen = gui
	local v = visitCard
	if not screen or not v then
		return
	end
	mode = "visit"
	visitData = data
	relayout()
	refreshVisit(v, data)
	v.frame.Visible = true
	local w = own
	if w then
		w.frame.Visible = false
	end
	screen.Enabled = true
end

--- Açıksa yeni durumla yeniler (kendi panelin; kartın verisi değişmez).
function TerminalPanel.refresh(state: Types.PlayerState?)
	local w = own
	if mode == "own" and w then
		refreshOwn(w, state)
	end
end

--- Kartı yeni veriyle yeniler (açık kart aynı terminalinse).
function TerminalPanel.updateVisit(data: Visit)
	local v = visitCard
	local shown = visitData
	if mode == "visit" and v and shown and shown.index == data.index then
		visitData = data
		refreshVisit(v, data)
	end
end

function TerminalPanel.hide()
	mode = nil
	visitData = nil
	local screen = gui
	if screen then
		screen.Enabled = false
	end
	local w = own
	if w then
		w.frame.Visible = false
	end
	local v = visitCard
	if v then
		v.frame.Visible = false
	end
end

function TerminalPanel.mode(): Mode?
	return mode
end

function TerminalPanel.isShown(): boolean
	return mode ~= nil
end

--- Ekranı kurar (gizli). Controllers/TerminalView ilk yakın bakışta çağırır.
function TerminalPanel.mount(playerGui: Instance)
	if gui then
		return
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "TerminalEkrani"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.DisplayOrder = 12 -- Hud'un (10) üstünde, kutlamanın (30) ve bildirimlerin (50) altında
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.Enabled = false
	gui = screen
	own = buildOwn(screen)
	visitCard = buildVisit(screen)
	table.insert(connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout))
	relayout()
	screen.Parent = playerGui
end

function TerminalPanel.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local screen = gui
	if screen then
		screen:Destroy()
	end
	gui = nil
	own = nil
	visitCard = nil
	mode = nil
	visitData = nil
end

return TerminalPanel
