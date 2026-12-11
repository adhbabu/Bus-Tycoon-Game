--!strict
-- Şehir ekranı (Hud kurar ve her durumda günceller): bütün arayüzün üstünde, haritayı örten yarı saydam perde ve
-- ortada beyaz kart. Üç hâli var:
--   * Seçim: yeni oyuncunun başlangıç şehri ya da rebirth sonrası sıradaki şehir (PlayerState.city.choices). Her
--     şehir bir düğme ("Berlin · Almanya"); bu sunucunun şehri "(buradasın)" diye işaretli. Dokununca ChooseCity.
--     Rebirth sonrası bölge seçimi (pick "region"): her kilitli bölge bir düğme, dokununca ChooseRegion.
--   * Yolculuk: "Şehrine gidiliyor…" (sunucu oyuncuyu kendi şehrinin sunucusuna ışınlıyor).
--   * Olmadı: "X şehrine gidilemedi" + "Tekrar dene" ve yeni turdaysa "Burada devam et".
-- Kart görünürken öbür kartlar (rehber, günlük ödül) ve ipucu balonu gizlenir; açık panel kapanır. Kararı sunucu
-- verir (Systems/Travel); istemci yalnız ister. Alçak ekranda (yatay telefon) kart ekrana sığar, seçenekler kayar.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cities = require(Shared:WaitForChild("Cities"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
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
}

local PAD = 18
local MAX_WIDTH = 420
local MIN_WIDTH = 260
local SIDE_MARGIN = 24
local EDGE_MARGIN = 12 -- kartla ekranın üst/alt kenarı arası en az (alçak ekranda liste kısalır, kayar)
local TITLE_HEIGHT = 28
local SUBTITLE_HEIGHT = 40
local BUTTON_HEIGHT = 46
local GAP = 8
local ENTER_SCALE = 0.94
local VEIL = 0.35
local Z = 12 -- panel kabuğunun (5–6) ve ödül kartının (8) üstünde

local CityScreen = {}

local widgets: Widgets? = nil
local screenGui: ScreenGui? = nil
local connections: { RBXScriptConnection } = {}
local mode: Mode = "hidden"
local signature = "" -- kartın son kurulduğu içerik (aynıysa düğmeler yeniden kurulmaz)
local waiting = false -- istek yollandı: yeni durum gelene dek düğmeler kapalı
local buttons: { Components.Button } = {}

local function layout()
	local w, screen = widgets, screenGui
	if not w or not screen then
		return
	end
	local width = math.clamp(screen.AbsoluteSize.X - SIDE_MARGIN, MIN_WIDTH, MAX_WIDTH)
	local count = #buttons
	local listHeight = if count > 0 then count * BUTTON_HEIGHT + (count - 1) * GAP else 0
	local chrome = PAD + TITLE_HEIGHT + 4 + SUBTITLE_HEIGHT + GAP + PAD
	-- liste ekrana sığmazsa kısalır (en az bir düğme boyu) ve kayar
	local room = math.max(BUTTON_HEIGHT, screen.AbsoluteSize.Y - EDGE_MARGIN * 2 - chrome)
	local shown = math.min(listHeight, room)
	w.list.Size = UDim2.new(1, -PAD * 2, 0, shown)
	w.list.CanvasSize = UDim2.fromOffset(0, listHeight)
	w.card.Size = UDim2.fromOffset(width, chrome + shown)
end

local function clearButtons()
	for _, button in buttons do
		button.instance:Destroy()
	end
	table.clear(buttons)
end

local function choose(id: string, region: boolean?)
	if waiting then
		return
	end
	waiting = true
	for _, button in buttons do
		button.setEnabled(false)
	end
	Store.send(if region then "ChooseRegion" else "ChooseCity", id)
end

local function addButton(text: string, style: Components.ButtonStyle, name: string, onClick: () -> ())
	local w = widgets
	if not w then
		return
	end
	local button = Components.button(text, style, onClick)
	button.instance.Name = name
	button.instance.Size = UDim2.new(1, 0, 0, BUTTON_HEIGHT)
	button.instance.LayoutOrder = #buttons + 1
	button.instance.Parent = w.list
	table.insert(buttons, button)
end

local function cityText(template: string, id: string): string
	return Text.fill(template, { city = Cities.name(id, Text.lang), country = Cities.country(id, Text.lang) })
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
	local key = `{nextMode}|{city.pick}|{city.target}|{city.canStay}|{city.server}|{choices}|{city.seq}`
	if key == signature then
		return
	end
	signature = key
	waiting = false
	clearButtons()
	w.list.CanvasPosition = Vector2.zero
	if nextMode == "pick" and city.pick == "region" then
		-- rebirth sonrası bölge seçimi (ChooseRegion); ardından sunucu nerede oynanacağını sorar
		w.title.Text = Text.City.regionTitle
		w.subtitle.Text = Text.City.regionSubtitle
		for _, id in city.choices do
			addButton(cityText(Text.City.regionChoice, id), "secondary", `Bolge_{id}`, function()
				choose(id, true)
			end)
		end
	elseif nextMode == "pick" then
		local start = city.pick == "start"
		w.title.Text = if start then Text.City.startTitle else Text.City.nextTitle
		w.subtitle.Text = if start then Text.City.startSubtitle else Text.City.nextSubtitle
		for _, id in city.choices do
			local here = id == city.server
			addButton(
				cityText(if here then Text.City.here else Text.City.choice, id),
				if here then "primary" else "secondary",
				`Sehir_{id}`,
				function()
					choose(id)
				end
			)
		end
	elseif nextMode == "going" then
		w.title.Text = Text.City.going
		local target = if city.target ~= "" then city.target else city.home
		w.subtitle.Text = cityText(Text.City.goingTo, target)
	else
		local target = if city.target ~= "" then city.target else city.home
		w.title.Text = cityText(Text.City.failed, target)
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

	card.ZIndex = Z + 1 -- ScreenGui kardeş sıralı: yalnız üst düzey çerçevelerin sırası önemli
	veil.Parent = screen
	card.Parent = screen
	widgets = { veil = veil, card = card, scale = scale, title = title, subtitle = subtitle, list = list }
	screenGui = screen
	table.insert(connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	layout()
end

function CityScreen.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	clearButtons()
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
end

return CityScreen
