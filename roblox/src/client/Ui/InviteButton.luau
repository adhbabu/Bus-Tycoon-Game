--!strict
-- "Arkadaşını davet et" hapı (sol üstte, şehir hapının altında): Roblox'un kendi davet penceresini açar
-- (SocialService:CanSendGameInviteAsync → PromptGameInvite). Davet gönderilemiyorsa (hesap ayarı, Studio, hata) küçük bir
-- bildirim çıkar. Ödülleri sunucu verir (Systems/Referrals: davetle gelen yeni oyuncu ve davet eden).
-- Config.INVITE_ENABLED false ise hiç kurulmaz. Görünüm şehir hapıyla aynıdır (krem zemin, ince çizgi, mercan simge,
-- küçük kalın yazı); görünen hap 30 px, dokunma hedefi 44 px.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Components = require(script.Parent.Components)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Notifications = require(script.Parent.Parent.Controllers.Notifications)

local HEIGHT = 44 -- dokunma hedefi (telefon)
local PILL_HEIGHT = 30
local GLYPH_SIZE = 15

local InviteButton = {}

local busy = false

--- Davet penceresini açar (gönderilemiyorsa bildirim). Art arda basışlar tek istek olur.
function InviteButton.prompt()
	if busy then
		return
	end
	busy = true
	task.spawn(function()
		local player = Players.LocalPlayer
		local ok, can = pcall(function(): boolean
			return SocialService:CanSendGameInviteAsync(player)
		end)
		local shown = false
		if ok and can == true then
			shown = pcall(function()
				SocialService:PromptGameInvite(player)
			end)
		end
		if not shown then
			Notifications.show(Text.Invite.unavailable, "info")
		end
		busy = false
	end)
end

--- Hap (TextButton, 44 px yüksek); davet kapalıysa nil.
function InviteButton.new(): TextButton?
	if not Config.INVITE_ENABLED then
		return nil
	end
	local button = Instance.new("TextButton")
	button.Name = "DavetEt"
	button.AutoButtonColor = false
	button.Text = ""
	button.BackgroundTransparency = 1
	button.BorderSizePixel = 0
	button.Size = UDim2.fromOffset(0, HEIGHT)
	button.AutomaticSize = Enum.AutomaticSize.X

	local pill = Instance.new("Frame")
	pill.Name = "Hap"
	pill.BackgroundColor3 = Theme.Colors.cream
	pill.BorderSizePixel = 0
	pill.AnchorPoint = Vector2.new(0, 0.5)
	pill.Position = UDim2.fromScale(0, 0.5)
	pill.Size = UDim2.fromOffset(0, PILL_HEIGHT)
	pill.AutomaticSize = Enum.AutomaticSize.X
	Components.corner(pill, UDim.new(1, 0))
	Components.stroke(pill)
	local layout = Components.listLayout(pill, Enum.FillDirection.Horizontal, 6)
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = pill

	local icon = Instance.new("Frame")
	icon.Name = "Simge"
	icon.BackgroundTransparency = 1
	icon.Size = UDim2.fromOffset(GLYPH_SIZE, GLYPH_SIZE)
	icon.LayoutOrder = 1
	Components.glyph("friends", Theme.Colors.accent, Theme.Colors.cream).Parent = icon
	icon.Parent = pill

	local label = Components.inlineLabel(Text.Invite.button, Theme.Fonts.bold, 13, Theme.Colors.text)
	label.Name = "Yazi"
	label.LayoutOrder = 2
	label.Parent = pill

	pill.Parent = button
	button.Activated:Connect(InviteButton.prompt)
	return button
end

return InviteButton
