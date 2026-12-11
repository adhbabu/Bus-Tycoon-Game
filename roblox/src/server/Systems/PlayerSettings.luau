--!strict
-- Oyuncu ayarları (sunucu): SetSetting(anahtar, değer) isteği kayıttaki ayarı değiştirir (Profile.settings; kurallar
-- Util/Settings). İki ses anahtarı ("music", "sfx": boolean) ve görsel efekt düzeyi ("effects": "full" | "low" |
-- "off"). İstek hız sınırlıdır; bilinmeyen anahtar, anahtarın türünde olmayan değer ya da fazladan argüman düşer.
-- Ayar kayıtla birlikte saklanır (oyuncu başka cihazdan girince de geçerli) ve State ile istemciye döner; istemci
-- sesi ve efektleri buna göre açar/kapatır. Ayarlar ömür boyudur (rebirth'te korunur). Bu modül State'i require etmez: PlayerData.changed durumu kirli işaretler.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Settings = require(ReplicatedStorage.Shared.Util.Settings)
local Guard = require(script.Parent.Parent.Lib.Guard)
local PlayerData = require(script.Parent.PlayerData)

local PlayerSettings = {}

local function onSetSetting(player: Player, rawKey: unknown, rawValue: unknown, ...: unknown)
	if select("#", ...) > 0 then
		return -- beklenmeyen fazladan argüman
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	if Settings.apply(profile.settings, rawKey, rawValue) then
		PlayerData.changed.fire(player)
	end
end

function PlayerSettings.init()
	Guard.listen("SetSetting", 2, 6, onSetSetting)
end

return PlayerSettings
