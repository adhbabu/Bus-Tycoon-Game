--!strict
-- Garajlar: profil yüklenince oyuncuya ilk boş garaj verilir (tabelada "<Ad> Turizm"), çıkınca boşalır.
-- Boş garaj yoksa oyuncu bilgilendirilip birkaç saniye sonra atılır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)
local WorldApi = require(script.Parent.Parent.Lib.WorldApi)
local PlayerData = require(script.Parent.PlayerData)

local KICK_DELAY = 6

-- Garaj tabelası renkleri (garaj numarasına göre)
local COLORS: { Color3 } = {
	Color3.fromRGB(231, 76, 60),
	Color3.fromRGB(52, 152, 219),
	Color3.fromRGB(46, 204, 113),
	Color3.fromRGB(241, 196, 15),
	Color3.fromRGB(155, 89, 182),
	Color3.fromRGB(230, 126, 34),
	Color3.fromRGB(26, 188, 156),
	Color3.fromRGB(236, 112, 160),
}

local Garages = {}

--- Oyuncuya garaj verildi: (player, index)
Garages.assigned = Signal.new() :: Signal.Signal<Player, number>
--- Garaj boşaldı: (player, index)
Garages.released = Signal.new() :: Signal.Signal<Player, number>

local owners: { [number]: Player } = {}
local indexByPlayer: { [Player]: number } = {}

local function sideName(garage: CityLayout.GarageDef): string
	if garage.outZ < 0 then
		return "kuzey"
	elseif garage.outZ > 0 then
		return "güney"
	elseif garage.outX > 0 then
		return "doğu"
	end
	return "batı"
end

local function garageLabel(index: number): string
	for _, garage in CityLayout.GARAGES do
		if garage.index == index then
			return `No. {index} ({sideName(garage)})`
		end
	end
	return `No. {index}`
end

local function release(player: Player)
	local index = indexByPlayer[player]
	if not index then
		return
	end
	indexByPlayer[player] = nil
	if owners[index] == player then
		owners[index] = nil
		WorldApi.setGarageOwner(index, nil, nil)
	end
	Garages.released.fire(player, index)
end

local function onLoaded(player: Player, profile: Types.Profile)
	if indexByPlayer[player] or player.Parent ~= Players then
		return
	end
	local free: number? = nil
	for _, garage in CityLayout.GARAGES do
		local owner: Player? = owners[garage.index]
		if not owner then
			free = garage.index
			break
		end
	end
	if not free then
		Notify.send(player, Strings.NoGarage, "error")
		task.delay(KICK_DELAY, function()
			if player.Parent == Players and not indexByPlayer[player] then
				player:Kick(Strings.NoGarage)
			end
		end)
		return
	end
	local index = free
	owners[index] = player
	indexByPlayer[player] = index
	local color = COLORS[(index - 1) % #COLORS + 1]
	WorldApi.setGarageOwner(index, `{player.DisplayName} Turizm`, color)

	local fresh = #profile.buses == 0 and profile.totalEarned == 0
	if fresh then
		Notify.send(player, Strings.fill(Strings.Welcome, { garage = garageLabel(index) }), "info")
	else
		Notify.send(player, Strings.WelcomeBack, "info")
	end
	Garages.assigned.fire(player, index)
end

--- Oyuncunun garaj numarası (1..#CityLayout.GARAGES); henüz yoksa nil.
function Garages.indexOf(player: Player): number?
	return indexByPlayer[player]
end

--- Garajın sahibi (yoksa nil).
function Garages.ownerOf(index: number): Player?
	return owners[index]
end

function Garages.init()
	PlayerData.loaded.connect(onLoaded)
	PlayerData.removing.connect(release)
	Players.PlayerRemoving:Connect(release)
end

return Garages
