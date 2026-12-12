--!strict
-- Davet ödülleri ("Arkadaşını davet et"; kurallar Util/Growth). Oyuncu kaydından AYRI bir DataStore kullanır (profil
-- sürümü değişmez, eski sunucu yeni kaydı reddetmez):
--   "in_<davetliId>" → { by = davet eden, t = zaman, j = bu yazmanın kimliği }  davetli ömründe tek bir davet edene
--                       sayılır (ilk yazan kazanır; j: yazıp yanıtı kaybolan denemenin kaydı yeniden denemede tanınır)
--   "q_<davet edenId>" → Growth.Queue                   davet edenin bekleyen ödülleri (günlük sınır, en çok 30)
-- Akış: yeni oyuncunun kaydı ilk kez açılınca (PlayerData.isFresh) GetJoinData'nın ReferredByPlayerId'sine bakılır
-- (ışınlanmayla gelen, kendini davet ve eski oyuncu sayılmaz: Growth.inviter). "in_" kaydı yazılabilirse davetli
-- INVITE_WELCOME alır, davet edenin sırasına yazılır; davet eden bu sunucudaysa sırası hemen alınır. Davet eden
-- başka sunucuda ya da çevrimdışıysa sırası girişinde ya da INVITE_POLL_SECONDS'ta bir yapılan bakışta alınır.
-- Ödül davet edenin şimdiki gelirine göre hesaplanır (Growth.inviterReward). DataStore yoksa (Studio, hata) özellik
-- sessizce kapalıdır; hatalar oyunu durdurmaz.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local DailyReward = require(ReplicatedStorage.Shared.Util.DailyReward)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Growth = require(ReplicatedStorage.Shared.Util.Growth)
local Notify = require(script.Parent.Parent.Lib.Notify)
local PlayerData = require(script.Parent.PlayerData)

local STORE_NAME = "OtobusImparatoru_referrals_v1"
local ATTEMPTS = 3

local RULES: Growth.Rules = Config :: any

local Referrals = {}

local store: DataStore? = nil
local claiming: { [Player]: boolean } = {}
local again: { [Player]: boolean } = {} -- alma sürerken yeni istek geldi: bitince bir kez daha bakılır

-- UpdateAsync birkaç denemeyle; başarısızsa false. transform her denemede yeniden çalışabilir.
local function update(key: string, transform: (any) -> any): boolean
	local dataStore = store
	if not dataStore then
		return false
	end
	for attempt = 1, ATTEMPTS do
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, transform)
		end)
		if ok then
			return true
		end
		warn(`[Referrals] {key}: yazma denemesi {attempt}/{ATTEMPTS} başarısız: {err}`)
		if attempt < ATTEMPTS then
			task.wait(attempt * 2)
		end
	end
	return false
end

local function today(): number
	return DailyReward.dayOf(os.time())
end

--- Oyuncunun sırasındaki bekleyen ödülleri alır (girişte, dönemli bakışta, aynı sunucudaki arkadaş katılınca).
function Referrals.claim(player: Player)
	local dataStore = store
	if not dataStore or not PlayerData.get(player) then
		return
	end
	if claiming[player] then
		again[player] = true
		return
	end
	claiming[player] = true
	again[player] = nil
	local key = `q_{player.UserId}`
	-- önce ucuz bir bakış: sıra boşsa yazma yok
	local ok, peek = pcall(function(): any
		return dataStore:GetAsync(key)
	end)
	local waiting = ok and #Growth.sanitizeQueue(RULES, peek).items > 0
	local taken: { Growth.Item } = {}
	if waiting and player.Parent == Players and PlayerData.get(player) then
		local written = update(key, function(old: any): any
			local queue, items = Growth.claim(RULES, old)
			taken = items
			if #items == 0 then
				return nil -- yazma: başka sunucu zaten aldı
			end
			return queue
		end)
		if not written then
			-- sıra boşaltılamadı (dönüşüm çalışıp yazma başarısız olmuş olabilir): ödeme yok, sıra sonraki bakışta
			taken = {}
		end
	end
	local profile = PlayerData.get(player)
	if #taken > 0 and (not profile or player.Parent ~= Players) then
		-- ödül yazılmadan çıktı: bekleyenler sıraya geri (günün sayacı değişmez)
		update(key, function(old: any): any
			return Growth.restore(RULES, old, taken)
		end)
	elseif #taken > 0 and profile then
		local each = Growth.inviterReward(RULES, DailyReward.reference(profile.income, today()))
		local amount = each * #taken
		PlayerData.addMoney(player, amount)
		local texts = Strings.of(player)
		local money = Format.money(amount, Strings.lang(player))
		local name = taken[1].n
		local text = if #taken == 1 and name ~= ""
			then Strings.fill(texts.InviteFriendJoined, { name = name, amount = money })
			else Strings.fill(texts.InviteFriendsJoined, { n = #taken, amount = money })
		Notify.send(player, text, "success")
	end
	claiming[player] = nil
	if again[player] and player.Parent == Players then
		Referrals.claim(player)
	end
end

-- Yeni oyuncu davetle mi geldi: davetliyi tek davet edene yazar, hoş geldin hediyesini verir, davet edeni sıraya yazar.
local function onFresh(player: Player)
	local ok, joinData = pcall(function(): any
		return player:GetJoinData()
	end)
	local inviterId = if ok then Growth.inviter(joinData, player.UserId, true) else nil
	if not inviterId then
		return
	end
	local inviteeId = player.UserId
	local recorded = false
	local nonce = HttpService:GenerateGUID(false) -- bu çağrının yazması (yeniden denemede kendi kaydını tanır)
	local written = update(`in_{inviteeId}`, function(old: any): any
		if old ~= nil then
			-- önceki deneme yazdı ama yanıtı kayboldu: kayıt bizim, yeniden yazma yok
			recorded = typeof(old) == "table" and old.by == inviterId and old.j == nonce
			return nil -- bu davetli zaten bir davet edene sayıldı
		end
		recorded = true
		return { by = inviterId, t = os.time(), j = nonce }
	end)
	if not written or not recorded then
		return
	end
	if PlayerData.addMoney(player, RULES.INVITE_WELCOME) then
		local money = Format.money(RULES.INVITE_WELCOME, Strings.lang(player))
		Notify.send(player, Strings.fill(Strings.of(player).InviteWelcome, { amount = money }), "success")
	end
	local accepted = false
	update(`q_{inviterId}`, function(old: any): any
		local queue, added = Growth.enqueue(RULES, old, inviteeId, player.Name, today())
		accepted = added
		if not added then
			return nil -- günün sınırı ya da sıra dolu: yazma
		end
		return queue
	end)
	local inviter = Players:GetPlayerByUserId(inviterId)
	if accepted and inviter then
		Referrals.claim(inviter)
	end
end

local function onLoaded(player: Player)
	if not store or not Config.INVITE_ENABLED then
		return
	end
	if PlayerData.isFresh(player) then
		onFresh(player)
	end
	Referrals.claim(player)
end

function Referrals.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn(`[Referrals] DataStore açılamadı: {result}`)
	end
	PlayerData.loaded.connect(function(player: Player, _profile: any)
		onLoaded(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		claiming[player] = nil
		again[player] = nil
	end)
end

function Referrals.start()
	while true do
		task.wait(Config.INVITE_POLL_SECONDS)
		if store and Config.INVITE_ENABLED then
			for _, player in Players:GetPlayers() do
				if PlayerData.get(player) then
					task.spawn(Referrals.claim, player)
				end
			end
		end
	end
end

return Referrals
