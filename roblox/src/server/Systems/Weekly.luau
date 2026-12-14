--!strict
-- Haftalık sıralama (kurallar Util/Weekly, ayarlar Config.WEEKLY). Hafta ISO haftasıdır (UTC Pazartesi), saat hep
-- sunucunun os.time()'ı.
--   * Sayaç: her sefer geliri (PlayerData.earned) Profile.weekly.earned'e yazılır; hafta dönünce sayaç sıfırlanır,
--     eski haftanın son değeri bir kez daha yazılır. Sen yokken kazancı, ödüller ve kodlar yazılmaz (earned değil).
--   * Yazma: haftanın OrderedDataStore'una (Weekly.storeName) anahtar = oyuncu numarası, değer = kazanç (tam sayı).
--     Oyuncu başına en çok WRITE_SECONDS'ta bir (yalnız değiştiyse) ve çıkışta; yazma bütçesi azsa ertelenir.
--     UpdateAsync büyük olanı tutar: yolculukta iki sunucunun gecikmeli yazıları ya da geri alınan bir sürüm değeri
--     küçültemez.
--   * Okuma: her sunucu ilk RANKED'i READ_SECONDS'ta bir okur (okuma bütçesine bakarak). Gösterilen liste bu okuma ile
--     sunucudaki oyuncuların canlı kazancının birleşimidir (BOARD_SECONDS'ta bir kurulur); ilk TOP'un görünen adları
--     (Roblox görünen adı, oyuncunun yazdığı metin değil) UserService'ten bir kez sorulup önbelleğe alınır.
--   * Ödül: girişte ve oyun sırasında (döngü her TICK'te) bakılır. Bekleyen geçmiş hafta (Util/Weekly.pending: önce
--     prior, sonra check) bitip GRACE_SECONDS geçtiyse o haftanın ilk 10'u (sunucu başına bir kez) okunur; oyuncu
--     oradaysa REWARDS[sıra] × gelir payı bir kez kasaya geçer (seferden kazanılmış sayılmaz) ve o hafta kapanır.
--     Okuma o an bitmediyse ya da başarısızsa yeniden denenir. Oyun sırasında dönen hafta da bekleme bitince aynı
--     oturumda ödenir; bakılmamış bir hafta yeni haftanın kontrolüyle ezilmez (en çok iki hafta bekler).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserService = game:GetService("UserService")

local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local DailyReward = require(ReplicatedStorage.Shared.Util.DailyReward)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local WeeklyRules = require(ReplicatedStorage.Shared.Util.Weekly)
local Notify = require(script.Parent.Parent.Lib.Notify)
local PlayerData = require(script.Parent.PlayerData)

local RULES: WeeklyRules.Rules = Config :: any
local OPTIONS = Config.WEEKLY
local TICK = 5
local BOARD_SECONDS = 5 -- birleşik liste en çok bu kadar saniyede bir kurulur
local RETRY_SECONDS = 60 -- başarısız okuma/yazmadan sonra bekleme
local MIN_BUDGET = 3 -- bütçe bundan azsa istek ertelenir

type Writer = {
	written: number, -- depoya son yazılan değer (bu hafta)
	week: number, -- o değerin haftası
	nextWrite: number, -- os.clock
	busy: boolean,
}

type Board = {
	week: number,
	stored: { WeeklyRules.Entry }, -- depodan okunan ilk RANKED
	readAt: number, -- os.clock; -inf = hiç
	reading: boolean,
	merged: { WeeklyRules.Entry }, -- depodaki + canlı, sıralı
	mergedAt: number,
}

local Weekly = {}

local profiles: { [Player]: Types.Profile } = {} -- çıkışta PlayerData.get nil döner: başvuru burada tutulur
local writers: { [Player]: Writer } = {}
local names: { [number]: string } = {} -- oyuncu numarası → görünen ad
local naming = false
local past: { [number]: { WeeklyRules.Entry } } = {} -- biten haftaların ilk 10'u (sunucu başına bir kez okunur)
local pastReading: { [number]: boolean } = {}
local pastFailedAt: { [number]: number } = {}
local checking: { [Player]: boolean } = {} -- ödül kontrolü süren oyuncular (giriş ya da döngü başlatır)
local board: Board = { week = 0, stored = {}, readAt = -math.huge, reading = false, merged = {}, mergedAt = -math.huge }
local started = false

local warned: { [string]: boolean } = {}

local function now(): number
	return os.time()
end

-- Aynı tür uyarı bir kez (Studio'da DataStore kapalıyken günlük dolmasın)
local function warnOnce(kind: string, message: string)
	if not warned[kind] then
		warned[kind] = true
		warn(message)
	end
end

local function budget(kind: Enum.DataStoreRequestType): number
	local ok, value = pcall(function(): number
		return DataStoreService:GetRequestBudgetForRequestType(kind)
	end)
	return if ok then value else 0
end

local function storeFor(week: number): OrderedDataStore?
	local ok, result = pcall(function(): OrderedDataStore
		return DataStoreService:GetOrderedDataStore(WeeklyRules.storeName(RULES, week))
	end)
	if not ok then
		warnOnce("open", `[Weekly] sıralama deposu açılamadı: {result}`)
		return nil
	end
	return result
end

-- Depodan okunan sayfa → girişler (bozuk satır düşer)
local function readTop(week: number, count: number): { WeeklyRules.Entry }?
	local store = storeFor(week)
	if not store then
		return nil
	end
	local ok, result = pcall(function(): { WeeklyRules.Entry }
		local pages = store:GetSortedAsync(false, count)
		local entries: { WeeklyRules.Entry } = {}
		for _, item in pages:GetCurrentPage() do
			local row = item :: any
			local userId = tonumber(row.key)
			local amount = row.value
			if userId and userId > 0 and typeof(amount) == "number" and amount > 0 then
				table.insert(entries, { userId = math.floor(userId), amount = math.floor(amount) })
			end
		end
		return entries
	end)
	if not ok then
		warnOnce("read", `[Weekly] sıralama okunamadı: {result}`)
		return nil
	end
	return result
end

-- Değeri yazar (büyük olan kalır); başarı döner
local function writeValue(week: number, userId: number, amount: number): boolean
	local store = storeFor(week)
	if not store then
		return false
	end
	local value = math.floor(amount)
	local ok, err = pcall(function()
		store:UpdateAsync(tostring(userId), function(old: any): any
			if typeof(old) == "number" and old >= value then
				return nil -- depodaki zaten büyük ya da eşit: yazma
			end
			return value
		end)
	end)
	if not ok then
		warnOnce("write", `[Weekly] {userId}: sıralamaya yazılamadı: {err}`)
	end
	return ok
end

-- Sayaç bu haftaya geçer; eski haftanın son değeri yazılır
local function roll(player: Player, profile: Types.Profile)
	local week = WeeklyRules.weekOf(now())
	local oldWeek, oldEarned = WeeklyRules.roll(profile.weekly, week)
	local writer = writers[player]
	-- eski haftanın son değeri, ancak o haftanın ödülleri dağıtılmadan önce (bekleme süresi içinde) yazılır
	local late = oldWeek ~= nil and now() > WeeklyRules.endsAt(oldWeek) + OPTIONS.GRACE_SECONDS
	if oldWeek and writer and not late and not (writer.week == oldWeek and writer.written >= oldEarned) then
		task.spawn(writeValue, oldWeek, player.UserId, oldEarned)
	end
	if writer and writer.week ~= week then
		writer.week = week
		writer.written = 0
	end
end

local function flushPlayer(player: Player, profile: Types.Profile, force: boolean)
	local writer = writers[player]
	if not writer or (writer.busy and not force) then
		return -- (zorunlu son yazı süren yazıyı beklemez: UpdateAsync büyük olanı tutar)
	end
	local clock = os.clock()
	if not force and clock < writer.nextWrite then
		return
	end
	local state = profile.weekly
	if state.earned <= 0 or (writer.week == state.week and writer.written >= state.earned) then
		writer.nextWrite = clock + OPTIONS.WRITE_SECONDS
		return
	end
	if not force and budget(Enum.DataStoreRequestType.SetIncrementSortedAsync) < MIN_BUDGET then
		writer.nextWrite = clock + 30
		return
	end
	local week, amount = state.week, state.earned
	writer.busy = true
	writer.nextWrite = clock + OPTIONS.WRITE_SECONDS
	task.spawn(function()
		local ok = writeValue(week, player.UserId, amount)
		writer.busy = false
		if ok then
			if writer.week == week then
				writer.written = math.max(writer.written, amount)
			end
		else
			writer.nextWrite = os.clock() + RETRY_SECONDS
		end
	end)
end

-- İlk TOP'un bilinmeyen adları (UserService; olmazsa kullanıcı adı); hepsi ayrı iş parçacığında
local function resolveNames(entries: { WeeklyRules.Entry })
	if naming then
		return
	end
	local missing: { number } = {}
	for index, entry in entries do
		if index > OPTIONS.TOP then
			break
		end
		if names[entry.userId] == nil then
			local here = Players:GetPlayerByUserId(entry.userId)
			if here then
				names[entry.userId] = here.DisplayName
			else
				table.insert(missing, entry.userId)
			end
		end
	end
	if #missing == 0 then
		return
	end
	naming = true
	task.spawn(function()
		local ok, infos = pcall(function(): { any }
			return UserService:GetUserInfosByUserIdsAsync(missing)
		end)
		if ok and typeof(infos) == "table" then
			for _, info in infos do
				if typeof(info) == "table" and typeof(info.Id) == "number" and typeof(info.DisplayName) == "string" then
					names[info.Id] = string.sub(info.DisplayName, 1, 40)
				end
			end
		end
		for _, userId in missing do
			if names[userId] == nil then
				local found, name = pcall(function(): string
					return Players:GetNameFromUserIdAsync(userId)
				end)
				names[userId] = if found and typeof(name) == "string" then string.sub(name, 1, 40) else ""
			end
		end
		naming = false
	end)
end

local function refreshStored(week: number)
	if board.reading then
		return
	end
	if board.week == week and os.clock() < board.readAt + OPTIONS.READ_SECONDS then
		return
	end
	if budget(Enum.DataStoreRequestType.GetSortedAsync) < MIN_BUDGET then
		return
	end
	board.reading = true
	task.spawn(function()
		local entries = readTop(week, OPTIONS.RANKED)
		board.reading = false
		if entries then
			board.week = week
			board.stored = entries
			board.readAt = os.clock()
			board.mergedAt = -math.huge
		else
			board.readAt = os.clock() - OPTIONS.READ_SECONDS + RETRY_SECONDS
		end
	end)
end

-- Depodaki liste + bu sunucudaki oyuncuların canlı kazancı (bu hafta)
local function rebuild(week: number)
	if board.week ~= week then
		board.week = week
		board.stored = {}
		board.readAt = -math.huge
	end
	local live: { WeeklyRules.Entry } = {}
	for player, profile in profiles do
		if profile.weekly.week == week and profile.weekly.earned > 0 then
			table.insert(live, { userId = player.UserId, amount = profile.weekly.earned })
			names[player.UserId] = player.DisplayName
		end
	end
	board.merged = WeeklyRules.merge(board.stored, live)
	board.mergedAt = os.clock()
	resolveNames(board.merged)
end

local function mergedBoard(): { WeeklyRules.Entry }
	local week = WeeklyRules.weekOf(now())
	if board.week ~= week or os.clock() >= board.mergedAt + BOARD_SECONDS then
		rebuild(week)
	end
	return board.merged
end

-- Geçmiş haftanın ödül kontrolü (zamanı geldiyse; ilk 10 sunucu başına bir kez okunur). Bitince checking düşer.
local function checkReward(player: Player, profile: Types.Profile)
	local state = profile.weekly
	if not WeeklyRules.due(RULES, state, now()) then
		checking[player] = nil
		return
	end
	local week = WeeklyRules.pending(state)
	if week <= state.rewarded then
		WeeklyRules.resolve(state, week)
		if not WeeklyRules.due(RULES, state, now()) then
			checking[player] = nil -- daha eski/yeni bekleyen varsa kontrol sürer
		end
		return
	end
	local top = past[week]
	if not top then
		if pastReading[week] or os.clock() < (pastFailedAt[week] or -math.huge) + RETRY_SECONDS then
			return
		end
		if budget(Enum.DataStoreRequestType.GetSortedAsync) < MIN_BUDGET then
			return
		end
		pastReading[week] = true
		task.spawn(function()
			local entries = readTop(week, OPTIONS.TOP)
			pastReading[week] = nil
			if entries then
				past[week] = entries
			else
				pastFailedAt[week] = os.clock()
			end
		end)
		return
	end
	local rank = 0
	for index, entry in top do
		if entry.userId == player.UserId then
			rank = index
			break
		end
	end
	WeeklyRules.resolve(state, week)
	if not WeeklyRules.due(RULES, state, now()) then
		checking[player] = nil -- daha eski/yeni bekleyen varsa kontrol sürer
	end
	local amount = WeeklyRules.reward(RULES, rank, DailyReward.reference(profile.income, DailyReward.dayOf(now())))
	if amount > 0 and PlayerData.addMoney(player, amount) then
		Notify.send(
			player,
			Strings.fill(
				Strings.of(player).WeeklyReward,
				{ rank = rank, amount = Format.money(amount, Strings.lang(player)) }
			),
			"success"
		)
	end
	PlayerData.changed.fire(player)
end

--- İstemciye giden "Bu hafta" kartı: ilk TOP (canlı birleşik liste), oyuncunun kazancı ve sırası.
function Weekly.info(player: Player): Types.WeeklyInfo
	local week = WeeklyRules.weekOf(now())
	local profile = PlayerData.get(player)
	local mine = if profile and profile.weekly.week == week then profile.weekly.earned else 0
	local merged = mergedBoard()
	local top: { Types.WeeklyRow } = {}
	for index, entry in merged do
		if index > OPTIONS.TOP then
			break
		end
		local row: Types.WeeklyRow = {
			name = names[entry.userId] or "",
			amount = entry.amount,
			me = entry.userId == player.UserId,
		}
		table.insert(top, row)
	end
	return {
		week = week,
		endsAt = WeeklyRules.endsAt(week),
		top = top,
		mine = mine,
		rank = WeeklyRules.rank(RULES, merged, player.UserId, mine),
	}
end

--- Giriş kontrolü: geçmiş haftanın ödülü bekliyorsa kontrolü başlatır (okuma bitince döngü öder). Sürüyor mu döner.
function Weekly.checkLogin(player: Player): boolean
	local profile = profiles[player]
	if not profile then
		return false
	end
	roll(player, profile)
	if WeeklyRules.due(RULES, profile.weekly, now()) then
		checking[player] = true
		checkReward(player, profile)
	end
	return checking[player] == true
end

--- QA: oyuncunun değerini hemen yazar ve listeyi yeniden okur.
function Weekly.flushNow(player: Player): boolean
	local profile = profiles[player]
	if not profile then
		return false
	end
	roll(player, profile)
	flushPlayer(player, profile, true)
	board.readAt = -math.huge
	board.mergedAt = -math.huge
	refreshStored(WeeklyRules.weekOf(now()))
	return true
end

--- QA: geçen haftayı `rank`. bitirmiş gibi ödülü verir (depoya bakmadan; ödülü dener).
function Weekly.grantReward(player: Player, rank: number): number
	local profile = PlayerData.get(player)
	if not profile then
		return 0
	end
	local amount = WeeklyRules.reward(RULES, rank, DailyReward.reference(profile.income, DailyReward.dayOf(now())))
	if amount > 0 and PlayerData.addMoney(player, amount) then
		Notify.send(
			player,
			Strings.fill(
				Strings.of(player).WeeklyReward,
				{ rank = rank, amount = Format.money(amount, Strings.lang(player)) }
			),
			"success"
		)
	end
	return amount
end

local function onLoaded(player: Player, profile: Types.Profile)
	profiles[player] = profile
	writers[player] = {
		written = 0,
		week = profile.weekly.week,
		-- ilk yazı biraz sonra ve oyuncular arasında dağınık
		nextWrite = os.clock() + 60 + player.UserId % 60,
		busy = false,
	}
	Weekly.checkLogin(player)
	PlayerData.changed.fire(player)
end

local function onEarned(player: Player, amount: number)
	local profile = profiles[player]
	if not profile then
		return
	end
	roll(player, profile)
	WeeklyRules.add(profile.weekly, amount)
end

local function onRemoving(player: Player)
	local profile = profiles[player]
	if profile then
		roll(player, profile)
		flushPlayer(player, profile, true) -- son değer (kayıttan önce; yazı kendi iş parçacığında)
	end
	profiles[player] = nil
	writers[player] = nil
	checking[player] = nil
	board.mergedAt = -math.huge
end

function Weekly.init()
	PlayerData.loaded.connect(onLoaded)
	PlayerData.earned.connect(onEarned)
	PlayerData.removing.connect(onRemoving)
end

function Weekly.start()
	if started then
		return
	end
	started = true
	while true do
		local week = WeeklyRules.weekOf(now())
		refreshStored(week)
		for player, profile in profiles do
			if player.Parent == Players then
				roll(player, profile)
				flushPlayer(player, profile, false)
				-- oyun sırasında biten haftanın bekleme süresi de dolmuş olabilir: ödül oturumda kapanır
				if not checking[player] and WeeklyRules.due(RULES, profile.weekly, now()) then
					checking[player] = true
				end
				if checking[player] then
					checkReward(player, profile)
				end
			end
		end
		task.wait(TICK)
	end
end

return Weekly
