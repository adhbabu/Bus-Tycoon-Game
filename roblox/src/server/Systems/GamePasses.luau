--!strict
-- Oyun geçişleri (Robux): sahiplik sunucuda sorulur ve oyuncu başına önbelleğe alınır. id = 0 olan geçiş henüz
-- oluşturulmamıştır: kimsede yoktur (QA için Cheats oturumluk geçersiz kılma tablosunu kullanır).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)

local CHECK_ATTEMPTS = 3

local GamePasses = {}

--- Oyuncunun geçişleri değişti (satın alma, sorgu sonucu, QA).
GamePasses.changed = Signal.new() :: Signal.Signal<Player>

local owned: { [Player]: { [string]: boolean } } = {}
local overrides: { [Player]: { [string]: boolean } } = {}
local checked: { [Player]: boolean } = {}

local function ownsAsync(userId: number, passId: number): boolean
	for attempt = 1, CHECK_ATTEMPTS do
		local ok, result = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(userId, passId)
		end)
		if ok then
			return result == true
		end
		warn(`[GamePasses] sahiplik sorgusu {attempt}/{CHECK_ATTEMPTS} başarısız: {result}`)
		if attempt < CHECK_ATTEMPTS then
			task.wait(attempt * 2)
		end
	end
	return false
end

local function onPlayerAdded(player: Player)
	if checked[player] then
		return
	end
	checked[player] = true
	local set = owned[player] or {}
	owned[player] = set
	for _, pass in Config.GAME_PASSES do
		if pass.id ~= 0 then
			task.spawn(function()
				local has = ownsAsync(player.UserId, pass.id)
				if has and player.Parent == Players and owned[player] == set then
					set[pass.key] = true
					GamePasses.changed.fire(player)
				end
			end)
		end
	end
end

local function onPurchaseFinished(player: Player, passId: number, purchased: boolean)
	if not purchased or typeof(passId) ~= "number" then
		return
	end
	for _, pass in Config.GAME_PASSES do
		if pass.id ~= 0 and pass.id == passId then
			local set = owned[player] or {}
			owned[player] = set
			set[pass.key] = true
			Notify.send(
				player,
				Strings.fill(Strings.of(player).PassThanks, { pass = Config.passName(pass, Strings.lang(player)) }),
				"success"
			)
			GamePasses.changed.fire(player)
			return
		end
	end
end

--- Oyuncu bu geçişe sahip mi (QA geçersiz kılması önce gelir).
function GamePasses.has(player: Player, key: string): boolean
	local override = overrides[player]
	if override then
		local forced: boolean? = override[key]
		if forced ~= nil then
			return forced
		end
	end
	local set = owned[player]
	if not set then
		return false
	end
	return set[key] == true
end

--- Bütün geçişler: anahtar → sahip mi (State için).
function GamePasses.all(player: Player): { [string]: boolean }
	local result: { [string]: boolean } = {}
	for _, pass in Config.GAME_PASSES do
		result[pass.key] = GamePasses.has(player, pass.key)
	end
	return result
end

--- QA: geçişi bu oturum için aç/kapat. Yeni durumu döndürür.
function GamePasses.toggleOverride(player: Player, key: string): boolean
	if not Config.gamePass(key) then
		return false
	end
	local set = overrides[player] or {}
	overrides[player] = set
	local value = not GamePasses.has(player, key)
	set[key] = value
	GamePasses.changed.fire(player)
	return value
end

function GamePasses.init()
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(onPurchaseFinished)
	Players.PlayerRemoving:Connect(function(player: Player)
		owned[player] = nil
		overrides[player] = nil
		checked[player] = nil
	end)
end

function GamePasses.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

return GamePasses
