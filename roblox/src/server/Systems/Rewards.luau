--!strict
-- Günlük ödül ve hedefler (sunucu). Kurallar saf modüllerde (Util/DailyReward, Util/Goals), değerler Config'te.
--   * Günlük ödül: ClaimDaily (argümansız; gelen her argüman yok sayılır) bugünün ödülünü bir kez verir. Gün sunucu
--     saatinden gelir (os.time, UTC); aynı günde ikinci istek hiçbir şey yapmaz, bir gün kaçarsa seri 1. güne döner.
--   * Gelir sayacı: her sefer geliri (PlayerData.earned) bugünün sayacına yazılır; günlük ödülün gelir payı buradan.
--   * Hedefler: State her durumu toplamadan önce Rewards.evaluate çağırır. Sayacı hedefe varan hedef "done" olur
--     (kalıcı). ClaimGoal(goalId) "done" hedefin ödülünü bir kez verir ("claimed"); başka her istek düşer.
-- Ödüller seferden kazanılmış sayılmaz: toplam kazanca yazılmaz, PlayerData.earned ateşlenmez (rehber ve hedef
-- sayaçları ödülle şişmez). Alım bildirimi buradan gider; tamamlanma bildirimini istemci gösterir (State'te
-- "active" → "done"; Ui/Rewards). Bu modül State'i require etmez (State bunu require eder); para değişince
-- PlayerData.changed durumu kirli işaretler. Gün dönümünde de (start döngüsü) herkesin durumu yeniden yollanır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local DailyReward = require(ReplicatedStorage.Shared.Util.DailyReward)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Goals = require(ReplicatedStorage.Shared.Util.Goals)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Notify = require(script.Parent.Parent.Lib.Notify)
local PlayerData = require(script.Parent.PlayerData)

local RULES: DailyReward.Rules = Config :: any
local DAY_CHECK = 30 -- gün dönümü bu kadar saniyede bir yoklanır

local Rewards = {}

-- Bugünün UTC gün numarası (sunucu saati)
local function today(): number
	return DailyReward.dayOf(os.time())
end

-- Hedeflerin sayaçları (Util/Goals)
local function statsOf(profile: Types.Profile): Goals.Stats
	local assigned: { string } = {}
	for _, bus in profile.buses do
		local lineId = bus.line
		if lineId then
			table.insert(assigned, lineId)
		end
	end
	return {
		buses = #profile.buses,
		lines = #profile.lines,
		garage = profile.garageLevel,
		lineBuses = Goals.busiest(assigned),
		passengers = profile.stats.passengers,
		earned = profile.totalEarned,
	}
end

--- Sayacı hedefe varan hedefleri tamamlar ("done", kalıcı). State her durumu toplamadan önce çağırır.
function Rewards.evaluate(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	for _, id in Goals.evaluate(Config.GOALS, statsOf(profile), profile.goals) do
		profile.goals[id] = "done"
	end
end

--- İstemciye giden günlük ödül kartı: bugünün günü, alınabilir mi, yedi günün ödülü.
function Rewards.daily(profile: Types.Profile): Types.DailyInfo
	local day = today()
	local claimable, streakDay = DailyReward.status(profile.daily, day)
	return {
		today = day,
		day = streakDay,
		claimable = claimable,
		amounts = DailyReward.amounts(RULES, DailyReward.reference(profile.income, day)),
	}
end

--- İstemciye giden hedef listesi (Config.GOALS sırasıyla).
function Rewards.goals(profile: Types.Profile): { Types.GoalInfo }
	return Goals.view(Config.GOALS, statsOf(profile), profile.goals)
end

local function onClaimDaily(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local day = today()
	local claimed, streakDay = DailyReward.claim(profile.daily, day)
	if not claimed then
		return -- bugün alındı: istek yinelenmiş (çift dokunma, yavaş ağ)
	end
	local amount = DailyReward.amount(RULES, streakDay, DailyReward.reference(profile.income, day))
	profile.daily = claimed -- önce seri yazılır: ikinci istek ne olursa olsun ödül almaz
	PlayerData.addMoney(player, amount)
	Notify.send(
		player,
		Strings.fill(
			Strings.of(player).DailyClaimed,
			{ amount = Format.money(amount, Strings.lang(player)), day = streakDay }
		),
		"success"
	)
end

local function onClaimGoal(player: Player, rawId: unknown)
	local id = Guard.id(rawId)
	local profile = PlayerData.get(player)
	if not id or not profile then
		return
	end
	Rewards.evaluate(player) -- hedefe az önce varıldıysa durum henüz toplanmamış olabilir
	local def = Goals.claimable(Config.GOALS, profile.goals, id)
	if not def then
		return -- bilinmeyen, sürmekte olan ya da ödülü alınmış hedef
	end
	profile.goals[id] = "claimed"
	PlayerData.addMoney(player, def.reward)
	Notify.send(
		player,
		Strings.fill(Strings.of(player).GoalClaimed, { amount = Format.money(def.reward, Strings.lang(player)) }),
		"success"
	)
end

-- Sefer geliri: bugünün gelir sayacına
local function onEarned(player: Player, amount: number)
	local profile = PlayerData.get(player)
	if profile then
		DailyReward.record(profile.income, today(), amount)
	end
end

function Rewards.init()
	PlayerData.earned.connect(onEarned)
	Guard.listen("ClaimDaily", 1, 3, onClaimDaily)
	Guard.listen("ClaimGoal", 4, 8, onClaimGoal)
end

--- Gün dönümü (UTC): oyundaki herkesin durumu yeniden yollanır, yeni günün ödül kartı oyuncu bir şey yapmadan gelir.
function Rewards.start()
	local last = today()
	while true do
		task.wait(DAY_CHECK)
		local now = today()
		if now ~= last then
			last = now
			for _, player in Players:GetPlayers() do
				PlayerData.changed.fire(player)
			end
		end
	end
end

return Rewards
