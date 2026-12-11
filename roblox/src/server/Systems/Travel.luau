--!strict
-- Şehirler arası yolculuk: her sunucu tek şehir çalıştırır (Lib/CityBoot). Oyuncunun şehri (Profile.cityId) bu
-- sunucunun şehri değilse oyuncu kendi şehrinin sunucusuna ışınlanır; seçim bekleyen oyuncuya (yeni oyuncu ya da
-- rebirth sonrası) seçim kartı açılır, seçimi ChooseCity ile gelir.
--
-- Sunucu bulma (Util/Matchmaking):
--   - Varsayılan şehir (İstanbul) herkese açık sunucularda: giriş kodu olmadan TeleportAsync (Roblox eşleştirir).
--   - Öteki şehirler ayrılmış sunucularda. Önce şehrin açık sunucuları (MemoryStore sıralı haritası) arasından yeri
--     olan en kalabalığı UpdateAsync ile tutulur; yoksa ReserveServer → kayıt (DataStore "ps_<PrivateServerId>" →
--     şehir + kod) IŞINLAMADAN ÖNCE yazılır → açık sunucu listesine 1 oyuncuyla eklenir.
--   - Ayrılmış sunucu MemoryStore'a nabız atar (oyuncu sayısı, en çok oyuncu); kayıt süresiyle düşer, kapanışta silinir.
-- Işınlanma TeleportAsync + TeleportOptions (TeleportData: { cityId }) ile; hata ya da TeleportInitFailed'da birkaç
-- kez yeniden denenir. Hepsi olmazsa oyuncu kalır: "Tekrar dene" ya da yeni turdaysa "Burada devam et" (bu sunucunun
-- şehrini benimser). Studio'da ışınlanma olmaz: günlüğe yazılır, oyuncu yeni turdaysa burada kalır.

local MemoryStoreService = game:GetService("MemoryStoreService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Cities = require(ReplicatedStorage.Shared.Cities)
local City = require(ReplicatedStorage.Shared.City)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Matchmaking = require(ReplicatedStorage.Shared.Util.Matchmaking)
local CityBoot = require(script.Parent.Parent.Lib.CityBoot)
local Guard = require(script.Parent.Parent.Lib.Guard)
local TravelState = require(script.Parent.Parent.Lib.TravelState)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local TELEPORT_ATTEMPTS = 3
local STORE_ATTEMPTS = 3
local CLAIM_ATTEMPTS = 3
local GOING_TIMEOUT = 45 -- ışınlanma bu kadar saniyede bitmediyse başarısız sayılır
local DEFAULT_MAX = 16 -- yeni ayrılmış sunucunun ilk nabzına kadar varsayılan en çok oyuncu
-- Dünya sunucusu en çok herkesin açık olan ilk bölgesindeki (Avrupa) garaj sayısı kadar oyuncu alır: fazlası kilitli
-- bölgede (Çin, Japonya…) garaj alırdı, kamera oraya inerdi. tests/sim/world.luau bunu garaj listesiyle denetler.
local WORLD_MAX = 8

--- Bu türde bir sunucunun en çok oyuncusu (MaxPlayers'tan ayrı: matchmaking listesindeki üst sınır)
local function capacityOf(kind: string, depots: number): number
	return math.min(Players.MaxPlayers, if kind == "world" then WORLD_MAX else depots)
end

local Travel = {}
Travel.WORLD_MAX = WORLD_MAX

local busy: { [Player]: boolean } = {} -- yolculuk hazırlanıyor (aynı anda ikinci istek yok)
local attempts: { [Player]: number } = {} -- bu yolculuktaki ışınlanma denemesi
local trips: { [Player]: number } = {} -- başlayan her ışınlanmada artar: eski denemenin süre sayacı yenisini düşürmesin
local isStudio = RunService:IsStudio()

-- ---------------------------------------------------------------- yardımcılar

local function cityName(player: Player, id: string): string
	return Cities.name(id, Strings.lang(player))
end

-- Seçim kartındaki şehirler (pick = "region" iken açılabilecek bölgeler)
function Travel.choices(profile: Types.Profile): { string }
	if profile.pick == "start" then
		return table.clone(Cities.START)
	elseif profile.pick == "region" then
		return Cities.regionChoices(profile.regions) -- bölge kimlikleri (ChooseRegion)
	elseif profile.pick == "travel" then
		return Cities.available(profile.regions)
	end
	return {}
end

-- Yolculuk olmazsa oyuncu bu sunucunun şehrinde kalabilir mi: yeni turda (otobüs, hat yok) ve bu şehir ona açık.
-- Studio'da şehir kilidi yok: DevCityId ile açılan şehir (ör. Berlin) yeni profille denenebilsin.
function Travel.canStay(profile: Types.Profile): boolean
	return #profile.buses == 0 and #profile.lines == 0 and (isStudio or Cities.canVisit(City.ID, profile.regions))
end

local function retry<T>(label: string, count: number, fn: () -> T): (boolean, T?)
	for attempt = 1, count do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(`[Travel] {label} ({attempt}/{count}): {result}`)
		if attempt < count then
			task.wait(Matchmaking.backoff(attempt))
		end
	end
	return false, nil
end

local function openMap(cityId: string): MemoryStoreSortedMap?
	local ok, map = pcall(function(): MemoryStoreSortedMap
		return MemoryStoreService:GetSortedMap(Matchmaking.mapName(cityId))
	end)
	if not ok then
		warn(`[Travel] açık sunucu listesi açılamadı: {map}`)
		return nil
	end
	return map
end

-- Şehrin açık sunucularından birinde yer tutar; giriş kodu ya da nil
local function claimServer(cityId: string): string?
	local map = openMap(cityId)
	if not map then
		return nil
	end
	local exclude: { [string]: boolean } = {}
	for _ = 1, CLAIM_ATTEMPTS do
		local ok, entries = pcall(function(): { any }
			return map:GetRangeAsync(Enum.SortDirection.Descending, 100)
		end)
		if not ok then
			warn(`[Travel] açık sunucular okunamadı: {entries}`)
			return nil
		end
		local key = Matchmaking.pick(entries :: { Matchmaking.Entry }, os.time(), exclude)
		if not key then
			return nil
		end
		local claimed: Matchmaking.Server? = nil
		local updated = pcall(function()
			map:UpdateAsync(key, function(old: any): any
				claimed = Matchmaking.claim(old, os.time())
				return claimed
			end, Matchmaking.EXPIRY)
		end)
		local server = claimed
		if updated and server then
			return server.code
		end
		exclude[key] = true -- doldu ya da bayatladı: bir sonrakine bak
	end
	return nil
end

-- Yeni ayrılmış sunucu: kayıt ışınlamadan ÖNCE yazılır (sunucu şehrini oradan okur); giriş kodu ya da nil
local function reserveServer(cityId: string): string?
	local reserved, code, privateId = pcall(function(): (string, string)
		return TeleportService:ReserveServer(game.PlaceId)
	end)
	if not reserved or typeof(code) ~= "string" or typeof(privateId) ~= "string" or privateId == "" then
		warn(`[Travel] sunucu ayrılamadı: {code}`)
		return nil
	end
	local storeOk, store = pcall(function(): DataStore
		return DataStoreService:GetDataStore(CityBoot.STORE_NAME)
	end)
	if not storeOk then
		warn(`[Travel] sunucu kaydı deposu açılamadı: {store}`)
		return nil
	end
	local destination = Cities.get(cityId)
	local kind = if destination then destination.kind else "city"
	local written = retry("sunucu kaydı yazılamadı", STORE_ATTEMPTS, function(): boolean
		store:SetAsync(Matchmaking.recordKey(privateId), Matchmaking.record(cityId, code, os.time(), kind))
		return true
	end)
	if not written then
		return nil
	end
	-- ötekiler de buraya katılabilsin: gelen oyuncuyla birlikte açık sunucu olarak ilan edilir
	local map = openMap(cityId)
	if map then
		local max = capacityOf(kind, DEFAULT_MAX)
		local now = os.time()
		local entry = Matchmaking.server(code, 1, max, now)
		entry.claimed = now -- gelen oyuncu yolda: sunucunun ilk nabzı onu saymadan silmesin
		pcall(function()
			map:SetAsync(privateId, entry, Matchmaking.EXPIRY)
		end)
	end
	return code
end

-- ---------------------------------------------------------------- yolculuk

local fail: (Player, string) -> ()

-- Bir ışınlanma denemesi: hedef sunucuyu bulur, kaydı bırakır, TeleportAsync çağırır
local function attempt(player: Player, cityId: string): boolean
	local options = Instance.new("TeleportOptions")
	options:SetTeleportData({ cityId = cityId })
	if cityId ~= Cities.DEFAULT then
		local code = claimServer(cityId) or reserveServer(cityId)
		if not code then
			return false
		end
		-- (tür tanımlarında bu özellik eksik: any üstünden yazılır)
		local untyped: any = options
		untyped.ReservedServerAccessCode = code
	end
	if player.Parent ~= Players then
		return false
	end
	-- kilit bırakılır: varılan sunucu kaydı beklemeden yükler (ışınlanma olmazsa sonraki kayıt kilidi yeniden alır).
	-- Kayıt yazılamadıysa (DataStore kapalı) ışınlanılmaz: varılan sunucu eski kaydı yükler, bu turun ilerlemesi
	-- kaybolurdu. Oyuncu burada kalır, ilerlemesi bellekte durur; deneme sonra yinelenir.
	if not PlayerData.saveNow(player, true) then
		warn(`[Travel] {player.Name} → {cityId}: kayıt yazılamadı, ışınlanma ertelendi`)
		return false
	end
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(game.PlaceId, { player }, options)
	end)
	if not ok then
		warn(`[Travel] {player.Name} → {cityId}: ışınlanma başlamadı: {err}`)
	end
	return ok
end

-- Işınlanma başladı: oyuncu bir süre sonra çıkar; çıkmazsa başarısız sayılır. Yalnız bu deneme (trips) hâlâ
-- sürüyorsa: yeniden denemenin ya da sonraki yolculuğun sayacı ayrıdır.
local function watch(player: Player, cityId: string)
	local trip = trips[player]
	task.delay(GOING_TIMEOUT, function()
		local entry = TravelState.get(player)
		if
			trips[player] == trip
			and player.Parent == Players
			and entry.status == "going"
			and entry.target == cityId
			and not busy[player]
		then
			fail(player, cityId)
		end
	end)
end

local function go(player: Player, cityId: string)
	if busy[player] or player.Parent ~= Players then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	busy[player] = true
	attempts[player] = 0
	trips[player] = (trips[player] or 0) + 1
	TravelState.set(player, "going", cityId, false)
	State.markDirty(player)
	if isStudio then
		busy[player] = nil
		print(`[Travel] Studio: {player.Name} → {cityId} ışınlanması atlandı`)
		State.notify(player, Strings.fill(Strings.of(player).TravelStudio, { city = cityName(player, cityId) }), "info")
		fail(player, cityId)
		return
	end
	local started = false
	while not started and (attempts[player] or TELEPORT_ATTEMPTS) < TELEPORT_ATTEMPTS and player.Parent == Players do
		attempts[player] = (attempts[player] or 0) + 1
		started = attempt(player, cityId)
		if not started then
			task.wait(Matchmaking.backoff(attempts[player] or 1))
		end
	end
	busy[player] = nil
	if not started then
		fail(player, cityId)
		return
	end
	watch(player, cityId)
end

-- Yolculuk olmadı: oyuncu kalır; yeni turdaysa Studio'da kendiliğinden burada devam eder
function fail(player: Player, cityId: string)
	local profile = PlayerData.get(player)
	if not profile or player.Parent ~= Players then
		return
	end
	local stay = Travel.canStay(profile)
	if isStudio and stay then
		profile.cityId = City.ID
		profile.pick = "none"
		TravelState.clear(player)
		PlayerData.settle(player)
		State.markDirty(player)
		return
	end
	TravelState.set(player, "failed", cityId, stay)
	local failed = if cityId == Cities.WORLD
		then Strings.of(player).TravelFailedWorld
		else Strings.fill(Strings.of(player).TravelFailed, { city = cityName(player, cityId) })
	State.notify(player, failed, "error")
	State.markDirty(player)
end

--- Oyuncuyu şehrine gönderir (bu sunucunun şehriyse yerleşik sayar).
function Travel.send(player: Player, cityId: string)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	if cityId == City.ID then
		TravelState.clear(player)
		-- dünya haritasında garaj alınınca WorldWelcome zaten çıkar (Garages): ikinci karşılama yok
		if PlayerData.settle(player) and not City.IS_WORLD then
			State.notify(
				player,
				Strings.fill(Strings.of(player).CityWelcome, { city = cityName(player, cityId) }),
				"info"
			)
		end
		State.markDirty(player)
		return
	end
	task.spawn(go, player, cityId)
end

-- ChooseCity: seçim kartı (başlangıç / rebirth sonrası) ya da başarısız yolculukta yeniden dene / burada kal
local function onChooseCity(player: Player, raw: unknown)
	local id = Guard.word(raw, 32)
	local profile = PlayerData.get(player)
	if not id or not profile or not Cities.get(id) or PlayerData.isSettled(player) or busy[player] then
		return
	end
	if profile.pick == "start" then
		if not Cities.isStart(id) then
			return
		end
	elseif profile.pick == "travel" then
		if not Cities.canVisit(id, profile.regions) then
			return
		end
	else
		local entry = TravelState.get(player)
		if entry.status ~= "failed" then
			return
		end
		if id == City.ID then
			if not Travel.canStay(profile) then
				return
			end
		elseif id ~= profile.cityId then
			return
		end
	end
	profile.cityId = id
	profile.pick = "none"
	Travel.send(player, id)
end

-- Profil yüklendi: seçim bekliyorsa kart (tek seçenek varsa kendiliğinden), başka şehrin oyuncusuysa yolculuk
local function onLoaded(player: Player, profile: Types.Profile)
	if profile.pick == "region" then
		State.markDirty(player) -- bölge seçilene dek kart açık kalır (tek seçenek olsa da oyuncu seçer)
		return
	end
	if profile.pick ~= "none" then
		local choices = Travel.choices(profile)
		if #choices == 1 then
			profile.cityId = choices[1]
			profile.pick = "none"
			Travel.send(player, choices[1])
		else
			State.markDirty(player)
		end
		return
	end
	if profile.cityId ~= City.ID then
		Travel.send(player, profile.cityId)
	end
end

local function onTeleportFailed(player: Player, _result: Enum.TeleportResult, message: string)
	local entry = TravelState.get(player)
	if entry.status ~= "going" or busy[player] then
		return
	end
	warn(`[Travel] {player.Name}: ışınlanma başarısız: {message}`)
	if (attempts[player] or TELEPORT_ATTEMPTS) < TELEPORT_ATTEMPTS then
		busy[player] = true
		trips[player] = (trips[player] or 0) + 1 -- önceki denemenin süre sayacı artık geçmez
		task.spawn(function()
			task.wait(Matchmaking.backoff(attempts[player] or 1))
			attempts[player] = (attempts[player] or 0) + 1
			local started = player.Parent == Players and attempt(player, entry.target)
			busy[player] = nil
			if started then
				watch(player, entry.target)
			else
				fail(player, entry.target)
			end
		end)
	else
		fail(player, entry.target)
	end
end

-- ---------------------------------------------------------------- ayrılmış sunucunun nabzı

local function heartbeatLoop()
	local info = CityBoot.info()
	local code = info.code
	if not info.reserved or not code then
		return
	end
	local map = openMap(City.ID)
	if not map then
		return
	end
	local closing = false
	game:BindToClose(function()
		closing = true -- kapanırken atılan nabız kapanan sunucuyu yeniden açık gösterirdi
		pcall(function()
			map:RemoveAsync(info.privateId)
		end)
	end)
	while not closing do
		local count = #Players:GetPlayers()
		local max = capacityOf(City.KIND, #City.DEPOTS)
		-- UpdateAsync: yeni yer tutan (yoldaki) oyuncular canlı sayıyla silinmesin (Matchmaking.beat)
		local ok, err = pcall(function()
			map:UpdateAsync(info.privateId, function(old: any): any
				if closing then
					return nil
				end
				return Matchmaking.beat(old, code, count, max, os.time())
			end, Matchmaking.EXPIRY)
		end)
		if not ok then
			warn(`[Travel] nabız yazılamadı: {err}`)
		end
		task.wait(Matchmaking.HEARTBEAT)
	end
end

function Travel.init()
	Guard.listen("ChooseCity", 1, 3, onChooseCity)
	PlayerData.loaded.connect(function(player: Player, profile: Types.Profile)
		task.spawn(onLoaded, player, profile)
	end)
	TravelState.changed.connect(State.markDirty)
	TeleportService.TeleportInitFailed:Connect(onTeleportFailed)
	Players.PlayerRemoving:Connect(function(player: Player)
		busy[player] = nil
		attempts[player] = nil
		trips[player] = nil
		TravelState.forget(player)
	end)
end

function Travel.start()
	heartbeatLoop()
end

return Travel
