--!strict
-- "Arkadaşla oyna": aynı sunucudaki her Roblox arkadaşı sefer gelirine +FRIEND_BONUS katar, en çok FRIEND_MAX arkadaş
-- (Util/Growth.friendMultiplier; Systems/Income okur). Arkadaşlığı yalnız sunucu sorar: bir oyuncu girince sunucudaki
-- her oyuncuyla çifti bir kez Player:IsFriendsWithAsync ile (pcall, ayrı iş parçacığında) sorulur ve önbelleğe alınır;
-- çıkan oyuncunun çiftleri silinir (yeniden girerse yeniden sorulur). Başarısız sorgu önbelleğe yazılmaz: çift
-- RETRY_SECONDS (+ rastgele en çok RETRY_JITTER) sonra yeniden sorulur, en çok MAX_TRIES kez. Sayı artınca
-- oyuncuya kısa bir bildirim gider; şirket hapı " · arkadaş +%10" yazar (State.friends).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Growth = require(ReplicatedStorage.Shared.Util.Growth)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)

local RULES: Growth.Rules = Config :: any
local MAX_TRIES = 3 -- başarısız sorgu: toplam deneme
local RETRY_SECONDS = 30
local RETRY_JITTER = 15
local rng = Random.new()

local Friends = {}

--- Oyuncunun sayılan arkadaş sayısı değişti (State yeni durum yollar).
Friends.changed = Signal.new() :: Signal.Signal<Player>

local pairsKnown: { [string]: boolean } = {} -- "küçükId:büyükId" → arkadaş mı (sorgu bitti)
local asking: { [string]: boolean } = {}
local overrides: { [Player]: number } = {} -- QA: oturumluk arkadaş sayısı (yönetici paneli)
local lastCount: { [Player]: number } = {}

local function pairKey(a: number, b: number): string
	return if a < b then `{a}:{b}` else `{b}:{a}`
end

local function present(player: Player): boolean
	return player.Parent == Players
end

--- Bu sunucuda sayılan arkadaş (0..FRIEND_MAX).
function Friends.count(player: Player): number
	local forced = overrides[player]
	if forced then
		return Growth.friendCount(RULES, forced)
	end
	local count = 0
	for _, other in Players:GetPlayers() do
		if other ~= player and pairsKnown[pairKey(player.UserId, other.UserId)] == true then
			count += 1
		end
	end
	return Growth.friendCount(RULES, count)
end

--- Sefer gelirinin arkadaş çarpanı: 1 + FRIEND_BONUS × sayılan arkadaş.
function Friends.multiplier(player: Player): number
	return Growth.friendMultiplier(RULES, Friends.count(player))
end

-- Sayı değiştiyse haber ver; arttıysa oyuncuya kısa bildirim (kim geldiyse onun adıyla)
local function refresh(player: Player, newcomer: Player?)
	if not present(player) then
		return
	end
	local count = Friends.count(player)
	local before = lastCount[player] or 0
	lastCount[player] = count
	if count == before then
		return
	end
	if count > before and newcomer then
		local percent = math.floor(RULES.FRIEND_BONUS * count * 100 + 0.5)
		Notify.send(
			player,
			Strings.fill(Strings.of(player).FriendHere, { name = newcomer.DisplayName, p = percent }),
			"success"
		)
	end
	Friends.changed.fire(player)
end

local function ask(a: Player, b: Player, attempt: number?)
	local key = pairKey(a.UserId, b.UserId)
	if pairsKnown[key] ~= nil or asking[key] or not present(a) or not present(b) then
		return
	end
	asking[key] = true
	local ok, result = pcall(function(): boolean
		return a:IsFriendsWithAsync(b.UserId)
	end)
	asking[key] = nil
	if not present(a) or not present(b) then
		return -- biri sorgu sürerken çıktı: çift kaydedilmez
	end
	if not ok then
		-- geçici hata (kısıtlama, ağ): "arkadaş değil" diye saklanmaz, biraz sonra yeniden sorulur
		local tries = attempt or 1
		warn(`[Friends] {key}: arkadaşlık sorgusu başarısız ({tries}/{MAX_TRIES}): {result}`)
		if tries < MAX_TRIES then
			task.delay(RETRY_SECONDS + rng:NextNumber() * RETRY_JITTER, ask, a, b, tries + 1)
		end
		return
	end
	pairsKnown[key] = result == true
	if pairsKnown[key] then
		refresh(a, b)
		refresh(b, a)
	end
end

local function onPlayerAdded(player: Player)
	for _, other in Players:GetPlayers() do
		if other ~= player then
			task.spawn(ask, player, other)
		end
	end
end

local function onPlayerRemoving(player: Player)
	local userId = player.UserId
	overrides[player] = nil
	lastCount[player] = nil
	local friends: { Player } = {}
	for _, other in Players:GetPlayers() do
		local key = pairKey(userId, other.UserId)
		if other ~= player then
			if pairsKnown[key] then
				table.insert(friends, other)
			end
			pairsKnown[key] = nil
		end
	end
	-- çıkanın çiftleri silindi: arkadaşlarının sayısı onu saymadan yenilenir
	for _, other in friends do
		refresh(other, nil)
	end
end

--- QA: oturumluk arkadaş sayısını zorlar (nil: gerçek sayı). Yeni sayıyı döndürür.
function Friends.setOverride(player: Player, count: number?): number
	if count then
		overrides[player] = math.max(math.floor(count), 0)
	else
		overrides[player] = nil
	end
	refresh(player, nil)
	Friends.changed.fire(player)
	return Friends.count(player)
end

function Friends.init()
	Players.PlayerRemoving:Connect(onPlayerRemoving)
end

function Friends.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

return Friends
