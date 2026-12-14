--!strict
-- Duraklarda bekleyen yolcular (sunucu yetkili; bütün oyuncular aynı duraktan alır). Saniyede bir artar: geliş hızı
-- durağın ağırlığıyla (City.STOPS[].weight) çarpılır, kalabalık semtler daha çabuk dolar. Durak modelinin
-- "Waiting" özniteliği yalnız tam sayı değişince yazılır (istemci kalabalığı buradan çizer).
-- Durak yükseltmesi (Util/StopUpgrade): yükselten oyuncu için durakta ayrı, küçük bir havuz da dolar; onu yalnız o
-- oyuncunun araçları alır. Araç önce ortak havuzdan yükseltme yokmuş gibi alır, boş kalan yeri kendi havuzundan
-- doldurur: ortak havuz hiç etkilenmez (başka oyuncunun yükseltmesi senin yolcunu ne alır ne de sana yolcu verir).
-- Oyuncu başına durak sayaçları (binen, bunun yükseltmeden gelen kısmı) kart ve denemeler içindir.
-- Yoğun saat (Systems/RushHour): o sırada tek bir durağın ortak yolcu gelişi bir çarpanla artar (setRush); durağın
-- bekleyen sınırı (PASSENGER_CAP) yine geçerli. Yükseltmenin oyuncuya ait havuzu etkilenmez.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local StopUpgrade = require(ReplicatedStorage.Shared.Util.StopUpgrade)
local WorldApi = require(script.Parent.Parent.Lib.WorldApi)
local PlayerData = require(script.Parent.PlayerData)

local RULES: Economy.Rules = Rules
local UPGRADES: StopUpgrade.Rules = Rules
local START_SHARE = 0.25 -- açılışta durak (ağırlığı oranında) bu kadar dolu başlar
local ATTRIBUTE = "Waiting"

type Count = { total: number, extra: number }

local Passengers = {}

local waiting: { [string]: number } = {}
local shown: { [string]: number } = {}
local extra: { [Player]: { [string]: number } } = {} -- oyuncunun yükselttiği duraklardaki kendi havuzu
local counts: { [Player]: { [string]: Count } } = {}
local rushStop: string? = nil -- yoğun saatteki durak
local rushFactor = 1

local function publish(stopId: string)
	local value = math.floor(waiting[stopId] or 0)
	if shown[stopId] == value then
		return
	end
	local model = WorldApi.stopModel(stopId)
	if model then
		model:SetAttribute(ATTRIBUTE, value)
		shown[stopId] = value
	end
end

local function note(player: Player, stopId: string, total: number, fromUpgrade: number)
	local byStop = counts[player]
	if not byStop then
		byStop = {}
		counts[player] = byStop
	end
	local count = byStop[stopId]
	if not count then
		count = { total = 0, extra = 0 }
		byStop[stopId] = count
	end
	count.total += total
	count.extra += fromUpgrade
end

-- Yükseltilmiş duraklardaki oyuncu havuzları (saniyede bir)
local function fillExtra(dt: number)
	for _, player in Players:GetPlayers() do
		local profile = PlayerData.home(player) -- yolculuktaki oyuncunun yükseltmeleri başka şehrin duraklarında
		local levels = if profile then profile.stopLevels else nil
		local stale = extra[player]
		if stale then
			-- yükseltmesi kalkan durağın havuzu da kalkar (QA sıfırlaması, rebirth)
			for stopId in stale do
				if not levels or not levels[stopId] then
					stale[stopId] = nil
				end
			end
		end
		if levels and next(levels) then
			local pools = extra[player]
			if not pools then
				pools = {}
				extra[player] = pools
			end
			for stopId, level in levels do
				local stop = City.stopById(stopId)
				if stop then
					pools[stopId] = StopUpgrade.fill(UPGRADES, stop.weight, level, pools[stopId] or 0, dt)
				end
			end
		end
	end
end

--- Duraktaki ortak bekleyen (tam sayı).
function Passengers.waiting(stopId: string): number
	return math.floor(waiting[stopId] or 0)
end

--- Oyuncunun o durakta yükseltmeden biriken, yalnız kendi araçlarını bekleyen yolcusu (tam sayı).
function Passengers.extra(player: Player, stopId: string): number
	local pools = extra[player]
	return if pools then math.floor(pools[stopId] or 0) else 0
end

--- Bu oturumda oyuncunun araçlarına o duraktan binen: (toplam, bunun yükseltmeden gelen kısmı).
function Passengers.boarded(player: Player, stopId: string): (number, number)
	local byStop = counts[player]
	local count = byStop and byStop[stopId]
	if not count then
		return 0, 0
	end
	return count.total, count.extra
end

--- Araç durağa yanaştı: binen yolcu sayısını döndürür ve havuzlardan alınanları düşer. owner verilirse boş kalan yer
--- o oyuncunun durak havuzundan (yükseltme) doldurulur.
function Passengers.board(stopId: string, capacity: number, owner: Player?): number
	local current: number? = waiting[stopId]
	if not current then
		return 0
	end
	local boarded, taken = Economy.board(RULES, capacity, current)
	waiting[stopId] = math.max(current - taken, 0)
	publish(stopId)
	if not owner then
		return boarded
	end
	local more = 0
	local pools = extra[owner]
	local pool = if pools then pools[stopId] else nil
	if pools and pool then
		more = StopUpgrade.topUp(capacity, boarded, pool)
		pools[stopId] = math.max(pool - more, 0)
	end
	note(owner, stopId, boarded + more, more)
	return boarded + more
end

--- Yoğun saat: o durağın ortak yolcu gelişi `factor` katı (nil: yoğun saat bitti).
function Passengers.setRush(stopId: string?, factor: number?)
	rushStop = stopId
	local value = factor or 1
	rushFactor = if stopId and value == value and value < math.huge then math.max(value, 1) else 1
end

--- Durağa saniyede gelen ortak yolcu (yoğun saat dahil).
function Passengers.arrivalRate(stopId: string): number
	local stop = City.stopById(stopId)
	if not stop then
		return 0
	end
	local factor = if stopId == rushStop then rushFactor else 1
	return Rules.PASSENGER_RATE * math.max(stop.weight, 0) * factor
end

--- Oyuncunun durak havuzlarını siler (yükseltmeler sıfırlandı: rebirth, QA). Sayaçlar kalır.
function Passengers.resetPlayer(player: Player)
	extra[player] = nil
end

function Passengers.init()
	for _, stop in City.STOPS do
		waiting[stop.id] = math.floor(Rules.PASSENGER_CAP * START_SHARE * math.clamp(stop.weight, 0, 1))
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		extra[player] = nil
		counts[player] = nil
	end)
end

function Passengers.start()
	for _, stop in City.STOPS do
		publish(stop.id)
	end
	local last = os.clock()
	while true do
		task.wait(1)
		local now = os.clock()
		local dt = math.min(now - last, 5)
		last = now
		for _, stop in City.STOPS do
			local id = stop.id
			local arrivals = Rules.PASSENGER_RATE * math.max(stop.weight, 0) * dt
			if id == rushStop then
				arrivals *= rushFactor
			end
			waiting[id] = math.min((waiting[id] or 0) + arrivals, Rules.PASSENGER_CAP)
			publish(id)
		end
		fillExtra(dt)
	end
end

return Passengers
