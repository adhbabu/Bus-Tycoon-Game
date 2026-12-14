--!strict
-- Yönetici paneli: yalnız Studio'da ya da oyunun sahibinde kurulur (Hud, Util/Admin kuralıyla); yetkiyi yine her
-- istekte sunucu denetler (Systems/Cheats). Sunucu komutları: money, maxmoney, level, pass, passes, day, run,
-- rebirth, unlock, world, city <kimlik>, terminal (Terminalim'i sıfırla), reset. "Şehre git…" düğmesi şehir listesini
-- açıp kapar (her başlangıç şehri bir düğme); dünya ve bölge komutları ayrı düğmelerdir (Hemen rebirth, Bütün bölgeleri
-- aç, Dünya Haritası'na git).
-- Gece/gündüz düğmeleri yalnız bu istemcinin ışık görünümünü zorlar (DayNight.setOverride).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cities = require(Shared:WaitForChild("Cities"))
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

-- Bu istemcinin gece/gündüz görünümünü zorlar (nil: otomatik). DayNight bu kapıyı sunmuyorsa sessizce geçer.
local function setNight(value: boolean?)
	local override = (DayNight :: any).setOverride
	if typeof(override) == "function" then
		override(value)
	end
end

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

	for _, amount in { 1e6, 1e9 } do
		add(scroll, nextOrder(), Text.fill(Text.Qa.money, { n = Format.compact(amount) }), "success", function()
			Store.send("Cheat", "money", amount)
		end)
	end
	add(scroll, nextOrder(), Text.Qa.fill, "success", function()
		Store.send("Cheat", "maxmoney")
	end)
	add(scroll, nextOrder(), Text.Qa.levelMax, "primary", function()
		Store.send("Cheat", "level")
	end)
	add(scroll, nextOrder(), Text.Qa.levelMin, "secondary", function()
		Store.send("Cheat", "level", 1)
	end)
	add(scroll, nextOrder(), Text.Qa.allPasses, "primary", function()
		Store.send("Cheat", "passes")
	end)
	for index, pass in Config.GAME_PASSES do
		local label = Text.fill(Text.Qa.pass, { name = Config.passName(pass, Text.lang) })
		add(scroll, nextOrder(), label, "secondary", function()
			Store.send("Cheat", "pass", index)
		end)
	end
	add(scroll, nextOrder(), Text.Qa.nextDay, "secondary", function()
		Store.send("Cheat", "day")
	end)
	add(scroll, nextOrder(), Text.Qa.away, "secondary", function()
		Store.send("Cheat", "away", 2 * 3600)
	end)
	add(scroll, nextOrder(), Text.Qa.boost, "primary", function()
		Store.send("Cheat", "boost", 15)
	end)
	add(scroll, nextOrder(), Text.Qa.boostOff, "secondary", function()
		Store.send("Cheat", "boostoff")
	end)
	add(scroll, nextOrder(), Text.Qa.friends, "secondary", function()
		Store.send("Cheat", "friends")
	end)
	add(scroll, nextOrder(), Text.Qa.quests, "secondary", function()
		Store.send("Cheat", "quests")
	end)
	add(scroll, nextOrder(), Text.Qa.questsDone, "primary", function()
		Store.send("Cheat", "questsdone")
	end)
	add(scroll, nextOrder(), Text.Qa.board, "secondary", function()
		Store.send("Cheat", "board")
	end)
	add(scroll, nextOrder(), Text.Qa.weekReward, "secondary", function()
		Store.send("Cheat", "weekreward", 1)
	end)
	add(scroll, nextOrder(), Text.Qa.codes, "secondary", function()
		Store.send("Cheat", "codes")
	end)
	add(scroll, nextOrder(), Text.Qa.rushNow, "secondary", function()
		Store.send("Cheat", "rush")
	end)
	add(scroll, nextOrder(), Text.Qa.dispatchNow, "secondary", function()
		Store.send("Cheat", "dispatch")
	end)
	add(scroll, nextOrder(), Text.Qa.notifyTest, "secondary", function()
		Store.send("Cheat", "notify")
	end)
	local terminalReset = add(scroll, nextOrder(), Text.Qa.terminalReset, "secondary", function()
		Store.send("Cheat", "terminal")
	end)
	terminalReset.instance.Name = "Admin_Terminal"
	add(scroll, nextOrder(), Text.Qa.rebirthReady, "primary", function()
		Store.send("Cheat", "run")
	end)
	local rebirthNow = add(scroll, nextOrder(), Text.Qa.rebirthNow, "primary", function()
		Store.send("Cheat", "rebirth")
	end)
	rebirthNow.instance.Name = "Admin_Rebirth"
	local unlockAll = add(scroll, nextOrder(), Text.Qa.unlockAll, "primary", function()
		Store.send("Cheat", "unlock")
	end)
	unlockAll.instance.Name = "Admin_Bolgeler"
	local goWorld = add(scroll, nextOrder(), Text.Qa.goWorld, "secondary", function()
		Store.send("Cheat", "world")
	end)
	goWorld.instance.Name = "Admin_Dunya"
	-- şehir listesi: "Şehre git…" açar/kapar; her başlangıç şehri bir düğme (ızgarada hemen altında)
	local cityButtons: { TextButton } = {}
	local goCity = add(scroll, nextOrder(), Text.Qa.goCity, "secondary", function()
		for _, button in cityButtons do
			button.Visible = not button.Visible
		end
	end)
	goCity.instance.Name = "Admin_Sehirler"
	for _, id in Cities.START do
		local label = Text.fill(Text.Qa.goCityItem, { city = Cities.name(id, Text.lang) })
		local button = add(scroll, nextOrder(), label, "ghost", function()
			Store.send("Cheat", "city", id)
		end)
		button.instance.Name = `Admin_Sehir_{id}`
		button.instance.Visible = false
		table.insert(cityButtons, button.instance)
	end
	add(scroll, nextOrder(), Text.Qa.night, "secondary", function()
		setNight(true)
	end)
	add(scroll, nextOrder(), Text.Qa.day, "secondary", function()
		setNight(false)
	end)
	add(scroll, nextOrder(), Text.Qa.auto, "secondary", function()
		setNight(nil)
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
