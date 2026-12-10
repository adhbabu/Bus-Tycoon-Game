--!strict
-- Garaj paneli: seviye, dolu/toplam park yeri, büyütme düğmesi (UpgradeGarage), "Garaja git" (kamerayı garaja
-- götürür) ve filo/galeri kısayolları.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Camera = require(script.Parent.Parent.Controllers.Camera)
local Store = require(script.Parent.Parent.Controllers.Store)

type Widgets = {
	header: TextLabel,
	level: TextLabel,
	slots: TextLabel,
	bar: Components.Progress,
	nextLevel: TextLabel,
	upgrade: Components.Button,
	passHint: Frame,
}

local widgets: Widgets? = nil

local function line(text: string, font: Enum.Font, size: number, color: Color3, order: number, parent: Instance)
	local label = Components.label(text, font, size, color)
	label.Size = UDim2.new(1, -8, 0, size + 8)
	label.LayoutOrder = order
	label.Parent = parent
	return label
end

local function build(content: Frame)
	local scroll = Components.scroll(8)
	scroll.Parent = content

	local card = Components.card("GarajKarti", Theme.Colors.paper)
	card.Size = UDim2.new(1, -8, 0, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.LayoutOrder = 1
	Components.padding(card, 14)
	Components.listLayout(card, Enum.FillDirection.Vertical, 6)
	card.Parent = scroll

	local header = line("", Theme.Fonts.title, 26, Theme.Colors.text, 1, card)
	local level = line("", Theme.Fonts.bold, 18, Theme.Colors.textSoft, 2, card)
	local slots = line("", Theme.Fonts.bold, 18, Theme.Colors.text, 3, card)

	local bar = Components.progress(Theme.Colors.gold)
	bar.instance.Size = UDim2.new(1, -8, 0, 16)
	bar.instance.LayoutOrder = 4
	bar.instance.Parent = card

	local nextLevel = line("", Theme.Fonts.body, 16, Theme.Colors.textSoft, 5, card)

	local upgrade = Components.button(Text.Garage.upgrade, "primary", function()
		Store.send("UpgradeGarage")
	end)
	upgrade.instance.Size = UDim2.new(1, -8, 0, 52)
	upgrade.instance.LayoutOrder = 6
	upgrade.instance.Parent = card

	-- kamerayı garaja götürür (panel kapanır: harita görünsün)
	local home = Components.button(`{Text.Icons.home} {Text.GoToGarage}`, "secondary", function()
		Router.close()
		Camera.home()
	end)
	home.instance.Name = "GarajaGit"
	home.instance.Size = UDim2.new(1, -8, 0, 46)
	home.instance.LayoutOrder = 2
	home.instance.Parent = scroll

	-- kısayollar
	local shortcuts = Instance.new("Frame")
	shortcuts.Name = "Kisayollar"
	shortcuts.BackgroundTransparency = 1
	shortcuts.Size = UDim2.new(1, -8, 0, 46)
	shortcuts.LayoutOrder = 3
	local layout = Components.listLayout(shortcuts, Enum.FillDirection.Horizontal, 10)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	shortcuts.Parent = scroll

	local fleet = Components.button(`{Text.Icons.fleet} {Text.Garage.fleet}`, "secondary", function()
		Router.open("fleet")
	end)
	fleet.instance.Size = UDim2.new(0.5, -5, 1, 0)
	fleet.instance.LayoutOrder = 1
	fleet.instance.Parent = shortcuts

	local gallery = Components.button(`{Text.Icons.gallery} {Text.Garage.gallery}`, "secondary", function()
		Router.open("gallery")
	end)
	gallery.instance.Size = UDim2.new(0.5, -5, 1, 0)
	gallery.instance.LayoutOrder = 2
	gallery.instance.Parent = shortcuts

	-- Büyük Garaj geçişi önerisi (sahip değilse)
	local passHint = Components.card("GecisOnerisi", Theme.Colors.cream)
	passHint.Size = UDim2.new(1, -8, 0, 60)
	passHint.LayoutOrder = 4
	passHint.Visible = false
	local bonus = Text.fill(Text.Garage.bigGarageHint, { n = Config.BIG_GARAGE_BONUS })
	local hintText = Components.label(`🏗️ {bonus}`, Theme.Fonts.bold, 15, Theme.Colors.text)
	hintText.TextWrapped = true
	hintText.TextTruncate = Enum.TextTruncate.None
	hintText.Position = UDim2.fromOffset(12, 0)
	hintText.Size = UDim2.new(1, -150, 1, 0)
	hintText.Parent = passHint
	local storeButton = Components.button(`{Text.Icons.passes} {Text.Garage.store}`, "primary", function()
		Router.open("passes")
	end)
	storeButton.instance.AnchorPoint = Vector2.new(1, 0.5)
	storeButton.instance.Position = UDim2.new(1, -8, 0.5, 0)
	storeButton.instance.Size = UDim2.fromOffset(128, 44)
	storeButton.instance.Parent = passHint
	passHint.Parent = scroll

	widgets = {
		header = header,
		level = level,
		slots = slots,
		bar = bar,
		nextLevel = nextLevel,
		upgrade = upgrade,
		passHint = passHint,
	}
end

local function refresh(state: Types.PlayerState?)
	local w = widgets
	if not w then
		return
	end
	if not state then
		w.header.Text = `{Text.Icons.garage} {Text.Loading}`
		w.level.Text = ""
		w.slots.Text = ""
		w.nextLevel.Text = ""
		w.bar.set(0)
		w.upgrade.setText(Text.Loading)
		w.upgrade.setEnabled(false)
		w.passHint.Visible = false
		return
	end

	local garageName = if state.garageIndex > 0
		then Text.fill(Text.Garage.header, { index = state.garageIndex })
		else Text.Garage.noGarage
	w.header.Text = `{Text.Icons.garage} {garageName}`
	w.level.Text = Text.fill(Text.Garage.level, { level = state.garageLevel })
	local used = #state.buses
	w.slots.Text = Text.fill(Text.Garage.slots, { used = used, total = state.slots })
	w.bar.set(if state.slots > 0 then used / state.slots else 0)

	local bigGarage = Store.ownsPass(state, "bigGarage")
	local nextDef = Config.GARAGE_LEVELS[state.garageLevel + 1]
	local cost = state.nextUpgradeCost
	if nextDef and cost then
		local nextSlots = nextDef.slots + (if bigGarage then Config.BIG_GARAGE_BONUS else 0)
		w.nextLevel.Text = Text.fill(Text.Garage.nextLevel, { slots = nextSlots })
		if state.money >= cost then
			w.upgrade.setText(Text.fill(Text.Garage.upgrade, { cost = Format.money(cost) }))
			w.upgrade.setEnabled(true)
		else
			w.upgrade.setText(`{Text.Garage.noMoney} · {Format.money(cost)}`)
			w.upgrade.setEnabled(false)
		end
	else
		w.nextLevel.Text = ""
		w.upgrade.setText(Text.Garage.maxed)
		w.upgrade.setEnabled(false)
	end
	w.passHint.Visible = not bigGarage
end

local function onOpen(_arg: string?) end

local function onClose() end

local panel: Router.Panel = {
	id = "garage",
	title = Text.Garage.title,
	icon = Text.Icons.garage,
	build = build,
	refresh = refresh,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
