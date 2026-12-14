--!strict
-- Filo istekleri: araç al / sat, hatta ata / garaja çek, garajı büyüt. Her istek: hız sınırı → tür → aralık →
-- yetki (profil, garaj, geçiş) → akla yatkınlık (park yeri, para). Fiyatlar yalnız Config'ten okunur. Profil
-- PlayerData.home'dan: başka şehrin oyuncusu (yolculuk ya da seçim bekleyen) bu sunucuda filo değiştiremez.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local BusTouch = require(script.Parent.Parent.Lib.BusTouch)
local Guard = require(script.Parent.Parent.Lib.Guard)
local BusSim = require(script.Parent.BusSim)
local GamePasses = require(script.Parent.GamePasses)
local Garages = require(script.Parent.Garages)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local RULES: Economy.Rules = Rules

local Fleet = {}

local function findBus(profile: Types.Profile, busId: string): (Types.SavedBus?, number)
	for index, bus in profile.buses do
		if bus.id == busId then
			return bus, index
		end
	end
	return nil, 0
end

local function findLine(profile: Types.Profile, lineId: string): Types.SavedLine?
	for _, line in profile.lines do
		if line.id == lineId then
			return line
		end
	end
	return nil
end

local function modelName(player: Player, modelId: string): string
	local model = Config.busModel(modelId)
	return if model then Config.busName(model, Strings.lang(player)) else modelId
end

local function stopName(stopId: string, lang: string?): string
	local stop = City.stopById(stopId)
	return if stop then City.stopName(stop, lang or "tr") else stopId
end

--- Hattın görünen adı: "Kadıköy – Taksim".
function Fleet.lineName(line: Types.SavedLine, lang: string?): string
	return `{stopName(line.a, lang)} – {stopName(line.b, lang)}`
end

--- Oyuncunun park yeri sayısı (geçiş dahil).
function Fleet.slots(player: Player, profile: Types.Profile): number
	return Economy.slots(RULES, profile.garageLevel, GamePasses.has(player, "bigGarage"))
end

--- Aracı hatta ata (lineId nil: garaja çek); profil ve simülasyon birlikte güncellenir. Elle taşıma sayılır: "Otomatik"
--- dağıtım bu otobüse bir süre dokunmaz (Lib/BusTouch).
function Fleet.assign(player: Player, bus: Types.SavedBus, line: Types.SavedLine?)
	BusTouch.mark(player, bus.id)
	bus.line = if line then line.id else nil
	BusSim.setLine(player, bus.id, bus.line)
	if line then
		State.notify(
			player,
			Strings.fill(
				Strings.of(player).BusAssigned,
				{ name = modelName(player, bus.model), line = Fleet.lineName(line, Strings.lang(player)) }
			),
			"success"
		)
	else
		State.notify(
			player,
			Strings.fill(Strings.of(player).BusUnassigned, { name = modelName(player, bus.model) }),
			"info"
		)
	end
	State.markDirty(player)
end

local function onBuyBus(player: Player, rawModel: unknown)
	local modelId = Guard.id(rawModel)
	if not modelId then
		return
	end
	local model = Config.busModel(modelId)
	local profile = PlayerData.home(player)
	if not model or not profile or not Garages.indexOf(player) then
		return
	end
	-- şehirde şehir otobüsleri, dünya haritasında şehirlerarası otobüsler (Config.COACHES)
	if not Config.fitsMap(model, City.KIND) then
		local texts = Strings.of(player)
		State.notify(player, if City.IS_WORLD then texts.CoachOnly else texts.CityBusOnly, "error")
		return
	end
	local passKey = model.pass
	if passKey and not GamePasses.has(player, passKey) then
		local pass = Config.gamePass(passKey)
		State.notify(
			player,
			Strings.fill(
				Strings.of(player).NeedPass,
				{ pass = if pass then Config.passName(pass, Strings.lang(player)) else passKey }
			),
			"error"
		)
		return
	end
	if #profile.buses >= Fleet.slots(player, profile) then
		State.notify(player, Strings.of(player).GarageFull, "error")
		return
	end
	if not PlayerData.spend(player, model.price) then
		State.notify(
			player,
			Strings.fill(Strings.of(player).NotEnoughMoney, { cost = Format.money(model.price, Strings.lang(player)) }),
			"error"
		)
		return
	end
	local id = PlayerData.newId(player, "b")
	if not id then
		return
	end
	local saved: Types.SavedBus = { id = id, model = model.id, line = nil }
	table.insert(profile.buses, saved)
	BusSim.addBus(player, saved)
	BusTouch.mark(player, id) -- yeni alınan otobüs: oyuncu hatta kendisi vermek isteyebilir ("Otomatik" bir süre bekler)
	State.notify(
		player,
		Strings.fill(Strings.of(player).BusBought, { name = Config.busName(model, Strings.lang(player)) }),
		"success"
	)
	State.markDirty(player)
end

local function onSellBus(player: Player, rawBus: unknown)
	local busId = Guard.id(rawBus)
	local profile = PlayerData.home(player)
	if not busId or not profile then
		return
	end
	local bus, index = findBus(profile, busId)
	if not bus then
		return
	end
	local model = Config.busModel(bus.model)
	local value = Economy.sellValue(RULES, if model then model.price else 0)
	table.remove(profile.buses, index)
	BusSim.removeBus(player, bus.id)
	if value > 0 then
		PlayerData.addMoney(player, value)
	end
	State.notify(
		player,
		Strings.fill(
			Strings.of(player).BusSold,
			{ name = modelName(player, bus.model), amount = Format.money(value, Strings.lang(player)) }
		),
		"success"
	)
	State.markDirty(player)
end

local function onAssignBus(player: Player, rawBus: unknown, rawLine: unknown)
	local busId = Guard.id(rawBus)
	local profile = PlayerData.home(player)
	if not busId or not profile or typeof(rawLine) ~= "string" then
		return
	end
	local lineText = rawLine :: string
	if #lineText > Guard.MAX_ID_LENGTH then
		return
	end
	local bus = findBus(profile, busId)
	if not bus then
		return
	end
	if lineText == "" then
		if bus.line ~= nil then
			Fleet.assign(player, bus, nil)
		end
		return
	end
	local lineId = Guard.id(lineText)
	local line = if lineId then findLine(profile, lineId) else nil
	if not line or bus.line == line.id then
		return
	end
	Fleet.assign(player, bus, line)
end

local function onUpgradeGarage(player: Player)
	local profile = PlayerData.home(player)
	if not profile then
		return
	end
	local cost = Economy.upgradeCost(RULES, profile.garageLevel)
	if not cost then
		State.notify(player, Strings.of(player).GarageMaxed, "info")
		return
	end
	if not PlayerData.spend(player, cost) then
		State.notify(
			player,
			Strings.fill(Strings.of(player).NotEnoughMoney, { cost = Format.money(cost, Strings.lang(player)) }),
			"error"
		)
		return
	end
	profile.garageLevel = math.min(profile.garageLevel + 1, #Config.GARAGE_LEVELS)
	Garages.showLevel(player, profile.garageLevel) -- garaj binası herkesin gözü önünde büyür
	local slots = Fleet.slots(player, profile)
	local name = Config.garageLevelName(profile.garageLevel, Strings.lang(player))
	State.notify(
		player,
		Strings.fill(Strings.of(player).GarageUpgraded, { name = name, level = profile.garageLevel, slots = slots }),
		"success"
	)
	State.markDirty(player)
end

function Fleet.init()
	Guard.listen("BuyBus", 2, 4, onBuyBus)
	Guard.listen("SellBus", 3, 5, onSellBus)
	Guard.listen("AssignBus", 4, 8, onAssignBus)
	Guard.listen("UpgradeGarage", 1, 3, onUpgradeGarage)
end

return Fleet
