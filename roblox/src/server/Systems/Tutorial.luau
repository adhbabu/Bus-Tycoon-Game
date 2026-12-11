--!strict
-- İlk dakika rehberi (sunucu). Rehberin durumu kayıttadır (Profile.tutorial: "active" / "done" / "skipped");
-- adımı her State'te oyuncunun gerçek durumundan hesaplanır (State → Util/TutorialFlow), bu yüzden rehber satın
-- alma, hat açma ve atama isteklerinin kendisiyle ilerler. Bu sistem yalnız iki geçişi yapar:
--   * oyuncunun ilk sefer geliri (PlayerData.earned) → "done" ve başlangıç ödülü (Config.TUTORIAL_REWARD); ödül
--     yalnız "active" → "done" geçişinde verildiği için oyuncu başına en çok bir kez,
--   * SkipTutorial isteği → "skipped" (ödülsüz). İstek argüman taşımaz; gelen her argüman yok sayılır.
-- Kutlama bildirimini istemci gösterir (State'te "active" → "done" görünce; Ui/TutorialCard).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local TutorialFlow = require(ReplicatedStorage.Shared.Util.TutorialFlow)
local Guard = require(script.Parent.Parent.Lib.Guard)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local Tutorial = {}

-- İlk sefer geliri: süren rehber biter, ödül bir kez verilir (bitmiş ya da atlanmış rehberde hiçbir şey olmaz)
local function onEarned(player: Player, _amount: number)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	-- tür açıkça yazılır: yerel değişkende "done" gibi sabit dizgeler string'e genişlemesin
	local status: Types.TutorialStatus, reward: boolean = TutorialFlow.complete(profile.tutorial)
	if status == profile.tutorial then
		return
	end
	profile.tutorial = status
	if reward then
		-- seferden kazanılmış sayılmaz (earned = false): toplam kazanca yazılmaz, bu dinleyiciyi yeniden tetiklemez
		PlayerData.addMoney(player, Config.TUTORIAL_REWARD)
	end
	State.markDirty(player)
end

local function onSkip(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local status: Types.TutorialStatus, changed: boolean = TutorialFlow.skip(profile.tutorial)
	if changed then
		profile.tutorial = status
		State.markDirty(player)
	end
end

function Tutorial.init()
	PlayerData.earned.connect(onEarned)
	Guard.listen("SkipTutorial", 1, 3, onSkip)
end

return Tutorial
