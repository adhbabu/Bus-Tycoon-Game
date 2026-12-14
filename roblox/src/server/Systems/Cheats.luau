--!strict
-- Yönetici komutları (Cheat uzak olayı): yalnız Studio'da, oyunun sahibinde ya da kullanıcıya ait deneyimin
-- kurucusunda çalışır (kural: Util/Admin). Kapı her istekte sunucuda denetlenir; istemciye asla güvenilmez.
-- Komutlar gerçek oyunun sistem API'lerinden geçer (PlayerData, GamePasses, BusSim, State). Bildirim yalnız komutu
-- verene gider; her komut sunucu günlüğüne "[Yönetici]" önekiyle yazılır.
--   money [miktar]  : para ekle (varsayılan 100.000; en çok 1 milyar, kasa PlayerData.MAX_MONEY'yi aşmaz)
--   maxmoney        : kasayı üst sınıra doldur
--   level [seviye]  : garaj seviyesini ayarla (varsayılan en üst)
--   pass <1|2|3>    : Config.GAME_PASSES sırasındaki geçişi bu oturum için aç/kapat
--   passes          : bütün geçişleri bu oturum için aç
--   run [miktar]    : bu turun kazancına ekle (rebirth eşiği; varsayılan: eşiğe kalan)
--   reset           : profili varsayılana döndür, araçları kaldır
--   day             : günlük ödül için bir gün geçmiş say (seri ve gelir sayacı bir gün geri alınır)
--   rebirth         : eşiği beklemeden rebirth (kendi yerinde yerleşikken; bölge seçimi olağan akıştaki gibi)
--   unlock          : bütün bölgeleri aç (bölge seçimi bekliyorsa nerede oynayacağını seçmeye geçer)
--   world           : dünya haritası sunucusuna git (hiç bölge yoksa Avrupa açılır)
--   city <kimlik>   : o şehrin sunucusuna git (Cities kimliği: başlangıç şehri ya da "world")
--   away [saniye]   : o kadar süre yokmuş gibi "sen yokken" kazancı ekle (varsayılan 2 saat; kart açılır)
--   boost [dakika]  : süreli 2x gelir bileti ekle (varsayılan 15; ücretsiz, en çok Config.BOOST_CAP_MINUTES)
--   boostoff        : 2x gelir biletini bitir
--   friends [sayı]  : arkadaş bonusu için sunucudaki arkadaş sayısını zorla (sayısız: 0 → 1 → 2 → gerçek sayı)
--   quests          : bugünün günlük görevlerini baştan kur (ilerleme ve alımlar silinir)
--   questsdone      : bugünün görevlerini tamamla (ödüller Hedefler'den "Al" ile alınır)
--   board           : haftalık kazancını sıralamaya hemen yaz ve listeyi yeniden oku
--   weekreward [n]  : geçen haftayı n. (varsayılan 1) bitirmiş gibi ilk 10 ödülünü al (depoya bakmadan)
--   codes           : kullanılmış kodları unut (kodlar yeniden denenebilir)
--   rush            : "Yoğun saat"i hemen başlat (sunucu çapında; durak rastgele, sürmekte olan biter)
--   dispatch        : "Otomatik" dağıtımı bir kez hemen çalıştır (anahtar kapalı olsa da; para harcamaz)
--   notify          : bildirimler açıksa izin penceresini yeniden aç ve kendine hemen bir deneme bildirimi gönder
--                     (Config.NOTIFY.templateId boşsa yalnız "kapalı" der)
--   terminal        : Terminalim'i varsayılana döndür (otomatik renk, Klasik stil, süsler silinir; para geri verilmez)
-- Başka yere giderken araçlar garaja çekilir; eski haritanın hatları varılan sunucuda kapanır (ruhsat iade edilir),
-- o haritada çalışmayan araçlar (şehir ↔ dünya) satılır (PlayerData.sanitize).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Admin = require(ReplicatedStorage.Shared.Util.Admin)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Rebirth = require(ReplicatedStorage.Shared.Util.Rebirth)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Boost = require(script.Parent.Boost)
local BusSim = require(script.Parent.BusSim)
local Codes = require(script.Parent.Codes)
local Dispatch = require(script.Parent.Dispatch)
local Friends = require(script.Parent.Friends)
local GamePasses = require(script.Parent.GamePasses)
local Offline = require(script.Parent.Offline)
local PlayerData = require(script.Parent.PlayerData)
local Progress = require(script.Parent.Progress)
local Quests = require(script.Parent.Quests)
local Reminders = require(script.Parent.Reminders)
local RushHour = require(script.Parent.RushHour)
local State = require(script.Parent.State)
local StopUpgrades = require(script.Parent.StopUpgrades)
local Terminal = require(script.Parent.Terminal)
local Travel = require(script.Parent.Travel)
local Weekly = require(script.Parent.Weekly)

local DEFAULT_MONEY = 100000
local MAX_MONEY_STEP = 1e9
local DEFAULT_AWAY = 2 * 3600
local DEFAULT_BOOST = 15

local Cheats = {}

local friendCycle: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any -- "friends" sayısız: 0 → 1 → 2 → gerçek

local function isAuthorized(player: Player): boolean
	return Admin.allowed(player.UserId, Admin.place())
end

local function log(player: Player, text: string)
	print(`[Yönetici] {player.Name} ({player.UserId}): {text}`)
end

-- Yönetici yolculuğu: kilit yok (dünya haritasına bölgesiz gidilirse Avrupa açılır); araçlar garaja çekilir.
local function goTo(player: Player, target: string?)
	local profile = PlayerData.get(player)
	if not target or not profile or not Cities.get(target) then
		return
	end
	if target == Cities.WORLD and #profile.regions == 0 then
		table.insert(profile.regions, Cities.FIRST_REGION)
	end
	if not Cities.canVisit(target, profile.regions) then
		return
	end
	profile.cityId = target
	profile.pick = "none"
	if target ~= City.ID then
		BusSim.clearPlayer(player)
		PlayerData.unsettle(player)
	end
	State.notify(player, `Yönetici: → {Cities.name(target, "tr")}`, "info")
	log(player, `yolculuk → {target}`)
	Travel.send(player, target)
end

local function onCheat(player: Player, rawCommand: unknown, rawValue: unknown)
	if not isAuthorized(player) then
		return
	end
	local command = Guard.word(rawCommand, 16)
	if not command or not PlayerData.get(player) then
		return
	end
	if command == "city" or command == "world" then
		local target = if command == "world" then Cities.WORLD else Guard.word(rawValue, 32)
		goTo(player, target)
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
			State.notify(player, `Yönetici: +{Format.money(amount)}`, "info")
			log(player, `+{amount} para`)
		end
	elseif command == "maxmoney" then
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		local missing = math.floor(PlayerData.MAX_MONEY - profile.money)
		if missing > 0 and PlayerData.addMoney(player, missing) then
			State.notify(player, `Yönetici: kasa dolu ({Format.money(profile.money)})`, "info")
			log(player, `kasa dolduruldu (+{missing})`)
		end
	elseif command == "level" then
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		local maxLevel = #Config.GARAGE_LEVELS
		profile.garageLevel = math.clamp(math.floor(value or maxLevel), 1, maxLevel)
		State.notify(player, `Yönetici: garaj seviyesi {profile.garageLevel}`, "info")
		State.markDirty(player)
		log(player, `garaj seviyesi {profile.garageLevel}`)
	elseif command == "pass" then
		local index = math.floor(value or 0)
		local pass: Config.GamePass? = Config.GAME_PASSES[index]
		if not pass then
			return
		end
		local enabled = GamePasses.toggleOverride(player, pass.key)
		local word = if enabled then "açık" else "kapalı"
		State.notify(player, `Yönetici: “{pass.name}” {word}`, "info")
		State.markDirty(player)
		log(player, `geçiş {pass.key} {word}`)
	elseif command == "passes" then
		for _, pass in Config.GAME_PASSES do
			if not GamePasses.has(player, pass.key) then
				GamePasses.toggleOverride(player, pass.key)
			end
		end
		State.notify(player, "Yönetici: bütün geçişler açık", "info")
		State.markDirty(player)
		log(player, "bütün geçişler açık")
	elseif command == "day" then
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		profile.daily.lastDay = math.max(profile.daily.lastDay - 1, 0)
		profile.income.day = math.max(profile.income.day - 1, 0)
		State.notify(player, "Yönetici: günlük ödülde ertesi gün", "info")
		State.markDirty(player)
		log(player, "günlük ödülde ertesi gün")
	elseif command == "run" then
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		local need = Rebirth.requirement(Config :: any, profile.rebirths) - profile.runEarned
		local amount = math.floor(value or math.max(need, 0))
		if amount <= 0 then
			return
		end
		profile.runEarned = math.min(profile.runEarned + amount, PlayerData.MAX_MONEY)
		State.notify(player, `Yönetici: bu turun kazancı +{Format.money(amount)}`, "info")
		State.markDirty(player)
		log(player, `tur kazancı +{amount}`)
	elseif command == "rebirth" then
		if Progress.forceRebirth(player) then
			log(player, "rebirth (eşiksiz)")
		end
	elseif command == "unlock" then
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		for _, region in Cities.REGIONS do
			if not table.find(profile.regions, region.id) then
				table.insert(profile.regions, region.id)
			end
		end
		if profile.pick == "region" then
			profile.pick = "travel"
		end
		State.notify(player, "Yönetici: bütün bölgeler açık", "info")
		State.markDirty(player)
		log(player, "bütün bölgeler açıldı")
	elseif command == "away" then
		local seconds = math.clamp(math.floor(value or DEFAULT_AWAY), 0, 7 * 24 * 3600)
		local amount = Offline.simulateAway(player, seconds)
		State.notify(player, `Yönetici: {Format.duration(seconds)} yokmuş gibi → {Format.money(amount)}`, "info")
		log(player, `yokluk {seconds} sn → {amount}`)
	elseif command == "boost" then
		local minutes = math.clamp(math.floor(value or DEFAULT_BOOST), 1, Config.BOOST_CAP_MINUTES)
		local added = Boost.add(player, minutes, false)
		if added <= 0 then
			State.notify(player, "Yönetici: 2x bileti zaten dolu", "info")
		end
		log(player, `2x bileti +{added} sn`)
	elseif command == "boostoff" then
		Boost.clear(player)
		State.notify(player, "Yönetici: 2x bileti bitti", "info")
		log(player, "2x bileti bitirildi")
	elseif command == "friends" then
		local count: number?
		if value then
			count = math.clamp(math.floor(value), 0, Config.FRIEND_MAX)
		else
			local step = ((friendCycle[player] or -1) + 1) % (Config.FRIEND_MAX + 2)
			friendCycle[player] = step
			count = if step <= Config.FRIEND_MAX then step else nil
		end
		local now = Friends.setOverride(player, count)
		local word = if count then `{now}` else `gerçek ({now})`
		State.notify(player, `Yönetici: arkadaş sayısı {word}`, "info")
		log(player, `arkadaş sayısı {word}`)
	elseif command == "quests" then
		if Quests.reset(player) then
			State.notify(player, "Yönetici: bugünün görevleri baştan", "info")
			log(player, "günlük görevler baştan")
		end
	elseif command == "questsdone" then
		if Quests.completeAll(player) then
			State.notify(player, "Yönetici: bugünün görevleri tamam (Hedefler'den al)", "info")
			log(player, "günlük görevler tamamlandı")
		end
	elseif command == "board" then
		if Weekly.flushNow(player) then
			State.notify(player, "Yönetici: haftalık kazanç yazıldı, sıralama yenileniyor", "info")
			log(player, "haftalık sıralama yazıldı")
		end
	elseif command == "weekreward" then
		local rank = math.clamp(math.floor(value or 1), 1, #Config.WEEKLY.REWARDS)
		local amount = Weekly.grantReward(player, rank)
		log(player, `haftalık ödül ({rank}.) → {amount}`)
	elseif command == "codes" then
		if Codes.forget(player) then
			State.notify(player, "Yönetici: kullanılmış kodlar unutuldu", "info")
			log(player, "kodlar unutuldu")
		end
	elseif command == "rush" then
		local stopId = RushHour.begin(nil)
		local stop = if stopId then City.stopById(stopId) else nil
		if stop then
			State.notify(player, `Yönetici: yoğun saat → {City.stopName(stop, "tr")}`, "info")
		else
			State.notify(player, "Yönetici: hattı olan durak yok", "info")
		end
		log(player, `yoğun saat → {stopId or "-"}`)
	elseif command == "dispatch" then
		local moved = Dispatch.run(player)
		State.notify(player, `Yönetici: otomatik dağıtım → {moved} otobüs`, "info")
		log(player, `otomatik dağıtım → {moved}`)
	elseif command == "notify" then
		local outcome, status = Reminders.test(player)
		if outcome == "off" then
			State.notify(player, "Yönetici: bildirimler kapalı (Config.NOTIFY.templateId boş)", "info")
		else
			State.notify(player, `Yönetici: bildirim denemesi → {outcome} ({status})`, "info")
		end
		log(player, `bildirim denemesi → {outcome} {status}`)
	elseif command == "terminal" then
		if Terminal.reset(player) then
			log(player, "Terminalim sıfırlandı")
		end
	elseif command == "reset" then
		BusSim.clearPlayer(player)
		if PlayerData.reset(player) then
			StopUpgrades.reset(player) -- oyuncunun durak havuzları da (Passengers)
			State.notify(player, "Yönetici: profil sıfırlandı", "info")
			log(player, "profil sıfırlandı")
			PlayerData.settle(player) -- seçim kartındaysa bu şehirde sürer
		end
		State.markDirty(player)
	end
end

function Cheats.init()
	Guard.listen("Cheat", 5, 10, onCheat)
end

return Cheats
