--!strict
-- Oyuncu getiren oyuncu: davet ödülleri, grup bonusu, arkadaş bonusu ve rozetlerin saf kuralları (Roblox'suz; CI
-- testleri de okur).
-- Kurallar (Config) parametreyle verilir: modül hiçbir şey require etmez. Sunucu tek yetkilidir (Systems/Referrals,
-- Systems/Group, Systems/Badges); istemci yalnız gösterir.
--
-- Davet: yeni oyuncunun Player:GetJoinData().ReferredByPlayerId'si davet edeni gösterir. Ödül yalnız şu durumda:
-- kayıt ilk kez açılıyor (yeni oyuncu), giriş ışınlanma değil (SourcePlaceId / TeleportData yok: şehirler arası
-- yolculuk ve dünya haritası ödül vermez), davet eden başka biri (kendini davet sayılmaz). Davet edenin ödülü ayrı bir
-- DataStore'daki sırasına yazılır (Queue): UTC günü başına en çok INVITE_DAILY_CAP arkadaş, sırada en çok
-- INVITE_QUEUE_MAX bekleyen; aynı arkadaş iki kez yazılmaz. Davet eden girince (ya da aynı sunucudaysa hemen) sıra
-- boşaltılır ve bekleyen her arkadaş için ödül alır.

export type Rules = {
	INVITE_WELCOME: number,
	INVITE_REWARD: number,
	INVITE_DAILY_CAP: number,
	INVITE_QUEUE_MAX: number,
	DAILY_INCOME_STEP: number,
	DAILY_MAX_BONUS: number,
	GROUP_ID: number,
	GROUP_BONUS: number,
	BADGES: { [string]: number },
	MILLIONAIRE: number,
	FRIEND_BONUS: number,
	FRIEND_MAX: number,
}

-- Sırada bekleyen arkadaş: kullanıcı numarası ve (bildirim için) adı
export type Item = { u: number, n: string }

-- Davet edenin sırası (DataStore kaydı): bugünün UTC günü, bugün sıraya yazılan arkadaş sayısı, bekleyenler
export type Queue = { day: number, today: number, items: { Item } }

-- Rozet koşullarının okuduğu gerçekler (sunucu profilden ve sunucunun haritasından doldurur)
export type Facts = {
	lines: number, -- şimdiki hat sayısı
	lineGoal: boolean, -- "ilk hat" hedefine ulaşıldı (ömür boyu; rebirth'ten sonra hat sıfırlansa da)
	totalEarned: number,
	rebirths: number,
	world: boolean, -- oyuncu Dünya Haritası sunucusunda yerleşik
}

local Growth = {}

-- Rozetlerin sırası (Config.BADGES anahtarları)
Growth.BADGE_KEYS = table.freeze({ "welcome", "firstLine", "millionaire", "firstRebirth", "worldTraveler" })

local MAX_NAME = 20 -- Roblox kullanıcı adı en çok 20 karakter

local function positiveInteger(value: unknown): number?
	if typeof(value) ~= "number" then
		return nil
	end
	local n = value :: number
	if n ~= n or n <= 0 or n == math.huge or n ~= math.floor(n) then
		return nil
	end
	return n
end

local function cleanName(value: unknown): string
	if typeof(value) ~= "string" then
		return ""
	end
	local text = string.sub(value :: string, 1, MAX_NAME)
	return if string.match(text, "^[%w_]+$") then text else ""
end

--- Davet eden (ödül alacak kullanıcı numarası) ya da nil. joinData: Player:GetJoinData(); fresh: kayıt ilk kez
--- açılıyor. Işınlanmayla gelen (SourcePlaceId ya da TeleportData var), eski oyuncu ve kendini davet sayılmaz.
function Growth.inviter(joinData: unknown, userId: number, fresh: boolean): number?
	if not fresh or typeof(joinData) ~= "table" then
		return nil
	end
	local data = joinData :: { [string]: any }
	local source = data.SourcePlaceId
	if (source ~= nil and source ~= 0) or data.TeleportData ~= nil then
		return nil
	end
	local id = positiveInteger(data.ReferredByPlayerId)
	if not id or id == userId then
		return nil
	end
	return id
end

--- DataStore'dan okunan sıra kaydı → geçerli sıra (bozuk alanlar düşer; en çok INVITE_QUEUE_MAX bekleyen).
function Growth.sanitizeQueue(rules: Rules, raw: unknown): Queue
	local queue: Queue = { day = 0, today = 0, items = {} }
	if typeof(raw) ~= "table" then
		return queue
	end
	local data = raw :: { [string]: any }
	queue.day = positiveInteger(data.day) or 0
	queue.today = math.min(positiveInteger(data.today) or 0, rules.INVITE_DAILY_CAP)
	if typeof(data.items) == "table" then
		local seen: { [number]: boolean } = {}
		for _, item in data.items do
			if #queue.items >= rules.INVITE_QUEUE_MAX then
				break
			end
			local u = if typeof(item) == "table" then positiveInteger(item.u) else nil
			if u and not seen[u] then
				seen[u] = true
				table.insert(queue.items, { u = u, n = cleanName(item.n) })
			end
		end
	end
	return queue
end

--- Arkadaşı davet edenin sırasına yazar. (yeni sıra, yazıldı mı): bugünün sınırı dolduysa, sıra doluysa ya da
--- arkadaş zaten sıradaysa yazılmaz (sıra yine geçerli biçimde döner).
function Growth.enqueue(rules: Rules, raw: unknown, inviteeId: number, name: string, today: number): (Queue, boolean)
	local queue = Growth.sanitizeQueue(rules, raw)
	if queue.day ~= today then
		queue.day = today
		queue.today = 0
	end
	if not positiveInteger(inviteeId) or queue.today >= rules.INVITE_DAILY_CAP then
		return queue, false
	end
	if #queue.items >= rules.INVITE_QUEUE_MAX then
		return queue, false
	end
	for _, item in queue.items do
		if item.u == inviteeId then
			return queue, false
		end
	end
	table.insert(queue.items, { u = inviteeId, n = cleanName(name) })
	queue.today += 1
	return queue, true
end

--- Sırayı boşaltır: (boş sıra, alınan bekleyenler). Günün sayacı korunur (sınır aynı gün yeniden dolmasın).
function Growth.claim(rules: Rules, raw: unknown): (Queue, { Item })
	local queue = Growth.sanitizeQueue(rules, raw)
	local items = queue.items
	queue.items = {}
	return queue, items
end

--- Alınıp verilemeyen bekleyenleri sıraya geri koyar (oyuncu ödül yazılmadan çıktıysa); günün sayacı değişmez.
function Growth.restore(rules: Rules, raw: unknown, items: { Item }): Queue
	local queue = Growth.sanitizeQueue(rules, raw)
	local merged: { Item } = table.clone(items)
	for _, item in queue.items do
		table.insert(merged, item)
	end
	queue.items = merged
	return Growth.sanitizeQueue(rules, queue)
end

--- Davet edenin bir arkadaş için ödülü: INVITE_REWARD × (1 + gelir payı), 10 dolara aşağı yuvarlı. Gelir payı günlük
--- ödülünkiyle aynıdır (son oynanan günün sefer geliri / DAILY_INCOME_STEP, en çok DAILY_MAX_BONUS).
function Growth.inviterReward(rules: Rules, income: number): number
	local share = if income == income and income > 0 then income / rules.DAILY_INCOME_STEP else 0
	local amount = rules.INVITE_REWARD * (1 + math.min(share, rules.DAILY_MAX_BONUS))
	return math.floor(amount / 10) * 10
end

--- Grup özelliği açık mı (Config.GROUP_ID ayarlı)?
function Growth.groupEnabled(rules: Rules): boolean
	return positiveInteger(rules.GROUP_ID) ~= nil
end

--- Grup bonusunun gelir çarpanı: grup açıksa ve oyuncu üyeyse 1 + GROUP_BONUS, değilse 1. Sefer gelirinin öteki
--- çarpanlarıyla (2x geçişi × rebirth) çarpılır.
function Growth.groupMultiplier(rules: Rules, member: boolean): number
	if not member or not Growth.groupEnabled(rules) then
		return 1
	end
	return 1 + math.clamp(rules.GROUP_BONUS, 0, 1)
end

--- Sayılan arkadaş: aynı sunucudaki arkadaş sayısı, en çok FRIEND_MAX.
function Growth.friendCount(rules: Rules, friends: number): number
	if friends ~= friends or friends <= 0 then
		return 0
	end
	return math.min(math.floor(friends), math.max(math.floor(rules.FRIEND_MAX), 0))
end

--- "Arkadaşla oyna" çarpanı: 1 + FRIEND_BONUS × sayılan arkadaş (en çok FRIEND_MAX). Sefer gelirinin öteki
--- çarpanlarıyla çarpılır.
function Growth.friendMultiplier(rules: Rules, friends: number): number
	return 1 + math.clamp(rules.FRIEND_BONUS, 0, 1) * Growth.friendCount(rules, friends)
end

--- Rozetin numarası; kapalı (0 ya da bozuk) ise nil.
function Growth.badgeId(rules: Rules, key: string): number?
	return positiveInteger(rules.BADGES[key])
end

--- Koşulu sağlanan ve numarası ayarlı rozetler (BADGE_KEYS sırasıyla).
function Growth.badgesDue(rules: Rules, facts: Facts): { string }
	local due: { string } = {}
	local met: { [string]: boolean } = {
		welcome = true,
		firstLine = facts.lines >= 1 or facts.lineGoal,
		millionaire = facts.totalEarned >= rules.MILLIONAIRE,
		firstRebirth = facts.rebirths >= 1,
		worldTraveler = facts.world,
	}
	for _, key in Growth.BADGE_KEYS do
		if met[key] and Growth.badgeId(rules, key) then
			table.insert(due, key)
		end
	end
	return due
end

return Growth
