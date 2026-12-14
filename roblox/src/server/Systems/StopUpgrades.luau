--!strict
-- Durak bilgi kartı ve durak yükseltmeleri (kurallar Util/StopUpgrade, sayılar Config.STOP_UPGRADES; dünya haritasında Rules).
--   InspectStop(stopId): hız sınırı → kimlik → durak var mı → StopInfo yalnız soran oyuncuya (ortak bekleyen, kendi ek
--   havuzu, seviye, sıradaki bedel, dakikada gelen yolcu, yoğunluk, oyuncunun hattı geçiyor mu).
--   UpgradeStop(stopId, level): level şimdiki seviyenin bir fazlası olmalı (çift dokunuş iki kez almaz, eski kart
--   yanlış seviyeyi istemez); oyuncunun bir hattı duraktan geçmeli; bedel sunucuda ağırlıktan hesaplanır ve
--   PlayerData.spend ile tek adımda düşer (yetmezse hiçbir şey değişmez). Seviye kayda yazılır (Profile.stopLevels);
--   ek yolcu yalnız bu oyuncunun araçlarına gider (Systems/Passengers). Her denemeden sonra güncel StopInfo gider.
-- Yükseltmeler tur başına ilerlemedir: StopUpgrades.reset (rebirth) hepsini ve oyuncunun durak havuzlarını siler.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local StopUpgrade = require(ReplicatedStorage.Shared.Util.StopUpgrade)
local Activity = require(script.Parent.Parent.Lib.Activity)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Passengers = require(script.Parent.Passengers)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local RULES: StopUpgrade.Rules = Rules

local StopUpgrades = {}

local infoEvent: RemoteEvent

local function serves(profile: Types.Profile, stopId: string): boolean
	for _, line in profile.lines do
		if line.a == stopId or line.b == stopId then
			return true
		end
	end
	return false
end

--- Oyuncu için durağın kart bilgisi (profil ya da durak yoksa nil).
function StopUpgrades.info(player: Player, stopId: string): Types.StopInfo?
	local profile = PlayerData.home(player) -- yalnız kendi şehrinde yerleşik oyuncu (yolculukta kart yok)
	local stop = City.stopById(stopId)
	if not profile or not stop then
		return nil
	end
	local level = StopUpgrade.level(RULES, profile.stopLevels[stopId])
	local shared, bonus = StopUpgrade.perMinute(RULES, stop.weight, level)
	local nextCost = StopUpgrade.nextCost(RULES, stop.weight, level)
	local nextBonus = 0
	if nextCost then
		local _, after = StopUpgrade.perMinute(RULES, stop.weight, level + 1)
		nextBonus = after - bonus
	end
	return {
		stop = stopId,
		waiting = Passengers.waiting(stopId),
		extra = Passengers.extra(player, stopId),
		level = level,
		nextCost = nextCost,
		perMinute = shared + bonus,
		bonusPerMinute = bonus,
		nextBonusPerMinute = nextBonus,
		busy = StopUpgrade.busy(RULES, shared + bonus),
		served = serves(profile, stopId),
	}
end

local function sendInfo(player: Player, stopId: string)
	local info = StopUpgrades.info(player, stopId)
	if info then
		infoEvent:FireClient(player, info)
	end
end

local function onInspect(player: Player, rawStop: unknown)
	local stopId = Guard.id(rawStop)
	if stopId and City.stopById(stopId) then
		sendInfo(player, stopId)
	end
end

local function onUpgrade(player: Player, rawStop: unknown, rawLevel: unknown)
	local stopId = Guard.id(rawStop)
	local wanted = Guard.integer(rawLevel, 1, StopUpgrade.maxLevel(RULES))
	local stop = if stopId then City.stopById(stopId) else nil
	local profile = PlayerData.home(player)
	if not stopId or not wanted or not stop or not profile then
		return
	end
	local texts = Strings.of(player)
	local current = StopUpgrade.level(RULES, profile.stopLevels[stopId])
	if wanted ~= current + 1 then
		-- eski kart ya da çift dokunuş: hiçbir şey alınmaz, kart güncellenir
		if current >= StopUpgrade.maxLevel(RULES) then
			State.notify(player, texts.StopMaxed, "info")
		end
		sendInfo(player, stopId)
		return
	end
	if not serves(profile, stopId) then
		State.notify(player, texts.StopNeedsLine, "error")
		sendInfo(player, stopId)
		return
	end
	local cost = StopUpgrade.cost(RULES, stop.weight, wanted)
	if not cost then
		return
	end
	if not PlayerData.spend(player, cost) then
		State.notify(
			player,
			Strings.fill(texts.NotEnoughMoney, { cost = Format.money(cost, Strings.lang(player)) }),
			"error"
		)
		sendInfo(player, stopId)
		return
	end
	profile.stopLevels[stopId] = wanted
	Activity.record(player, "stopUp", 1) -- günlük görev
	local _, gain = StopUpgrade.perMinute(RULES, stop.weight, wanted)
	State.notify(
		player,
		Strings.fill(texts.StopUpgraded, {
			stop = stop.name,
			name = StopUpgrade.name(RULES, wanted, Strings.lang(player)),
			n = math.floor(gain + 0.5),
		}),
		"success"
	)
	State.markDirty(player)
	sendInfo(player, stopId)
end

--- Tur başına ilerlemeyi siler (rebirth; QA sıfırlaması PlayerData.reset ile aynı işi yapar): bütün durak
--- yükseltmeleri ve oyuncunun durak havuzları kalkar.
function StopUpgrades.reset(player: Player)
	local profile = PlayerData.get(player)
	if profile then
		StopUpgrade.reset(profile)
		State.markDirty(player)
	end
	Passengers.resetPlayer(player)
end

function StopUpgrades.init()
	infoEvent = Net.event("StopInfo")
	Guard.listen("InspectStop", 4, 8, onInspect)
	Guard.listen("UpgradeStop", 2, 4, onUpgrade)
end

return StopUpgrades
