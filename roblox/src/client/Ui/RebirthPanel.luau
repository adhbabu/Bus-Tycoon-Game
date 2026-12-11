--!strict
-- Rebirth paneli: kalıcı gelir çarpanı (şimdiki → rebirth sonrası), bu turun kazancının eşiğe ilerlemesi, rebirth'in
-- açacağı yer (küçük dünya kartında açık bölgeler yeşil, açılacak ya da seçilebilecekler mercan: ilk rebirth "Avrupa
-- haritası açılır", sonrakiler "Yeni bölge seç"), sıfırlananlar ve kalanlar, iki adımlı onaylı "Rebirth yap" düğmesi (ilk dokunuş "Emin misin?", birkaç
-- saniye içinde ikinci dokunuş isteği yollar). Eşiği, çarpanı ve sıfırlamayı sunucu belirler (Systems/Progress);
-- istemci yalnız ister. Rebirth olunca panel kapanır ve seçim kartı açılır (Ui/CityScreen).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cities = require(Shared:WaitForChild("Cities"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local RegionMap = require(script.Parent.RegionMap)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Store = require(script.Parent.Parent.Controllers.Store)

type Widgets = {
	multiplier: TextLabel,
	count: TextLabel,
	progressLabel: TextLabel,
	bar: Components.Progress,
	status: TextLabel,
	unlock: TextLabel,
	unlockHint: TextLabel,
	map: RegionMap.Map,
	button: Components.Button,
}

local PAD = 14
local CONFIRM_SECONDS = 4
local BUTTON_HEIGHT = 48
local MAP_WIDTH = 132
local MAP_HEIGHT = 58

local widgets: Widgets? = nil
local confirmUntil = 0

-- Seçilebilecek bölgelerin adları: "Doğu Avrupa, Çin, Japonya"
local function regionNames(ids: { string }): string
	local names: { string } = {}
	for _, id in ids do
		table.insert(names, Cities.regionName(id, Text.lang))
	end
	return table.concat(names, ", ")
end

-- İç kutu: zemin koyu krem, başlık ve sarılan açıklama
local function box(name: string, order: number, height: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = Theme.Colors.creamDark
	frame.BorderSizePixel = 0
	frame.Size = UDim2.new(1, -8, 0, height)
	frame.LayoutOrder = order
	Components.corner(frame, Theme.RADIUS)
	return frame
end

local function wrapped(text: string, font: Enum.Font, size: number, color: Color3): TextLabel
	local label = Components.label(text, font, size, color)
	label.TextWrapped = true
	label.TextTruncate = Enum.TextTruncate.None
	label.TextYAlignment = Enum.TextYAlignment.Top
	return label
end

local function infoBox(name: string, order: number, title: string, body: string): Frame
	local frame = box(name, order, 86)
	local heading = Components.label(title, Theme.Fonts.title, 16, Theme.Colors.text)
	heading.Position = UDim2.fromOffset(PAD, 10)
	heading.Size = UDim2.new(1, -PAD * 2, 0, 20)
	heading.Parent = frame
	local text = wrapped(body, Theme.Fonts.body, 14, Theme.Colors.textSoft)
	text.Name = "Aciklama"
	text.Position = UDim2.fromOffset(PAD, 34)
	text.Size = UDim2.new(1, -PAD * 2, 1, -42)
	text.Parent = frame
	return frame
end

local function resetConfirm()
	confirmUntil = 0
	local w = widgets
	if w then
		w.button.setText(Text.Rebirth.button)
		w.button.setStyle("rebirth")
	end
end

local function onRebirth()
	local w = widgets
	local state = Store.get()
	if not w or not state or not state.rebirth.ready or not Store.playing(state) then
		return
	end
	local now = os.clock()
	if now <= confirmUntil then
		resetConfirm()
		Store.send("Rebirth")
		return
	end
	confirmUntil = now + CONFIRM_SECONDS
	w.button.setText(Text.Rebirth.confirm)
	w.button.setStyle("danger")
	task.delay(CONFIRM_SECONDS, function()
		if confirmUntil > 0 and os.clock() >= confirmUntil then
			resetConfirm()
		end
	end)
end

local function build(content: Frame)
	local scroll = Components.scroll(10)
	scroll.Parent = content

	-- çarpan kutusu
	local head = box("Carpan", 1, 74)
	local multiplier = Components.label("", Theme.Fonts.title, 22, Theme.Colors.text)
	multiplier.Name = "Carpan"
	multiplier.Position = UDim2.fromOffset(PAD, 10)
	multiplier.Size = UDim2.new(1, -PAD * 2, 0, 30)
	multiplier.Parent = head
	local count = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.textSoft)
	count.Name = "Sayi"
	count.Position = UDim2.fromOffset(PAD, 44)
	count.Size = UDim2.new(1, -PAD * 2, 0, 20)
	count.Parent = head
	head.Parent = scroll

	-- ilerleme kutusu
	local progress = box("Ilerleme", 2, 84)
	local progressLabel = Components.label("", Theme.Fonts.bold, 15, Theme.Colors.text)
	progressLabel.Name = "Kazanc"
	progressLabel.Position = UDim2.fromOffset(PAD, 10)
	progressLabel.Size = UDim2.new(1, -PAD * 2, 0, 22)
	progressLabel.Parent = progress
	local bar = Components.progress(Theme.Colors.rebirth)
	bar.instance.Position = UDim2.fromOffset(PAD, 40)
	bar.instance.Size = UDim2.new(1, -PAD * 2, 0, 10)
	bar.instance.Parent = progress
	local status = Components.label("", Theme.Fonts.body, 14, Theme.Colors.textSoft)
	status.Name = "Durum"
	status.Position = UDim2.fromOffset(PAD, 58)
	status.Size = UDim2.new(1, -PAD * 2, 0, 18)
	status.Parent = progress
	progress.Parent = scroll

	-- rebirth'in açacağı yer: küçük dünya kartı, başlık ve açıklama
	local world = box("Dunya", 3, MAP_HEIGHT + 24)
	local map = RegionMap.new("Harita", MAP_WIDTH, MAP_HEIGHT)
	map.frame.Position = UDim2.fromOffset(10, 12)
	map.frame.Parent = world
	local left = MAP_WIDTH + 22
	local unlock = Components.scaledLabel("", Theme.Fonts.title, 12, 16)
	unlock.Name = "Bolge"
	unlock.TextColor3 = Theme.Colors.text
	unlock.Position = UDim2.fromOffset(left, 10)
	unlock.Size = UDim2.new(1, -(left + PAD), 0, 22)
	unlock.Parent = world
	local unlockHint = wrapped("", Theme.Fonts.body, 13, Theme.Colors.textSoft)
	unlockHint.Name = "BolgeAciklama"
	unlockHint.Position = UDim2.fromOffset(left, 34)
	unlockHint.Size = UDim2.new(1, -(left + PAD), 1, -40)
	unlockHint.Parent = world
	world.Parent = scroll

	infoBox("Sifirlananlar", 4, Text.Rebirth.resetsTitle, Text.Rebirth.resets).Parent = scroll
	infoBox("Kalanlar", 5, Text.Rebirth.keepsTitle, Text.Rebirth.keeps).Parent = scroll

	local button = Components.button(Text.Rebirth.button, "rebirth", onRebirth)
	button.instance.Name = "RebirthYap"
	button.instance.Size = UDim2.new(1, -8, 0, BUTTON_HEIGHT)
	button.instance.LayoutOrder = 6
	button.instance.Parent = scroll

	widgets = {
		multiplier = multiplier,
		count = count,
		progressLabel = progressLabel,
		bar = bar,
		status = status,
		unlock = unlock,
		unlockHint = unlockHint,
		map = map,
		button = button,
	}
end

local function refresh(state: Types.PlayerState?)
	local w = widgets
	if not w or not state then
		return
	end
	local info = state.rebirth
	w.multiplier.Text = Text.fill(
		Text.Rebirth.multiplier,
		{ now = Format.decimal(info.multiplier), next = Format.decimal(info.nextMultiplier) }
	)
	w.count.Text = Text.fill(Text.Rebirth.count, { n = info.count })
	w.progressLabel.Text = Text.fill(
		Text.Rebirth.progress,
		{ earned = Format.money(math.min(info.earned, info.required)), need = Format.money(info.required) }
	)
	w.bar.set(if info.required > 0 then info.earned / info.required else 1)
	if info.ready then
		w.status.Text = Text.Rebirth.ready
		w.status.TextColor3 = Theme.Colors.money
	else
		w.status.Text = Text.fill(Text.Rebirth.left, { left = Format.money(math.max(info.required - info.earned, 0)) })
		w.status.TextColor3 = Theme.Colors.textSoft
	end
	local states: { [string]: RegionMap.State } = {}
	for _, id in info.regions do
		states[id] = "open"
	end
	if info.nextRegion ~= "" then
		states[info.nextRegion] = "focus"
		w.unlock.Text = Text.fill(Text.Rebirth.unlock, { region = Cities.regionName(info.nextRegion, Text.lang) })
		w.unlockHint.Text = Text.Rebirth.unlockHint
	elseif #info.regionChoices > 0 then
		for _, id in info.regionChoices do
			states[id] = "focus"
		end
		w.unlock.Text = Text.Rebirth.unlockPick
		w.unlockHint.Text = Text.fill(Text.Rebirth.unlockPickHint, { regions = regionNames(info.regionChoices) })
	else
		w.unlock.Text = Text.Rebirth.mapTitle
		w.unlockHint.Text = Text.Rebirth.unlockNone
	end
	w.map.paint(states)
	local enabled = info.ready and Store.playing(state)
	w.button.setEnabled(enabled)
	if not enabled then
		confirmUntil = 0
		w.button.setStyle("rebirth")
		w.button.setText(if info.ready then Text.Rebirth.button else Text.Rebirth.locked)
	elseif confirmUntil == 0 then
		w.button.setText(Text.Rebirth.button)
	end
end

local panel: Router.Panel = {
	id = "rebirth",
	title = Text.Rebirth.title,
	icon = Text.Icons.rebirth,
	build = build,
	refresh = refresh,
	onOpen = function(_arg: string?)
		resetConfirm()
	end,
	onClose = function()
		resetConfirm()
	end,
}

return panel
