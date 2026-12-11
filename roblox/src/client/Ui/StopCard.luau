--!strict
-- Durak bilgi kartı: hat seçimi sürmüyorken haritada bir durağa dokununca (MapPicker.inspected) durağın yanında
-- küçük beyaz bir kart açılır. İçinde: durağın adı, şimdi bekleyen yolcu (ortak; yükseltmeden yalnız sana biriken de
-- yazılır), yoğunluk (beş nokta, bir sözcük, dakikada gelen yolcu), bu duraktan geçen KENDİ hatların (renk hapları)
-- ve durak yükseltmen (Bank → Sundurma → Bekleme salonu) ile sıradakinin düğmesi. Sayıları sunucu verir
-- (InspectStop → StopInfo); kart açıkken iki saniyede bir yenilenir. Kart her karede durağın ekrandaki yerini izler
-- (sağına, sığmazsa soluna; dar ekranda alt çubuğun üstüne ortalanır; kısa ekranda, yatay telefonda "Hatların"
-- başlığı ve kazanç satırı gizlenir, düğmeler 44 px kalır; uzun yazılar kesilmez, küçülür). Boş haritaya dokunmak,
-- ✕, Esc, bir panelin ya da hat seçiminin açılması kartı kapatır. Hat seçimi sürerken durak dokunuşları seçiciye
-- gider, kart açılmaz.
-- Kart kendi ScreenGui'sindedir (IgnoreGuiInset: kamera ekran noktası doğrudan kullanılır), Hud'un altında durur;
-- Hud'un sol üstteki para hapıyla ve sağdaki harita düğmeleriyle çakışırsa en kısa yoldan yanlarına kayar.
-- Dünya haritasında durak bir şehirdir: adın altında nüfusu ve bölgesi ("9,9 Mn nüfus · Avrupa") yazar; kilitli
-- bölgenin şehrinde yükseltme düğmesi "🔒 Kilitli bölge: rebirth ile açılır" olur.

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cities = require(Shared:WaitForChild("Cities"))
local City = require(Shared:WaitForChild("City"))
local Rules = require(Shared:WaitForChild("Rules"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Net = require(Shared:WaitForChild("Net"))
local StopUpgrade = require(Shared:WaitForChild("Util"):WaitForChild("StopUpgrade"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local LinePicker = require(script.Parent.LinePicker)
local Sfx = require(script.Parent.Sfx)
local Signal = require(script.Parent.Signal)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local MapPicker = require(script.Parent.Parent.Controllers.MapPicker)
local Store = require(script.Parent.Parent.Controllers.Store)

local RULES: StopUpgrade.Rules = Rules

local WIDTH = 272
local PAD = 12
local HEADER = 44 -- başlık satırı ve kapat düğmesi (parmakla basılacak boy)
local ROW = 20
local CHIP = 26
local BUTTON = 44
local GAP = 6
local SMALL_ROW = 16 -- "Hatların" başlığı ve kazanç satırı
local HEIGHT = PAD * 2 + HEADER + ROW * 2 + SMALL_ROW + CHIP + ROW + SMALL_ROW + BUTTON + GAP * 7 -- sekiz satır
-- Kısa ekranda (yatay telefon) iki küçük satır gizlenir: kart üst çubukla alt çubuk arasına sığar, düğmeler 44 px kalır
local COMPACT_HEIGHT = HEIGHT - 2 * (SMALL_ROW + GAP)
local DOT = 9
local MAX_CHIPS = 3
local SIDE_GAP = 26 -- kart ile durak arası (piksel)
local EDGE = 10 -- ekran kenarından en az
local TOP_SAFE = 52
local BOTTOM_SAFE = 96 -- alt çubuğun üstü
local NARROW = 560 -- bundan dar ekranda kart alt çubuğun üstüne ortalanır
local AVOID_GAP = 6 -- kart ile Hud öğeleri (para hapı, harita düğmeleri) arası
local REFRESH = 2 -- kart açıkken sunucudan yenileme (sn)
local ENTER_SCALE = 0.94
local BUSY_ON = Theme.Colors.text
local BUSY_OFF = Theme.Colors.disabled

local StopCard = {}

--- Kart açıldı ya da kapandı (açık mı).
local changed: Signal.Signal<boolean> = Signal.new()
StopCard.changed = changed

local screen: ScreenGui? = nil
local avoid: { GuiObject } = {} -- kartın örtmemesi gereken Hud öğeleri (mount)
local card: Frame? = nil
local cardScale: UIScale? = nil
local nameLabel: TextLabel? = nil
local waitingLabel: TextLabel? = nil
local busyLabel: TextLabel? = nil
local busyDots: { Frame } = {}
local chipRow: Frame? = nil
local noLinesLabel: TextLabel? = nil
local levelLabel: TextLabel? = nil
local gainLabel: TextLabel? = nil
local linesTitleLabel: TextLabel? = nil
local cityInfoLabel: TextLabel? = nil -- dünya haritası: nüfus ve bölge
local upgradeButton: Components.Button? = nil
local connections: { RBXScriptConnection } = {}
local subscriptions: { Signal.Connection } = {}

local openId: string? = nil
local info: Types.StopInfo? = nil -- açık durağın son bilgisi
local pending = false -- yükseltme isteği yanıt bekliyor
local clock = 0
local lastX, lastY = -1, -1
local chipKey = "" -- haplar yalnız hat listesi değişince yeniden kurulur
local compact = false -- kısa ekran düzeni (place her karede bakar, yalnız değişince yazar)

local function stopName(stopId: string): string
	local stop = City.stopById(stopId)
	return if stop then stop.name else stopId
end

-- Bu duraktan geçen kendi hatların (hat paneliyle aynı sıra)
local function linesAt(state: Types.PlayerState?, stopId: string): { Types.LineInfo }
	local list: { Types.LineInfo } = {}
	if not state then
		return list
	end
	for _, line in state.lines do
		if line.a == stopId or line.b == stopId then
			table.insert(list, line)
		end
	end
	return list
end

-- Renk hapı: hattın renginde, öbür ucun adı ("→ Beşiktaş")
local function makeChip(line: Types.LineInfo, stopId: string, order: number): Frame
	local color = Style.lineColorFor(line.id)
	local chip = Instance.new("Frame")
	chip.Name = `Hat_{line.id}`
	chip.BackgroundColor3 = color
	chip.BorderSizePixel = 0
	chip.Size = UDim2.fromOffset(0, CHIP)
	chip.AutomaticSize = Enum.AutomaticSize.X
	chip.LayoutOrder = order
	Components.corner(chip, UDim.new(1, 0))
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.Parent = chip
	local other = if line.a == stopId then line.b else line.a
	local label = Components.inlineLabel(`→ {stopName(other)}`, Theme.Fonts.bold, 13, Components.inkOn(color))
	label.Name = "HatAdi"
	label.Size = UDim2.fromOffset(0, CHIP)
	label.Parent = chip
	return chip
end

local function moreChip(count: number, order: number): Frame
	local chip = Instance.new("Frame")
	chip.Name = "Daha"
	chip.BackgroundColor3 = Theme.Colors.creamDark
	chip.BorderSizePixel = 0
	chip.Size = UDim2.fromOffset(0, CHIP)
	chip.AutomaticSize = Enum.AutomaticSize.X
	chip.LayoutOrder = order
	Components.corner(chip, UDim.new(1, 0))
	local label = Components.inlineLabel(Text.fill(Text.Stops.moreLines, { n = count }), Theme.Fonts.bold, 13)
	label.Size = UDim2.fromOffset(0, CHIP)
	label.Parent = chip
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = chip
	return chip
end

local function renderLines(state: Types.PlayerState?, stopId: string)
	local row, empty = chipRow, noLinesLabel
	if not row or not empty then
		return
	end
	local list = linesAt(state, stopId)
	local ids: { string } = { stopId }
	for _, line in list do
		table.insert(ids, line.id)
	end
	local key = table.concat(ids, ",")
	if key == chipKey then
		return
	end
	chipKey = key
	for _, child in row:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for index, line in list do
		if index > MAX_CHIPS then
			moreChip(#list - MAX_CHIPS, index).Parent = row
			break
		end
		makeChip(line, stopId, index).Parent = row
	end
	empty.Visible = #list == 0
end

-- Kartın yazıları: açık durağın son bilgisi ve son durum (para, hatlar)
local function render()
	local stopId = openId
	if not stopId then
		return
	end
	local state = Store.get()
	local data = info
	local name, waiting, busy, level, gain = nameLabel, waitingLabel, busyLabel, levelLabel, gainLabel
	local button = upgradeButton
	if not name or not waiting or not busy or not level or not gain or not button then
		return
	end
	name.Text = stopName(stopId)
	renderLines(state, stopId)
	local stop = City.stopById(stopId)
	local region = if stop then stop.region else nil
	local cityInfo = cityInfoLabel
	if cityInfo and stop and region then
		cityInfo.Text = Text.fill(Text.Stops.cityInfo, {
			pop = Format.short(stop.pop or 0),
			region = Cities.regionName(region, Text.lang),
		})
	end
	local locked = City.IS_WORLD
		and region ~= nil
		and region ~= ""
		and (state == nil or table.find(state.rebirth.regions, region) == nil)
	local max = StopUpgrade.maxLevel(RULES)
	if not data or data.stop ~= stopId then
		waiting.Text = Text.Stops.loading
		busy.Text = ""
		level.Text = ""
		gain.Text = ""
		button.setText(Text.Stops.loading)
		button.setEnabled(false)
		for _, dot in busyDots do
			dot.BackgroundColor3 = BUSY_OFF
		end
		return
	end

	waiting.Text = if data.extra > 0
		then Text.fill(Text.Stops.waitingExtra, { n = data.waiting, extra = data.extra })
		else Text.fill(Text.Stops.waiting, { n = data.waiting })
	for index, dot in busyDots do
		dot.BackgroundColor3 = if index <= data.busy then BUSY_ON else BUSY_OFF
	end
	local word = Text.Stops.busy[math.clamp(data.busy, 1, #Text.Stops.busy)]
	busy.Text = `{word} · {Text.fill(Text.Stops.perMinute, { n = math.floor(data.perMinute + 0.5) })}`
	busy:SetAttribute("Noktalar", data.busy) -- deneme okur

	level.Text = if data.level > 0
		then Text.fill(Text.Stops.level, {
			name = StopUpgrade.name(RULES, data.level, Text.lang),
			level = data.level,
			max = max,
		})
		else Text.Stops.levelNone
	level:SetAttribute("Seviye", data.level)

	local cost = data.nextCost
	if not cost then
		gain.Text = Text.fill(Text.Stops.gainMax, { n = math.floor(data.bonusPerMinute + 0.5) })
		button.setText(Text.Stops.max)
		button.setEnabled(false)
	else
		gain.Text = Text.fill(Text.Stops.gainNext, { n = math.floor(data.nextBonusPerMinute + 0.5) })
		if not data.served then
			button.setText(Text.Stops.needLine)
			button.setEnabled(false)
		else
			button.setText(Text.fill(Text.Stops.upgrade, {
				name = StopUpgrade.name(RULES, data.level + 1, Text.lang),
				cost = Format.money(cost),
			}))
			local money = if state then state.money else 0
			button.setEnabled(not pending and money >= cost)
		end
	end
	if locked then
		-- kilitli bölgenin şehri: haritada bekleyen noktası ve sayısı gizli, kart da göstermez
		waiting.Text = ""
		busy.Text = ""
		for _, dot in busyDots do
			dot.BackgroundColor3 = BUSY_OFF
		end
		button.setText(Text.Stops.lockedRegion)
		button.setEnabled(false)
	end
	button.instance:SetAttribute("Kilitli", locked) -- denemeler okur
end

local function request(stopId: string)
	Store.send("InspectStop", stopId)
end

-- Kart (x, y, WIDTH × height) Hud öğelerine (para hapı, harita düğmeleri) değiyorsa ekranda kalan, hiçbirine
-- değmeyen en yakın yere kayar. Adaylar her öğenin sağı/solu ile altı/üstünün birleşimleridir; öğeler birlikte
-- denetlenir (birinden kaçarken öbürünün altına girilmez). Hiçbir aday temiz değilse öğelerle en az örtüşen seçilir.
-- Hud'un ekranı üst çubuğun altından başlar (IgnoreGuiInset yok): konumuna üst boşluk eklenir.
local boxes: { number } = {} -- her öğe için sol, üst, sağ, alt (her karede yeniden doldurulur)
local spotsX: { number } = {}
local spotsY: { number } = {}

-- Kartın (x, y) konumunda Hud öğeleriyle örtüştüğü alan (piksel²)
local function overlapAt(x: number, y: number, height: number): number
	local total = 0
	for index = 1, #boxes, 4 do
		local w = math.min(x + WIDTH, boxes[index + 2]) - math.max(x, boxes[index])
		local h = math.min(y + height, boxes[index + 3]) - math.max(y, boxes[index + 1])
		if w > 0 and h > 0 then
			total += w * h
		end
	end
	return total
end

local function clearOfHud(x: number, y: number, height: number, viewport: Vector2): (number, number)
	if #avoid == 0 then
		return x, y
	end
	table.clear(boxes)
	local inset = GuiService:GetGuiInset()
	for _, item in avoid do
		if item.Parent and item.Visible then
			local position, size = item.AbsolutePosition, item.AbsoluteSize
			if size.X > 0 and size.Y > 0 then
				local left, top = position.X + inset.X - AVOID_GAP, position.Y + inset.Y - AVOID_GAP
				table.insert(boxes, left)
				table.insert(boxes, top)
				table.insert(boxes, left + size.X + 2 * AVOID_GAP)
				table.insert(boxes, top + size.Y + 2 * AVOID_GAP)
			end
		end
	end
	local bestOverlap = overlapAt(x, y, height)
	if bestOverlap == 0 then
		return x, y
	end
	table.clear(spotsX)
	table.clear(spotsY)
	table.insert(spotsX, x)
	table.insert(spotsY, y)
	for index = 1, #boxes, 4 do
		table.insert(spotsX, boxes[index + 2]) -- sağı
		table.insert(spotsX, boxes[index] - WIDTH) -- solu
		table.insert(spotsY, boxes[index + 3]) -- altı
		table.insert(spotsY, boxes[index + 1] - height) -- üstü
	end
	local maxX = math.max(viewport.X - EDGE - WIDTH, EDGE)
	local maxY = math.max(viewport.Y - BOTTOM_SAFE - height, TOP_SAFE)
	local bestX, bestY, bestDistance = x, y, 0
	for _, sx in spotsX do
		if sx >= EDGE and sx <= maxX then
			for _, sy in spotsY do
				if sy >= TOP_SAFE and sy <= maxY then
					local covered = overlapAt(sx, sy, height)
					local distance = math.abs(sx - x) + math.abs(sy - y)
					if covered < bestOverlap or (covered == bestOverlap and distance < bestDistance) then
						bestX, bestY, bestOverlap, bestDistance = sx, sy, covered, distance
					end
				end
			end
		end
	end
	return bestX, bestY
end

-- Kartı durağın ekrandaki yerine koyar (her kare; yalnız yer değişince yazar)
local function place()
	local frame, stopId = card, openId
	local camera = workspace.CurrentCamera
	if not frame or not stopId or not camera then
		return
	end
	local stop = City.stopById(stopId)
	if not stop then
		return
	end
	local viewport = camera.ViewportSize
	local short = viewport.Y - TOP_SAFE - BOTTOM_SAFE < HEIGHT
	if short ~= compact then
		compact = short
		local title, gain = linesTitleLabel, gainLabel
		if title and gain then
			title.Visible = not short
			gain.Visible = not short
		end
		frame.Size = UDim2.fromOffset(WIDTH, if short then COMPACT_HEIGHT else HEIGHT)
	end
	local height = if short then COMPACT_HEIGHT else HEIGHT
	local point = camera:WorldToViewportPoint(Vector3.new(stop.x, City.ROAD_Y, stop.z))
	local x: number, y: number
	if viewport.X < NARROW then
		x = (viewport.X - WIDTH) / 2
		y = viewport.Y - BOTTOM_SAFE - height
	else
		x = point.X + SIDE_GAP
		if x + WIDTH > viewport.X - EDGE or point.Z < 0 then
			x = point.X - SIDE_GAP - WIDTH
		end
		y = point.Y - height / 2
	end
	x = math.clamp(x, EDGE, math.max(viewport.X - EDGE - WIDTH, EDGE))
	y = math.clamp(y, TOP_SAFE, math.max(viewport.Y - BOTTOM_SAFE - height, TOP_SAFE))
	x, y = clearOfHud(x, y, height, viewport)
	x, y = math.floor(x), math.floor(y)
	if x ~= lastX or y ~= lastY then
		lastX, lastY = x, y
		frame.Position = UDim2.fromOffset(x, y)
	end
end

--- Açık kartın durağı (kapalıysa nil).
function StopCard.current(): string?
	return openId
end

function StopCard.isOpen(): boolean
	return openId ~= nil
end

--- Durağın kartını açar (açıksa o durağa geçer).
function StopCard.open(stopId: string)
	local frame, scale = card, cardScale
	if not frame or not scale or not City.stopById(stopId) or LinePicker.isActive() then
		return
	end
	local wasOpen = openId ~= nil
	if openId ~= stopId then
		info = nil
		pending = false
	end
	openId = stopId
	chipKey = ""
	clock = 0
	lastX, lastY = -1, -1
	MapPicker.setFocus(stopId)
	render()
	place()
	frame.Visible = true
	request(stopId)
	if not wasOpen then
		scale.Scale = ENTER_SCALE
		Components.tween(scale, Theme.Tween.open, { Scale = 1 })
		Sfx.play("open")
		changed.fire(true)
	end
end

--- Kartı kapatır. quiet: kapanış sesi çalmasın (yerine başka bir şey açılıyor).
function StopCard.close(quiet: boolean?)
	if not openId then
		return
	end
	openId = nil
	info = nil
	pending = false
	MapPicker.setFocus(nil)
	local frame = card
	if frame then
		frame.Visible = false
	end
	if not quiet then
		Sfx.play("close")
	end
	changed.fire(false)
end

local function onInspected(stopId: string?)
	if stopId and Store.playing(Store.get()) then -- şehir kartı (seçim ya da yolculuk) açıkken kart açılmaz
		StopCard.open(stopId)
	else
		StopCard.close()
	end
end

-- Sunucunun yanıtını doğrula: biçimi bozuksa nil
local function normalize(raw: any): Types.StopInfo?
	if typeof(raw) ~= "table" or typeof(raw.stop) ~= "string" then
		return nil
	end
	local function count(value: any): number
		return if typeof(value) == "number" and value == value and value >= 0 and value < math.huge then value else 0
	end
	local cost = raw.nextCost
	return {
		stop = raw.stop,
		waiting = math.floor(count(raw.waiting)),
		extra = math.floor(count(raw.extra)),
		level = StopUpgrade.level(RULES, raw.level),
		nextCost = if typeof(cost) == "number" and cost == cost and cost >= 0 then cost else nil,
		perMinute = count(raw.perMinute),
		bonusPerMinute = count(raw.bonusPerMinute),
		nextBonusPerMinute = count(raw.nextBonusPerMinute),
		busy = math.clamp(math.floor(count(raw.busy)), 1, StopUpgrade.BUSY_MAX),
		served = raw.served == true,
	}
end

local function onUpgrade()
	local stopId, data = openId, info
	if not stopId or not data or pending or not data.nextCost or not data.served then
		return
	end
	pending = true
	render()
	Store.send("UpgradeStop", stopId, data.level + 1)
end

--- Kartı kurar: PlayerGui altında kendi ScreenGui'si (Hud'un altında).
function StopCard.mount(playerGui: Instance, hudItems: { GuiObject }?)
	if screen then
		return
	end
	avoid = hudItems or {}
	local gui = Instance.new("ScreenGui")
	gui.Name = "DurakKartiEkrani"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- kamera ekran noktası doğrudan konum olur
	gui.DisplayOrder = 9 -- Hud panellerinin altında
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local frame = Components.card("DurakKarti")
	local glow = frame:FindFirstChildOfClass("UIStroke")
	if glow then
		local edge = glow :: UIStroke
		edge.Color = Theme.Colors.info -- durak kartı camgöbeği parlar (bilgi)
	end
	frame.Size = UDim2.fromOffset(WIDTH, HEIGHT)
	frame.Active = true -- karta dokunmak haritaya geçmesin
	frame.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	Components.padding(frame, PAD)
	Components.listLayout(frame, Enum.FillDirection.Vertical, GAP)

	-- başlık: ad ve kapat düğmesi
	local header = Instance.new("Frame")
	header.Name = "Baslik"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, HEADER)
	header.LayoutOrder = 1
	header.Parent = frame
	local title = Components.scaledLabel("", Theme.Fonts.title, 13, 18) -- uzun durak adı küçülür, kesilmez
	title.Name = "Ad"
	title.Size = UDim2.new(1, -(HEADER + 4), 1, 0)
	title.Parent = header
	local close = Instance.new("TextButton")
	close.Name = "KartKapat"
	close.AutoButtonColor = false
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.fromScale(1, 0)
	close.Size = UDim2.fromOffset(HEADER, HEADER)
	close.BackgroundColor3 = Theme.Colors.danger
	close.BorderSizePixel = 0
	close.Font = Theme.Fonts.title
	close.TextSize = 20
	close.TextColor3 = Theme.Colors.white
	close.Text = Text.Close
	Components.corner(close, UDim.new(1, 0))
	Components.stroke(close, 2, Components.shade(Theme.Colors.danger, 0.45))
	Components.gloss(close)
	close.Activated:Connect(function()
		StopCard.close()
	end)
	close.Parent = header
	if City.IS_WORLD then
		-- şehrin nüfusu ve bölgesi adın altında
		title.Size = UDim2.new(1, -(HEADER + 4), 0, 25)
		local cityInfo = Components.scaledLabel("", Theme.Fonts.body, 10, 13)
		cityInfo.Name = "SehirBilgisi"
		cityInfo.TextColor3 = Theme.Colors.textSoft
		cityInfo.Position = UDim2.fromOffset(0, 26)
		cityInfo.Size = UDim2.new(1, -(HEADER + 4), 0, 16)
		cityInfo.Parent = header
		cityInfoLabel = cityInfo
	end

	local waiting = Components.scaledLabel("", Theme.Fonts.bold, 11, 14)
	waiting.Name = "Bekleyen"
	waiting.Size = UDim2.new(1, 0, 0, ROW)
	waiting.LayoutOrder = 2
	waiting.Parent = frame

	-- yoğunluk: beş nokta ve sözcük
	local busyRow = Instance.new("Frame")
	busyRow.Name = "Yogunluk"
	busyRow.BackgroundTransparency = 1
	busyRow.Size = UDim2.new(1, 0, 0, ROW)
	busyRow.LayoutOrder = 3
	busyRow.Parent = frame
	table.clear(busyDots)
	for index = 1, StopUpgrade.BUSY_MAX do
		local dot = Components.dot(BUSY_OFF, DOT)
		dot.Name = `Nokta{index}`
		dot.AnchorPoint = Vector2.new(0, 0.5)
		dot.Position = UDim2.new(0, (index - 1) * (DOT + 4), 0.5, 0)
		dot.Parent = busyRow
		table.insert(busyDots, dot)
	end
	local busyText = Components.scaledLabel("", Theme.Fonts.body, 10, 13)
	busyText.TextColor3 = Theme.Colors.textSoft
	busyText.Name = "Yazi"
	local dotsWidth = StopUpgrade.BUSY_MAX * (DOT + 4) + 6
	busyText.Position = UDim2.fromOffset(dotsWidth, 0)
	busyText.Size = UDim2.new(1, -dotsWidth, 1, 0)
	busyText.Parent = busyRow

	-- kendi hatların: renk hapları
	local linesTitle = Components.label(Text.Stops.yourLines, Theme.Fonts.bold, 12, Theme.Colors.textSoft)
	linesTitle.Name = "HatlarBaslik"
	linesTitle.Size = UDim2.new(1, 0, 0, SMALL_ROW)
	linesTitle.LayoutOrder = 4
	linesTitle.Parent = frame
	local chips = Instance.new("Frame")
	chips.Name = "Hatlar"
	chips.BackgroundTransparency = 1
	chips.ClipsDescendants = true
	chips.Size = UDim2.new(1, 0, 0, CHIP)
	chips.LayoutOrder = 5
	Components.listLayout(chips, Enum.FillDirection.Horizontal, 6)
	chips.Parent = frame
	local empty = Components.label(Text.Stops.noLines, Theme.Fonts.body, 13, Theme.Colors.textSoft)
	empty.Name = "HatYok"
	empty.Size = UDim2.fromScale(1, 1)
	empty.Visible = false
	empty.Parent = chips

	-- yükseltme: seviye, kazanç ve düğme
	local level = Components.scaledLabel("", Theme.Fonts.bold, 11, 14)
	level.Name = "Seviye"
	level.Size = UDim2.new(1, 0, 0, ROW)
	level.LayoutOrder = 6
	level.Parent = frame
	local gain = Components.scaledLabel("", Theme.Fonts.body, 10, 12)
	gain.TextColor3 = Theme.Colors.textSoft
	gain.Name = "Kazanc"
	gain.Size = UDim2.new(1, 0, 0, SMALL_ROW)
	gain.LayoutOrder = 7
	gain.Parent = frame
	local button = Components.button(Text.Stops.loading, "primary", onUpgrade)
	button.instance.Name = "Yukselt"
	button.instance.Size = UDim2.new(1, 0, 0, BUTTON)
	button.instance.LayoutOrder = 8
	button.instance.Parent = frame

	frame.Parent = gui
	gui.Parent = playerGui
	screen, card, cardScale = gui, frame, scale
	nameLabel, waitingLabel, busyLabel = title, waiting, busyText
	chipRow, noLinesLabel, levelLabel, gainLabel = chips, empty, level, gain
	linesTitleLabel = linesTitle
	upgradeButton = button
	compact = false

	table.insert(subscriptions, MapPicker.inspected.connect(onInspected))
	table.insert(
		subscriptions,
		LinePicker.changed.connect(function(picking: boolean)
			if picking then
				StopCard.close(true) -- hat seçimi başladı: dokunuşlar seçiciye
			end
		end)
	)
	table.insert(
		subscriptions,
		Store.changed.connect(function(state: Types.PlayerState)
			if openId and not Store.playing(state) then
				StopCard.close(true) -- rebirth ya da yolculuk: bu şehrin durakları artık oyuncunun değil
			elseif openId then
				render() -- para ve hatlar değişti
			end
		end)
	)
	table.insert(
		connections,
		Net.event("StopInfo").OnClientEvent:Connect(function(raw: any)
			local data = normalize(raw)
			if data and data.stop == openId then
				info = data
				pending = false
				render()
			end
		end)
	)
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function(dt: number)
			local stopId = openId
			if not stopId then
				return
			end
			place()
			clock += dt
			if clock >= REFRESH then
				clock = 0
				request(stopId)
			end
		end)
	)
end

--- Kaldırır (test/yeniden kurulum için).
function StopCard.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	avoid = {}
	for _, subscription in subscriptions do
		subscription.disconnect()
	end
	table.clear(subscriptions)
	if openId then
		MapPicker.setFocus(nil)
	end
	local gui = screen
	if gui then
		gui:Destroy()
	end
	screen, card, cardScale = nil, nil, nil
	nameLabel, waitingLabel, busyLabel = nil, nil, nil
	chipRow, noLinesLabel, levelLabel, gainLabel = nil, nil, nil, nil
	linesTitleLabel = nil
	cityInfoLabel = nil
	upgradeButton = nil
	compact = false
	table.clear(busyDots)
	openId, info, pending = nil, nil, false
end

return StopCard
