--!strict
-- Rozetler (Roblox Badges; Config.BADGES, koşullar Util/Growth.badgesDue): hoş geldin, ilk hat, milyoner (toplam
-- kazanç $1.000.000), ilk rebirth, dünya gezgini (Dünya Haritası'nda ilk kez yerleşmek). Numarası 0 olan rozet hiç
-- verilmez. Profil değişince koşullar en çok CHECK_GAP saniyede bir değerlendirilir; her rozet oyuncuya oturum başına en
-- çok bir kez denenir: önce UserHasBadgeAsync (zaten varsa verilmez), sonra AwardBadge (birkaç deneme, artan bekleme).
-- Hepsi ayrı iş parçacığında ve pcall içinde: rozet servisi yavaşsa ya da hata verirse oyun hiç beklemez.

local BadgeService = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Growth = require(ReplicatedStorage.Shared.Util.Growth)
local PlayerData = require(script.Parent.PlayerData)

local RULES: Growth.Rules = Config :: any
local ATTEMPTS = 3
local CHECK_GAP = 2 -- sn: art arda profil değişimleri tek değerlendirme olur

local Badges = {}

local tried: { [Player]: { [string]: boolean } } = {} -- bu oturumda denenen (ya da zaten sahip olunan) rozetler
local dirty: { [Player]: boolean } = {}

local function award(player: Player, key: string, badgeId: number)
	local userId = player.UserId
	local okHas, has = pcall(function(): boolean
		return BadgeService:UserHasBadgeAsync(userId, badgeId)
	end)
	if okHas and has then
		return
	end
	local backoff = 1
	for attempt = 1, ATTEMPTS do
		if player.Parent ~= Players then
			return
		end
		local ok, result = pcall(function(): boolean
			return BadgeService:AwardBadge(userId, badgeId)
		end)
		if ok then
			if result ~= true then
				warn(`[Badges] {key} ({badgeId}) verilemedi`)
			end
			return
		end
		warn(`[Badges] {key} ({badgeId}) denemesi {attempt}/{ATTEMPTS} başarısız: {result}`)
		if attempt < ATTEMPTS then
			task.wait(backoff)
			backoff *= 2
		end
	end
end

--- Oyuncunun koşulu sağlanan ve henüz denenmemiş rozetlerini (ayrı iş parçacığında) verir.
function Badges.evaluate(player: Player)
	local profile = PlayerData.get(player)
	local done = tried[player]
	if not profile or not done or player.Parent ~= Players then
		return
	end
	local goal = profile.goals["line1"]
	local facts: Growth.Facts = {
		lines = #profile.lines,
		lineGoal = goal == "done" or goal == "claimed",
		totalEarned = profile.totalEarned,
		rebirths = profile.rebirths,
		world = City.IS_WORLD and PlayerData.isSettled(player),
	}
	for _, key in Growth.badgesDue(RULES, facts) do
		local badgeId = Growth.badgeId(RULES, key)
		if badgeId and not done[key] then
			done[key] = true
			task.spawn(award, player, key, badgeId)
		end
	end
end

function Badges.init()
	local function mark(player: Player)
		dirty[player] = true
	end
	PlayerData.loaded.connect(function(player: Player, _profile: any)
		tried[player] = tried[player] or {}
		dirty[player] = true
	end)
	PlayerData.changed.connect(mark)
	Players.PlayerRemoving:Connect(function(player: Player)
		tried[player] = nil
		dirty[player] = nil
	end)
end

function Badges.start()
	while true do
		task.wait(CHECK_GAP)
		if next(dirty) then
			local players: { Player } = {}
			for player in dirty do
				table.insert(players, player)
			end
			table.clear(dirty)
			for _, player in players do
				Badges.evaluate(player)
			end
		end
	end
end

return Badges
