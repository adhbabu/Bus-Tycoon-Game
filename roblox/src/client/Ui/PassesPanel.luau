--!strict
-- Mağaza: Config.GAME_PASSES kartları. Sahipse "Sahipsin ✓"; id 0 ise "Yakında"; değilse Robux satın alma
-- penceresi açılır. Geçişi sunucu doğrular ve yeni State yollar (istemci yalnız pencereyi açar).
-- Kartlar: geçişin simgesi dönen gökkuşağı kenarlı koyu bir dairede, yanında ad, açıklama ve fiyat; satın alma düğmesi
-- "pass" biçeminde (pembe, gökkuşağı kenar, parıltı).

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

local cards: { PassCard } = {}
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
	Components.rainbow(Components.stroke(icon, 3, Theme.Colors.white)) -- geçişler: dönen gökkuşağı kenar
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

	local button = Components.button(Text.Passes.buy, "pass", function()
		onBuy(pass)
	end)
	button.instance.AnchorPoint = Vector2.new(1, 0.5)
	button.instance.Position = UDim2.new(1, -10, 0.5, 0)
	button.instance.Size = UDim2.fromOffset(140, 46)
	button.instance.Parent = frame

	frame.Parent = parent
	return { pass = pass, price = price, button = button }
end

local function build(content: Frame)
	local scroll = Components.scroll(8)
	for index, pass in Config.GAME_PASSES do
		table.insert(cards, makeCard(pass, index, scroll))
	end
	scroll.Parent = content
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
			card.button.setStyle("pass")
			card.button.setEnabled(state ~= nil)
		end
	end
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
