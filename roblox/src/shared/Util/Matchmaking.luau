--!strict
-- Şehir sunucusu eşleştirmesinin saf kuralları (Roblox API'si yok; CI testleri de okur). Sunucu tarafı:
-- server/Systems/Travel.luau (TeleportService, MemoryStore, DataStore) ve server/Lib/CityBoot.luau.
--
-- Herkese açık sunucular varsayılan şehri (İstanbul) çalıştırır; öteki şehirler ayrılmış (reserved) sunucularda.
--   - Kayıt (DataStore, anahtar "ps_<PrivateServerId>"): { city, code, time, kind }. Sunucuyu ayıran, oyuncuyu
--     yollamadan ÖNCE yazar; ayrılmış sunucu açılışta şehrini buradan okur.
--   - Açık sunucular (MemoryStore sıralı haritası, şehir başına): anahtar PrivateServerId, değer
--     { code, players, max, time, claimed? }. Ayrılmış sunucu nabız atar (oyuncu sayısı + süre); kayıt süresi dolunca
--     düşer. Yer tutma (claim) sayıyı 1 artırır ve zamanını yazar: son CLAIM_HOLD saniyede yer tutulduysa nabız sayıyı
--     canlı oyuncu sayısının altına indirmez (yoldaki oyuncular sayılır, sunucu taşmaz).
--   - Seçim: taze (STALE saniyeden yeni), yeri olan sunuculardan en kalabalığı (aynı şehrin oyuncuları bir arada
--     olsun); yoksa yeni sunucu ayrılır.

export type Record = {
	city: string,
	code: string,
	time: number,
	kind: string, -- "city" (sokak ölçeğinde şehir) ya da "world" (şehirlerarası dünya haritası); eski kayıtta "city"
}

export type Server = {
	code: string, -- ReservedServerAccessCode
	players: number,
	max: number,
	time: number, -- son nabız (os.time)
	claimed: number?, -- son yer tutma (os.time): yoldaki oyuncular nabızda silinmesin
}

export type Entry = { key: string, value: any }

local Matchmaking = {}

Matchmaking.STALE = 90 -- bu kadar saniyedir nabız atmayan sunucu seçilmez
Matchmaking.EXPIRY = 120 -- açık sunucu kaydının MemoryStore süresi (nabız bunu yeniler)
Matchmaking.HEARTBEAT = 30 -- ayrılmış sunucunun nabız aralığı
Matchmaking.RECORD_DAYS = 30 -- DataStore kaydı (eski sunucuların kaydı ara sıra okunmaz; bilgi amaçlı)
Matchmaking.CLAIM_HOLD = 60 -- yer tutan oyuncunun ışınlanması bu kadar saniyede biter (nabız onu sayımda tutar)

local MAX_CODE = 200

local function validText(value: unknown, maxLength: number): boolean
	return typeof(value) == "string" and #value > 0 and #value <= maxLength
end

local function validCount(value: unknown): boolean
	return typeof(value) == "number" and value == value and value >= 0 and value < 1e6 and value == math.floor(value)
end

--- DataStore'daki sunucu kaydının anahtarı.
function Matchmaking.recordKey(privateServerId: string): string
	return `ps_{privateServerId}`
end

--- MemoryStore'daki açık sunucu listesinin adı (şehir başına).
function Matchmaking.mapName(cityId: string): string
	return `OtobusImparatoru_open_{cityId}`
end

--- Yazılacak sunucu kaydı.
function Matchmaking.record(cityId: string, code: string, now: number, kind: string?): Record
	return { city = cityId, code = code, time = now, kind = kind or "city" }
end

--- Kayıttan okunan değeri doğrular: şehir `isCity` ile bilinen bir şehir olmalı. Geçersizse nil.
function Matchmaking.readRecord(raw: unknown, isCity: (string) -> boolean): Record?
	if typeof(raw) ~= "table" then
		return nil
	end
	local data = raw :: any
	if not validText(data.city, 32) or not isCity(data.city) then
		return nil
	end
	if not validText(data.code, MAX_CODE) then
		return nil
	end
	local time = if typeof(data.time) == "number" and data.time == data.time then data.time else 0
	local kind = if data.kind == "world" then "world" else "city"
	return { city = data.city, code = data.code, time = time, kind = kind }
end

--- Ayrılmış sunucunun nabız değeri.
function Matchmaking.server(code: string, players: number, max: number, now: number): Server
	return { code = code, players = math.max(0, math.floor(players)), max = math.max(1, math.floor(max)), time = now }
end

--- Açık sunucu değerini doğrular; geçersizse nil.
function Matchmaking.readServer(raw: unknown): Server?
	if typeof(raw) ~= "table" then
		return nil
	end
	local data = raw :: any
	if not validText(data.code, MAX_CODE) or not validCount(data.players) or not validCount(data.max) then
		return nil
	end
	if data.max < 1 or typeof(data.time) ~= "number" or data.time ~= data.time then
		return nil
	end
	local claimed = if typeof(data.claimed) == "number" and data.claimed == data.claimed then data.claimed else nil
	return { code = data.code, players = data.players, max = data.max, time = data.time, claimed = claimed }
end

--- Sunucu seçilebilir mi: taze ve yeri var.
function Matchmaking.open(server: Server, now: number): boolean
	return now - server.time <= Matchmaking.STALE and server.players < server.max
end

--- Açık sunuculardan (GetRangeAsync sonucu) seçim: yeri olan taze sunuculardan en kalabalığı; eşitlikte anahtar
--- sırası. `exclude`: denenip olmayan sunucular (anahtar → true). Uygun yoksa nil.
function Matchmaking.pick(entries: { Entry }, now: number, exclude: { [string]: boolean }?): (string?, Server?)
	local bestKey: string? = nil
	local best: Server? = nil
	for _, entry in entries do
		if typeof(entry) ~= "table" or typeof(entry.key) ~= "string" then
			continue
		end
		if exclude and exclude[entry.key] then
			continue
		end
		local server = Matchmaking.readServer(entry.value)
		if not server or not Matchmaking.open(server, now) then
			continue
		end
		local current = best
		if
			current == nil
			or server.players > current.players
			or (server.players == current.players and entry.key < (bestKey :: string))
		then
			best = server
			bestKey = entry.key
		end
	end
	return bestKey, best
end

--- UpdateAsync dönüşümü: sunucuda yer ayırır (oyuncu sayısı +1). Yer yoksa ya da kayıt bayatsa nil (yazma).
function Matchmaking.claim(raw: unknown, now: number): Server?
	local server = Matchmaking.readServer(raw)
	if not server or not Matchmaking.open(server, now) then
		return nil
	end
	server.players += 1
	server.claimed = now
	return server
end

--- UpdateAsync dönüşümü (ayrılmış sunucunun nabzı): canlı oyuncu sayısı yazılır. Son CLAIM_HOLD saniyede yer
--- tutulduysa sayı eskisinin altına inmez: yer tutup henüz varmamış oyuncular silinmez.
function Matchmaking.beat(raw: unknown, code: string, players: number, max: number, now: number): Server
	local server = Matchmaking.server(code, players, max, now)
	local old = Matchmaking.readServer(raw)
	local claimed = old and old.claimed
	if old and claimed and now - claimed <= Matchmaking.CLAIM_HOLD then
		server.players = math.max(server.players, old.players)
		server.claimed = claimed
	end
	return server
end

--- n. başarısız denemeden sonra bekleme (sn): 1, 2, 4, 8, 8…
function Matchmaking.backoff(attempt: number): number
	return math.min(2 ^ math.max(0, math.floor(attempt) - 1), 8)
end

--- Gelen oyuncunun TeleportData'sından şehir (doğrulanmış; geçersizse nil).
function Matchmaking.teleportCity(data: unknown, isCity: (string) -> boolean): string?
	if typeof(data) ~= "table" then
		return nil
	end
	local city = (data :: any).cityId
	if validText(city, 32) and isCity(city) then
		return city
	end
	return nil
end

return Matchmaking
