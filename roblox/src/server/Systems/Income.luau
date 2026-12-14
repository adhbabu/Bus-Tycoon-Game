--!strict
-- Sefer gelirinin çarpanları tek yerde (BusSim geliri, State gösterimi, Offline ölçüsü aynı sayıyı kullanır):
--   kalıcı  = 2x Gelir geçişi × rebirth çarpanı × grup bonusu (oyuncu yokken de geçerli)
--   anlık   = arkadaş bonusu × 2x gelir bileti (yalnız oyundayken; "sen yokken" ölçüsü bunları ayırır)
--   toplam  = kalıcı × anlık
-- Hat seviyesinin çarpanı hatta bağlıdır (Util/LineLevel), burada değil: BusSim ayrıca çarpar. Sistem değil (init yok).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rebirth = require(ReplicatedStorage.Shared.Util.Rebirth)
local Boost = require(script.Parent.Boost)
local Friends = require(script.Parent.Friends)
local GamePasses = require(script.Parent.GamePasses)
local Group = require(script.Parent.Group)
local PlayerData = require(script.Parent.PlayerData)

local REBIRTH: Rebirth.Rules = Config :: any

local Income = {}

--- Kalıcı çarpan: 2x geçişi × rebirth × grup.
function Income.permanent(player: Player): number
	local profile = PlayerData.get(player)
	local rebirths = if profile then profile.rebirths else 0
	return Rebirth.incomeMultiplier(REBIRTH, GamePasses.has(player, "doubleIncome"), rebirths)
		* Group.multiplier(player)
end

--- Anlık çarpan: arkadaş bonusu × 2x gelir bileti.
function Income.timed(player: Player): number
	return Friends.multiplier(player) * Boost.multiplier(player)
end

--- Sefer gelirinin toplam çarpanı (hat seviyesi hariç).
function Income.multiplier(player: Player): number
	return Income.permanent(player) * Income.timed(player)
end

return Income
