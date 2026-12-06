--!strict
-- Bildirimler: ekranın üst ortasında kısa kartlar. En çok 4 tane görünür, 3,5 sn sonra kaybolur, dokununca kapanır.
-- Sunucunun Notify olayını dinler; diğer denetleyiciler Notifications.show ile yerel bildirim de gösterebilir.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local Components = require(Ui.Components)
local Text = require(Ui.Text)
local Theme = require(Ui.Theme)

local Notifications = {}

local MAX_VISIBLE = 4
local LIFETIME = 3.5

type Style = { background: Color3, text: Color3, icon: string }

type Toast = {
	button: TextButton,
	label: TextLabel,
	stroke: UIStroke,
	alive: boolean,
}

local STYLES: { [string]: Style } = {
	info = { background = Theme.Colors.cream, text = Theme.Colors.text, icon = Text.Icons.info },
	success = { background = Theme.Colors.money, text = Theme.Colors.white, icon = Text.Icons.success },
	error = { background = Theme.Colors.danger, text = Theme.Colors.white, icon = Text.Icons.error },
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
	local info = Theme.Tween.fade
	TweenService:Create(toast.label, info, { TextTransparency = 1 }):Play()
	TweenService:Create(toast.stroke, info, { Transparency = 1 }):Play()
	local tween = TweenService:Create(toast.button, info, { BackgroundTransparency = 1 })
	tween.Completed:Connect(function()
		toast.button:Destroy()
	end)
	tween:Play()
end

--- Yerel bildirim gösterir. kind: "info" | "success" | "error".
function Notifications.show(message: string, kind: Types.NotifyKind?)
	local holder = container
	if not holder or message == "" then
		return
	end
	local style = STYLES[kind or "info"] or STYLES.info

	-- en eski fazlalıklar beklemeden gider
	while #toasts >= MAX_VISIBLE do
		local oldest = table.remove(toasts, 1)
		if oldest then
			oldest.alive = false
			oldest.button:Destroy()
		end
	end

	order += 1
	local button = Instance.new("TextButton")
	button.Name = "Toast"
	button.AutoButtonColor = false
	button.Text = ""
	button.BackgroundColor3 = style.background
	button.BackgroundTransparency = 1
	button.BorderSizePixel = 0
	button.Size = UDim2.fromScale(1, 0)
	button.AutomaticSize = Enum.AutomaticSize.Y
	button.LayoutOrder = order
	Components.corner(button, Theme.RADIUS_SMALL)
	local stroke = Components.stroke(button)
	stroke.Transparency = 1
	Components.padding(button, 10)
	local scale = Instance.new("UIScale")
	scale.Scale = 0.85
	scale.Parent = button

	local label = Components.label(`{style.icon}  {message}`, Theme.Fonts.bold, 17, style.text)
	label.TextWrapped = true
	label.TextTruncate = Enum.TextTruncate.None
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.Size = UDim2.fromScale(1, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.TextTransparency = 1
	label.Parent = button

	local toast: Toast = { button = button, label = label, stroke = stroke, alive = true }
	table.insert(toasts, toast)
	button.Activated:Connect(function()
		dismiss(toast)
	end)
	button.Parent = holder

	-- giriş: hafif büyüyerek belir
	TweenService:Create(scale, Theme.Tween.open, { Scale = 1 }):Play()
	TweenService:Create(button, Theme.Tween.fade, { BackgroundTransparency = 0 }):Play()
	TweenService:Create(label, Theme.Tween.fade, { TextTransparency = 0 }):Play()
	TweenService:Create(stroke, Theme.Tween.fade, { Transparency = 0 }):Play()

	task.delay(LIFETIME, dismiss, toast)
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
	holder.Position = UDim2.new(0.5, 0, 0, 8)
	holder.Size = UDim2.fromScale(0.46, 0.6)
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(260, 0)
	limit.MaxSize = Vector2.new(460, math.huge)
	limit.Parent = holder
	local layout = Components.listLayout(holder, Enum.FillDirection.Vertical, 6)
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
