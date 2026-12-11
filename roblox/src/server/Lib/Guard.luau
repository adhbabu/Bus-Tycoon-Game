--!strict
-- Uzak olay kapısı: oyuncu başına hız sınırı (jeton kovası) ve argüman doğrulayıcıları. Her istemci isteği önce
-- buradan geçer: hız sınırı → tür → aralık (NaN/sonsuz/uzunluk). Hatalı istekler sessizce düşer.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

type Bucket = {
	tokens: number,
	last: number,
}

local Guard = {}

Guard.MAX_ID_LENGTH = 24

local buckets: { [Player]: { [string]: Bucket } } = {}
local cleanupConnected = false

local function ensureCleanup()
	if cleanupConnected then
		return
	end
	cleanupConnected = true
	Players.PlayerRemoving:Connect(function(player: Player)
		buckets[player] = nil
	end)
end

--- Jeton kovası: saniyede `rate` istek, en çok `burst` birikir. İzin yoksa false.
function Guard.allow(player: Player, key: string, rate: number, burst: number): boolean
	ensureCleanup()
	if player.Parent ~= Players then
		return false
	end
	local now = os.clock()
	local playerBuckets = buckets[player]
	if not playerBuckets then
		playerBuckets = {}
		buckets[player] = playerBuckets
	end
	local bucket = playerBuckets[key]
	if not bucket then
		bucket = { tokens = burst, last = now }
		playerBuckets[key] = bucket
	end
	bucket.tokens = math.min(burst, bucket.tokens + (now - bucket.last) * rate)
	bucket.last = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

--- Kimlik biçiminde metin ("b12", "kadikoy", "vip_altin"): yalnız harf, rakam, alt çizgi; boş değil, kısa.
function Guard.id(value: unknown): string?
	if typeof(value) ~= "string" then
		return nil
	end
	local text = value :: string
	if #text == 0 or #text > Guard.MAX_ID_LENGTH then
		return nil
	end
	if not string.match(text, "^[%w_]+$") then
		return nil
	end
	return text
end

--- Kısa düz metin (komut adları): 1..maxLength bayt, yalnız harf/rakam/alt çizgi.
function Guard.word(value: unknown, maxLength: number): string?
	if typeof(value) ~= "string" then
		return nil
	end
	local text = value :: string
	if #text == 0 or #text > maxLength or not string.match(text, "^[%w_]+$") then
		return nil
	end
	return text
end

--- Sonlu sayı, [min, max] aralığında (NaN ve ±sonsuz düşer).
function Guard.number(value: unknown, min: number, max: number): number?
	if typeof(value) ~= "number" then
		return nil
	end
	local n = value :: number
	if n ~= n or n == math.huge or n == -math.huge then
		return nil
	end
	if n < min or n > max then
		return nil
	end
	return n
end

--- Tam sayı, [min, max] aralığında.
function Guard.integer(value: unknown, min: number, max: number): number?
	local n = Guard.number(value, min, max)
	if n == nil or n ~= math.floor(n) then
		return nil
	end
	return n
end

--- İstemci → sunucu olayını hız sınırıyla bağlar. Dinleyici argümanları `unknown` olarak alır ve kendisi doğrular.
function Guard.listen(name: Remotes.Name, rate: number, burst: number, handler: (Player, ...any) -> ())
	ensureCleanup()
	Net.event(name).OnServerEvent:Connect(function(player: Player, ...: any)
		if not Guard.allow(player, name, rate, burst) then
			return
		end
		handler(player, ...)
	end)
end

return Guard
