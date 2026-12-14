--!strict
-- Günlük görevler (kurallar Util/Quests, ayarlar Config.QUESTS). Gün sunucu saatinden gelir (os.time, UTC).
--   * Kurulum: oyuncunun kaydı yüklenince ve gün dönünce (DAY_CHECK'te bir yoklanır) Profile.quests bugüne ait
--     değilse bugünün üç görevi oyuncunun numarası ve günden kurulur (hedefler o anki filo ve ölçülen gelir hızıyla,
--     gün boyu sabit). Eski günün tamamlanmış ama alınmamış ödülleri kaybolmaz: "owed"a geçer, yeni günde ayrı satırdan
--     "Al" ile alınır (para oyuncu istemeden kasaya girmez).
--   * İlerleme: sefer geliri (PlayerData.earned: "earn" tutar, "trips" bir), inen yolcu, hat açma, hat ve durak
--     yükseltme (Lib/Activity). "line3" durumdan okunur (State her toplamada Quests.info'yu çağırır).
--   * Alım: ClaimQuest(id) tamamlanmış görevin, "bonus"un ya da "owed"un ödülünü bir kez verir; başka her istek düşer.
-- Ödüller seferden kazanılmış sayılmaz (PlayerData.addMoney, earned yok): bu turun kazancına (rebirth eşiği), toplam
-- kazanca ve haftalık sıralamaya yazılmaz. Tamamlanma bildirimini istemci gösterir (Ui/Rewards).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local DailyReward = require(ReplicatedStorage.Shared.Util.DailyReward)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Goals = require(ReplicatedStorage.Shared.Util.Goals)
local LineLevel = require(ReplicatedStorage.Shared.Util.LineLevel)
local QuestRules = require(ReplicatedStorage.Shared.Util.Quests)
local Activity = require(script.Parent.Parent.Lib.Activity)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Notify = require(script.Parent.Parent.Lib.Notify)
local PlayerData = require(script.Parent.PlayerData)

local RULES: QuestRules.Rules = Config :: any
local LEVELS: LineLevel.Rules = Config :: any
local DAY_CHECK = 30 -- gün dönümü bu kadar saniyede bir yoklanır

local Quests = {}

local started = false

local function today(): number
	return DailyReward.dayOf(os.time())
end

-- Tek bir hatta çalışan en çok otobüs (Goals.busiest)
local function busiest(profile: Types.Profile): number
	local assigned: { string } = {}
	for _, bus in profile.buses do
		local lineId = bus.line
		if lineId then
			table.insert(assigned, lineId)
		end
	end
	return Goals.busiest(assigned)
end

-- Görevleri kurarken oyuncunun durumu
local function contextOf(profile: Types.Profile, day: number): QuestRules.Context
	local canLevel = #profile.lines < Config.MAX_LINES
	for _, line in profile.lines do
		if LineLevel.clamp(LEVELS, line.level) < LineLevel.max(LEVELS) then
			canLevel = true
		end
	end
	return {
		buses = #profile.buses,
		lines = #profile.lines,
		lineBuses = busiest(profile),
		canLevel = canLevel,
		rate = profile.offline.rate,
		income = DailyReward.reference(profile.income, day),
	}
end

-- Görevler bugüne ait değilse bugünün görevleri kurulur (alınmamış ödüller "owed"a geçer). Değişti mi döner.
local function ensure(player: Player, profile: Types.Profile): boolean
	local day = today()
	if profile.quests.day == day then
		return false
	end
	profile.quests = QuestRules.roll(RULES, profile.quests, player.UserId, day, contextOf(profile, day))
	PlayerData.changed.fire(player)
	return true
end

--- İstemciye giden görev kartı (State her toplamada çağırır): "line3" durumdan güncellenir.
function Quests.info(player: Player): Types.QuestsInfo
	local profile = PlayerData.get(player)
	if not profile then
		return QuestRules.view(QuestRules.default())
	end
	QuestRules.observe(profile.quests, busiest(profile))
	return QuestRules.view(profile.quests)
end

--- QA: bugünün görevlerini baştan kurar (ilerleme ve alımlar silinir; dünden kalan korunur).
function Quests.reset(player: Player): boolean
	local profile = PlayerData.get(player)
	if not profile then
		return false
	end
	local day = today()
	local owed = profile.quests.owed
	profile.quests = QuestRules.generate(RULES, player.UserId, day, contextOf(profile, day))
	profile.quests.owed = owed
	PlayerData.changed.fire(player)
	return true
end

--- QA: bugünün görevlerini tamamlar (ödüller "Al" ile alınır).
function Quests.completeAll(player: Player): boolean
	local profile = PlayerData.get(player)
	if not profile then
		return false
	end
	ensure(player, profile)
	QuestRules.complete(profile.quests)
	PlayerData.changed.fire(player)
	return true
end

local function record(player: Player, kind: string, amount: number)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	ensure(player, profile)
	if #QuestRules.record(profile.quests, kind, amount) > 0 then
		PlayerData.changed.fire(player)
	end
end

local function onClaimQuest(player: Player, rawId: unknown)
	local id = Guard.id(rawId)
	local profile = PlayerData.get(player)
	if not id or not profile then
		return
	end
	ensure(player, profile) -- gün döndüyse eski görevlerin ödülleri "owed"da
	QuestRules.observe(profile.quests, busiest(profile))
	local amount = QuestRules.claim(profile.quests, id)
	if not amount then
		return -- bilinmeyen, sürmekte olan ya da ödülü alınmış görev (çift dokunma)
	end
	local texts = Strings.of(player)
	local template = texts.QuestClaimed
	if id == QuestRules.BONUS_ID then
		template = texts.QuestBonusClaimed
	elseif id == QuestRules.OWED_ID then
		template = texts.QuestOwedClaimed
	end
	if amount > 0 then
		PlayerData.addMoney(player, amount)
	end
	PlayerData.changed.fire(player)
	Notify.send(player, Strings.fill(template, { amount = Format.money(amount, Strings.lang(player)) }), "success")
end

function Quests.init()
	PlayerData.loaded.connect(function(player: Player, profile: Types.Profile)
		ensure(player, profile)
	end)
	PlayerData.earned.connect(function(player: Player, amount: number)
		record(player, "earn", amount)
		record(player, "trips", 1)
	end)
	Activity.done.connect(record)
	Guard.listen("ClaimQuest", 4, 8, onClaimQuest)
end

--- Gün dönümü (UTC): oyundaki herkesin görevleri yenilenir (alınmamış ödüller "owed"a geçer).
function Quests.start()
	if started then
		return
	end
	started = true
	while true do
		task.wait(DAY_CHECK)
		for _, player in Players:GetPlayers() do
			local profile = PlayerData.get(player)
			if profile then
				ensure(player, profile)
			end
		end
	end
end

return Quests
