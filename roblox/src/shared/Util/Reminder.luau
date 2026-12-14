--!strict
-- Roblox deneyim bildirimlerinin saf kuralları (Roblox'suz; CI testleri okur). Sistem: Systems/Reminders.
-- Config.NOTIFY.templateId "" iken hepsi kapalıdır (Reminder.enabled false).
--   * Kuyruk: oyuncu çıkınca "sen yokken" kazancının dolacağı an (çıkış + OFFLINE.MAX_SECONDS) MemoryStore sıralı
--     haritasına yazılır: anahtar pendingKey(userId), değer { due, tries }, sıralama anahtarı due. Vadesi geçenler
--     sırayla okunur. Kayıt vadeden KEEP_AFTER saniye sonra kendiliğinden silinir (bellek kotası küçük kalsın).
--   * Günde bir: gönderilen her bildirimden sonra ayrı haritaya sentKey(userId) = UTC gün numarası yazılır (gün
--     bitince silinir); aynı gün ikinci bildirim gitmez.
--   * Gönderim: Open Cloud "user notifications" (POST /cloud/v2/users/{userId}/notifications). Yanıt: 2xx "ok", 429 ve
--     5xx geçici ("retry"), öteki hepsi kalıcı ("drop").

export type Options = {
	templateId: string,
	secretName: string,
	mapName: string,
	pollSeconds: number,
	batch: number,
	retries: number,
	retrySeconds: number,
	claimSeconds: number,
	category: string,
}

export type Outcome = "ok" | "retry" | "drop"

local Reminder = {}

Reminder.DAY_SECONDS = 86400
Reminder.KEEP_AFTER = 12 * 3600 -- vadeden sonra kaydın MemoryStore'da kalabileceği süre (yeniden denemeler için)
Reminder.MAX_EXPIRY = 45 * 86400 -- MemoryStore'un en uzun süresi
Reminder.URL = "https://apis.roblox.com/cloud/v2/users/%d/notifications"

local function finite(value: number, fallback: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

--- Bildirimler açık mı? (bildirim metni tanımlı)
function Reminder.enabled(options: Options): boolean
	return typeof(options.templateId) == "string" and string.find(options.templateId, "%S") ~= nil
end

--- Çıkıştan sonra bildirimin vadesi: "sen yokken" kazancının dolduğu an.
function Reminder.dueAt(leftAt: number, capSeconds: number): number
	return math.floor(finite(leftAt, 0) + math.max(finite(capSeconds, 0), 0))
end

--- Kuyruktaki kaydın MemoryStore süresi (sn): vadeye kalan + KEEP_AFTER, MemoryStore sınırları içinde.
function Reminder.keepSeconds(now: number, due: number): number
	local left = math.max(finite(due, 0) - finite(now, 0), 0)
	return math.clamp(math.floor(left + Reminder.KEEP_AFTER), 60, Reminder.MAX_EXPIRY)
end

--- UTC gün numarası.
function Reminder.dayOf(time: number): number
	return math.floor(finite(time, 0) / Reminder.DAY_SECONDS)
end

--- "Bugün gönderildi" işaretinin süresi: günün sonuna dek (en az bir dakika).
function Reminder.markSeconds(now: number): number
	local nextDay = (Reminder.dayOf(now) + 1) * Reminder.DAY_SECONDS
	return math.max(math.floor(nextDay - finite(now, 0)), 60)
end

function Reminder.pendingKey(userId: number): string
	return `u{math.floor(userId)}`
end

function Reminder.sentKey(userId: number): string
	return `s{math.floor(userId)}`
end

--- Kuyruk anahtarından oyuncu numarası ("u123" → 123); bozuksa nil.
function Reminder.userOf(key: unknown): number?
	if typeof(key) ~= "string" then
		return nil
	end
	local digits = string.match(key :: string, "^u(%d+)$")
	local id = if digits then tonumber(digits) else nil
	return if id and id > 0 then id else nil
end

--- Kuyruktaki değeri doğrular: { due: sayı, tries: sayı ≥ 0 }; bozuksa nil.
function Reminder.entry(raw: unknown): { due: number, tries: number }?
	if typeof(raw) ~= "table" then
		return nil
	end
	local data = raw :: { [any]: any }
	local due, tries = data.due, data.tries
	if typeof(due) ~= "number" or due ~= due or due == math.huge or due == -math.huge then
		return nil
	end
	local count = if typeof(tries) == "number" and tries == tries and tries >= 0 and tries < 1e6 then tries else 0
	return { due = due, tries = math.floor(count) }
end

--- Oyuncu çıkarken kuyruğa yazılmalı mı? İzin bir kez sorulmuş, ölçülmüş bir geliri ve otobüsü olan oyuncu.
function Reminder.shouldQueue(asked: boolean, rate: number, buses: number): boolean
	return asked and finite(rate, 0) > 0 and buses > 0
end

--- Open Cloud yanıt kodunun anlamı.
function Reminder.outcome(status: number): Outcome
	if status >= 200 and status < 300 then
		return "ok"
	elseif status == 429 or status >= 500 then
		return "retry"
	end
	return "drop"
end

--- İstek adresi.
function Reminder.url(userId: number): string
	return string.format(Reminder.URL, math.floor(userId))
end

--- İstek gövdesi (JSON'a çevrilecek tablo). universeId: game.GameId.
function Reminder.body(options: Options, universeId: number): { [string]: any }
	return {
		source = { universe = `universes/{math.floor(universeId)}` },
		payload = {
			message_id = options.templateId,
			type = "MOMENT",
			join_experience = { launch_data = "offline" },
			analytics_data = { category = options.category },
		},
	}
end

return Reminder
