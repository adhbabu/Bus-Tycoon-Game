--!strict
-- "Yoğun saat" (sunucu çapında olay; kurallar Util/Rush, ayarlar Config.RUSH): ortalama 12 dakikada bir (± 2 dk),
-- üstünden en az bir hat geçen bir durakta (kalabalık ve çok hatlı duraklar daha olası) 3 dakika boyunca ortak yolcu
-- gelişi 2 katı (Systems/Passengers.setRush; bekleyen sınırı yine geçerli). Olay ReplicatedStorage'ın "RushStop"
-- niteliğiyle herkese gider ("" = yok): istemci kısa bir bildirim ("Göster" kamerayı durağa götürür; ses menüsünden
-- susturulur) ve durakta ince, nabız gibi atan bir halka gösterir (Controllers/RushHour). Uygun durak yoksa RETRY
-- saniye sonra yeniden bakılır. Ayarlar her adımda Config.RUSH'tan okunur (denemeler değiştirebilir).
-- Yönetici: "rush" (RushHour.begin) olayı hemen başlatır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Rush = require(ReplicatedStorage.Shared.Util.Rush)
local Passengers = require(script.Parent.Passengers)
local PlayerData = require(script.Parent.PlayerData)

local RushHour = {}

RushHour.ATTRIBUTE = "RushStop"

local rng = Random.new()
local active: string? = nil
local endsAt = 0
local nextAt = math.huge
local last: string? = nil

local function rules(): Rush.Rules
	return Config.RUSH
end

-- Adaylar: yerleşik oyuncuların hatlarının durakları (durak → hat sayısı)
local function candidates(): { Rush.Candidate }
	local counts: { [string]: number } = {}
	for _, player in Players:GetPlayers() do
		local profile = if PlayerData.isSettled(player) then PlayerData.get(player) else nil
		if profile then
			for _, line in profile.lines do
				counts[line.a] = (counts[line.a] or 0) + 1
				counts[line.b] = (counts[line.b] or 0) + 1
			end
		end
	end
	local list: { Rush.Candidate } = {}
	for stopId, lines in counts do
		local stop = City.stopById(stopId)
		if stop then
			table.insert(list, { id = stopId, weight = stop.weight, lines = lines })
		end
	end
	return list
end

local function publish()
	ReplicatedStorage:SetAttribute(RushHour.ATTRIBUTE, active or "")
end

local function finish()
	if not active then
		return
	end
	last = active
	active = nil
	Passengers.setRush(nil)
	publish()
	nextAt = os.clock() + Rush.delay(rules(), rng:NextNumber())
end

--- Yoğun saati şimdi başlatır (süren olay varsa onun yerine). stopId verilmezse adaylardan seçilir (az önceki ya da
--- süren durak, başka aday varsa seçilmez). Başladıysa durağın kimliği, uygun durak yoksa nil.
function RushHour.begin(stopId: string?): string?
	local chosen = stopId
	if chosen and not City.stopById(chosen) then
		return nil
	end
	if not chosen then
		chosen = Rush.pick(candidates(), active or last, rng:NextNumber())
	end
	if not chosen then
		return nil
	end
	local options = rules()
	if active then
		last = active
	end
	active = chosen
	endsAt = os.clock() + Rush.duration(options)
	Passengers.setRush(chosen, Rush.factor(options))
	publish()
	return chosen
end

--- Süren yoğun saatin durağı (yoksa nil).
function RushHour.current(): string?
	return active
end

--- Süren yoğun saatin bitmesine kalan süre (sn; yoksa 0).
function RushHour.left(): number
	return if active then math.max(endsAt - os.clock(), 0) else 0
end

--- Sonraki olayın zamanını ayarlardan yeniden kurar (Config.RUSH değişince; denemeler).
function RushHour.reschedule()
	nextAt = os.clock() + Rush.delay(rules(), rng:NextNumber())
end

--- Saniyede bir: süresi dolan olayı bitirir, vakti gelen olayı başlatır (uygun durak yoksa RETRY sonra yeniden).
function RushHour.step()
	local now = os.clock()
	if active then
		if now >= endsAt then
			finish()
		end
		return
	end
	if now >= nextAt and not RushHour.begin(nil) then
		nextAt = now + math.max(rules().RETRY, 1)
	end
end

function RushHour.init()
	publish()
end

function RushHour.start()
	RushHour.reschedule()
	while true do
		task.wait(1)
		RushHour.step()
	end
end

return RushHour
