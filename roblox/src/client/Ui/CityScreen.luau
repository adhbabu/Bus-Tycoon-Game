--!strict
-- Şehir ekranı (Hud kurar ve her durumda günceller): bütün arayüzün üstünde, haritayı örten yarı saydam perde ve
-- ortada beyaz kart. Hâlleri:
--   * Bölge seçimi (rebirth sonrası, pick "region"): Avrupa dışındaki her bölge bir satır: solunda bölgenin dünyadaki
--     yerini gösteren küçük harita (Ui/RegionMap), adı ve hâli. Açık bölgeler işaretli ve soluk ("✓ Açık"),
--     seçilebilecek kilitli bölgeler kilitli ("🔒 Kilitli · 36 şehir"). Dokunulan satır seçilir; alttaki
--     "<bölge> bölgesini aç" düğmesi ChooseRegion yollar (seçim kalıcı: iki adım).
--   * Yer seçimi: yeni oyuncunun başlangıç şehri ya da rebirth sonrası sıradaki yer (PlayerState.city.choices).
--     Dünya haritası açıksa en üstte "Şehirlerarası" öbeğinde tek geniş düğme; şehirler öbek öbek (Türkiye, Dünya,
--     Avrupa; Cities.group) iki sütunlu ızgarada. Bu sunucunun şehri "buradasın" diye işaretli. Dokununca ChooseCity.
--   * Yolculuk: "Şehrine gidiliyor…" (sunucu oyuncuyu kendi şehrinin sunucusuna ışınlıyor).
--   * Olmadı: "X şehrine gidilemedi" + "Tekrar dene" ve yeni turdaysa "Burada devam et".
-- Kart görünürken öbür kartlar (rehber, günlük ödül) ve ipucu balonu gizlenir; açık panel kapanır. Kararı sunucu
-- verir (Systems/Travel, Systems/Progress); istemci yalnız ister. Alçak ekranda (yatay telefon) kart ekrana sığar,
-- seçenekler kayar; dar ekranda (dikey telefon) kart ekranın enine sığar. Bütün düğmeler en az 44 px.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cities = require(Shared:WaitForChild("Cities"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local RegionMap = require(script.Parent.RegionMap)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Store = require(script.Parent.Parent.Controllers.Store)

type Mode = "hidden" | "pick" | "going" | "failed"

type Widgets = {
	veil: Frame,
	card: Frame,
	scale: UIScale,
	title: TextLabel,
	subtitle: TextLabel,
	list: ScrollingFrame,
	footer: Frame,
	confirm: Components.Button,
}

type RegionRow = {
	row: TextButton,
	sub: TextLabel,
	stroke: UIStroke,
	selectable: boolean,
}

local PAD = 18
local MAX_WIDTH = 420
local MIN_WIDTH = 260
local SIDE_MARGIN = 24
local EDGE_MARGIN = 12 -- kartla ekranın üst/alt kenarı arası en az (alçak ekranda liste kısalır, kayar)
local TITLE_HEIGHT = 28
local SUBTITLE_HEIGHT = 40
local BUTTON_HEIGHT = 46
local CELL_HEIGHT = 44 -- şehir ızgarasının bir hücresi
local GROUP_TITLE = 20 -- öbek başlığı
local ROW_HEIGHT = 60 -- bölge satırı
local MAP_WIDTH = 116 -- bölge satırındaki küçük harita
local MAP_HEIGHT = 46
local GAP = 8
local ENTER_SCALE = 0.94
local VEIL = 0.35
local Z = 12 -- panel kabuğunun (5–6) ve ödül kartının (8) üstünde
local CHROME = PAD + TITLE_HEIGHT + 4 + SUBTITLE_HEIGHT + GAP + PAD

local CityScreen = {}

local widgets: Widgets? = nil
local screenGui: ScreenGui? = nil
local connections: { RBXScriptConnection } = {}
local mode: Mode = "hidden"
local signature = "" -- kartın son kurulduğu içerik (aynıysa düğmeler yeniden kurulmaz)
local waiting = false -- istek yollandı: yeni durum gelene dek düğmeler kapalı
local buttons: { Components.Button } = {}
local items: { GuiObject } = {} -- listenin öğeleri (sırayla) ve yükseklikleri
local heights: { number } = {}
local rows: { [string]: RegionRow } = {}
local selected: string? = nil -- bölge seçiminde dokunulan bölge
local footerShown = false

local function layout()
	local w, screen = widgets, screenGui
	if not w or not screen then
		return
	end
	local width = math.clamp(screen.AbsoluteSize.X - SIDE_MARGIN, MIN_WIDTH, MAX_WIDTH)
	local listHeight = 0
	for index, height in heights do
		listHeight += height
		if index > 1 then
			listHeight += GAP
		end
	end
	local footer = if footerShown then BUTTON_HEIGHT + GAP else 0
	-- liste ekrana sığmazsa kısalır (en az bir düğme boyu) ve kayar
	local room = math.max(BUTTON_HEIGHT, screen.AbsoluteSize.Y - EDGE_MARGIN * 2 - CHROME - footer)
	local shown = math.min(listHeight, room)
	w.list.Size = UDim2.new(1, -PAD * 2, 0, shown)
	w.list.CanvasSize = UDim2.fromOffset(0, listHeight)
	w.footer.Visible = footerShown
	w.footer.Position = UDim2.fromOffset(PAD, CHROME - PAD + shown + GAP)
	w.card.Size = UDim2.fromOffset(width, CHROME + shown + footer)
end

local function clearItems()
	for _, item in items do
		item:Destroy()
	end
	table.clear(items)
	table.clear(heights)
	table.clear(buttons)
	table.clear(rows)
	selected = nil
end

local function addItem(item: GuiObject, height: number)
	local w = widgets
	if not w then
		item:Destroy()
		return
	end
	item.LayoutOrder = #items + 1
	item.Parent = w.list
	table.insert(items, item)
	table.insert(heights, height)
end

local function choose(id: string, region: boolean?)
	if waiting then
		return
	end
	waiting = true
	for _, button in buttons do
		button.setEnabled(false)
	end
	local w = widgets
	if w then
		w.confirm.setEnabled(false)
	end
	Store.send(if region then "ChooseRegion" else "ChooseCity", id)
end

local function makeButton(text: string, style: Components.ButtonStyle, name: string, onClick: () -> ()): TextButton
	local button = Components.button(text, style, onClick)
	button.instance.Name = name
	table.insert(buttons, button)
	return button.instance
end

-- Tam genişlikte tek düğme (yolculuk kartları ve dünya haritası)
local function addButton(text: string, style: Components.ButtonStyle, name: string, onClick: () -> ())
	local instance = makeButton(text, style, name, onClick)
	instance.Size = UDim2.new(1, 0, 0, BUTTON_HEIGHT)
	addItem(instance, BUTTON_HEIGHT)
end

local function addGroupTitle(name: string, text: string)
	local label = Components.label(text, Theme.Fonts.title, 14, Theme.Colors.textSoft)
	label.Name = `Grup_{name}`
	label.Size = UDim2.new(1, 0, 0, GROUP_TITLE)
	label.TextYAlignment = Enum.TextYAlignment.Bottom
	addItem(label, GROUP_TITLE)
end

local function cityText(template: string, id: string): string
	return Text.fill(template, { city = Cities.name(id, Text.lang), country = Cities.country(id, Text.lang) })
end

local GROUP_TITLES: { [string]: string } = {
	turkey = Text.City.groupTurkey,
	world = Text.City.groupWorld,
	europe = Text.City.groupEurope,
}

-- Yer seçimi: dünya haritası (açıksa) ve öbek öbek şehirler (iki sütunlu ızgara)
local function fillPlaces(state: Types.PlayerState)
	local city = state.city
	if table.find(city.choices, Cities.WORLD) then
		addGroupTitle("intercity", Text.City.groupIntercity)
		local here = city.server == Cities.WORLD
		local text = Text.fill(Text.City.worldChoice, { n = #state.rebirth.regions })
		addButton(if here then `{text} ✓` else text, "primary", `Sehir_{Cities.WORLD}`, function()
			choose(Cities.WORLD)
		end)
	end
	for _, group in Cities.GROUPS do
		local ids: { string } = {}
		for _, id in city.choices do
			if id ~= Cities.WORLD and Cities.group(id) == group then
				table.insert(ids, id)
			end
		end
		if #ids > 0 then
			addGroupTitle(group, GROUP_TITLES[group] or group)
			local grid = Instance.new("Frame")
			grid.Name = `Izgara_{group}`
			grid.BackgroundTransparency = 1
			local rowCount = (#ids + 1) // 2
			local height = rowCount * CELL_HEIGHT + (rowCount - 1) * GAP
			grid.Size = UDim2.new(1, 0, 0, height)
			local layoutGrid = Instance.new("UIGridLayout")
			layoutGrid.SortOrder = Enum.SortOrder.LayoutOrder
			layoutGrid.CellPadding = UDim2.fromOffset(GAP, GAP)
			layoutGrid.CellSize = UDim2.new(0.5, -GAP // 2, 0, CELL_HEIGHT)
			layoutGrid.Parent = grid
			for order, id in ids do
				local here = id == city.server
				local instance = makeButton(
					cityText(if here then Text.City.cityHere else Text.City.cityChoice, id),
					if here then "primary" else "secondary",
					`Sehir_{id}`,
					function()
						choose(id)
					end
				)
				instance.LayoutOrder = order
				instance.Parent = grid
			end
			addItem(grid, height)
		end
	end
end

local function paintRows()
	for id, entry in rows do
		local chosen = selected == id
		entry.stroke.Color = if chosen then Theme.Colors.info else Theme.Colors.stroke
		entry.stroke.Thickness = if chosen then 3 else 1.5
		if entry.selectable then
			entry.sub.Text = Text.fill(
				if chosen then Text.City.regionPicked else Text.City.regionLocked,
				{ n = RegionMap.cities(id) }
			)
			entry.sub.TextColor3 = if chosen then Theme.Colors.info else Theme.Colors.textSoft
		end
	end
	local w = widgets
	if w then
		local pick = selected
		w.confirm.setText(
			if pick
				then Text.fill(Text.City.regionConfirm, { region = Cities.regionName(pick, Text.lang) })
				else Text.City.regionIdle
		)
		w.confirm.setEnabled(pick ~= nil and not waiting)
		w.confirm.setStyle(if pick then "primary" else "secondary")
	end
end

-- Bölge seçimi: her bölge bir satır (küçük harita, ad, hâl); açık olanlar işaretli, seçilemez
local function fillRegions(state: Types.PlayerState)
	local unlocked = state.rebirth.regions
	local choices = state.city.choices
	for _, region in Cities.REGIONS do
		local id = region.id
		local selectable = table.find(choices, id) ~= nil
		local open = table.find(unlocked, id) ~= nil
		if selectable or (open and id ~= Cities.FIRST_REGION) then
			local row = Instance.new("TextButton")
			row.Name = `Bolge_{id}`
			row.AutoButtonColor = false
			row.Text = ""
			row.BackgroundColor3 = if selectable then Theme.Colors.paper else Theme.Colors.creamDark
			row.BorderSizePixel = 0
			row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
			row:SetAttribute("Secilebilir", selectable)
			Components.corner(row, Theme.RADIUS)
			local stroke = Components.stroke(row)

			local map = RegionMap.new("Harita", MAP_WIDTH, MAP_HEIGHT)
			map.frame.Position = UDim2.fromOffset(7, (ROW_HEIGHT - MAP_HEIGHT) // 2)
			map.frame.Parent = row
			local states: { [string]: RegionMap.State } = {}
			for _, other in unlocked do
				states[other] = "open"
			end
			states[id] = "focus"
			map.paint(states)

			local left = MAP_WIDTH + 18
			local name = Components.scaledLabel(region.name, Theme.Fonts.title, 13, 17)
			name.Name = "Ad"
			name.Text = Cities.regionName(id, Text.lang)
			name.TextColor3 = if selectable then Theme.Colors.text else Theme.Colors.textSoft
			name.Position = UDim2.fromOffset(left, 9)
			name.Size = UDim2.new(1, -(left + 8), 0, 22)
			name.Parent = row
			local sub = Components.scaledLabel("", Theme.Fonts.bold, 11, 14)
			sub.Name = "Durum"
			sub.Position = UDim2.fromOffset(left, 33)
			sub.Size = UDim2.new(1, -(left + 8), 0, 18)
			sub.TextColor3 = if open then Theme.Colors.money else Theme.Colors.textSoft
			sub.Text = Text.fill(if open then Text.City.regionOpen else Text.City.regionLocked, {
				n = RegionMap.cities(id),
			})
			sub.Parent = row
			if selectable then
				row.Activated:Connect(function()
					if waiting then
						return
					end
					selected = id
					paintRows()
				end)
			end
			rows[id] = { row = row, sub = sub, stroke = stroke, selectable = selectable }
			addItem(row, ROW_HEIGHT)
		end
	end
	paintRows()
end

-- Kartın içeriği: başlık, açıklama ve düğmeler (yalnız içerik değişince yeniden kurulur)
local function fill(state: Types.PlayerState, nextMode: Mode)
	local w = widgets
	if not w then
		return
	end
	local city = state.city
	-- seq: sunucu aynı içerikle yeniden yanıtlasa da (hemen yine "olmadı") kart yenilenir, düğmeler açılır
	local choices = table.concat(city.choices, ",")
	local regions = table.concat(state.rebirth.regions, ",")
	local key = `{nextMode}|{city.pick}|{city.target}|{city.canStay}|{city.server}|{choices}|{regions}|{city.seq}`
	if key == signature then
		return
	end
	signature = key
	waiting = false
	clearItems()
	w.list.CanvasPosition = Vector2.zero
	footerShown = false
	if nextMode == "pick" and city.pick == "region" then
		-- rebirth sonrası bölge seçimi (ChooseRegion); ardından sunucu nerede oynanacağını sorar
		w.title.Text = Text.City.regionTitle
		w.subtitle.Text = Text.City.regionSubtitle
		footerShown = true
		fillRegions(state)
	elseif nextMode == "pick" then
		local start = city.pick == "start"
		w.title.Text = if start then Text.City.startTitle else Text.City.nextTitle
		w.subtitle.Text = if start then Text.City.startSubtitle else Text.City.nextSubtitle
		fillPlaces(state)
	elseif nextMode == "going" then
		local target = if city.target ~= "" then city.target else city.home
		w.title.Text = if target == Cities.WORLD then Text.City.goingWorld else Text.City.going
		w.subtitle.Text = cityText(Text.City.goingTo, target)
	else
		local target = if city.target ~= "" then city.target else city.home
		w.title.Text = if target == Cities.WORLD then Text.City.failedWorld else cityText(Text.City.failed, target)
		w.subtitle.Text = Text.City.failedHint
		addButton(Text.City.retry, "primary", "TekrarDene", function()
			choose(target)
		end)
		if city.canStay then
			addButton(cityText(Text.City.stay, city.server), "secondary", "BuradaKal", function()
				choose(city.server)
			end)
		end
	end
	layout()
end

local function show(value: boolean)
	local w = widgets
	if not w or w.veil.Visible == value then
		return
	end
	w.veil.Visible = value
	w.card.Visible = value
	if value then
		w.scale.Scale = ENTER_SCALE
		Components.tween(w.scale, Theme.Tween.open, { Scale = 1 })
	end
end

local function modeFor(state: Types.PlayerState?): Mode
	if not state then
		return "hidden"
	end
	local city = state.city
	if city.travel == "going" then
		return "going"
	elseif city.travel == "failed" then
		return "failed"
	elseif city.pick ~= "none" and #city.choices > 0 then
		return "pick"
	elseif not city.settled then
		return "going" -- sunucu yolculuğu başlatıyor
	end
	return "hidden"
end

--- Duruma göre kartı açar, kapatır ya da yeniler. Kart görünüyorsa true (Hud öbür kartları ve paneli kapatır).
function CityScreen.update(state: Types.PlayerState?): boolean
	local nextMode: Mode = modeFor(state)
	if nextMode == "hidden" or not state then
		mode = "hidden"
		signature = ""
		waiting = false
		show(false)
		return false
	end
	fill(state, nextMode :: Mode)
	mode = nextMode :: Mode
	show(true)
	return true
end

--- Kart açık mı?
function CityScreen.isShown(): boolean
	return mode ~= "hidden"
end

--- Kartın hâli ("hidden", "pick", "going", "failed"); denemeler okur.
function CityScreen.mode(): string
	return mode
end

function CityScreen.mount(screen: ScreenGui)
	if widgets then
		return
	end
	local veil = Instance.new("Frame")
	veil.Name = "SehirPerdesi"
	veil.BackgroundColor3 = Theme.Colors.shadow
	veil.BackgroundTransparency = VEIL
	veil.BorderSizePixel = 0
	veil.Size = UDim2.fromScale(1, 1)
	veil.Active = true -- perdenin arkasındaki haritaya ve düğmelere dokunulmasın
	veil.Visible = false
	veil.ZIndex = Z

	local card = Components.card("SehirKarti")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(MAX_WIDTH, 200)
	card.Active = true
	card.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = card
	Components.accentBar(card, Theme.Colors.info) -- üst kenarda camgöbeği neon şerit

	local glyphHolder = Instance.new("Frame")
	glyphHolder.Name = "Simge"
	glyphHolder.BackgroundTransparency = 1
	glyphHolder.Position = UDim2.fromOffset(PAD, PAD + 2)
	glyphHolder.Size = UDim2.fromOffset(24, 24)
	Components.glyph("city").Parent = glyphHolder
	glyphHolder.Parent = card

	local title = Components.scaledLabel("", Theme.Fonts.title, 14, 22)
	title.Name = "Baslik"
	title.Position = UDim2.fromOffset(PAD + 32, PAD)
	title.Size = UDim2.new(1, -(PAD * 2 + 32), 0, TITLE_HEIGHT)
	title.Parent = card

	local subtitle = Components.label("", Theme.Fonts.body, 15, Theme.Colors.textSoft)
	subtitle.Name = "Aciklama"
	subtitle.TextWrapped = true
	subtitle.TextTruncate = Enum.TextTruncate.None
	subtitle.TextYAlignment = Enum.TextYAlignment.Top
	subtitle.Position = UDim2.fromOffset(PAD, PAD + TITLE_HEIGHT + 4)
	subtitle.Size = UDim2.new(1, -PAD * 2, 0, SUBTITLE_HEIGHT)
	subtitle.Parent = card

	local list = Instance.new("ScrollingFrame")
	list.Name = "Secenekler"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Position = UDim2.fromOffset(PAD, PAD + TITLE_HEIGHT + 4 + SUBTITLE_HEIGHT + GAP)
	list.Size = UDim2.new(1, -PAD * 2, 0, 0)
	list.CanvasSize = UDim2.new()
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.ScrollBarThickness = 4
	list.ScrollBarImageColor3 = Theme.Colors.textSoft
	list.ScrollBarImageTransparency = 0.55
	list.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	Components.listLayout(list, Enum.FillDirection.Vertical, GAP)
	list.Parent = card

	-- bölge seçiminin onay düğmesi: listenin altında, liste kaysa da görünür
	local footer = Instance.new("Frame")
	footer.Name = "Alt"
	footer.BackgroundTransparency = 1
	footer.Size = UDim2.new(1, -PAD * 2, 0, BUTTON_HEIGHT)
	footer.Visible = false
	footer.Parent = card
	local confirm = Components.button(Text.City.regionIdle, "secondary", function()
		local pick = selected
		if pick then
			choose(pick, true)
		end
	end)
	confirm.instance.Name = "BolgeOnay"
	confirm.instance.Size = UDim2.fromScale(1, 1)
	confirm.setEnabled(false)
	confirm.instance.Parent = footer

	card.ZIndex = Z + 1 -- ScreenGui kardeş sıralı: yalnız üst düzey çerçevelerin sırası önemli
	veil.Parent = screen
	card.Parent = screen
	widgets = {
		veil = veil,
		card = card,
		scale = scale,
		title = title,
		subtitle = subtitle,
		list = list,
		footer = footer,
		confirm = confirm,
	}
	screenGui = screen
	table.insert(connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	layout()
end

function CityScreen.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	clearItems()
	local w = widgets
	if w then
		w.veil:Destroy()
		w.card:Destroy()
	end
	widgets = nil
	screenGui = nil
	mode = "hidden"
	signature = ""
	waiting = false
	footerShown = false
end

return CityScreen
