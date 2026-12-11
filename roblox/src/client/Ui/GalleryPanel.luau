--!strict
-- Galeri: Config.BUSES kartları (3B önizleme, ad, fiyat, kapasite, hız) ve satın alma düğmesi.
-- Düğme durumu: para yetmiyor / garaj dolu → devre dışı ve sebep; geçiş gerekiyor → "Mağazada" (mağazayı açar).
-- Karttaki yazılar kutuya sığacak kadar küçülür; açıklama iki satıra kayabilir (uzun İngilizce metin kesilmesin).
-- Kartlar beyaz ve ince çizgili; önizleme açık, düz bir zeminde ve yumuşak, gölgesiz ışıkla durur.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local City = require(Shared:WaitForChild("City"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local ModelKit = require(script.Parent.ModelKit)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Store = require(script.Parent.Parent.Controllers.Store)

type Card = {
	model: Config.BusModel,
	frame: Frame,
	button: Components.Button,
	badge: TextLabel,
	setAngle: (angle: number) -> (),
}

local CELL_HEIGHT = 246
local SPIN_SPEED = 0.5 -- radyan/sn
local SPIN_INTERVAL = 1 / 30

local cards: { Card } = {}
local spinConnection: RBXScriptConnection? = nil
local angle = math.rad(-35)

-- Kartın düğmesine basıldığında ne olacağı o anki duruma göre seçilir
local function onBuy(model: Config.BusModel)
	local state = Store.get()
	if not state then
		return
	end
	if model.pass and not Store.ownsPass(state, model.pass) then
		Router.open("passes")
		return
	end
	Store.send("BuyBus", model.id)
end

local function makeCard(model: Config.BusModel, order: number, parent: ScrollingFrame): Card
	local frame = Components.card(model.id)
	frame.LayoutOrder = order
	Components.padding(frame, 8)
	local layout = Components.listLayout(frame, Enum.FillDirection.Vertical, 2)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Onizleme"
	viewport.BackgroundColor3 = Theme.Colors.creamDark
	viewport.BorderSizePixel = 0
	viewport.Size = UDim2.new(1, 0, 0, 86)
	viewport.LayoutOrder = 1
	viewport.Ambient = Color3.fromRGB(205, 203, 200) -- düz görünüm: güçlü ortam ışığı, yumuşak yön ışığı
	viewport.LightColor = Color3.fromRGB(255, 255, 255)
	viewport.LightDirection = Vector3.new(-0.4, -1, -0.3)
	Components.corner(viewport, Theme.RADIUS_SMALL)
	local setAngle = ModelKit.preview(viewport, ModelKit.bus(model.id))

	local badge = Components.label("", Theme.Fonts.bold, 12, Theme.Colors.white)
	badge.BackgroundTransparency = 0
	badge.BackgroundColor3 = Theme.Colors.primary
	badge.TextXAlignment = Enum.TextXAlignment.Center
	badge.AnchorPoint = Vector2.new(1, 0)
	badge.Position = UDim2.new(1, -4, 0, 4)
	badge.Size = UDim2.fromOffset(0, 20)
	badge.AutomaticSize = Enum.AutomaticSize.X
	badge.Visible = false
	Components.corner(badge, UDim.new(1, 0))
	local badgePadding = Instance.new("UIPadding")
	badgePadding.PaddingLeft = UDim.new(0, 8)
	badgePadding.PaddingRight = UDim.new(0, 8)
	badgePadding.Parent = badge
	badge.Parent = viewport

	if model.pass then
		local vip = Components.label(Text.Gallery.vip, Theme.Fonts.title, 12, Theme.Colors.accent)
		vip.BackgroundTransparency = 0
		vip.BackgroundColor3 = Theme.Colors.cream
		vip.TextXAlignment = Enum.TextXAlignment.Center
		vip.Position = UDim2.fromOffset(4, 4)
		vip.Size = UDim2.fromOffset(44, 20)
		Components.corner(vip, UDim.new(1, 0))
		Components.stroke(vip)
		vip.Parent = viewport
	end
	viewport.Parent = frame

	local name = Components.scaledLabel(Config.busName(model, Text.lang), Theme.Fonts.title, 11, 19)
	name.TextXAlignment = Enum.TextXAlignment.Center
	name.Size = UDim2.new(1, 0, 0, 22)
	name.LayoutOrder = 2
	name.Parent = frame

	local capacity = Text.fill(Text.Gallery.capacity, { n = model.capacity })
	local speed = Text.fill(Text.Gallery.speed, { n = model.speed })
	local statsText = `{capacity} · {speed}`
	local stats = Components.scaledLabel(statsText, Theme.Fonts.body, 9, 14)
	stats.TextColor3 = Theme.Colors.textSoft
	stats.TextXAlignment = Enum.TextXAlignment.Center
	stats.Size = UDim2.new(1, 0, 0, 17)
	stats.LayoutOrder = 3
	stats.Parent = frame

	local price = Components.scaledLabel(Format.money(model.price), Theme.Fonts.title, 11, 19)
	price.TextColor3 = Theme.Colors.money
	price.TextXAlignment = Enum.TextXAlignment.Center
	price.Size = UDim2.new(1, 0, 0, 22)
	price.LayoutOrder = 4
	price.Parent = frame

	-- açıklama: iki satıra kadar kayar, sığmazsa küçülür (kesilmez)
	local description = Components.scaledLabel(Config.busDescription(model, Text.lang), Theme.Fonts.body, 9, 13)
	description.TextColor3 = Theme.Colors.textSoft
	description.TextXAlignment = Enum.TextXAlignment.Center
	description.Size = UDim2.new(1, 0, 0, 30)
	description.LayoutOrder = 5
	description.Parent = frame

	local button = Components.button(Text.Gallery.buy, "primary", function()
		onBuy(model)
	end)
	button.instance.Size = UDim2.new(1, -4, 0, 42)
	button.instance.LayoutOrder = 6
	button.instance.Parent = frame

	frame.Parent = parent
	return { model = model, frame = frame, button = button, badge = badge, setAngle = setAngle }
end

local function build(content: Frame)
	local scroll, listLayout = Components.scroll(0)
	listLayout:Destroy() -- liste yerine ızgara
	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.CellPadding = UDim2.fromOffset(10, 10)
	grid.CellSize = UDim2.new(1 / 3, -10, 0, CELL_HEIGHT)
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.Parent = scroll

	-- sütun sayısı genişliğe göre: telefonda 2, geniş ekranda 4
	local function relayout()
		local width = scroll.AbsoluteSize.X
		local columns = math.clamp(math.floor(width / 190), 2, 4)
		grid.CellSize = UDim2.new(1 / columns, -10, 0, CELL_HEIGHT)
	end
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)

	for index, model in Config.models(City.KIND) do
		table.insert(cards, makeCard(model, index, scroll))
	end
	scroll.Parent = content
	relayout()
end

local function refresh(state: Types.PlayerState?)
	for _, card in cards do
		local model = card.model
		local button = card.button
		if not state then
			button.setText(Text.Loading)
			button.setEnabled(false)
			card.badge.Visible = false
			continue
		end
		local owned = Store.countModel(state, model.id)
		card.badge.Visible = owned > 0
		card.badge.Text = Text.fill(Text.Gallery.owned, { n = owned })
		if model.pass and not Store.ownsPass(state, model.pass) then
			button.setText(Text.Gallery.inStore)
			button.setStyle("secondary")
			button.setEnabled(true)
		elseif #state.buses >= state.slots then
			button.setText(Text.Gallery.garageFull)
			button.setEnabled(false)
		elseif state.money < model.price then
			button.setText(Text.Gallery.noMoney)
			button.setEnabled(false)
		else
			button.setText(Text.Gallery.buy)
			button.setStyle("primary")
			button.setEnabled(true)
		end
	end
end

local function onOpen(_arg: string?)
	if spinConnection then
		return
	end
	-- açıkken önizlemeler yavaşça döner (30 Hz yeter)
	local elapsed = 0
	spinConnection = RunService.Heartbeat:Connect(function(dt: number)
		angle += dt * SPIN_SPEED
		elapsed += dt
		if elapsed < SPIN_INTERVAL then
			return
		end
		elapsed = 0
		for _, card in cards do
			card.setAngle(angle)
		end
	end)
end

local function onClose()
	local connection = spinConnection
	if connection then
		connection:Disconnect()
	end
	spinConnection = nil
end

local panel: Router.Panel = {
	id = "gallery",
	title = Text.Gallery.title,
	icon = Text.Icons.gallery,
	build = build,
	refresh = refresh,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
