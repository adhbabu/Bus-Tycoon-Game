--!strict
-- Kod kutusu (kurallar Util/Codes, kodlar Config.CODES). RedeemCode(metin): hız sınırı 3 saniyede bir (en çok 3 art
-- arda), metin normalize edilir (büyük-küçük harf ve boşluk fark etmez), kod hesap başına bir kez kullanılır
-- (Profile.codes). Para seferden kazanılmış sayılmaz (rebirth eşiği, toplam kazanç ve sıralama dışı); 2x bileti
-- süresi Systems/Boost'tan ücretsiz süre olarak eklenir (bilet doluysa kod kullanılmış sayılmaz: "full"). Sonuç
-- CodeResult ile yalnız o oyuncuya döner: (durum, verilen para, verilen dakika).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local BoostRules = require(ReplicatedStorage.Shared.Util.Boost)
local CodeRules = require(ReplicatedStorage.Shared.Util.Codes)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Boost = require(script.Parent.Boost)
local PlayerData = require(script.Parent.PlayerData)

local BOOST: BoostRules.Rules = Config :: any
local CODES: { [string]: CodeRules.Def } = Config.CODES
local RATE = 1 / 3 -- saniyede istek (3 saniyede bir)
local BURST = 3

local Codes = {}

local resultEvent: RemoteEvent

local function reply(player: Player, status: string, money: number, minutes: number)
	resultEvent:FireClient(player, status, money, minutes)
end

--- Kodu dener; (durum, para, dakika) döner. Sunucu tek yetkilidir.
function Codes.redeem(player: Player, raw: unknown): (CodeRules.Status, number, number)
	local profile = PlayerData.get(player)
	local code = CodeRules.normalize(raw)
	if not profile or not code then
		return "unknown", 0, 0
	end
	local status: CodeRules.Status, def: CodeRules.Def? = CodeRules.check(CODES, profile.codes, code, os.time())
	if status ~= "ok" or not def then
		return status, 0, 0
	end
	local minutes = math.max(math.floor(def.boostMinutes or 0), 0)
	if minutes > 0 then
		local _, added = BoostRules.add(BOOST, profile.boostLeft, minutes, false)
		if added <= 0 then
			return "full", 0, 0 -- bilet dolu: kod harcanmaz, sonra yeniden denenebilir
		end
	end
	CodeRules.remember(profile.codes, code, Config.CODES_KEPT) -- önce kayıt: ikinci istek ne olursa olsun almaz
	local money = math.max(math.floor(def.money or 0), 0)
	if money > 0 then
		PlayerData.addMoney(player, money)
	end
	local given = 0
	if minutes > 0 then
		given = math.floor(Boost.add(player, minutes, false) / 60 + 0.5)
	end
	PlayerData.changed.fire(player)
	print(`[Kod] {player.UserId}: {code} → para {money}, bilet {given} dk`)
	return "ok", money, given
end

--- QA: kullanılmış kodları unutur.
function Codes.forget(player: Player): boolean
	local profile = PlayerData.get(player)
	if not profile then
		return false
	end
	table.clear(profile.codes)
	PlayerData.changed.fire(player)
	return true
end

local function onRedeem(player: Player, raw: unknown)
	local status, money, minutes = Codes.redeem(player, raw)
	reply(player, status, money, minutes)
end

function Codes.init()
	resultEvent = Net.event("CodeResult")
	Guard.listen("RedeemCode", RATE, BURST, onRedeem)
end

return Codes
