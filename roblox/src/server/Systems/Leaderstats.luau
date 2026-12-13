--!strict
-- Oyuncu listesi (leaderstats): "💰" (para) ve "🚌" (otobüs); simge adlar her dilde okunur. Yalnız gösterim; sunucu bu değerleri hiç geri okumaz.
-- State her yollandığında güncellenir (değer değişmediyse dokunulmaz).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local MONEY_NAME = "💰"
local BUSES_NAME = "🚌"
local MAX_INT = 2 ^ 53

local Leaderstats = {}

type Stats = {
	money: IntValue,
	buses: IntValue,
}

local stats: { [Player]: Stats } = {}

local function ensure(player: Player): Stats
	local existing = stats[player]
	if existing and existing.money.Parent then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	local money = Instance.new("IntValue")
	money.Name = MONEY_NAME
	money.Parent = folder
	local buses = Instance.new("IntValue")
	buses.Name = BUSES_NAME
	buses.Parent = folder
	folder.Parent = player
	local created: Stats = { money = money, buses = buses }
	stats[player] = created
	return created
end

local function apply(player: Player, money: number, busCount: number)
	local entry = ensure(player)
	local value = math.clamp(math.floor(money), 0, MAX_INT)
	if entry.money.Value ~= value then
		entry.money.Value = value
	end
	if entry.buses.Value ~= busCount then
		entry.buses.Value = busCount
	end
end

function Leaderstats.init()
	PlayerData.loaded.connect(function(player: Player, profile: Types.Profile)
		apply(player, profile.money, #profile.buses)
	end)
	State.sent.connect(function(player: Player, state: Types.PlayerState)
		apply(player, state.money, #state.buses)
	end)
	PlayerData.removing.connect(function(player: Player)
		stats[player] = nil
	end)
	game:GetService("Players").PlayerRemoving:Connect(function(player: Player)
		stats[player] = nil
	end)
end

return Leaderstats
