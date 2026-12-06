--!strict
-- Filo paneli: her araç için model, durum, yolcu, hat. "Hat" düğmesi dokundukça oyuncunun hatları ve "Garaj"
-- arasında döner; son dokunuştan kısa süre sonra seçim AssignBus olarak istenir (ara seçimler sunucuya gitmez).
-- "Sat": ilk dokunuş geri ödemeyi gösterir, ikincisi SellBus ister.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Util"):WaitForChild("Economy"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Store = require(script.Parent.Parent.Controllers.Store)

type BusRow = {
	frame: Frame,
	swatch: Frame,
	name: TextLabel,
	status: TextLabel,
	line: TextLabel,
	assign: Components.Button,
	sell: Components.Button,
}

type Pending = { target: string, token: number }

local ROW_HEIGHT = 80
local CONFIRM_SECONDS = 3
local COMMIT_DELAY = 1.1 -- son "Hat" dokunuşundan sonra bekleme (sn)

local rows: { [string]: BusRow } = {}
local sellConfirm: { [string]: number } = {}
local pending: { [string]: Pending } = {}
local tokenCounter = 0

local listScroll: ScrollingFrame? = nil
local countLabel: TextLabel? = nil
local emptyView: Frame? = nil

local function rerender()
	if Router.current() == "fleet" then
		local state = Store.get()
		local scroll = listScroll
		if scroll then
			-- refresh ile aynı işi yapar (aşağıda tanımlı render'a erişim için Router üzerinden değil doğrudan)
			scroll:SetAttribute("Yenile", os.clock())
		end
		if state then
			Store.changed.fire(state)
		end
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
		Router.open("lines", "new")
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

local function makeRow(busId: string, parent: ScrollingFrame): BusRow
	local frame = Components.card("Arac", Theme.Colors.paper)
	frame.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)

	local swatch = Instance.new("Frame")
	swatch.Name = "Renk"
	swatch.AnchorPoint = Vector2.new(0, 0.5)
	swatch.Position = UDim2.new(0, 10, 0.5, 0)
	swatch.Size = UDim2.fromOffset(46, 46)
	swatch.BorderSizePixel = 0
	Components.corner(swatch, Theme.RADIUS_SMALL)
	Components.stroke(swatch)
	local icon = Components.scaledLabel(Text.Icons.fleet, Theme.Fonts.title, 10, 28)
	icon.TextXAlignment = Enum.TextXAlignment.Center
	icon.Size = UDim2.fromScale(1, 1)
	icon.Parent = swatch
	swatch.Parent = frame

	local info = Instance.new("Frame")
	info.Name = "Bilgi"
	info.BackgroundTransparency = 1
	info.Position = UDim2.fromOffset(66, 6)
	info.Size = UDim2.new(0.52, -66, 1, -12)
	Components.listLayout(info, Enum.FillDirection.Vertical, 1)
	info.Parent = frame

	local name = Components.label("", Theme.Fonts.title, 18, Theme.Colors.text)
	name.Size = UDim2.new(1, 0, 0, 23)
	name.LayoutOrder = 1
	name.Parent = info
	local status = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.textSoft)
	status.Size = UDim2.new(1, 0, 0, 19)
	status.LayoutOrder = 2
	status.Parent = info
	local line = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.money)
	line.Size = UDim2.new(1, 0, 0, 19)
	line.LayoutOrder = 3
	line.Parent = info

	local actions = Instance.new("Frame")
	actions.Name = "Islemler"
	actions.BackgroundTransparency = 1
	actions.AnchorPoint = Vector2.new(1, 0.5)
	actions.Position = UDim2.new(1, -10, 0.5, 0)
	actions.Size = UDim2.new(0.48, -16, 0, 46)
	local layout = Components.listLayout(actions, Enum.FillDirection.Horizontal, 8)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	actions.Parent = frame

	local assign = Components.button("", "secondary", function()
		onCycle(busId)
	end)
	assign.instance.Size = UDim2.new(0.62, -4, 0, 44)
	assign.instance.LayoutOrder = 1
	assign.instance.Parent = actions

	local sell = Components.button(Text.Fleet.sell, "secondary", function()
		onSell(busId)
	end)
	sell.instance.Size = UDim2.new(0.38, -4, 0, 44)
	sell.instance.LayoutOrder = 2
	sell.instance.Parent = actions

	frame.Parent = parent
	return {
		frame = frame,
		swatch = swatch,
		name = name,
		status = status,
		line = line,
		assign = assign,
		sell = sell,
	}
end

local function updateRow(row: BusRow, bus: Types.BusInfo, order: number, state: Types.PlayerState)
	local def = Config.busModel(bus.model)
	local modelName = if def then def.name else bus.model
	local capacity = if def then def.capacity else 0
	local number = string.match(bus.id, "%d+") or bus.id
	row.frame.LayoutOrder = order
	row.swatch.BackgroundColor3 = Theme.hex(if def then def.color else nil, Theme.Colors.gold)
	row.name.Text = Text.fill(Text.Fleet.name, { name = modelName, id = number })
	local statusText = Text.BusStatus[bus.status] or Text.Unknown
	local passengers = Text.fill(Text.Fleet.passengers, { n = bus.passengers or 0, max = capacity })
	row.status.Text = `{statusText} · {passengers}`

	local lineInfo = Store.findLine(state, bus.line)
	row.line.Text = if lineInfo then Store.lineName(lineInfo) else Text.Fleet.noLine
	row.line.TextColor3 = if lineInfo then Theme.Colors.money else Theme.Colors.textSoft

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

local function render(state: Types.PlayerState?)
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

local function build(content: Frame)
	local header = Instance.new("Frame")
	header.Name = "Ust"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, 48)
	header.Parent = content

	local count = Components.label("", Theme.Fonts.bold, 17, Theme.Colors.textSoft)
	count.Position = UDim2.fromOffset(4, 0)
	count.Size = UDim2.new(1, -170, 1, 0)
	count.Parent = header

	local gallery = Components.button(`{Text.Icons.gallery} {Text.Bar.gallery}`, "primary", function()
		Router.open("gallery")
	end)
	gallery.instance.AnchorPoint = Vector2.new(1, 0.5)
	gallery.instance.Position = UDim2.new(1, -4, 0.5, 0)
	gallery.instance.Size = UDim2.fromOffset(150, 44)
	gallery.instance.Parent = header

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
	refresh = render,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
