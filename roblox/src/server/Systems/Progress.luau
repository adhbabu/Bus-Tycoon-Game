--!strict
-- Rebirth (Rebirth uzak olayı; kurallar Util/Rebirth, eşikler Config). Sunucu tek yetkilidir: istek hız sınırlı,
-- oyuncu kendi şehrinde yerleşik olmalı ve bu turun kazancı eşiğe varmalı.
-- Etki: araçlar dünyadan kalkar, hat güzergâhları silinir; para başlangıca, garaj 1. seviyeye döner (garaj
-- bırakılınca binası kulübeye küçülür: Garages); otobüsler, hatlar, durak yükseltmeleri ve bu turun sayaçları
-- sıfırlanır; rebirth 1 artar. 1. rebirth Avrupa'yı kendiliğinden açar; sonrakilerde oyuncu seçim kartından kilitli
-- bölgelerden birini seçer (ChooseRegion; hepsi açıksa yine de olur: "yeni bölgeler yakında"). Robux geçişleri,
-- ayarlar, rehber, günlük seri ve alınmış hedefler korunur. Kayıt hemen yazılır; oyuncu garajını bırakır ve seçim
-- kartından nerede oynayacağını seçer: bir başlangıç şehri ya da dünya haritası (Systems/Travel).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Rebirth = require(ReplicatedStorage.Shared.Util.Rebirth)
local Guard = require(script.Parent.Parent.Lib.Guard)
local BusSim = require(script.Parent.BusSim)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)
local StopUpgrades = require(script.Parent.StopUpgrades)
local Travel = require(script.Parent.Travel)

local RULES: Rebirth.Rules = Config :: any

local Progress = {}

local routeEvent: RemoteEvent

-- Rebirth'i uygular (eşik denetimi çağıranda). 1. rebirth Avrupa'yı açar; sonrakilerde oyuncu kilitli bölgelerden
-- birini seçer (pick = "region", ChooseRegion), sonra nerede oynayacağını (pick = "travel").
local function perform(player: Player, profile: Types.Profile)
	local lang: Strings.Lang = Strings.lang(player)
	-- araçlar dünyadan, hatlar haritadan kalkar
	BusSim.clearPlayer(player)
	for _, line in profile.lines do
		routeEvent:FireClient(player, line.id, nil)
	end
	local region = Cities.nextRegion(profile.regions)
	local choices = if region then {} else Cities.regionChoices(profile.regions)
	Rebirth.apply(profile, RULES, if region then region.id else nil, choices)
	StopUpgrades.reset(player) -- durak yükseltmeleri ve oyuncunun durak havuzları da (Rebirth.apply seviyeleri sildi)
	PlayerData.unsettle(player)
	local multiplier = Format.decimal(Rebirth.multiplier(RULES, profile.rebirths), lang)
	local texts = Strings.of(player)
	if region then
		local name = Cities.regionName(region.id, lang)
		State.notify(player, Strings.fill(texts.RebirthDone, { multiplier = multiplier, region = name }), "success")
	elseif profile.pick == "region" then
		State.notify(player, Strings.fill(texts.RebirthPickRegion, { multiplier = multiplier }), "success")
	else
		State.notify(player, Strings.fill(texts.RebirthDoneNoRegion, { multiplier = multiplier }), "success")
	end
	print(`[Progress] {player.Name}: rebirth {profile.rebirths}{if region then ", " .. region.id else ""}`)
	State.markDirty(player)
	task.spawn(PlayerData.saveNow, player)
	-- tek seçenek kaldıysa (yalnız başlangıç şehri) kart açılmaz
	local options = Travel.choices(profile)
	if profile.pick == "travel" and #options == 1 then
		profile.cityId = options[1]
		profile.pick = "none"
		Travel.send(player, options[1])
	end
end

local function onRebirth(player: Player)
	local profile = PlayerData.home(player)
	if not profile then
		return
	end
	if not Rebirth.ready(RULES, profile.rebirths, profile.runEarned) then
		local need = Rebirth.requirement(RULES, profile.rebirths)
		local lang: Strings.Lang = Strings.lang(player)
		State.notify(
			player,
			Strings.fill(Strings.of(player).RebirthNotReady, { need = Format.money(need, lang) }),
			"error"
		)
		return
	end
	perform(player, profile)
end

-- ChooseRegion: rebirth sonrası bölge seçimi (yalnız pick = "region" iken; seçenekleri sunucu hesaplar)
local function onChooseRegion(player: Player, raw: unknown)
	local id = Guard.word(raw, 32)
	local profile = PlayerData.get(player)
	if not id or not profile or PlayerData.isSettled(player) then
		return
	end
	if not Rebirth.chooseRegion(profile, id, Cities.regionChoices(profile.regions)) then
		return
	end
	local lang: Strings.Lang = Strings.lang(player)
	local text = Strings.fill(Strings.of(player).RegionUnlocked, { region = Cities.regionName(id, lang) })
	State.notify(player, text, "success")
	print(`[Progress] {player.Name}: bölge {id} açıldı`)
	State.markDirty(player)
	task.spawn(PlayerData.saveNow, player)
end

--- Yönetici: eşiği beklemeden rebirth (oyuncu kendi yerinde yerleşik olmalı). Olduysa true.
function Progress.forceRebirth(player: Player): boolean
	local profile = PlayerData.home(player)
	if not profile then
		return false
	end
	perform(player, profile)
	return true
end

function Progress.init()
	routeEvent = Net.event("LineRoute")
	Guard.listen("Rebirth", 0.2, 1, onRebirth)
	Guard.listen("ChooseRegion", 1, 3, onChooseRegion)
end

return Progress
