--!strict
-- QA komutları (Cheat uzak olayı): yalnız Studio'da ya da izinli UserId'lerde çalışır; kapı her istekte sunucuda
-- denetlenir. Komutlar gerçek oyunun sistem API'lerinden geçer (PlayerData, GamePasses, BusSim, State).
--   money [miktar]  : para ekle (varsayılan 100.000)
--   level [seviye]  : garaj seviyesini ayarla (varsayılan en üst)
--   pass <1|2|3>    : Config.GAME_PASSES sırasındaki geçişi bu oturum için aç/kapat
--   reset           : profili varsayılana döndür, araçları kaldır
--   day             : günlük ödül için bir gün geçmiş say (seri ve gelir sayacı bir gün geri alınır)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Guard = require(script.Parent.Parent.Lib.Guard)
local BusSim = require(script.Parent.BusSim)
local GamePasses = require(script.Parent.GamePasses)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

-- Canlı sunucuda QA yetkisi olan geliştiriciler (UserId → true). Boş: yalnız Studio.
local DEV_USER_IDS: { [number]: boolean } = {}

local DEFAULT_MONEY = 100000
local MAX_MONEY_STEP = 1e9

local Cheats = {}

local function isAuthorized(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	return DEV_USER_IDS[player.UserId] == true
end

local function onCheat(player: Player, rawCommand: unknown, rawValue: unknown)
	if not isAuthorized(player) then
		return
	end
	local command = Guard.word(rawCommand, 16)
	if not command or not PlayerData.get(player) then
		return
	end
	local value: number? = nil
	if rawValue ~= nil then
		value = Guard.number(rawValue, -MAX_MONEY_STEP, MAX_MONEY_STEP)
		if value == nil then
			return
		end
	end

	if command == "money" then
		local amount = math.floor(value or DEFAULT_MONEY)
		if amount > 0 and PlayerData.addMoney(player, amount) then
			State.notify(player, `QA: +{Format.money(amount)}`, "info")
		end
	elseif command == "level" then
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		local maxLevel = #Config.GARAGE_LEVELS
		profile.garageLevel = math.clamp(math.floor(value or maxLevel), 1, maxLevel)
		State.notify(player, `QA: garaj seviyesi {profile.garageLevel}`, "info")
		State.markDirty(player)
	elseif command == "pass" then
		local index = math.floor(value or 0)
		local pass: Config.GamePass? = Config.GAME_PASSES[index]
		if not pass then
			return
		end
		local enabled = GamePasses.toggleOverride(player, pass.key)
		local word = if enabled then "açık" else "kapalı"
		State.notify(player, `QA: “{pass.name}” {word}`, "info")
		State.markDirty(player)
	elseif command == "day" then
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		profile.daily.lastDay = math.max(profile.daily.lastDay - 1, 0)
		profile.income.day = math.max(profile.income.day - 1, 0)
		State.notify(player, "QA: günlük ödülde ertesi gün", "info")
		State.markDirty(player)
	elseif command == "reset" then
		BusSim.clearPlayer(player)
		if PlayerData.reset(player) then
			State.notify(player, "QA: profil sıfırlandı", "info")
		end
		State.markDirty(player)
	end
end

function Cheats.init()
	Guard.listen("Cheat", 5, 10, onCheat)
end

return Cheats
