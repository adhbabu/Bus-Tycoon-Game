--!strict
-- Rebirth (Rebirth uzak olayı; kurallar Util/Rebirth, eşikler Config). Sunucu tek yetkilidir: istek hız sınırlı,
-- oyuncu kendi şehrinde yerleşik olmalı ve bu turun kazancı eşiğe varmalı.
-- Etki: araçlar dünyadan kalkar, hat güzergâhları silinir; para başlangıca, garaj 1. seviyeye döner (garaj
-- bırakılınca binası kulübeye küçülür: Garages); otobüsler, hatlar, durak yükseltmeleri ve bu turun sayaçları
-- sıfırlanır; rebirth 1 artar, sıradaki bölge açılır (hepsi açıksa yine de olur: "yeni bölgeler yakında"). Robux
-- geçişleri, ayarlar, rehber, günlük seri ve alınmış hedefler korunur. Kayıt hemen
-- yazılır; oyuncu garajını bırakır ve seçim kartından sıradaki şehrini seçer (Systems/Travel).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Strings = require(ReplicatedStorage.Shared.Strings)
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

local function onRebirth(player: Player)
	local profile = PlayerData.home(player)
	if not profile then
		return
	end
	local lang: Strings.Lang = Strings.lang(player)
	if not Rebirth.ready(RULES, profile.rebirths, profile.runEarned) then
		local need = Rebirth.requirement(RULES, profile.rebirths)
		State.notify(
			player,
			Strings.fill(Strings.of(player).RebirthNotReady, { need = Format.money(need, lang) }),
			"error"
		)
		return
	end
	-- araçlar dünyadan, hatlar haritadan kalkar
	BusSim.clearPlayer(player)
	for _, line in profile.lines do
		routeEvent:FireClient(player, line.id, nil)
	end
	local region = Cities.nextRegion(profile.regions)
	Rebirth.apply(profile, RULES, if region then region.id else nil)
	StopUpgrades.reset(player) -- durak yükseltmeleri ve oyuncunun durak havuzları da (Rebirth.apply seviyeleri sildi)
	PlayerData.unsettle(player)
	local multiplier = Format.decimal(Rebirth.multiplier(RULES, profile.rebirths), lang)
	if region then
		local text = Strings.fill(
			Strings.of(player).RebirthDone,
			{ multiplier = multiplier, region = Cities.regionName(region.id, lang) }
		)
		State.notify(player, text, "success")
	else
		State.notify(
			player,
			Strings.fill(Strings.of(player).RebirthDoneNoRegion, { multiplier = multiplier }),
			"success"
		)
	end
	print(`[Progress] {player.Name}: rebirth {profile.rebirths}{if region then ", " .. region.id else ""}`)
	State.markDirty(player)
	task.spawn(PlayerData.saveNow, player)
	-- tek seçenek kaldıysa (yalnız başlangıç şehri) kart açılmaz
	local choices = Travel.choices(profile)
	if #choices == 1 then
		profile.cityId = choices[1]
		profile.pick = "none"
		Travel.send(player, choices[1])
	end
end

function Progress.init()
	routeEvent = Net.event("LineRoute")
	Guard.listen("Rebirth", 0.2, 1, onRebirth)
end

return Progress
