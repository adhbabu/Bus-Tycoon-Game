--!strict
-- Bildirimler: ekranın üst ortasında koyu lacivert haplar; kenarı ve soldaki nokta türünün renginde parlar (bilgi
-- camgöbeği, başarı yeşil, hata kırmızı). En çok 4 tane görünür, 3,5 sn sonra yavaşça solar, dokununca kapanır.
-- Sunucunun Notify olayını dinler; diğer denetleyiciler Notifications.show ile yerel bildirim de gösterebilir.
-- Düğmeli bildirim (Notifications.action): yazının sağında küçük bir düğme (ör. yeni hatta "Otobüsleri ayarla");
-- düğmeye dokununca iş yapılır ve bildirim kapanır, yazıya dokunmak yalnız kapatır. Normalinden uzun kalır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local Components = require(Ui.Components)
local Theme = require(Ui.Theme)

local Notifications = {}

local MAX_VISIBLE = 4
local LIFETIME = 3.5
local MAX_WIDTH = 440
local DOT_SIZE = 10
local TEXT_LEFT = 30 -- yazının soldan boşluğu (noktaya yer)
local ENTER_SCALE = 0.96
local ACTION_LIFETIME = 9 -- düğmeli bildirim daha uzun kalır (okuyup karar verilsin)
local ACTION_WIDTH = 96 -- düğmeli bildirimdeki düğmenin eni
local ACTION_HEIGHT = 44 -- dokunma hedefi (telefon)
local ACTION_GAP = 10 -- yazı ile düğme arası
local ACTION_EDGE = 6 -- düğme ile hapın sağ kenarı arası
local TEXT_RIGHT = 16 -- yazının sağdan boşluğu

type Toast = {
	button: TextButton,
	stroke: UIStroke,
	dot: Frame,
	action: TextButton?, -- düğmeli bildirimin düğmesi
	alive: boolean,
}

local DOT_COLORS: { [string]: Color3 } = {
	info = Theme.Colors.info,
	success = Theme.Colors.buy,
	error = Theme.Colors.danger,
}

local gui: ScreenGui? = nil
local container: Frame? = nil
local notifyConnection: RBXScriptConnection? = nil
local toasts: { Toast } = {}
local order = 0

local function removeFromList(toast: Toast)
	local index = table.find(toasts, toast)
	if index then
		table.remove(toasts, index)
	end
end

local function dismiss(toast: Toast)
	if not toast.alive then
		return
	end
	toast.alive = false
	removeFromList(toast)
	local action = toast.action
	if action then
		action.Visible = false
	end
	local info = Theme.Tween.fade
	TweenService:Create(toast.stroke, info, { Transparency = 1 }):Play()
	TweenService:Create(toast.dot, info, { BackgroundTransparency = 1 }):Play()
	local tween = TweenService:Create(toast.button, info, { BackgroundTransparency = 1, TextTransparency = 1 })
	tween.Completed:Connect(function()
		toast.button:Destroy()
	end)
	tween:Play()
end

-- Hapı kurar ve listeye ekler (görünmez başlar, giriş animasyonu çağıranda). `reserve`: yazının sağında düğmeye
-- ayrılan yer (piksel)
local function create(holder: Frame, message: string, kind: Types.NotifyKind?, reserve: number): Toast
	local dotColor = DOT_COLORS[kind or "info"] or DOT_COLORS.info

	-- en eski fazlalıklar beklemeden gider
	while #toasts >= MAX_VISIBLE do
		local oldest = table.remove(toasts, 1)
		if oldest then
			oldest.alive = false
			oldest.button:Destroy()
		end
	end

	-- hap: yazı düğmenin kendisinde (boyu yazıya göre), nokta solda yazının önünde
	order += 1
	local button = Instance.new("TextButton")
	button.Name = "Toast"
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.BackgroundColor3 = Theme.Colors.cream
	button.BackgroundTransparency = 1
	button.Text = message
	button.Font = Theme.Fonts.bold
	button.TextSize = 15
	button.TextColor3 = Theme.Colors.text
	button.TextTransparency = 1
	button.TextWrapped = true
	button.TextXAlignment = Enum.TextXAlignment.Left
	button.LayoutOrder = order
	local right = TEXT_RIGHT + reserve
	Components.fitText(button, MAX_WIDTH, TEXT_LEFT + right, 18, if reserve > 0 then ACTION_HEIGHT + 12 else 38)
	Components.corner(button, UDim.new(0, 18))
	local stroke = Components.stroke(button, Theme.STROKE, dotColor) -- kenar türün renginde parlar
	stroke.Transparency = 1
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, TEXT_LEFT)
	padding.PaddingRight = UDim.new(0, right)
	padding.PaddingTop = UDim.new(0, 9)
	padding.PaddingBottom = UDim.new(0, 9)
	padding.Parent = button
	local scale = Instance.new("UIScale")
	scale.Scale = ENTER_SCALE
	scale.Parent = button

	-- nokta: dolgu alanının solunda (UIPadding çocukları da içeri iter; eksi konumla kenara yaklaşır)
	local dot = Components.dot(dotColor, DOT_SIZE)
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, -(TEXT_LEFT - 14), 0.5, 0)
	dot.BackgroundTransparency = 1
	dot.Parent = button

	local toast: Toast = { button = button, stroke = stroke, dot = dot, action = nil, alive = true }
	table.insert(toasts, toast)
	button.Activated:Connect(function()
		dismiss(toast)
	end)
	button.Parent = holder

	-- giriş: yavaşça belirip yerine oturur
	local info = Theme.Tween.fade
	TweenService:Create(scale, Theme.Tween.open, { Scale = 1 }):Play()
	TweenService:Create(button, info, { BackgroundTransparency = Theme.GLASS, TextTransparency = 0 }):Play()
	TweenService:Create(stroke, info, { Transparency = 0.2 }):Play()
	TweenService:Create(dot, info, { BackgroundTransparency = 0 }):Play()
	return toast
end

--- Yerel bildirim gösterir. kind: "info" | "success" | "error".
function Notifications.show(message: string, kind: Types.NotifyKind?)
	local holder = container
	if not holder or message == "" then
		return
	end
	local toast = create(holder, message, kind, 0)
	task.delay(LIFETIME, dismiss, toast)
end

--- Düğmeli bildirim: yazının sağında `actionText` yazılı küçük bir düğme. Düğmeye dokununca bildirim kapanır ve
--- `onAction` çalışır; yazıya dokunmak yalnız kapatır.
function Notifications.action(message: string, actionText: string, onAction: () -> ())
	local holder = container
	if not holder or message == "" then
		return
	end
	local toast = create(holder, message, "info", ACTION_WIDTH + ACTION_GAP)
	local button = Components.button(actionText, "primary", function()
		if toast.alive then
			dismiss(toast)
			onAction()
		end
	end)
	local instance = button.instance
	instance.Name = "Eylem"
	instance.AnchorPoint = Vector2.new(1, 0.5)
	-- dolgu alanının sağında (UIPadding çocukları da içeri iter; artı konumla kenara yaklaşır)
	instance.Position = UDim2.new(1, TEXT_RIGHT + ACTION_WIDTH + ACTION_GAP - ACTION_EDGE, 0.5, 0)
	instance.Size = UDim2.fromOffset(ACTION_WIDTH, ACTION_HEIGHT)
	instance.Parent = toast.button
	toast.action = instance
	task.delay(ACTION_LIFETIME, dismiss, toast)
end

function Notifications.init()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local screen = Instance.new("ScreenGui")
	screen.Name = "Bildirimler"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 50
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local holder = Instance.new("Frame")
	holder.Name = "Liste"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.Position = UDim2.new(0.5, 0, 0, 12)
	holder.Size = UDim2.fromScale(0.46, 0.6)
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(260, 0)
	limit.MaxSize = Vector2.new(MAX_WIDTH, math.huge)
	limit.Parent = holder
	local layout = Components.listLayout(holder, Enum.FillDirection.Vertical, 8)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	holder.Parent = screen

	screen.Parent = playerGui
	gui = screen
	container = holder
end

function Notifications.start()
	notifyConnection = Net.event("Notify").OnClientEvent:Connect(function(message: any, kind: any)
		if typeof(message) ~= "string" then
			return
		end
		local safeKind: Types.NotifyKind = "info"
		if kind == "success" or kind == "error" then
			safeKind = kind
		end
		Notifications.show(message, safeKind)
	end)
end

--- Arayüzü kaldırır (test/yeniden kurulum için).
function Notifications.destroy()
	local connection = notifyConnection
	if connection then
		connection:Disconnect()
	end
	notifyConnection = nil
	local screen = gui
	if screen then
		screen:Destroy()
	end
	gui = nil
	container = nil
	table.clear(toasts)
end

return Notifications
