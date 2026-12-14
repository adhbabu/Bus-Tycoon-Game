--!strict
-- "Otomatik" dağıtım (hatlar panelindeki anahtar; Profile.settings.auto, varsayılan kapalı; ayarlar Config.AUTO_DISPATCH,
-- kural FleetPlanner.dispatch). Açık olan yerleşik oyuncu için 3 dakikada bir (açılınca ilk kez 15 sn sonra) garajda
-- boş bekleyen otobüsler ve talebin açıkça üstünde taşıyan hatlardaki otobüsler en çok eksiği olan hatlara geçer; bir
-- turda en çok 3 otobüs. Hiç para harcamaz, otobüs almaz ya da satmaz. Oyuncunun son 60 sn içinde elle dokunduğu
-- (aldığı, hatta verdiği, garaja çektiği, "Otobüsleri ayarla"yla değiştirdiği) otobüse dokunmaz (Lib/BusTouch).
-- Taşıma olduysa tek bir kısa bildirim gider. Plan sunucuda, kayıttan kurulur.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local FleetPlanner = require(ReplicatedStorage.Shared.Util.FleetPlanner)
local BusTouch = require(script.Parent.Parent.Lib.BusTouch)
local AutoFleet = require(script.Parent.AutoFleet)
local BusSim = require(script.Parent.BusSim)
local Garages = require(script.Parent.Garages)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local RULES: FleetPlanner.Rules = Rules
local TICK_SECONDS = 5

local Dispatch = {}

local dueAt: { [Player]: number } = {}

local function findBus(profile: Types.Profile, busId: string): Types.SavedBus?
	for _, bus in profile.buses do
		if bus.id == busId then
			return bus
		end
	end
	return nil
end

local function hasLine(profile: Types.Profile, lineId: string): boolean
	for _, line in profile.lines do
		if line.id == lineId then
			return true
		end
	end
	return false
end

--- Oyuncunun otobüslerini şimdi dağıtır (ayar kapalı olsa da: yönetici paneli). Taşınan otobüs sayısını döndürür.
function Dispatch.run(player: Player): number
	local profile = PlayerData.home(player)
	if not profile or not Garages.indexOf(player) then
		return 0
	end
	local options = Config.AUTO_DISPATCH
	local held = BusTouch.held(player, options.HOLD_SECONDS)
	local moves = FleetPlanner.dispatch(
		RULES,
		AutoFleet.snapshot(player, profile),
		AutoFleet.weights(profile),
		AutoFleet.sharedWeight,
		held,
		options.EXCESS,
		options.MAX_MOVES
	)
	local count = 0
	for _, move in moves do
		local bus = findBus(profile, move.bus)
		if bus and bus.line == move.from and hasLine(profile, move.to) then
			bus.line = move.to
			BusSim.setLine(player, bus.id, move.to)
			count += 1
		end
	end
	if count > 0 then
		local texts = Strings.of(player)
		local buses = Strings.fill(if count == 1 then texts.BusCountOne else texts.BusCountMany, { n = count })
		State.notify(player, Strings.fill(texts.DispatchMoved, { buses = buses }), "info")
		State.markDirty(player)
	end
	return count
end

--- Oyuncunun sıradaki otomatik dağıtımına kalan süre (sn; ayar kapalıysa nil).
function Dispatch.dueIn(player: Player): number?
	local due = dueAt[player]
	return if due then math.max(due - os.clock(), 0) else nil
end

-- Birkaç saniyede bir: ayarı açık oyuncuların vakti gelen dağıtımı
local function tick()
	local now = os.clock()
	local options = Config.AUTO_DISPATCH
	for _, player in Players:GetPlayers() do
		local profile = PlayerData.home(player)
		if profile and profile.settings.auto then
			local due = dueAt[player]
			if not due then
				dueAt[player] = now + options.FIRST_DELAY
			elseif now >= due then
				dueAt[player] = now + options.INTERVAL
				Dispatch.run(player)
			end
		else
			dueAt[player] = nil
		end
	end
end

function Dispatch.init()
	Players.PlayerRemoving:Connect(function(player: Player)
		dueAt[player] = nil
	end)
end

function Dispatch.start()
	while true do
		task.wait(TICK_SECONDS)
		tick()
	end
end

return Dispatch
