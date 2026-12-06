--!strict
-- Gizli QA paneli (yalnız Studio'da görünür; yetkiyi yine sunucu denetler). Sunucu komutları: money, level,
-- pass, reset. Gece/gündüz düğmeleri yalnız bu istemcinin ışık görünümünü zorlar (DayNight.setOverride).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local DayNight = require(script.Parent.Parent.Controllers.DayNight)
local Store = require(script.Parent.Parent.Controllers.Store)

local CONFIRM_SECONDS = 3

local resetButton: Components.Button? = nil
local resetDeadline = 0

local function add(parent: Instance, order: number, text: string, style: Components.ButtonStyle, onClick: () -> ())
	local button = Components.button(text, style, onClick)
	button.instance.LayoutOrder = order
	button.instance.Parent = parent
	return button
end

local function build(content: Frame)
	local scroll, listLayout = Components.scroll(0)
	listLayout:Destroy()
	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.CellPadding = UDim2.fromOffset(8, 8)
	grid.CellSize = UDim2.new(0.5, -8, 0, 46)
	grid.Parent = scroll

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	for _, amount in { 10000, 1000000 } do
		add(scroll, nextOrder(), Text.fill(Text.Qa.money, { n = Format.compact(amount) }), "success", function()
			Store.send("Cheat", "money", amount)
		end)
	end
	add(scroll, nextOrder(), Text.Qa.levelMax, "primary", function()
		Store.send("Cheat", "level")
	end)
	add(scroll, nextOrder(), Text.Qa.levelMin, "secondary", function()
		Store.send("Cheat", "level", 1)
	end)
	for index, pass in Config.GAME_PASSES do
		add(scroll, nextOrder(), Text.fill(Text.Qa.pass, { name = pass.name }), "secondary", function()
			Store.send("Cheat", "pass", index)
		end)
	end
	add(scroll, nextOrder(), Text.Qa.night, "secondary", function()
		DayNight.setOverride(true)
	end)
	add(scroll, nextOrder(), Text.Qa.day, "secondary", function()
		DayNight.setOverride(false)
	end)
	add(scroll, nextOrder(), Text.Qa.auto, "secondary", function()
		DayNight.setOverride(nil)
	end)

	local reset: Components.Button
	reset = add(scroll, nextOrder(), Text.Qa.reset, "danger", function()
		local now = os.clock()
		if now <= resetDeadline then
			resetDeadline = 0
			reset.setText(Text.Qa.reset)
			Store.send("Cheat", "reset")
		else
			resetDeadline = now + CONFIRM_SECONDS
			reset.setText(Text.Qa.resetConfirm)
			task.delay(CONFIRM_SECONDS, function()
				if os.clock() >= resetDeadline then
					reset.setText(Text.Qa.reset)
				end
			end)
		end
	end)
	resetButton = reset

	local note = Components.label(Text.Qa.note, Theme.Fonts.body, 14, Theme.Colors.textSoft)
	note.TextWrapped = true
	note.TextTruncate = Enum.TextTruncate.None
	note.LayoutOrder = nextOrder()
	note.Parent = scroll

	scroll.Parent = content
end

local function refresh(_state: Types.PlayerState?) end

local function onOpen(_arg: string?) end

local function onClose()
	resetDeadline = 0
	local button = resetButton
	if button then
		button.setText(Text.Qa.reset)
	end
end

local panel: Router.Panel = {
	id = "qa",
	title = Text.Qa.title,
	icon = Text.Icons.qa,
	build = build,
	refresh = refresh,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
