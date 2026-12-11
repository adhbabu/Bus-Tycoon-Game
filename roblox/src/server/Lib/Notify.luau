--!strict
-- Oyuncuya bildirim (Notify uzak olayı). Her sistem buradan yollar; State.notify de buna sarılır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)

local Notify = {}

function Notify.send(player: Player, text: string, kind: Types.NotifyKind)
	if player.Parent ~= Players then
		return
	end
	Net.event("Notify"):FireClient(player, text, kind)
end

return Notify
