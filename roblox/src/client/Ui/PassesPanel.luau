--!strict
-- Mağaza: Config.GAME_PASSES kartları. Sahipse "Sahipsin ✓"; id 0 ise "Yakında"; değilse Robux satın alma
-- penceresi açılır. Geçişi sunucu doğrular ve yeni State yollar (istemci yalnız pencereyi açar).
-- Kartlar sade: geçişin simgesi açık renkli bir dairede, yanında ad, açıklama ve fiyat.
-- Geçişlerin altında aynı biçimde grup kartı ("Grubumuza katıl: +%5 gelir"): yalnız grup ayarlıyken (State.group.id > 0)
-- görünür. "Katıl" Roblox'un grup penceresini açar (GroupService:PromptJoinAsync), sonra sunucudan üyeliği yeniden
-- sormasını ister (CheckGroup); bonusu yalnız sunucu verir. Üyeyse düğme "Üyesin ✓".

local GroupService = game:GetService("GroupService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Store = require(script.Parent.Parent.Controllers.Store)

type PassCard = {
	pass: Config.GamePass,
	price: TextLabel,
	button: Components.Button,
}

local CARD_HEIGHT = 96

type GroupCard = {
	frame: Frame,
	description: TextLabel,
	bonus: TextLabel,
	button: Components.Button,
}

local cards: { PassCard } = {}
local groupCard: GroupCard? = nil
local joining = false
local prices: { [number]: number } = {}
local fetching: { [number]: boolean } = {}

local function onBuy(pass: Config.GamePass)
	if pass.id <= 0 or Store.ownsPass(Store.get(), pass.key) then
		return
	end
	MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, pass.id)
end

-- Robux fiyatını bir kez sorar (ağ isteği: ayrı iş parçacığında, hatada sessiz)
local function fetchPrice(card: PassCard)
	local id = card.pass.id
	if id <= 0 or prices[id] or fetching[id] then
		return
	end
	fetching[id] = true
	task.spawn(function()
		local ok, info = pcall(function(): any
			return MarketplaceService:GetProductInfo(id, Enum.InfoType.GamePass)
		end)
		if ok and typeof(info) == "table" and typeof(info.PriceInRobux) == "number" then
			prices[id] = info.PriceInRobux
			card.price.Text = Text.fill(Text.Passes.price, { price = Format.thousands(info.PriceInRobux) })
			card.price.Visible = true
		end
	end)
end

local function makeCard(pass: Config.GamePass, order: number, parent: ScrollingFrame): PassCard
	local frame = Components.card(pass.key, Theme.Colors.paper)
	frame.Size = UDim2.new(1, -8, 0, CARD_HEIGHT)
	frame.LayoutOrder = order

	local icon = Components.scaledLabel(pass.icon, Theme.Fonts.title, 16, 44)
	icon.TextXAlignment = Enum.TextXAlignment.Center
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, 10, 0.5, 0)
	icon.Size = UDim2.fromOffset(56, 56)
	icon.BackgroundTransparency = 0
	icon.BackgroundColor3 = Theme.Colors.creamDark
	Components.corner(icon, UDim.new(1, 0))
	Components.padding(icon, 10)
	icon.Parent = frame

	local info = Instance.new("Frame")
	info.Name = "Bilgi"
	info.BackgroundTransparency = 1
	info.Position = UDim2.fromOffset(78, 8)
	info.Size = UDim2.new(1, -78 - 160, 1, -16)
	Components.listLayout(info, Enum.FillDirection.Vertical, 2)
	info.Parent = frame

	local name = Components.label(Config.passName(pass, Text.lang), Theme.Fonts.title, 18, Theme.Colors.text)
	name.Size = UDim2.new(1, 0, 0, 24)
	name.LayoutOrder = 1
	name.Parent = info

	local description =
		Components.label(Config.passDescription(pass, Text.lang), Theme.Fonts.body, 14, Theme.Colors.textSoft)
	description.TextWrapped = true
	description.TextTruncate = Enum.TextTruncate.None
	description.TextYAlignment = Enum.TextYAlignment.Top
	description.Size = UDim2.new(1, 0, 0, 34)
	description.LayoutOrder = 2
	description.Parent = info

	local price = Components.label("", Theme.Fonts.title, 14, Theme.Colors.money)
	price.Size = UDim2.new(1, 0, 0, 18)
	price.LayoutOrder = 3
	price.Visible = false
	price.Parent = info

	local button = Components.button(Text.Passes.buy, "primary", function()
		onBuy(pass)
	end)
	button.instance.AnchorPoint = Vector2.new(1, 0.5)
	button.instance.Position = UDim2.new(1, -10, 0.5, 0)
	button.instance.Size = UDim2.fromOffset(140, 46)
	button.instance.Parent = frame

	frame.Parent = parent
	return { pass = pass, price = price, button = button }
end

-- Grup kartı: "Katıl" → Roblox'un grup penceresi (yoksa ya da hata verirse sessiz), ardından sunucu yeniden sorar
local function onJoin()
	local state = Store.get()
	if not state or state.group.id <= 0 or state.group.member or joining then
		return
	end
	joining = true
	local groupId = state.group.id
	task.spawn(function()
		pcall(function()
			local service: any = GroupService -- PromptJoinAsync yeni bir API: tür tanımlarında olmayabilir
			service:PromptJoinAsync(groupId)
		end)
		Store.send("CheckGroup")
		joining = false
	end)
end

local function makeGroupCard(order: number, parent: ScrollingFrame): GroupCard
	local frame = Components.card("Grup", Theme.Colors.paper)
	frame.Size = UDim2.new(1, -8, 0, CARD_HEIGHT)
	frame.LayoutOrder = order
	frame.Visible = false

	local icon = Components.scaledLabel(Text.Icons.people, Theme.Fonts.title, 16, 44)
	icon.TextXAlignment = Enum.TextXAlignment.Center
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, 10, 0.5, 0)
	icon.Size = UDim2.fromOffset(56, 56)
	icon.BackgroundTransparency = 0
	icon.BackgroundColor3 = Theme.Colors.creamDark
	Components.corner(icon, UDim.new(1, 0))
	Components.padding(icon, 10)
	icon.Parent = frame

	local info = Instance.new("Frame")
	info.Name = "Bilgi"
	info.BackgroundTransparency = 1
	info.Position = UDim2.fromOffset(78, 8)
	info.Size = UDim2.new(1, -78 - 160, 1, -16)
	Components.listLayout(info, Enum.FillDirection.Vertical, 2)
	info.Parent = frame

	local name = Components.label(Text.Group.title, Theme.Fonts.title, 18, Theme.Colors.text)
	name.Size = UDim2.new(1, 0, 0, 24)
	name.LayoutOrder = 1
	name.Parent = info

	local description = Components.label("", Theme.Fonts.body, 14, Theme.Colors.textSoft)
	description.Name = "Aciklama"
	description.TextWrapped = true
	description.TextTruncate = Enum.TextTruncate.None
	description.TextYAlignment = Enum.TextYAlignment.Top
	description.Size = UDim2.new(1, 0, 0, 34)
	description.LayoutOrder = 2
	description.Parent = info

	local bonus = Components.label("", Theme.Fonts.title, 14, Theme.Colors.money)
	bonus.Name = "Bonus"
	bonus.Size = UDim2.new(1, 0, 0, 18)
	bonus.LayoutOrder = 3
	bonus.Parent = info

	local button = Components.button(Text.Group.join, "primary", onJoin)
	button.instance.Name = "Katil"
	button.instance.AnchorPoint = Vector2.new(1, 0.5)
	button.instance.Position = UDim2.new(1, -10, 0.5, 0)
	button.instance.Size = UDim2.fromOffset(140, 46)
	button.instance.Parent = frame

	frame.Parent = parent
	return { frame = frame, description = description, bonus = bonus, button = button }
end

local function build(content: Frame)
	local scroll = Components.scroll(8)
	for index, pass in Config.GAME_PASSES do
		table.insert(cards, makeCard(pass, index, scroll))
	end
	groupCard = makeGroupCard(#Config.GAME_PASSES + 1, scroll)
	scroll.Parent = content
end

local function refreshGroup(state: Types.PlayerState?)
	local card = groupCard
	if not card then
		return
	end
	local group = if state then state.group else nil
	card.frame.Visible = group ~= nil and group.id > 0
	if not group or group.id <= 0 then
		return
	end
	local percent = math.floor(group.bonus * 100 + 0.5)
	card.description.Text = Text.fill(Text.Group.description, { p = percent })
	card.bonus.Text = Text.fill(Text.Group.bonus, { p = percent })
	if group.member then
		card.button.setText(Text.Group.member)
		card.button.setStyle("success")
	else
		card.button.setText(Text.Group.join)
		card.button.setStyle("primary")
	end
	card.button.setEnabled(true)
end

local function refresh(state: Types.PlayerState?)
	for _, card in cards do
		local pass = card.pass
		if Store.ownsPass(state, pass.key) then
			card.button.setText(Text.Passes.owned)
			card.button.setStyle("success")
			card.button.setEnabled(true) -- yeşil görünsün; onBuy sahipse hiçbir şey yapmaz
		elseif pass.id <= 0 then
			card.button.setText(Text.Passes.soon)
			card.button.setEnabled(false)
		else
			card.button.setText(Text.Passes.buy)
			card.button.setStyle("primary")
			card.button.setEnabled(state ~= nil)
		end
	end
	refreshGroup(state)
end

local function onOpen(_arg: string?)
	for _, card in cards do
		fetchPrice(card)
	end
end

local function onClose() end

local panel: Router.Panel = {
	id = "passes",
	title = Text.Passes.title,
	icon = Text.Icons.passes,
	build = build,
	refresh = refresh,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
