--!strict
-- Oyuncu kaydı: DataStore (UpdateAsync + oturum kilidi), yeniden deneme, otomatik kayıt, çıkışta ve kapanışta
-- kayıt. Oyun sistemleri yalnız bellekteki profili okur/yazar; DataStore'a yalnız bu modül dokunur.
--
-- Kayıt biçimi (anahtar "u_<UserId>"): { data = Profile, lock = { job = JobId, time = os.time() }? }
-- Studio'da DataStore erişimi kapalıysa bellekte varsayılan profil kullanılır (kaydedilmez, uyarı yazılır).
-- Canlı sunucuda yükleme başarısızsa oyuncu atılır: varsayılan profille oynatmak gerçek kaydı ezer.
-- Şehir değiştiyse (ör. eski ızgara kasabasından gerçek haritaya geçiş) durağı artık olmayan kayıtlı hatlar
-- yüklemede düşer, araçları garaja alınır; oyuncuya bildirilir ve hat başına ruhsatın sabit bedeli iade edilir.
-- Sürüm 2: ilk dakika rehberinin durumu (Profile.tutorial). Otobüsü ya da hattı olan eski oyuncu rehberi bitirmiş
-- sayılır (başlangıç ödülü verilmez); hiçbir şeyi olmayan eski kayıt rehbere baştan başlar.
-- Sürüm 3: günlük ödül ve hedefler. Yeni alanlar boş başlar: seri hiç alınmamış (bugün 1. gün alınabilir), gelir
-- sayacı ve taşınan yolcu sıfır, hiçbir hedef yazılı değil (eski oyuncunun ulaştığı hedefler ilk durumda tamamlanır).
-- Sürüm 4: oyuncu ayarları (Profile.settings: müzik ve efektler; Util/Settings). Eski kayıtta hepsi açık başlar.
-- Sürüm 5: durak yükseltmeleri (Profile.stopLevels; Util/StopUpgrade). Eski kayıtta boş başlar (sanitize bozuk
-- anahtar ve seviyeleri düşürür). Sürüm bu yüzden arttı: güncelleme sırasında eski sürümle açık kalan sunucu yeni
-- kaydı yüklemez (aşağıdaki migrate), yüklese bilmediği alanı bir sonraki kayıtta silerdi.
-- Sürüm 6: çok şehir ve rebirth (Cities, Util/Rebirth). Eski oyuncu İstanbul'daki ilerlemesiyle sürer: cityId
-- "istanbul", rebirth 0, açılmış bölge yok, bu turun kazancı (runEarned) şimdiye dek kazandığı, seçim yok; durak
-- yükseltmeleri (v5) korunur.
-- v6'ya EK alanlar (sürüm artmadan): offline (sen yokken kazanç), boostLeft (2x bileti), receipts (işlenmiş satın
-- almalar) ve hattın level'i (hat seviyesi). Sürüm bilerek artmadı: canlı sürüm (v6) bilmediği alanları okumaz
-- (sanitize yalnız bildiği alanları varsayılan profile kopyalar) ve yüklemeyi reddetmez; geri dönülürse oyuncular
-- girebilir, yalnız bu alanlar eski sürümün ilk kaydında düşer (kalan bilet süresi, hat seviyeleri, bekleyen kazanç).
-- Sürüm artsaydı eski sürüm v7 kaydını reddeder, geri dönüşte bu oyuncular hiç giremezdi. Bekleyen kazanç girişten
-- en geç AUTO_CLAIM_SECONDS sonra kasaya geçer; satın alma onayı kayıt yazıldıktan sonra verilir (Systems/Products).
-- Ek alanlar, ikinci tur (yine sürüm artmadan): quests (günlük görevler), weekly (haftalık sıralama sayacı), codes
-- (kullanılmış kodlar; en çok CODES_KEPT). Geri dönülürse bunlar da düşer: o günün görevleri sıfırdan kurulur, haftalık
-- sayaç sıfırlanır (depodaki değer büyük olanı tutar: Systems/Weekly), kullanılmış kodlar unutulur.
-- Ek alanlar, üçüncü tur (yine sürüm artmadan): notifyAsked (Roblox bildirim izni bir kez soruldu) ve ayarlarda
-- "rush" (yoğun saat bildirimi) ile "auto" (otomatik dağıtım). Canlı sürümün sanitize'ı bunları da düşürür (ayarlarda
-- yalnız music/sfx'i kopyalar): geri dönülürse yoğun saat bildirimi açık, otomatik kapalı başlar, izin bir kez daha
-- sorulabilir. Kayıt reddedilmez.
-- Ek alan, dördüncü tur (yine sürüm artmadan): terminal (Terminalim: renk, cephe stili, alınmış süsler; Util/Terminal).
-- Eski kayıtta otomatik renk, Klasik stil, süs yok başlar; bozuk değerler varsayılana döner, bilinmeyen süs düşer.
-- Geri dönülürse canlı sürümün sanitize'ı bu alanı düşürür: terminal varsayılan görünüme döner ve alınmış süsler
-- unutulur (parası geri gelmez), kayıt reddedilmez.
-- Ömür boyu alanlar (tutorial, daily, stats, goals, settings, totalEarned, rebirths, regions, offline, boostLeft,
-- receipts, quests, weekly, codes, notifyAsked, terminal) rebirth'te korunur;
-- tur başına alanlar (money, buses, lines, garageLevel, income, runEarned, stopLevels) sıfırlanır (Systems/Progress).
-- Hatlar oyuncunun KENDİ şehrinin duraklarına göre doğrulanır (Lib/CityCatalog): başka şehrin sunucusunda yüklenen
-- kayıt düşmez. Oyuncu "yerleşik" (settled) olunca, yani şehri bu sunucunun şehriyse ve seçim beklemiyorsa, garaj
-- ve araçlar kurulur (PlayerData.settled); değilse Systems/Travel onu şehrine gönderir ya da seçim kartını açar.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Cities = require(ReplicatedStorage.Shared.Cities)
local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local TerminalCatalog = require(ReplicatedStorage.Shared.TerminalCatalog)
local Types = require(ReplicatedStorage.Shared.Types)
local Boost = require(ReplicatedStorage.Shared.Util.Boost)
local Codes = require(ReplicatedStorage.Shared.Util.Codes)
local DailyReward = require(ReplicatedStorage.Shared.Util.DailyReward)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Goals = require(ReplicatedStorage.Shared.Util.Goals)
local LineLevel = require(ReplicatedStorage.Shared.Util.LineLevel)
local Offline = require(ReplicatedStorage.Shared.Util.Offline)
local Quests = require(ReplicatedStorage.Shared.Util.Quests)
local Rebirth = require(ReplicatedStorage.Shared.Util.Rebirth)
local Receipts = require(ReplicatedStorage.Shared.Util.Receipts)
local Settings = require(ReplicatedStorage.Shared.Util.Settings)
local StopUpgrade = require(ReplicatedStorage.Shared.Util.StopUpgrade)
local Terminal = require(ReplicatedStorage.Shared.Util.Terminal)
local TutorialFlow = require(ReplicatedStorage.Shared.Util.TutorialFlow)
local Weekly = require(ReplicatedStorage.Shared.Util.Weekly)
local Activity = require(script.Parent.Parent.Lib.Activity)
local CityCatalog = require(script.Parent.Parent.Lib.CityCatalog)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)

local STORE_NAME = "OtobusImparatoru_v1"
local CURRENT_VERSION = 6
local LOCK_EXPIRE = Config.AUTOSAVE_SECONDS * 3 -- bu kadar yenilenmeyen kilit bayattır (çöken sunucu)
local LOAD_ATTEMPTS = 5
local LOCK_ATTEMPTS = 10 -- kilit doluysa bekleme turu (her biri LOCK_WAIT sn; şehirler arası ışınlanmada eski sunucu kilidi bırakırken)
local LOCK_WAIT = 4
local SAVE_ATTEMPTS = 4
local CLOSE_TIMEOUT = 25
local MAX_MONEY = 1e15
local MAX_BUSES = 64
local MAX_LINES_STORED = 64
local MAX_PASSENGERS = 1e12
local LEVELS: LineLevel.Rules = Config :: any
local BOOST: Boost.Rules = Config :: any
local RECEIPTS: Receipts.Rules = Config :: any
local TERMINAL = Terminal.catalog(#TerminalCatalog.COLORS, #TerminalCatalog.STYLES, TerminalCatalog.DECOR)

type Session = {
	profile: Types.Profile,
	memoryOnly: boolean, -- Studio yedeği: hiç kaydedilmez
	fresh: boolean, -- kayıt ilk kez açıldı (DataStore'da bu oyuncunun verisi yoktu): davet ödülü buna bakar
	saving: boolean,
	closing: boolean,
	nextSave: number, -- os.clock()
}

type LoadResult = "ok" | "locked" | "error" | "studio"

local PlayerData = {}

--- Kasadaki paranın üst sınırı (addMoney bunu aşmaz).
PlayerData.MAX_MONEY = MAX_MONEY

--- Profil yüklendi (oyuncu oyunda): (player, profile)
PlayerData.loaded = Signal.new() :: Signal.Signal<Player, Types.Profile>
--- Oyuncu çıkıyor: son kayıttan ÖNCE ateşlenir (araçlar, garaj bırakılır).
PlayerData.removing = Signal.new() :: Signal.Signal<Player>
--- Para ya da profil değişti (State kirli işaretler).
PlayerData.changed = Signal.new() :: Signal.Signal<Player>
--- Seferden gelir kazanıldı: (player, miktar). addMoney(..., earned = true) ateşler (Tutorial ilk geliri dinler).
PlayerData.earned = Signal.new() :: Signal.Signal<Player, number>
--- Oyuncu kendi şehrinin sunucusunda oynamaya başladı (garaj ve araçlar kurulur): (player, profile). Yüklemeden hemen
--- sonra ya da seçim kartı / yolculuk bitince (PlayerData.settle) bir kez ateşlenir.
PlayerData.settled = Signal.new() :: Signal.Signal<Player, Types.Profile>
--- Oyuncu yerleşikliğini yitirdi (rebirth sonrası sıradaki şehrini seçiyor): (player). Garaj boşalır.
PlayerData.unsettled = Signal.new() :: Signal.Signal<Player>

local store: DataStore? = nil
local isStudio = RunService:IsStudio()
local sessions: { [Player]: Session } = {}
local settledPlayers: { [Player]: boolean } = {}
local loading: { [Player]: boolean } = {}
local cancelled: { [Player]: boolean } = {}
local started = false

-- ---------------------------------------------------------------- profil

local function defaultProfile(): Types.Profile
	return {
		version = CURRENT_VERSION,
		money = Config.START_MONEY,
		totalEarned = 0,
		garageLevel = 1,
		nextId = 1,
		buses = {},
		lines = {},
		tutorial = "active", -- yeni oyuncu ilk dakika rehberine başlar
		daily = { lastDay = 0, streak = 0, claims = 0 }, -- hiç alınmadı: bugün 1. gün
		income = { day = 0, today = 0, previous = 0 },
		stats = { passengers = 0 },
		goals = {},
		settings = Settings.default(), -- bütün sesler açık
		stopLevels = {}, -- durak yükseltmesi yok
		-- tek başlangıç şehri varken seçim kartı açılmaz: oyuncu doğrudan oradan başlar
		cityId = if #Cities.START == 1 then Cities.START[1] else Cities.DEFAULT,
		rebirths = 0,
		regions = {},
		runEarned = 0,
		pick = (if #Cities.START == 1 then "none" else "start") :: Types.CityPick,
		offline = Offline.default(), -- sen yokken kazanç: hiç görülmedi
		boostLeft = 0,
		receipts = {},
		quests = Quests.default(), -- günlük görevler: ilk girişte kurulur
		weekly = Weekly.default(),
		codes = {},
		notifyAsked = false, -- Roblox bildirim izni hiç sorulmadı (Systems/Reminders)
		terminal = Terminal.default(), -- Terminalim: otomatik renk, Klasik stil, süs yok
	}
end

local function copyProfile(profile: Types.Profile): Types.Profile
	local buses: { Types.SavedBus } = table.create(#profile.buses)
	for _, bus in profile.buses do
		table.insert(buses, { id = bus.id, model = bus.model, line = bus.line })
	end
	local lines: { Types.SavedLine } = table.create(#profile.lines)
	for _, line in profile.lines do
		local level = LineLevel.clamp(LEVELS, line.level)
		table.insert(lines, { id = line.id, a = line.a, b = line.b, level = if level > 0 then level else nil })
	end
	return {
		version = profile.version,
		money = profile.money,
		totalEarned = profile.totalEarned,
		garageLevel = profile.garageLevel,
		nextId = profile.nextId,
		buses = buses,
		lines = lines,
		tutorial = profile.tutorial,
		daily = table.clone(profile.daily),
		income = table.clone(profile.income),
		stats = table.clone(profile.stats),
		goals = table.clone(profile.goals),
		settings = table.clone(profile.settings),
		stopLevels = table.clone(profile.stopLevels),
		cityId = profile.cityId,
		rebirths = profile.rebirths,
		regions = table.clone(profile.regions),
		runEarned = profile.runEarned,
		pick = profile.pick,
		offline = table.clone(profile.offline),
		boostLeft = profile.boostLeft,
		receipts = table.clone(profile.receipts),
		quests = Quests.sanitize(profile.quests), -- derin kopya
		weekly = table.clone(profile.weekly),
		codes = table.clone(profile.codes),
		notifyAsked = profile.notifyAsked,
		terminal = Terminal.copy(profile.terminal),
	}
end

-- Sürüm geçişleri: [n] = vn → vn+1. Yeni alan eklerken CURRENT_VERSION artar ve buraya bir adım yazılır.
local MIGRATIONS: { [number]: (any) -> any } = {
	-- v1 → v2: ilk dakika rehberi. Otobüsü ya da hattı olan eski oyuncu rehberi bitirmiş sayılır (ödülsüz).
	[1] = function(data: any): any
		local hasBuses = typeof(data.buses) == "table" and next(data.buses) ~= nil
		local hasLines = typeof(data.lines) == "table" and next(data.lines) ~= nil
		data.tutorial = TutorialFlow.status(nil, hasBuses or hasLines)
		return data
	end,
	-- v2 → v3: günlük ödül ve hedefler. Alanlar boş başlar (bozuk ya da eksik alanı sanitize de sıfırlar).
	[2] = function(data: any): any
		data.daily = { lastDay = 0, streak = 0, claims = 0 }
		data.income = { day = 0, today = 0, previous = 0 }
		data.stats = { passengers = 0 }
		data.goals = {}
		return data
	end,
	-- v3 → v4: oyuncu ayarları (sesler). Hepsi açık başlar.
	[3] = function(data: any): any
		data.settings = Settings.default()
		return data
	end,
	-- v4 → v5: durak yükseltmeleri. Alan yoksa boş başlar; sürüm artmadan önce yazılmış seviyeler korunur.
	[4] = function(data: any): any
		if typeof(data.stopLevels) ~= "table" then
			data.stopLevels = {}
		end
		return data
	end,
	-- v5 → v6: çok şehir ve rebirth. Eski oyuncu İstanbul'da sürer; eşiğe şimdiye dek kazandığı sayılır.
	[5] = function(data: any): any
		return Rebirth.migrate(data, Cities.DEFAULT)
	end,
}

local function migrate(data: any): any
	local version = if typeof(data.version) == "number" then data.version else 1
	if version > CURRENT_VERSION then
		error(`kayıt sürümü ({version}) bu sunucudan yeni`)
	end
	while version < CURRENT_VERSION do
		local step = MIGRATIONS[version]
		if not step then
			error(`v{version} için geçiş yok`)
		end
		data = step(data)
		version += 1
		data.version = version
	end
	return data
end

local function finiteNumber(value: any, fallback: number, min: number, max: number): number
	if typeof(value) ~= "number" or value ~= value then
		return fallback
	end
	return math.clamp(value, min, max)
end

local function validId(value: any): boolean
	return typeof(value) == "string" and #value > 0 and #value <= 24 and string.match(value, "^[%w_]+$") ~= nil
end

-- Kayıttan gelen veriyi temiz bir profile çevirir (bozuk alanlar varsayılana döner). İkinci değer: durağı artık
-- şehirde olmadığı için düşen hat sayısı (bu hatlara atanmış araçlar garaja alınır, sabit ruhsat bedeli iade edilir).
local function kindOf(home: string): string
	local destination = Cities.get(home)
	return if destination then destination.kind else "city"
end

-- Kapanan hat başına iade: o haritanın sabit ruhsat ücreti (dünya haritasında şehirlerarası değer)
local function lineRefund(home: string): number
	return Config.forMap(kindOf(home)).LINE_BASE_FEE
end

local function sanitize(raw: any): (Types.Profile, number)
	local profile = defaultProfile()
	if typeof(raw) ~= "table" then
		return profile, 0
	end
	local data = migrate(raw)
	profile.money = math.floor(finiteNumber(data.money, Config.START_MONEY, 0, MAX_MONEY))
	profile.totalEarned = math.floor(finiteNumber(data.totalEarned, 0, 0, MAX_MONEY))
	-- şehir ve rebirth: oyuncunun gidemeyeceği (bilinmeyen ya da bölgesi açılmamış) şehir varsayılana döner
	profile.rebirths = math.floor(finiteNumber(data.rebirths, 0, 0, Rebirth.MAX))
	profile.regions = Cities.sanitizeRegions(data.regions)
	profile.runEarned = math.floor(finiteNumber(data.runEarned, 0, 0, MAX_MONEY))
	profile.pick = Rebirth.pick(data.pick)
	-- seçilecek bölge kalmadıysa bölge kartı boş kalırdı (yalnız elle düzenlenmiş kayıtta): yer seçimine geçer
	if profile.pick == "region" and #Cities.regionChoices(profile.regions) == 0 then
		profile.pick = "travel"
	end
	local cityId = data.cityId
	profile.cityId = if typeof(cityId) == "string" and Cities.canVisit(cityId, profile.regions)
		then cityId
		else Cities.DEFAULT
	local home = profile.cityId
	profile.garageLevel = math.floor(finiteNumber(data.garageLevel, 1, 1, #Config.GARAGE_LEVELS))
	profile.nextId = math.floor(finiteNumber(data.nextId, 1, 1, 1e9))

	local lineIds: { [string]: boolean } = {}
	local dropped = 0
	if typeof(data.lines) == "table" then
		for _, line in data.lines do
			if #profile.lines >= MAX_LINES_STORED then
				break
			end
			if typeof(line) == "table" and validId(line.id) and not lineIds[line.id] then
				local a, b = line.a, line.b
				if typeof(a) == "string" and typeof(b) == "string" and a ~= b then
					local known = CityCatalog.hasStop(home, a) and CityCatalog.hasStop(home, b)
					-- dünya haritası: iki şehir de açılmış bölgelerde olmalı
					if known and home == Cities.WORLD then
						known = CityCatalog.unlocked(a, profile.regions) and CityCatalog.unlocked(b, profile.regions)
					end
					if known then
						lineIds[line.id] = true
						local level = LineLevel.clamp(LEVELS, line.level)
						table.insert(profile.lines, {
							id = line.id :: string,
							a = a :: string,
							b = b :: string,
							level = if level > 0 then level else nil,
						})
					else
						dropped += 1 -- durak artık yok (şehir değişti)
					end
				end
			end
		end
	end

	local busIds: { [string]: boolean } = {}
	-- başka haritanın aracı (yönetici yolculuğu şehir ↔ dünya): satılmış sayılır, satış bedeli iade edilir
	local kind = kindOf(home)
	local sold = 0
	if typeof(data.buses) == "table" then
		for _, bus in data.buses do
			if #profile.buses >= MAX_BUSES then
				break
			end
			if typeof(bus) == "table" and validId(bus.id) and not busIds[bus.id] then
				local model = bus.model
				local known = if typeof(model) == "string" then Config.busModel(model) else nil
				if known and not Config.fitsMap(known, kind) then
					sold += Economy.sellValue(Config.forMap(kind), known.price)
				elseif known then
					busIds[bus.id] = true
					local line: string? = nil
					if typeof(bus.line) == "string" and lineIds[bus.line] then
						line = bus.line
					end
					table.insert(profile.buses, { id = bus.id :: string, model = model :: string, line = line })
				else
					warn(`[PlayerData] bilinmeyen araç modeli atlandı: {model}`)
				end
			end
		end
	end
	if dropped > 0 or sold > 0 then
		profile.money = math.min(profile.money + dropped * lineRefund(home) + sold, MAX_MONEY)
	end
	-- bozuk ya da eksik alan: ilerlemesi olan oyuncu bitirmiş sayılır (geçişle aynı kural)
	profile.tutorial = TutorialFlow.status(data.tutorial, #profile.buses > 0 or #profile.lines > 0)
	profile.daily = DailyReward.sanitizeState(data.daily)
	profile.income = DailyReward.sanitizeIncome(data.income)
	local stats = if typeof(data.stats) == "table" then data.stats else {}
	profile.stats = { passengers = math.floor(finiteNumber(stats.passengers, 0, 0, MAX_PASSENGERS)) }
	profile.goals = Goals.sanitize(Config.GOALS, data.goals)
	profile.settings = Settings.sanitize(data.settings)
	-- durak yükseltmeleri: yalnız oyuncunun şehrinde olan duraklar (şehir varsayılana döndüyse eskiler düşer)
	local stopLevels = StopUpgrade.sanitize(Config :: any, data.stopLevels)
	for stopId in stopLevels do
		if not CityCatalog.hasStop(home, stopId) then
			stopLevels[stopId] = nil
		end
	end
	profile.stopLevels = stopLevels
	-- v6'ya ek alanlar: yoksa ya da bozuksa varsayılan (eski kayıt, geri dönüşten sonraki kayıt)
	profile.offline = Offline.sanitize(data.offline)
	profile.boostLeft = Boost.sanitize(BOOST, data.boostLeft)
	profile.receipts = Receipts.sanitize(RECEIPTS, data.receipts)
	profile.quests = Quests.sanitize(data.quests)
	profile.weekly = Weekly.sanitize(data.weekly)
	profile.codes = Codes.sanitize(data.codes, Config.CODES_KEPT)
	profile.notifyAsked = data.notifyAsked == true
	profile.terminal = Terminal.sanitize(TERMINAL, data.terminal)
	return profile, dropped
end

-- Şehir değişince kapanan hatların bildirimi (Strings'te yok: iki dilde burada kurulur)
local function closedLinesText(player: Player, count: number, home: string): string
	local lang: Strings.Lang = Strings.lang(player)
	local refund = Format.money(count * lineRefund(home), lang)
	if lang == "tr" then
		return `Şehir yenilendi. Kapanan eski hat: {count} ({refund} iade edildi). Araçların garajında bekliyor.`
	end
	return `The city was rebuilt. Old lines closed: {count} ({refund} refunded). Your buses wait in the garage.`
end

-- ---------------------------------------------------------------- DataStore

local function keyFor(userId: number): string
	return `u_{userId}`
end

local function isApiAccessError(message: string): boolean
	local lower = string.lower(message)
	return string.find(lower, "studioaccesstoapisnotallowed", 1, true) ~= nil
		or string.find(lower, "access to apis", 1, true) ~= nil
		or string.find(lower, "api access", 1, true) ~= nil
		or string.find(lower, "publish this place", 1, true) ~= nil
		or string.find(lower, "api services", 1, true) ~= nil
end

local function lockIsForeign(lock: any): boolean
	if typeof(lock) ~= "table" then
		return false
	end
	if lock.job == game.JobId then
		return false
	end
	local time = lock.time
	if typeof(time) ~= "number" then
		return false
	end
	return os.time() - time < LOCK_EXPIRE
end

-- Kilidi al ve veriyi oku. "ok" ise ham veri (yeni oyuncuda nil) döner.
local function claim(dataStore: DataStore, userId: number): (LoadResult, any)
	local result: LoadResult = "error"
	local raw: any = nil
	local waitTime = 1
	local lockTries = 0
	local tries = 0
	while tries < LOAD_ATTEMPTS do
		tries += 1
		local foreign = false
		local ok, err = pcall(function()
			dataStore:UpdateAsync(keyFor(userId), function(old: any): any
				local record = if typeof(old) == "table" then old else {}
				if lockIsForeign(record.lock) then
					foreign = true
					return nil -- yazma: başka sunucu tutuyor
				end
				foreign = false
				raw = record.data
				record.lock = { job = game.JobId, time = os.time() }
				return record
			end)
		end)
		if ok and not foreign then
			return "ok", raw
		elseif ok and foreign then
			lockTries += 1
			if lockTries >= LOCK_ATTEMPTS then
				return "locked", nil
			end
			tries -= 1 -- kilit beklemesi hata sayılmaz
			task.wait(LOCK_WAIT)
		else
			local message = tostring(err)
			warn(`[PlayerData] yükleme denemesi {tries}/{LOAD_ATTEMPTS} başarısız: {message}`)
			if isStudio and isApiAccessError(message) then
				return "studio", nil
			end
			result = "error"
			if tries < LOAD_ATTEMPTS then
				task.wait(waitTime)
				waitTime = math.min(waitTime * 2, 8)
			end
		end
	end
	return result, nil
end

-- Kaydet; release ise kilidi bırakır. Başka sunucu kilidi aldıysa yazmaz.
local function write(dataStore: DataStore, userId: number, snapshot: Types.Profile?, release: boolean): boolean
	local waitTime = 1
	for attempt = 1, SAVE_ATTEMPTS do
		local stolen = false
		local ok, err = pcall(function()
			dataStore:UpdateAsync(keyFor(userId), function(old: any): any
				local record = if typeof(old) == "table" then old else {}
				if lockIsForeign(record.lock) then
					stolen = true
					return nil
				end
				stolen = false
				if snapshot then
					record.data = snapshot
				end
				record.lock = if release then nil else { job = game.JobId, time = os.time() }
				return record
			end)
		end)
		if ok then
			if stolen then
				warn(`[PlayerData] {userId}: kilit başka sunucuda, kayıt yazılmadı`)
				return false
			end
			return true
		end
		warn(`[PlayerData] kayıt denemesi {attempt}/{SAVE_ATTEMPTS} başarısız: {err}`)
		if attempt < SAVE_ATTEMPTS then
			task.wait(waitTime)
			waitTime = math.min(waitTime * 2, 8)
		end
	end
	return false
end

local function saveSession(userId: number, session: Session, release: boolean): boolean
	local dataStore = store
	if session.memoryOnly or not dataStore then
		return true
	end
	-- aynı anahtara iki yazma üst üste binmesin
	local waited = 0
	while session.saving and waited < 30 do
		waited += task.wait(0.2)
	end
	session.saving = true
	local snapshot = copyProfile(session.profile)
	local ok = write(dataStore, userId, snapshot, release)
	session.saving = false
	return ok
end

-- ---------------------------------------------------------------- yaşam döngüsü

local function kick(player: Player, message: string)
	if player.Parent == Players then
		player:Kick(message)
	end
end

local function onPlayerAdded(player: Player)
	if sessions[player] or loading[player] then
		return
	end
	loading[player] = true
	local userId = player.UserId

	local result: LoadResult = "error"
	local raw: any = nil
	local dataStore = store
	if dataStore then
		result, raw = claim(dataStore, userId)
	elseif isStudio then
		result = "studio"
	end

	local profile: Types.Profile? = nil
	local memoryOnly = false
	local closedLines = 0
	if result == "ok" then
		local ok, sanitized, dropped = pcall(sanitize, raw)
		if ok then
			profile = sanitized
			closedLines = dropped
		else
			warn(`[PlayerData] {userId}: kayıt okunamadı: {sanitized}`)
			result = "error"
			-- claim kilidi almıştı: bırakılır (kayıt değişmez), yoksa oyuncu kilit süresi dolana dek hiçbir sunucuda
			-- yükleyemez (ör. daha yeni sürümlü kayıt eski sürümlü sunucuya düştüğünde)
			if dataStore then
				write(dataStore, userId, nil, true)
			end
		end
	end
	if result == "studio" or (result == "error" and isStudio) then
		warn(`[PlayerData] {player.Name}: DataStore kullanılamıyor, bellekte varsayılan profil (kaydedilmez)`)
		profile = defaultProfile()
		memoryOnly = true
	end

	loading[player] = nil
	local left = cancelled[player] or player.Parent ~= Players
	cancelled[player] = nil

	if not profile then
		if result == "locked" then
			kick(player, Strings.of(player).DataLocked)
		else
			kick(player, Strings.of(player).DataLoadFailed)
		end
		return
	end
	if left then
		-- yükleme sürerken çıktı: aldığımız kilidi geri bırak
		if dataStore and not memoryOnly and result == "ok" then
			write(dataStore, userId, nil, true)
		end
		return
	end

	local session: Session = {
		profile = profile,
		memoryOnly = memoryOnly,
		fresh = result == "ok" and raw == nil,
		saving = false,
		closing = false,
		nextSave = os.clock() + Config.AUTOSAVE_SECONDS + (userId % Config.AUTOSAVE_SECONDS),
	}
	sessions[player] = session
	PlayerData.loaded.fire(player, profile)
	PlayerData.changed.fire(player)
	if closedLines > 0 then
		Notify.send(player, closedLinesText(player, closedLines, profile.cityId), "info")
	end
	PlayerData.settle(player)
end

-- Son kayıt + kilit bırakma (bir kez).
local function finalize(player: Player)
	local session = sessions[player]
	if not session or session.closing then
		return
	end
	session.closing = true
	settledPlayers[player] = nil
	PlayerData.removing.fire(player)
	saveSession(player.UserId, session, true)
	if sessions[player] == session then
		sessions[player] = nil
	end
end

local function onPlayerRemoving(player: Player)
	if loading[player] then
		cancelled[player] = true
	end
	finalize(player)
end

local function updateBudget(): number
	local ok, budget = pcall(function(): number
		return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.UpdateAsync)
	end)
	return if ok then budget else 0
end

local function autosaveLoop()
	while true do
		task.wait(1)
		local now = os.clock()
		for player, session in sessions do
			if not session.memoryOnly and not session.closing and not session.saving and now >= session.nextSave then
				if updateBudget() < 5 then
					session.nextSave = now + 10 -- bütçe az: biraz sonra
				else
					session.nextSave = now + Config.AUTOSAVE_SECONDS
					task.spawn(saveSession, player.UserId, session, false)
				end
			end
		end
	end
end

local function onClose()
	-- herkesi paralel kaydet; finalize oturumu kayıt bitince siler
	local players: { Player } = {}
	for player in sessions do
		table.insert(players, player)
	end
	for _, player in players do
		task.spawn(finalize, player)
	end
	if isStudio then
		return
	end
	local start = os.clock()
	while next(sessions) and os.clock() - start < CLOSE_TIMEOUT do
		task.wait(0.25)
	end
end

-- ---------------------------------------------------------------- API

--- Yüklenmiş profil; yükleme bitmediyse (ya da oyuncu çıktıysa) nil.
function PlayerData.get(player: Player): Types.Profile?
	local session = sessions[player]
	if not session or session.closing then
		return nil
	end
	return session.profile
end

--- Kayıt bu girişte ilk kez mi açıldı (yeni oyuncu; Studio'nun bellek yedeği sayılmaz)? Davet ödülü yalnız bunda.
function PlayerData.isFresh(player: Player): boolean
	local session = sessions[player]
	return session ~= nil and not session.closing and session.fresh
end

--- Oyuncu kendi şehrinde oynuyor mu (garajı ve hatları bu sunucuda)?
function PlayerData.isSettled(player: Player): boolean
	return settledPlayers[player] == true and PlayerData.get(player) ~= nil
end

--- Yerleşik oyuncunun profili; oyuncu başka şehrin oyuncusuysa ya da seçim bekliyorsa nil. Oyun komutları
--- (hat, araç, garaj) bununla okur: yolcu oyuncu bu sunucunun şehrinde hat açamaz.
function PlayerData.home(player: Player): Types.Profile?
	if not settledPlayers[player] then
		return nil
	end
	return PlayerData.get(player)
end

--- Oyuncunun şehri bu sunucunun şehriyse ve seçim beklemiyorsa yerleşik sayar (bir kez; settled ateşlenir).
function PlayerData.settle(player: Player): boolean
	if settledPlayers[player] then
		return true
	end
	local profile = PlayerData.get(player)
	if not profile or profile.pick ~= "none" or profile.cityId ~= City.ID or player.Parent ~= Players then
		return false
	end
	settledPlayers[player] = true
	PlayerData.settled.fire(player, profile)
	PlayerData.changed.fire(player)
	return true
end

--- Yerleşikliği kaldırır (rebirth: oyuncu sıradaki şehrini seçene dek garajı yok, oyun komutları kapalı).
function PlayerData.unsettle(player: Player)
	if not settledPlayers[player] then
		return
	end
	settledPlayers[player] = nil
	PlayerData.unsettled.fire(player)
	PlayerData.changed.fire(player)
end

--- Profili hemen kaydeder (rebirth'ten sonra; ışınlanmadan önce `release` ile kilidi de bırakır: varılan sunucu
--- beklemeden yükler). Kilit bırakılsa da oturum sürer; ışınlanma olmazsa sonraki kayıt kilidi yeniden alır.
function PlayerData.saveNow(player: Player, release: boolean?): boolean
	local session = sessions[player]
	if not session or session.closing then
		return false
	end
	if release then
		-- otomatik kayıt bırakılan kilidi ışınlanma sürerken geri almasın (varılan sunucu beklerdi); ışınlanma
		-- olmazsa kilit bu süre sonra yeniden alınır (AUTOSAVE_SECONDS, Travel'in GOING_TIMEOUT'undan uzun)
		session.nextSave = math.max(session.nextSave, os.clock() + Config.AUTOSAVE_SECONDS)
	end
	return saveSession(player.UserId, session, release == true)
end

--- Para ekler (pozitif, tam sayıya yuvarlanır). earned: seferden kazanılan (toplam kazanca da yazılır).
function PlayerData.addMoney(player: Player, amount: number, earned: boolean?): boolean
	local profile = PlayerData.get(player)
	if not profile or amount ~= amount or amount <= 0 or amount == math.huge then
		return false
	end
	local value = math.floor(amount)
	profile.money = math.min(profile.money + value, MAX_MONEY)
	if earned then
		profile.totalEarned = math.min(profile.totalEarned + value, MAX_MONEY)
		profile.runEarned = math.min(profile.runEarned + value, MAX_MONEY)
	end
	PlayerData.changed.fire(player)
	if earned then
		PlayerData.earned.fire(player, value)
	end
	return true
end

--- Seferde inen yolcuyu ömür boyu sayaca ekler (BusSim, sefer gelirinin hemen ardından çağırır).
function PlayerData.addPassengers(player: Player, count: number): boolean
	local profile = PlayerData.get(player)
	if not profile or count ~= count or count <= 0 or count == math.huge then
		return false
	end
	profile.stats.passengers = math.min(profile.stats.passengers + math.floor(count), MAX_PASSENGERS)
	PlayerData.changed.fire(player)
	Activity.record(player, "pax", math.floor(count)) -- günlük görev
	return true
end

--- Para harcar; yetmezse false (hiçbir şey değişmez).
function PlayerData.spend(player: Player, amount: number): boolean
	local profile = PlayerData.get(player)
	if not profile or amount ~= amount or amount < 0 or amount == math.huge then
		return false
	end
	local cost = math.ceil(amount)
	if profile.money < cost then
		return false
	end
	profile.money -= cost
	PlayerData.changed.fire(player)
	return true
end

--- Profili varsayılana döndürür (yerinde: tutulan başvurular geçerli kalır). Yalnız QA (Cheats).
function PlayerData.reset(player: Player): boolean
	local profile = PlayerData.get(player)
	if not profile then
		return false
	end
	local fresh = defaultProfile()
	profile.version = fresh.version
	profile.money = fresh.money
	profile.totalEarned = fresh.totalEarned
	profile.garageLevel = fresh.garageLevel
	profile.nextId = fresh.nextId
	profile.buses = fresh.buses
	profile.lines = fresh.lines
	profile.tutorial = fresh.tutorial -- QA: rehber yeniden denenebilsin (rebirth bunu yapmamalı: rehber ömür boyu)
	-- QA: günlük seri, sayaçlar ve hedefler de baştan (rebirth bunları korumalı: ömür boyu; gelir sayacı tur başına)
	profile.daily = fresh.daily
	profile.income = fresh.income
	profile.stats = fresh.stats
	profile.goals = fresh.goals
	-- QA: rebirth sayacı ve bu turun kazancı da baştan; oyuncu bulunduğu şehirde kalır (seçim kartı açılmaz)
	profile.rebirths = fresh.rebirths
	profile.runEarned = fresh.runEarned
	profile.pick = "none"
	StopUpgrade.reset(profile) -- durak yükseltmeleri tur başına (rebirth de sıfırlar)
	-- QA: sen yokken kazanç ve 2x bileti de baştan; işlenmiş satın almalar korunur (bir alım iki kez verilmesin)
	profile.offline = fresh.offline
	profile.boostLeft = fresh.boostLeft
	-- QA: günlük görevler de baştan (bugünün görevleri yeniden kurulur); haftalık sayaç (herkese açık sıralama) ve
	-- kullanılmış kodlar korunur (kodları "codes" yönetici komutu unutturur)
	profile.quests = fresh.quests
	-- ayarlar (sesler), açılmış bölgeler ve Terminalim (renk, stil, süsler) QA sıfırlamasında da korunur: oyuncunun
	-- tercihi, ilerleme değil (Terminalim'i "terminal" yönetici komutu sıfırlar)
	PlayerData.changed.fire(player)
	return true
end

--- Yeni kimlik (araç "b", hat "h" önekiyle).
function PlayerData.newId(player: Player, prefix: string): string?
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end
	local id = `{prefix}{profile.nextId}`
	profile.nextId += 1
	return id
end

function PlayerData.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn(`[PlayerData] DataStore açılamadı: {result}`)
	end
	game:BindToClose(onClose)
end

function PlayerData.start()
	if started then
		return
	end
	started = true
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	autosaveLoop()
end

return PlayerData
