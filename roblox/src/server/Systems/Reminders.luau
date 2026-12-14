--!strict
-- Roblox deneyim bildirimleri (kurallar Util/Reminder, ayarlar Config.NOTIFY). Config.NOTIFY.templateId "" iken HİÇBİR
-- ŞEY yapılmaz: izin sorulmaz, MemoryStore'a yazılmaz, istek gitmez, döngü çalışmaz. Sahibin yapacakları README'de
-- ("Deneyim bildirimleri").
-- Açıkken:
--   * İzin: oyuncunun oyundayken aldığı ilk "sen yokken" kazancından sonra (Offline.claimed) istemciye bir kez
--     NotifyOptIn gider; istemci ExperienceNotificationService:CanPromptOptInAsync / PromptOptIn ile sorar
--     (Controllers/NotifyOptIn). Profile.notifyAsked ile oyuncu başına bir kez.
--   * Kuyruk: izni sorulmuş, ölçülmüş bir geliri ve otobüsü olan oyuncu çıkınca, "sen yokken" kazancının dolacağı an
--     (çıkış + OFFLINE.MAX_SECONDS = 8 sa) MemoryStore sıralı haritasına yazılır (sıralama anahtarı vade). Oyuncu bir
--     sunucuya yeniden girince kaydı silinir.
--   * Gönderim: her sunucu pollSeconds'ta bir vadesi gelenleri okur; kaydı UpdateAsync ile kendine ayırır (iki sunucu
--     aynı bildirimi göndermesin), oyuncu bu sunucudaysa ya da bugün bildirim aldıysa (ayrı haritada gün işareti) siler,
--     değilse Open Cloud "user notifications" isteğini HttpService ile yollar. Anahtar kodda değil: HttpService:GetSecret
--     (secretName). Geçici hatada (429, 5xx) en çok `retries` kez, `retrySeconds` arayla yeniden denenir.
-- Metin sahibin Creator Hub'da yazdığı bildirim metnidir (templateId); oyun yalnız hangi metnin gideceğini seçer.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local Reminder = require(ReplicatedStorage.Shared.Util.Reminder)
local Offline = require(script.Parent.Offline)
local PlayerData = require(script.Parent.PlayerData)

local Reminders = {}

local profiles: { [Player]: Types.Profile } = {}
local optInEvent: RemoteEvent? = nil
local claimSeq = 0
local warned: { [string]: boolean } = {}
local rng = Random.new()

-- Ayarlar her çağrıda okunur (denemeler Config.NOTIFY'ı değiştirebilir)
local function options(): Reminder.Options
	return Config.NOTIFY
end

local function warnOnce(kind: string, text: string)
	if warned[kind] then
		return
	end
	warned[kind] = true
	warn(`[Bildirim] {text}`)
end

--- Bildirimler açık mı (Config.NOTIFY.templateId dolu)?
function Reminders.enabled(): boolean
	return Reminder.enabled(options())
end

local function sortedMap(name: string): any
	local ok, map = pcall(function(): any
		return MemoryStoreService:GetSortedMap(name)
	end)
	return if ok then map else nil
end

local function pendingMap(): any
	return sortedMap(options().mapName)
end

local function sentMap(): any
	return sortedMap(options().mapName .. "_sent")
end

--- Oyuncuyu kuyruğa yazar: vade çıkış + "sen yokken" üst sınırı. Yazıldıysa true.
function Reminders.queue(userId: number, leftAt: number): boolean
	local map = pendingMap()
	if not map then
		return false
	end
	local due = Reminder.dueAt(leftAt, Config.OFFLINE.MAX_SECONDS)
	local ok = pcall(function()
		map:SetAsync(Reminder.pendingKey(userId), { due = due, tries = 0 }, Reminder.keepSeconds(leftAt, due), due)
	end)
	return ok
end

-- Open Cloud isteği. Döner: "ok" | "retry" | "drop" ve yanıt kodu (istek gitmediyse 0)
local function send(userId: number): (string, number) -- Reminder.Outcome
	local opts = options()
	local universe = game.GameId
	if universe <= 0 then
		warnOnce("universe", "yayınlanmamış yer (GameId 0): bildirim gönderilmez")
		return "drop", 0
	end
	local okSecret, secret = pcall(function(): any
		return (HttpService :: any):GetSecret(opts.secretName)
	end)
	if not okSecret then
		warnOnce("secret", `gizli değer okunamadı ("{opts.secretName}"): {secret}`)
		return "retry", 0
	end
	local okBody, body = pcall(function(): string
		return HttpService:JSONEncode(Reminder.body(opts, universe))
	end)
	if not okBody then
		return "drop", 0
	end
	local okRequest, response = pcall(function(): any
		return (HttpService :: any):RequestAsync({
			Url = Reminder.url(userId),
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json", ["x-api-key"] = secret },
			Body = body,
		})
	end)
	if not okRequest then
		warnOnce("request", `istek gönderilemedi (HTTP istekleri açık mı?): {response}`)
		return "retry", 0
	end
	local status = if typeof(response) == "table" and typeof(response.StatusCode) == "number"
		then response.StatusCode
		else 0
	local outcome = Reminder.outcome(status)
	if outcome ~= "ok" then
		warnOnce(`status{status}`, `Open Cloud yanıtı {status}`)
	end
	return outcome, status
end

-- Vadesi gelen bir kayıt: sunucuya ayır, gerekiyorsa gönder. Döner: "sent" | "skipped" | "retry" | "dropped" | "busy"
local function process(map: any, sent: any, key: string, now: number): string
	local userId = Reminder.userOf(key)
	local function remove()
		pcall(function()
			map:RemoveAsync(key)
		end)
	end
	if not userId then
		remove()
		return "dropped"
	end
	local opts = options()
	claimSeq += 1
	local token = `{game.JobId}:{claimSeq}`
	local claimed: any = nil
	local ok = pcall(function()
		claimed = map:UpdateAsync(key, function(old: any): (any, any)
			local entry = Reminder.entry(old)
			if not entry or entry.due > now then
				return nil, nil
			end
			if typeof(old.claimUntil) == "number" and old.claimUntil > now then
				return nil, nil -- başka bir sunucu bunun üstünde
			end
			return { due = entry.due, tries = entry.tries, claim = token, claimUntil = now + opts.claimSeconds },
				entry.due
		end, Reminder.keepSeconds(now, now))
	end)
	if not ok or typeof(claimed) ~= "table" or claimed.claim ~= token then
		return "busy"
	end
	local entry = Reminder.entry(claimed)
	if not entry or Players:GetPlayerByUserId(userId) then
		remove() -- oyunda: hatırlatmaya gerek yok
		return "skipped"
	end
	local day = Reminder.dayOf(now)
	local okSent, sentDay = pcall(function(): any
		return sent:GetAsync(Reminder.sentKey(userId))
	end)
	if okSent and sentDay == day then
		remove() -- bugün zaten bir bildirim gitti (günde en çok bir)
		return "skipped"
	end
	local outcome = send(userId)
	if outcome == "ok" then
		pcall(function()
			sent:SetAsync(Reminder.sentKey(userId), day, Reminder.markSeconds(now))
		end)
		remove()
		return "sent"
	elseif outcome == "retry" and entry.tries + 1 < opts.retries then
		local due = now + opts.retrySeconds
		pcall(function()
			map:SetAsync(key, { due = due, tries = entry.tries + 1 }, Reminder.keepSeconds(now, due), due)
		end)
		return "retry"
	end
	remove()
	return "dropped"
end

--- Vadesi gelenleri bir kez işler (döngü ve denemeler). Gönderilen bildirim sayısını döndürür.
function Reminders.poll(): number
	if not Reminders.enabled() then
		return 0
	end
	local map, sent = pendingMap(), sentMap()
	if not map or not sent then
		return 0
	end
	local now = os.time()
	local opts = options()
	local ok, items = pcall(function(): any
		return map:GetRangeAsync(
			Enum.SortDirection.Ascending,
			math.clamp(opts.batch, 1, 200),
			nil,
			{ sortKey = now + 1 }
		)
	end)
	if not ok or typeof(items) ~= "table" then
		return 0
	end
	local count = 0
	for _, item in items do
		if typeof(item) == "table" and typeof(item.key) == "string" then
			local entry = Reminder.entry(item.value)
			if entry and entry.due <= now and process(map, sent, item.key, now) == "sent" then
				count += 1
			end
		end
	end
	return count
end

--- Yönetici paneli: izin penceresini yeniden açtırır ve oyuncunun kendisine hemen bir bildirim dener (kuyruk ve günlük
--- sınır yok). Döner: "off" (kapalı) ya da sonuç ve yanıt kodu.
function Reminders.test(player: Player): (string, number)
	if not Reminders.enabled() then
		return "off", 0
	end
	local event = optInEvent
	if event then
		event:FireClient(player)
	end
	local outcome, status = send(player.UserId)
	return outcome, status
end

local function onClaimed(player: Player, _amount: number, _auto: boolean)
	if not Reminders.enabled() then
		return
	end
	local profile = PlayerData.get(player) -- çıkışta kendiliğinden alınan kazançta nil: sorulmaz
	if not profile or profile.notifyAsked then
		return
	end
	profile.notifyAsked = true
	PlayerData.changed.fire(player)
	local event = optInEvent
	if event then
		event:FireClient(player)
	end
end

local function onLoaded(player: Player, profile: Types.Profile)
	profiles[player] = profile
	if not Reminders.enabled() then
		return
	end
	local userId = player.UserId
	task.spawn(function()
		local map = pendingMap()
		if map then
			pcall(function()
				map:RemoveAsync(Reminder.pendingKey(userId)) -- döndü: bekleyen hatırlatma silinir
			end)
		end
	end)
end

local function onRemoving(player: Player)
	local profile = profiles[player]
	profiles[player] = nil
	if not profile or not Reminders.enabled() then
		return
	end
	if Reminder.shouldQueue(profile.notifyAsked, profile.offline.rate, #profile.buses) then
		task.spawn(Reminders.queue, player.UserId, os.time())
	end
end

function Reminders.init()
	optInEvent = Net.event("NotifyOptIn")
	PlayerData.loaded.connect(onLoaded)
	PlayerData.removing.connect(onRemoving)
	Offline.claimed.connect(onClaimed)
end

function Reminders.start()
	if not Reminders.enabled() then
		return -- kapalı: döngü yok, MemoryStore'a hiç istek gitmez
	end
	while true do
		task.wait(options().pollSeconds + rng:NextNumber() * 10)
		Reminders.poll()
	end
end

return Reminders
