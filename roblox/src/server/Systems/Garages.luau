--!strict
-- Garajlar: şehirdeki 16 garaj arsası (City.DEPOTS; 1 numara en merkezî). Oyuncu bu şehirde yerleşik olunca
-- (PlayerData.settled: şehri bu sunucunun şehri, seçim beklemiyor) ilk boş garaj verilir (tabelada "<Ad> Turizm"), çıkınca boşalır. Boş garaj yoksa oyuncu bilgilendirilip birkaç saniye
-- sonra atılır. Garaj numarası = City.DEPOTS'taki sıra (State.garageIndex, BusSim, WorldApi aynı numarayı kullanır).
-- Garaj binası sahibin garaj seviyesiyle büyür (World/Depots): Garages.showLevel binayı o seviyeye getirir (garaj
-- verilince, büyütmede ve her durum yollanışında; değişmediyse bir şey yapmaz). Boşalan garaj 1. seviyeye döner.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)
local WorldApi = require(script.Parent.Parent.Lib.WorldApi)
local PlayerData = require(script.Parent.PlayerData)

local KICK_DELAY = 6

-- Garaj tabelası ve ofis çatısı renkleri (garaj numarasına göre; 16 garaj, 16 renk)
local COLORS: { Color3 } = {
	Color3.fromRGB(231, 76, 60),
	Color3.fromRGB(52, 152, 219),
	Color3.fromRGB(46, 204, 113),
	Color3.fromRGB(241, 196, 15),
	Color3.fromRGB(155, 89, 182),
	Color3.fromRGB(230, 126, 34),
	Color3.fromRGB(26, 188, 156),
	Color3.fromRGB(236, 112, 160),
	Color3.fromRGB(192, 57, 43),
	Color3.fromRGB(41, 128, 185),
	Color3.fromRGB(39, 174, 96),
	Color3.fromRGB(214, 162, 46),
	Color3.fromRGB(125, 96, 196),
	Color3.fromRGB(211, 84, 0),
	Color3.fromRGB(72, 201, 176),
	Color3.fromRGB(205, 97, 85),
}

local Garages = {}

--- Oyuncuya garaj verildi: (player, index)
Garages.assigned = Signal.new() :: Signal.Signal<Player, number>
--- Garaj boşaldı: (player, index)
Garages.released = Signal.new() :: Signal.Signal<Player, number>

local owners: { [number]: Player } = {}
local indexByPlayer: { [Player]: number } = {}
local shownLevels: { [number]: number } = {} -- garajın binası şu an hangi seviyede (sahipli garajlar)

--- Oyuncunun garaj binasını `level` seviyesine getirir (garajı yoksa ya da bina zaten o seviyedeyse bir şey yapmaz).
--- Bina sunucuda kurulur: herkes görür.
function Garages.showLevel(player: Player, level: number)
	local index = indexByPlayer[player]
	if not index or owners[index] ~= player or shownLevels[index] == level then
		return
	end
	shownLevels[index] = level
	WorldApi.setGarageLevel(index, level)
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
		if (shownLevels[index] or 1) ~= 1 then
			WorldApi.setGarageLevel(index, 1) -- boş garaj kulübeye döner
		end
		shownLevels[index] = nil
	end
	Garages.released.fire(player, index)
end

local function onLoaded(player: Player, profile: Types.Profile)
	if indexByPlayer[player] or player.Parent ~= Players then
		return
	end
	-- ilk boş garaj: liste merkezden dışa doğru sıralıdır. Dünya haritasında oyuncunun açtığı bölgelerdeki garajlar
	-- önce (araçlar garajdan hattına karayoluyla gider); orada yer yoksa herhangi bir boş garaj.
	local free: City.Depot? = nil
	for pass = 1, 2 do
		for _, depot in City.DEPOTS do
			local owner: Player? = owners[depot.index]
			local preferred = pass == 2 or not City.IS_WORLD or table.find(profile.regions, depot.region or "") ~= nil
			if not owner and preferred then
				free = depot
				break
			end
		end
		if free then
			break
		end
	end
	if not free then
		Notify.send(player, Strings.of(player).NoGarage, "error")
		task.delay(KICK_DELAY, function()
			if player.Parent == Players and not indexByPlayer[player] then
				player:Kick(Strings.of(player).NoGarage)
			end
		end)
		return
	end
	local index = free.index
	owners[index] = player
	indexByPlayer[player] = index
	local color = COLORS[(index - 1) % #COLORS + 1]
	WorldApi.setGarageOwner(index, Strings.fill(Strings.of(player).Company, { name = player.DisplayName }), color)
	Garages.showLevel(player, profile.garageLevel)

	local fresh = #profile.buses == 0 and profile.runEarned == 0 -- yeni oyuncu ya da rebirth sonrası yeni tur
	if fresh and City.IS_WORLD then
		Notify.send(player, Strings.of(player).WorldWelcome, "info")
	elseif fresh then
		-- {garage}: garajın bulunduğu semt
		Notify.send(player, Strings.fill(Strings.of(player).Welcome, { garage = free.name }), "info")
	else
		Notify.send(player, Strings.of(player).WelcomeBack, "info")
	end
	Garages.assigned.fire(player, index)
end

--- Oyuncunun garaj numarası (1..#City.DEPOTS); henüz yoksa nil.
function Garages.indexOf(player: Player): number?
	return indexByPlayer[player]
end

--- Garajın sahibi (yoksa nil).
function Garages.ownerOf(index: number): Player?
	return owners[index]
end

function Garages.init()
	PlayerData.settled.connect(onLoaded)
	PlayerData.unsettled.connect(release)
	PlayerData.removing.connect(release)
	Players.PlayerRemoving:Connect(release)
end

return Garages
