--!strict
-- Filo paneli: her araç için model, durum, yolcu, hat. "Hat" düğmesi dokundukça oyuncunun hatları ve "Garaj"
-- arasında döner; son dokunuştan kısa süre sonra seçim AssignBus olarak istenir (ara seçimler sunucuya gitmez).
-- "Sat": ilk dokunuş geri ödemeyi gösterir, ikincisi SellBus ister. Üstteki "Garaja git" kamerayı garaja götürür.
-- Satırın solundaki daire, aracın çalıştığı hattın rengindedir (haritadaki şerit ve otobüsle aynı renk); hatsız araç
-- beyaz dairede görünür.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Util"):WaitForChild("Economy"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Camera = require(script.Parent.Parent.Controllers.Camera)
local Store = require(script.Parent.Parent.Controllers.Store)

type BusRow = {
	frame: Frame,
	swatch: Frame,
	swatchStroke: UIStroke,
	glyph: Frame,
	info: Frame,
	actions: Frame,
	name: TextLabel,
	status: TextLabel,
	line: TextLabel,
	assign: Components.Button,
	sell: Components.Button,
}

type Pending = { target: string, token: number }

local ROW_WIDE = 80
local ROW_NARROW = 128
local SWATCH = 44 -- hat rengindeki dairenin çapı
local WIDE_WIDTH = 600 -- liste bundan genişse düğmeler bilginin sağında, darsa altında durur
local CONFIRM_SECONDS = 3
local COMMIT_DELAY = 1.1 -- son "Hat" dokunuşundan sonra bekleme (sn)

local rows: { [string]: BusRow } = {}
local sellConfirm: { [string]: number } = {}
local pending: { [string]: Pending } = {}
local tokenCounter = 0
local wide = false

local listScroll: ScrollingFrame? = nil
local countLabel: TextLabel? = nil
local emptyView: Frame? = nil

local render: (state: Types.PlayerState?) -> ()

-- panel açıksa son durumla yeniden çiz (onay süresi dolunca, seçim değişince)
local function rerender()
	if Router.current() == "fleet" then
		render(Store.get())
	end
end

local function findBus(state: Types.PlayerState, busId: string): Types.BusInfo?
	for _, bus in state.buses do
		if bus.id == busId then
			return bus
		end
	end
	return nil
end

local function targetName(state: Types.PlayerState, target: string): string
	if target == "" then
		return Text.Fleet.garage
	end
	local line = Store.findLine(state, target)
	return if line then Store.lineName(line) else Text.Fleet.noLine
end

local function onCycle(busId: string)
	local state = Store.get()
	if not state then
		return
	end
	local bus = findBus(state, busId)
	if not bus then
		return
	end
	if #state.lines == 0 then
		Router.open("lines", "new") -- hat yok: haritada yeni hat seçimi başlar
		return
	end
	local targets: { string } = {}
	for _, line in state.lines do
		table.insert(targets, line.id)
	end
	table.insert(targets, "")

	local entry = pending[busId]
	local current = if entry then entry.target else (bus.line or "")
	local index = table.find(targets, current) or 0
	local nextTarget = targets[index % #targets + 1]

	tokenCounter += 1
	local token = tokenCounter
	pending[busId] = { target = nextTarget, token = token }
	task.delay(COMMIT_DELAY, function()
		local waiting = pending[busId]
		if not waiting or waiting.token ~= token then
			return -- arada yeniden dokunuldu
		end
		pending[busId] = nil
		local latest = Store.get()
		local latestBus = if latest then findBus(latest, busId) else nil
		if latestBus and (latestBus.line or "") ~= nextTarget then
			Store.send("AssignBus", busId, nextTarget)
		end
		rerender()
	end)
	rerender()
end

local function onSell(busId: string)
	local now = os.clock()
	local deadline = sellConfirm[busId]
	if deadline and now <= deadline then
		sellConfirm[busId] = nil
		pending[busId] = nil
		Store.send("SellBus", busId)
	else
		sellConfirm[busId] = now + CONFIRM_SECONDS
		task.delay(CONFIRM_SECONDS + 0.05, rerender)
	end
	rerender()
end

-- Geniş listede düğmeler bilginin sağında; dar ekranda (telefon) altında, tam genişlikte
local function layoutRow(row: BusRow)
	if wide then
		row.frame.Size = UDim2.new(1, -8, 0, ROW_WIDE)
		row.info.Size = UDim2.new(0.52, -66, 0, 64)
		row.actions.AnchorPoint = Vector2.new(1, 0.5)
		row.actions.Position = UDim2.new(1, -10, 0.5, 0)
		row.actions.Size = UDim2.new(0.48, -16, 0, 46)
	else
		row.frame.Size = UDim2.new(1, -8, 0, ROW_NARROW)
		row.info.Size = UDim2.new(1, -76, 0, 64)
		row.actions.AnchorPoint = Vector2.new(0.5, 1)
		row.actions.Position = UDim2.new(0.5, 0, 1, -8)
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

local function infoLabel(font: Enum.Font, minSize: number, maxSize: number, color: Color3, order: number): TextLabel
	local label = Components.scaledLabel("", font, minSize, maxSize)
	label.TextColor3 = color
	label.Size = UDim2.new(1, 0, 0, maxSize + 5)
	label.LayoutOrder = order
	return label
end

local function makeRow(busId: string, parent: ScrollingFrame): BusRow
	local frame = Components.card("Arac", Theme.Colors.paper)

	-- hat rengindeki daire ve içinde küçük otobüs simgesi
	local swatch = Components.dot(Theme.Colors.cream, SWATCH)
	swatch.Name = "Renk"
	swatch.Position = UDim2.fromOffset(12, 18)
	local swatchStroke = Components.stroke(swatch)
	Components.padding(swatch, 11)
	local glyph = Components.glyph("fleet")
	glyph.Parent = swatch
	swatch.Parent = frame

	local info = Instance.new("Frame")
	info.Name = "Bilgi"
	info.BackgroundTransparency = 1
	info.Position = UDim2.fromOffset(66, 8)
	Components.listLayout(info, Enum.FillDirection.Vertical, 1)
	info.Parent = frame

	local name = infoLabel(Theme.Fonts.title, 12, 18, Theme.Colors.text, 1)
	name.Parent = info
	local status = infoLabel(Theme.Fonts.body, 10, 14, Theme.Colors.textSoft, 2)
	status.Parent = info
	local line = infoLabel(Theme.Fonts.bold, 10, 14, Theme.Colors.text, 3)
	line.Parent = info

	local actions = Instance.new("Frame")
	actions.Name = "Islemler"
	actions.BackgroundTransparency = 1
	local layout = Components.listLayout(actions, Enum.FillDirection.Horizontal, 8)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	actions.Parent = frame

	local assign = Components.button("", "secondary", function()
		onCycle(busId)
	end)
	assign.instance.Name = "HatSec"
	assign.instance.Size = UDim2.new(0.62, -4, 0, 44)
	assign.instance.LayoutOrder = 1
	assign.instance.Parent = actions

	local sell = Components.button(Text.Fleet.sell, "secondary", function()
		onSell(busId)
	end)
	sell.instance.Name = "Sat"
	sell.instance.Size = UDim2.new(0.38, -4, 0, 44)
	sell.instance.LayoutOrder = 2
	sell.instance.Parent = actions

	local row: BusRow = {
		frame = frame,
		swatch = swatch,
		swatchStroke = swatchStroke,
		glyph = glyph,
		info = info,
		actions = actions,
		name = name,
		status = status,
		line = line,
		assign = assign,
		sell = sell,
	}
	layoutRow(row)
	frame.Parent = parent
	return row
end

local function updateRow(row: BusRow, bus: Types.BusInfo, order: number, state: Types.PlayerState)
	local def = Config.busModel(bus.model)
	local modelName = if def then Config.busName(def, Text.lang) else bus.model
	local capacity = if def then def.capacity else 0
	local serial = string.match(bus.id, "%d+") or bus.id
	row.frame.LayoutOrder = order
	row.name.Text = Text.fill(Text.Fleet.name, { name = modelName, id = serial })
	local statusText = Text.BusStatus[bus.status] or Text.Unknown
	local passengers = Text.fill(Text.Fleet.passengers, { n = bus.passengers or 0, max = capacity })
	row.status.Text = `{statusText} · {passengers}`

	-- daire hattın renginde (üstünde okunan simge rengiyle); hatsız araç beyaz dairede soluk simge
	local lineInfo = Store.findLine(state, bus.line)
	if lineInfo then
		local color = Style.lineColorFor(lineInfo.id)
		row.swatch.BackgroundColor3 = color
		row.swatchStroke.Transparency = 1
		Components.paintGlyph(row.glyph, Components.inkOn(color), color)
	else
		row.swatch.BackgroundColor3 = Theme.Colors.cream
		row.swatchStroke.Transparency = 0
		Components.paintGlyph(row.glyph, Theme.Colors.textSoft, Theme.Colors.cream)
	end
	row.line.Text = if lineInfo then Store.lineName(lineInfo) else Text.Fleet.noLine
	row.line.TextColor3 = if lineInfo then Theme.Colors.text else Theme.Colors.textSoft

	local waiting = pending[bus.id]
	if #state.lines == 0 then
		row.assign.setText(Text.Lines.newLine)
		row.assign.setStyle("secondary")
	elseif waiting then
		row.assign.setText(Text.fill(Text.Fleet.pendingButton, { line = targetName(state, waiting.target) }))
		row.assign.setStyle("primary")
	else
		row.assign.setText(Text.fill(Text.Fleet.lineButton, { line = targetName(state, bus.line or "") }))
		row.assign.setStyle("secondary")
	end

	local deadline = sellConfirm[bus.id]
	if deadline and os.clock() <= deadline then
		local refund = Economy.sellValue(Store.RULES, if def then def.price else 0)
		row.sell.setText(Text.fill(Text.Fleet.sellConfirm, { amount = Format.money(refund) }))
		row.sell.setStyle("danger")
	else
		row.sell.setText(Text.Fleet.sell)
		row.sell.setStyle("secondary")
	end
end

render = function(state: Types.PlayerState?)
	local scroll, count, empty = listScroll, countLabel, emptyView
	if not scroll or not count or not empty then
		return
	end
	if not state then
		count.Text = Text.Loading
		empty.Visible = false
		return
	end
	count.Text = Text.fill(Text.Fleet.count, { n = #state.buses, max = state.slots })
	empty.Visible = #state.buses == 0
	local seen: { [string]: boolean } = {}
	for index, bus in state.buses do
		seen[bus.id] = true
		local row = rows[bus.id] or makeRow(bus.id, scroll)
		rows[bus.id] = row
		updateRow(row, bus, index, state)
	end
	for id, row in rows do
		if not seen[id] then
			row.frame:Destroy()
			rows[id] = nil
			sellConfirm[id] = nil
			pending[id] = nil
		end
	end
end

-- Üst satırdaki düğmeler geniş ekranda fazla uzamasın
local function headerLimit(button: TextButton)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(180, 44)
	limit.Parent = button
end

local function build(content: Frame)
	local header = Instance.new("Frame")
	header.Name = "Ust"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, 48)
	header.Parent = content

	local count = Components.label("", Theme.Fonts.bold, 17, Theme.Colors.textSoft)
	count.Position = UDim2.fromOffset(4, 0)
	count.Size = UDim2.new(0.36, -8, 1, 0)
	count.Parent = header

	-- sağda iki düğme: "Garaja git" (kamera) ve "Galeri"
	local buttons = Instance.new("Frame")
	buttons.Name = "Dugmeler"
	buttons.BackgroundTransparency = 1
	buttons.AnchorPoint = Vector2.new(1, 0)
	buttons.Position = UDim2.new(1, -4, 0, 0)
	buttons.Size = UDim2.fromScale(0.64, 1)
	local layout = Components.listLayout(buttons, Enum.FillDirection.Horizontal, 6)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	buttons.Parent = header

	local home = Components.button(Text.GoToGarage, "secondary", function()
		Router.close()
		Camera.home()
	end)
	home.instance.Name = "GarajaGit"
	home.instance.Size = UDim2.new(0.5, -3, 0, 44)
	home.instance.LayoutOrder = 1
	headerLimit(home.instance)
	home.instance.Parent = buttons

	local gallery = Components.button(Text.Bar.gallery, "primary", function()
		Router.open("gallery")
	end)
	gallery.instance.Name = "Galeri"
	gallery.instance.Size = UDim2.new(0.5, -3, 0, 44)
	gallery.instance.LayoutOrder = 2
	headerLimit(gallery.instance)
	gallery.instance.Parent = buttons

	local scroll = Components.scroll(8)
	scroll.Position = UDim2.fromOffset(0, 54)
	scroll.Size = UDim2.new(1, 0, 1, -54)
	scroll.Parent = content

	local empty = Components.emptyState(Text.Fleet.empty, Text.Fleet.toGallery, function()
		Router.open("gallery")
	end)
	empty.Position = UDim2.fromOffset(0, 54)
	empty.Size = UDim2.new(1, 0, 1, -54)
	empty.Visible = false
	empty.Parent = content

	listScroll = scroll
	countLabel = count
	emptyView = empty

	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
	relayout()
end

local function onOpen(_arg: string?) end

local function onClose()
	table.clear(sellConfirm)
end

local panel: Router.Panel = {
	id = "fleet",
	title = Text.Fleet.title,
	icon = Text.Icons.fleet,
	build = build,
	refresh = function(state: Types.PlayerState?)
		render(state)
	end,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
