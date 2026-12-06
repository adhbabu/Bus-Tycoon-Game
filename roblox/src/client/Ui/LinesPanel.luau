--!strict
-- Hatlar paneli. Liste: her hat için duraklar, uzunluk, bilet, araç sayısı, oturum geliri; "Araç ekle" (garajdaki
-- ilk boş aracı atar) ve "Kapat" (ikinci dokunuşla onay). "Yeni hat": mini haritada iki durak seçilir, ruhsat ve
-- tahmini gelir gösterilir, "Hattı aç" CreateLine ister. Tahminler istemcide; asıl hesabı sunucu yapar.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Util"):WaitForChild("Economy"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local RoadGraph = require(Shared:WaitForChild("Util"):WaitForChild("RoadGraph"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local MiniMap = require(script.Parent.MiniMap)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Store = require(script.Parent.Parent.Controllers.Store)

type LineRow = {
	frame: Frame,
	title: TextLabel,
	details: TextLabel,
	stats: TextLabel,
	add: Components.Button,
	close: Components.Button,
}

local CONFIRM_SECONDS = 3
local ROW_HEIGHT = 88

local rows: { [string]: LineRow } = {}
local confirmUntil: { [string]: number } = {}
local mode = "list" -- "list" | "new"

-- liste görünümü
local listView: Frame? = nil
local listScroll: ScrollingFrame? = nil
local countLabel: TextLabel? = nil
local emptyView: Frame? = nil

-- yeni hat görünümü
local newView: Frame? = nil
local map: MiniMap.MiniMap? = nil
local pickA: string? = nil
local pickB: string? = nil
local routeKey = ""
local routePoints: { RoadGraph.Point }? = nil

type NewLabels = {
	step: TextLabel,
	from: TextLabel,
	to: TextLabel,
	length: TextLabel,
	fee: TextLabel,
	fare: TextLabel,
	income: TextLabel,
	reason: TextLabel,
}
local labels: NewLabels? = nil
local openButton: Components.Button? = nil

local refresh: (state: Types.PlayerState?) -> ()

local function rerender()
	if Router.current() == "lines" then
		refresh(Store.get())
	end
end

local function setMode(newMode: string)
	mode = newMode
	local list, create = listView, newView
	if list then
		list.Visible = newMode == "list"
	end
	if create then
		create.Visible = newMode == "new"
	end
	local title = if newMode == "new" then Text.Lines.newTitle else Text.Lines.title
	Router.setTitle(`{Text.Icons.lines} {title}`)
end

-- ---------------------------------------------------------------- liste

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

local function makeRow(lineId: string, parent: ScrollingFrame): LineRow
	local frame = Components.card("Hat", Theme.Colors.paper)
	frame.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)

	local info = Instance.new("Frame")
	info.Name = "Bilgi"
	info.BackgroundTransparency = 1
	info.Position = UDim2.fromOffset(12, 8)
	info.Size = UDim2.new(0.58, -12, 1, -16)
	Components.listLayout(info, Enum.FillDirection.Vertical, 2)
	info.Parent = frame

	local title = Components.label("", Theme.Fonts.title, 19, Theme.Colors.text)
	title.Size = UDim2.new(1, 0, 0, 24)
	title.LayoutOrder = 1
	title.Parent = info
	local details = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.textSoft)
	details.Size = UDim2.new(1, 0, 0, 19)
	details.LayoutOrder = 2
	details.Parent = info
	local stats = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.money)
	stats.Size = UDim2.new(1, 0, 0, 19)
	stats.LayoutOrder = 3
	stats.Parent = info

	local actions = Instance.new("Frame")
	actions.Name = "Islemler"
	actions.BackgroundTransparency = 1
	actions.AnchorPoint = Vector2.new(1, 0.5)
	actions.Position = UDim2.new(1, -10, 0.5, 0)
	actions.Size = UDim2.new(0.42, -14, 0, 46)
	local layout = Components.listLayout(actions, Enum.FillDirection.Horizontal, 8)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	actions.Parent = frame

	local add = Components.button(Text.Lines.addBus, "primary", function()
		onAdd(lineId)
	end)
	add.instance.Size = UDim2.new(0.5, -4, 0, 44)
	add.instance.LayoutOrder = 1
	add.instance.Parent = actions

	local close = Components.button(Text.Lines.close, "secondary", function()
		onDelete(lineId)
	end)
	close.instance.Size = UDim2.new(0.5, -4, 0, 44)
	close.instance.LayoutOrder = 2
	close.instance.Parent = actions

	frame.Parent = parent
	return { frame = frame, title = title, details = details, stats = stats, add = add, close = close }
end

local function updateRow(row: LineRow, line: Types.LineInfo, order: number, hasIdle: boolean)
	local length = line.length or 0
	local fare = Economy.fare(Store.RULES, length)
	row.frame.LayoutOrder = order
	row.title.Text = Text.fill(Text.Lines.route, { a = Store.stopName(line.a), b = Store.stopName(line.b) })
	row.details.Text = Text.fill(Text.Lines.details, { length = Format.thousands(length), fare = Format.money(fare) })
	row.stats.Text = Text.fill(Text.Lines.stats, { buses = line.buses or 0, earned = Format.money(line.earned or 0) })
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
end

local function renderList(state: Types.PlayerState?)
	local scroll, count, empty = listScroll, countLabel, emptyView
	if not scroll or not count or not empty then
		return
	end
	if not state then
		count.Text = Text.Loading
		empty.Visible = false
		return
	end
	count.Text = Text.fill(Text.Lines.count, { n = #state.lines, max = Config.MAX_LINES })
	empty.Visible = #state.lines == 0
	local hasIdle = Store.idleBus(state) ~= nil
	local seen: { [string]: boolean } = {}
	for index, line in state.lines do
		seen[line.id] = true
		local row = rows[line.id] or makeRow(line.id, scroll)
		rows[line.id] = row
		updateRow(row, line, index, hasIdle)
	end
	for id, row in rows do
		if not seen[id] then
			row.frame:Destroy()
			rows[id] = nil
			confirmUntil[id] = nil
		end
	end
end

local function buildList(content: Frame)
	local view = Instance.new("Frame")
	view.Name = "Liste"
	view.BackgroundTransparency = 1
	view.Size = UDim2.fromScale(1, 1)

	local header = Instance.new("Frame")
	header.Name = "Ust"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, 48)
	header.Parent = view

	local count = Components.label("", Theme.Fonts.bold, 17, Theme.Colors.textSoft)
	count.Position = UDim2.fromOffset(4, 0)
	count.Size = UDim2.new(1, -180, 1, 0)
	count.Parent = header

	local create = Components.button(Text.Lines.newLine, "primary", function()
		Router.open("lines", "new")
	end)
	create.instance.AnchorPoint = Vector2.new(1, 0.5)
	create.instance.Position = UDim2.new(1, -4, 0.5, 0)
	create.instance.Size = UDim2.fromOffset(164, 44)
	create.instance.Parent = header

	local scroll = Components.scroll(8)
	scroll.Position = UDim2.fromOffset(0, 54)
	scroll.Size = UDim2.new(1, 0, 1, -54)
	scroll.Parent = view

	local empty = Components.emptyState(Text.Lines.empty, Text.Lines.newLine, function()
		Router.open("lines", "new")
	end)
	empty.Position = UDim2.fromOffset(0, 54)
	empty.Size = UDim2.new(1, 0, 1, -54)
	empty.Visible = false
	empty.Parent = view

	view.Parent = content
	listView = view
	listScroll = scroll
	countLabel = count
	emptyView = empty
end

-- ---------------------------------------------------------------- yeni hat

local function onStopTap(stopId: string)
	if stopId == pickA then
		pickA, pickB = pickB, nil
	elseif stopId == pickB then
		pickB = nil
	elseif not pickA then
		pickA = stopId
	else
		pickB = stopId
	end
	rerender()
end

local function lineExists(state: Types.PlayerState, a: string, b: string): boolean
	for _, line in state.lines do
		if (line.a == a and line.b == b) or (line.a == b and line.b == a) then
			return true
		end
	end
	return false
end

local function renderNew(state: Types.PlayerState?)
	local minimap, texts, button = map, labels, openButton
	if not minimap or not texts or not button then
		return
	end
	if state then
		minimap.setGarage(state.garageIndex)
	end
	minimap.setSelection(pickA, pickB)

	texts.step.Text = if not pickA then Text.Lines.pickA elseif not pickB then Text.Lines.pickB else Text.Lines.ready
	local nameA = if pickA then Store.stopName(pickA) else Text.Lines.none
	local nameB = if pickB then Store.stopName(pickB) else Text.Lines.none
	texts.from.Text = `{Text.Lines.from}: {nameA}`
	texts.to.Text = `{Text.Lines.to}: {nameB}`

	-- yol ve tahminler (aynı seçimde yeniden hesaplanmaz)
	local a, b = pickA, pickB
	local key = if a and b then `{a}>{b}` else ""
	if key ~= routeKey then
		routeKey = key
		routePoints = if a and b then Store.routePoints(a, b) else nil
	end
	local points = routePoints
	minimap.setRoute(points)

	local fee: number? = nil
	if points then
		local length = RoadGraph.length(points)
		local fare = Economy.fare(Store.RULES, length)
		local dolmus = Config.busModel("dolmus")
		local capacity = if dolmus then dolmus.capacity else 12
		local multiplier = if state then state.multiplier else 1
		local income = Economy.tripIncome(Store.RULES, length, capacity, multiplier)
		fee = Economy.lineFee(Store.RULES, length)
		texts.length.Text = Text.fill(Text.Lines.length, { n = Format.thousands(length) })
		texts.fee.Text = Text.fill(Text.Lines.fee, { fee = Format.money(fee or 0) })
		texts.fare.Text = Text.fill(Text.Lines.fare, { fare = Format.money(fare) })
		texts.income.Text = Text.fill(Text.Lines.income, { income = Format.money(income) })
	else
		texts.length.Text = Text.fill(Text.Lines.length, { n = Text.Lines.none })
		texts.fee.Text = Text.fill(Text.Lines.fee, { fee = Text.Lines.none })
		texts.fare.Text = Text.fill(Text.Lines.fare, { fare = Text.Lines.none })
		texts.income.Text = Text.fill(Text.Lines.income, { income = Text.Lines.none })
	end

	local reason: string? = nil
	if not state then
		reason = Text.Loading
	elseif #state.lines >= Config.MAX_LINES then
		reason = Text.fill(Text.Lines.tooMany, { max = Config.MAX_LINES })
	elseif a and b then
		if lineExists(state, a, b) then
			reason = Text.Lines.exists
		elseif not points then
			reason = Text.Lines.noPath
		elseif fee and state.money < fee then
			reason = Text.Lines.noMoney
		end
	end
	texts.reason.Text = reason or ""
	texts.reason.Visible = reason ~= nil
	button.setEnabled(a ~= nil and b ~= nil and reason == nil)
end

local function infoLabel(text: string, font: Enum.Font, size: number, color: Color3, order: number, parent: Instance)
	local label = Components.label(text, font, size, color)
	label.Size = UDim2.new(1, -8, 0, size + 6)
	label.LayoutOrder = order
	label.Parent = parent
	return label
end

local function buildNew(content: Frame)
	local view = Instance.new("Frame")
	view.Name = "YeniHat"
	view.BackgroundTransparency = 1
	view.Size = UDim2.fromScale(1, 1)
	view.Visible = false

	local holder = Instance.new("Frame")
	holder.Name = "HaritaKutusu"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(0.6, 1)
	holder.Parent = view

	local minimap = MiniMap.new(onStopTap)
	minimap.frame.Parent = holder

	local info = Components.scroll(4)
	info.Name = "Bilgi"
	info.Parent = view

	local soft, text = Theme.Colors.textSoft, Theme.Colors.text
	local texts: NewLabels = {
		step = infoLabel("", Theme.Fonts.title, 18, text, 1, info),
		from = infoLabel("", Theme.Fonts.bold, 16, text, 2, info),
		to = infoLabel("", Theme.Fonts.bold, 16, text, 3, info),
		length = infoLabel("", Theme.Fonts.body, 15, soft, 4, info),
		fee = infoLabel("", Theme.Fonts.bold, 16, Theme.Colors.danger, 5, info),
		fare = infoLabel("", Theme.Fonts.body, 15, soft, 6, info),
		income = infoLabel("", Theme.Fonts.bold, 16, Theme.Colors.money, 7, info),
		reason = infoLabel("", Theme.Fonts.bold, 15, Theme.Colors.danger, 8, info),
	}

	local create = Components.button(Text.Lines.open, "primary", function()
		local a, b = pickA, pickB
		if a and b then
			Store.send("CreateLine", a, b)
			pickA, pickB = nil, nil
			setMode("list")
			rerender()
		end
	end)
	create.instance.Size = UDim2.new(1, -8, 0, 46)
	create.instance.LayoutOrder = 9
	create.instance.Parent = info

	local back = Components.button(Text.Lines.back, "ghost", function()
		pickA, pickB = nil, nil
		setMode("list")
		rerender()
	end)
	back.instance.Size = UDim2.new(1, -8, 0, 44)
	back.instance.LayoutOrder = 10
	back.instance.Parent = info

	-- yatay ekranda harita solda, dikeyde üstte
	local function relayout()
		local size = view.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then
			return
		end
		if size.X >= size.Y * 1.25 then
			local side = math.min(size.Y, size.X * 0.6)
			holder.Position = UDim2.fromOffset(0, 0)
			holder.Size = UDim2.fromOffset(side, side)
			info.Position = UDim2.fromOffset(side + 12, 0)
			info.Size = UDim2.new(1, -(side + 12), 1, 0)
		else
			local side = math.min(size.X, size.Y * 0.62)
			holder.Position = UDim2.new(0.5, -side / 2, 0, 0)
			holder.Size = UDim2.fromOffset(side, side)
			info.Position = UDim2.fromOffset(0, side + 8)
			info.Size = UDim2.new(1, 0, 1, -(side + 8))
		end
	end
	view:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)

	view.Parent = content
	relayout()
	newView = view
	map = minimap
	labels = texts
	openButton = create
end

-- ---------------------------------------------------------------- panel

local function build(content: Frame)
	buildList(content)
	buildNew(content)
end

refresh = function(state: Types.PlayerState?)
	if mode == "new" then
		renderNew(state)
	else
		renderList(state)
	end
end

local function onOpen(arg: string?)
	if arg == "new" then
		pickA, pickB = nil, nil
		setMode("new")
	else
		setMode("list")
	end
end

local function onClose()
	table.clear(confirmUntil)
end

local panel: Router.Panel = {
	id = "lines",
	title = Text.Lines.title,
	icon = Text.Icons.lines,
	build = build,
	refresh = function(state: Types.PlayerState?)
		refresh(state)
	end,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
