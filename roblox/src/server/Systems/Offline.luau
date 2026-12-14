--!strict
-- "Sen yokken kazanç" (kurallar Util/Offline, ayarlar Config.OFFLINE). Saat hep sunucunun os.time()'ıdır.
--   * Ölçü: yerleşik oyuncunun sefer geliri (PlayerData.earned) anlık çarpanlara (2x bileti, arkadaş bonusu; Income)
--     bölünerek toplanır; her SAMPLE_SECONDS'ta dakikalık örnek üstel ortalamaya (Profile.offline.rate) katılır.
--     Ortalama, sahip olunan otobüslerin kuramsal en çok kazancıyla sınırlıdır (her ayak tam dolu; hat seviyesi ve
--     kalıcı çarpanlar dahil): kısa bir sıçrama ya da filosu satılmış bir oyuncu ortalamayı şişiremez. Yerleşince ilk
--     WARMUP_SECONDS ölçülmez (otobüsler garajdan çıkıyor). Otobüsü kalmayan oyuncunun hızı sıfırlanır (rebirth).
--   * Görülme: her örnekte ve çıkışta Profile.offline.seen = os.time() (kayıtla birlikte yazılır). Hız kayıttadır:
--     şehirler ve dünya haritası arasında son oynanan yerinkiyle sürer.
--   * Dönüş: yüklemede ayrılık süresi (en çok MAX_SECONDS, MIN_SECONDS'tan kısaysa yok) × hız × SHARE bekleyen
--     kazanca (pending) eklenir; istemci küçük kartı gösterir ("Al": ClaimOffline). Alınmazsa AUTO_CLAIM_SECONDS
--     sonra ya da çıkışta kendiliğinden kasaya geçer; hiç kaybolmaz. Para seferden kazanılmış sayılmaz: bu turun
--     kazancına (rebirth eşiği), toplam kazanca, gelir sayacına ve haftalık sıralamaya yazılmaz.
--   * Offline.claimed (oyuncu, tutar, kendiliğinden mi) her alımda ateşlenir: sonraki işler (bildirim izni) bunu
--     dinler.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local LineLevel = require(ReplicatedStorage.Shared.Util.LineLevel)
local OfflineRules = require(ReplicatedStorage.Shared.Util.Offline)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Network = require(script.Parent.Parent.Lib.Network)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)
local Income = require(script.Parent.Income)
local PlayerData = require(script.Parent.PlayerData)

local OPTIONS = Config.OFFLINE
local RULES: OfflineRules.Rules = Config :: any
local ECONOMY: Economy.Rules = Rules
local LEVELS: LineLevel.Rules = Config :: any

type Meter = {
	sum: number, -- bu örnekte toplanan sefer geliri (anlık çarpanlar hariç)
	since: number, -- örneğin başladığı an (os.clock)
	warmUntil: number, -- bu andan önce örnek alınmaz (os.clock)
}

local Offline = {}

--- "Sen yokken" kazancı kasaya geçti: (oyuncu, tutar, kendiliğinden mi). İlk alım: Profile.offline.claims == 1.
Offline.claimed = Signal.new() :: Signal.Signal<Player, number, boolean>
--- Bekleyen kazanç değişti (State kartı yeniler).
Offline.changed = Signal.new() :: Signal.Signal<Player>

local profiles: { [Player]: Types.Profile } = {} -- çıkışta PlayerData.get nil döner: başvuru burada tutulur
local meters: { [Player]: Meter } = {}
local awayFor: { [Player]: number } = {} -- kartın yazdığı ayrılık süresi (sn)
local autoToken: { [Player]: number } = {}
local started = false

--- Sahip olunan otobüslerin kuramsal en çok dakikalık geliri (kalıcı çarpanlarla; yalnız yerleşik oyuncuda, yoksa 0).
function Offline.maxRate(player: Player): number
	local profile = PlayerData.home(player)
	if not profile then
		return 0
	end
	local lines: { [string]: Types.SavedLine } = {}
	for _, line in profile.lines do
		lines[line.id] = line
	end
	local total = 0
	for _, bus in profile.buses do
		local line = if bus.line then lines[bus.line] else nil
		local model = Config.busModel(bus.model)
		if line and model then
			local length = Network.lineLength(line.a, line.b)
			if length > 0 then
				local fare = Economy.fare(ECONOMY, length) * LineLevel.factor(LEVELS, line.level or 0)
				total += OfflineRules.busRate(model.capacity, model.speed, length, Rules.DWELL_SECONDS, fare)
			end
		end
	end
	return total * Income.permanent(player)
end

--- Son ölçülen dakikalık hız ($/dk; anlık çarpanlar hariç).
function Offline.rate(player: Player): number
	local profile = profiles[player]
	return if profile then profile.offline.rate else 0
end

--- Kartın bilgisi: bekleyen kazanç ve sayılan ayrılık süresi.
function Offline.info(player: Player): Types.OfflineInfo
	local profile = profiles[player]
	local pending = if profile then profile.offline.pending else 0
	return { pending = pending, away = if pending > 0 then awayFor[player] or 0 else 0 }
end

-- Bekleyen kazancı kasaya koyar (çıkışta da çalışır: PlayerData.addMoney kapanan oturumu reddeder). Tutarı döndürür.
local function credit(player: Player, auto: boolean): number
	local profile = profiles[player]
	if not profile then
		return 0
	end
	local state = profile.offline
	local amount = state.pending
	if amount <= 0 then
		return 0
	end
	state.pending = 0
	state.claims = math.min(state.claims + 1, 1e9)
	awayFor[player] = nil
	autoToken[player] = (autoToken[player] or 0) + 1
	profile.money = math.min(profile.money + amount, PlayerData.MAX_MONEY) -- seferden kazanılmış sayılmaz
	if PlayerData.get(player) then
		local lang: Strings.Lang = Strings.lang(player)
		Notify.send(
			player,
			Strings.fill(Strings.of(player).OfflineClaimed, { amount = Format.money(amount, lang) }),
			"success"
		)
		PlayerData.changed.fire(player)
	end
	Offline.changed.fire(player)
	Offline.claimed.fire(player, amount, auto)
	return amount
end

-- Alınmayan kazanç AUTO_CLAIM_SECONDS sonra kendiliğinden kasaya geçer
local function scheduleAuto(player: Player)
	local token = (autoToken[player] or 0) + 1
	autoToken[player] = token
	task.delay(OPTIONS.AUTO_CLAIM_SECONDS, function()
		if autoToken[player] == token and player.Parent == Players then
			credit(player, true)
		end
	end)
end

local function addPending(player: Player, profile: Types.Profile, amount: number, away: number)
	local state = profile.offline
	state.pending = math.min(state.pending + amount, PlayerData.MAX_MONEY)
	awayFor[player] = math.min((awayFor[player] or 0) + away, OPTIONS.MAX_SECONDS)
	scheduleAuto(player)
	Offline.changed.fire(player)
end

local function resetMeter(player: Player)
	local now = os.clock()
	meters[player] = { sum = 0, since = now, warmUntil = now + OPTIONS.WARMUP_SECONDS }
end

local function onLoaded(player: Player, profile: Types.Profile)
	profiles[player] = profile
	resetMeter(player)
	local state = profile.offline
	local now = os.time()
	local away = OfflineRules.away(state.seen, now)
	local amount = OfflineRules.earnings(RULES, state.rate, away)
	state.seen = now
	if amount > 0 then
		addPending(player, profile, amount, away)
	elseif state.pending > 0 then
		scheduleAuto(player) -- önceki girişten kalan (ör. sunucu çöktü)
		Offline.changed.fire(player)
	end
end

-- Bir örnek: görülme anı ve (yerleşikse) dakikalık hız
local function sample(player: Player, profile: Types.Profile, now: number)
	local state = profile.offline
	state.seen = os.time()
	local meter = meters[player]
	if #profile.buses == 0 then
		state.rate = 0 -- filosu yok (rebirth): eski hız yokken kazandırmasın
	end
	if not meter then
		return
	end
	if not PlayerData.isSettled(player) then
		meter.sum, meter.since = 0, now
		return
	end
	local elapsed = now - meter.since
	if now >= meter.warmUntil and elapsed >= OPTIONS.SAMPLE_SECONDS / 2 then
		state.rate = OfflineRules.smooth(RULES, state.rate, meter.sum * 60 / elapsed)
	end
	state.rate = math.min(state.rate, Offline.maxRate(player))
	meter.sum, meter.since = 0, now
end

local function onEarned(player: Player, amount: number)
	local meter = meters[player]
	if meter then
		meter.sum += amount / math.max(Income.timed(player), 1e-6)
	end
end

local function onRemoving(player: Player)
	local profile = profiles[player]
	if profile then
		credit(player, true) -- alınmamış kazanç kasaya
		profile.offline.seen = os.time()
		if #profile.buses == 0 then
			profile.offline.rate = 0
		end
	end
	profiles[player] = nil
	meters[player] = nil
	awayFor[player] = nil
	autoToken[player] = nil
end

--- QA (yönetici paneli): oyuncu `seconds` yokmuş gibi bekleyen kazanç ekler. Hız henüz ölçülmediyse (yeni girdi)
--- kuramsal en çoğun yarısı kullanılır (kayda yazılmaz). Tutarı döndürür.
function Offline.simulateAway(player: Player, seconds: number): number
	local profile = profiles[player]
	if not profile then
		return 0
	end
	local rate = profile.offline.rate
	if rate <= 0 then
		rate = Offline.maxRate(player) / 2
	end
	local amount = OfflineRules.earnings(RULES, rate, seconds)
	if amount > 0 then
		addPending(player, profile, amount, seconds)
		PlayerData.changed.fire(player)
	end
	return amount
end

function Offline.init()
	Guard.listen("ClaimOffline", 1, 2, function(player: Player)
		credit(player, false)
	end)
	PlayerData.loaded.connect(onLoaded)
	PlayerData.earned.connect(onEarned)
	PlayerData.removing.connect(onRemoving)
	PlayerData.settled.connect(function(player: Player, _profile: Types.Profile)
		resetMeter(player)
	end)
	PlayerData.unsettled.connect(function(player: Player)
		local profile = profiles[player]
		if profile and #profile.buses == 0 then
			profile.offline.rate = 0
		end
	end)
end

function Offline.start()
	if started then
		return
	end
	started = true
	while true do
		task.wait(OPTIONS.SAMPLE_SECONDS)
		local now = os.clock()
		for player, profile in profiles do
			if PlayerData.get(player) == profile then
				sample(player, profile, now)
			end
		end
	end
end

return Offline
