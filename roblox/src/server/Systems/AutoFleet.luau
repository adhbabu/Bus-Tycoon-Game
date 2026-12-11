--!strict
-- "Otobüsleri ayarla": hattın otobüslerini yolcu talebine göre ayarlar (plan: Util/FleetPlanner).
-- AutoFleet(lineId, confirm, budget) isteği: hız sınırı → tür → yetki (profil, garaj, hat) → plan. Plan her zaman
-- sunucuda, kayıttan kurulur; istemcinin hiçbir sayısına güvenilmez.
--   confirm false/nil: yalnız plan AutoFleetPlan olayıyla geri gider, hiçbir şey değişmez.
--   confirm true: plan o anki duruma göre yeniden hesaplanır ve tek seferde uygulanır. `budget` (oyuncunun ekranda
--   gördüğü bedel) verildiyse plan en çok o kadar parayla kurulur: arada gelen gelir planı büyütüp onayı boşa
--   çıkarmaz, oyuncu görmediği bir bedeli ödemez (bedel yine de aşarsa hiçbir şey değişmez, güncel plan önizleme
--   olarak geri gider). Önce her şey denetlenir (park yeri, geçiş), sonra bedel bir
--   kerede düşülür (yetmezse hiçbir şey değişmez); garajdaki boş otobüsler hatta çıkar, fazlası garaja döner
--   (satılmaz), yeni otobüsler alınıp doğrudan hatta verilir; sonunda tek bir özet bildirimi gider.
-- Uygulanan planın ardından aynı durumda plan boştur: ikinci istek hiçbir şey değiştirmez.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local FleetPlanner = require(ReplicatedStorage.Shared.Util.FleetPlanner)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local StopUpgrade = require(ReplicatedStorage.Shared.Util.StopUpgrade)
local Guard = require(script.Parent.Parent.Lib.Guard)
local BusSim = require(script.Parent.BusSim)
local Fleet = require(script.Parent.Fleet)
local GamePasses = require(script.Parent.GamePasses)
local Garages = require(script.Parent.Garages)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local RULES: FleetPlanner.Rules = Rules
local UPGRADES: StopUpgrade.Rules = Rules
local MAX_BUDGET = 1e15

local AutoFleet = {}

local planEvent: RemoteEvent

-- Durağın bu oyuncudaki ağırlığı: yükselttiği durakta kendi ek yolcu akışı da sayılır (Util/StopUpgrade)
local function weightsFor(profile: Types.Profile): (string) -> number
	return function(stopId: string): number
		local stop = City.stopById(stopId)
		if not stop then
			return 0
		end
		return StopUpgrade.effectiveWeight(UPGRADES, stop.weight, profile.stopLevels[stopId] or 0)
	end
end

-- Durağın ortak ağırlığı: başka oyuncuların hatlarıyla bölünen yolcu (yükseltmenin ek yolcusu yalnız sahibine)
local function sharedWeight(stopId: string): number
	local stop = City.stopById(stopId)
	return if stop then stop.weight else 0
end

--- Planın girdisi (istemcinin PlayerState'ten kurduğuyla aynı değerler; başka oyuncuların duraklardan geçen hat
--- sayıları State.otherLines'tan, LineInfo.othersA/B ile aynı).
function AutoFleet.snapshot(player: Player, profile: Types.Profile): FleetPlanner.Snapshot
	local buses: { FleetPlanner.BusEntry } = table.create(#profile.buses)
	for _, bus in profile.buses do
		table.insert(buses, { id = bus.id, model = bus.model, line = bus.line })
	end
	local lines: { FleetPlanner.LineEntry } = table.create(#profile.lines)
	local others = State.otherLines(player)
	for _, line in profile.lines do
		local length = math.floor(BusSim.lineLength(line.a, line.b))
		table.insert(lines, {
			id = line.id,
			a = line.a,
			b = line.b,
			length = length,
			othersA = others[line.a] or 0,
			othersB = others[line.b] or 0,
		})
	end
	return {
		money = profile.money,
		slots = Fleet.slots(player, profile),
		garageLevel = profile.garageLevel,
		passes = GamePasses.all(player),
		buses = buses,
		lines = lines,
	}
end

--- Oyuncunun o hattının planı (profil ya da hat yoksa nil).
function AutoFleet.plan(player: Player, lineId: string): FleetPlanner.Plan?
	local profile = PlayerData.home(player) -- yalnız kendi şehrinde yerleşik oyuncu (Systems/Travel)
	if not profile then
		return nil
	end
	return FleetPlanner.plan(RULES, AutoFleet.snapshot(player, profile), lineId, weightsFor(profile), sharedWeight)
end

local function findBus(profile: Types.Profile, busId: string): Types.SavedBus?
	for _, bus in profile.buses do
		if bus.id == busId then
			return bus
		end
	end
	return nil
end

local function findLine(profile: Types.Profile, lineId: string): Types.SavedLine?
	for _, line in profile.lines do
		if line.id == lineId then
			return line
		end
	end
	return nil
end

local function busCount(player: Player, n: number): string
	local texts = Strings.of(player)
	return Strings.fill(if n == 1 then texts.BusCountOne else texts.BusCountMany, { n = n })
end

local function limitText(player: Player, limit: FleetPlanner.Limit): string
	local texts = Strings.of(player)
	if limit == "max" then
		return Strings.fill(texts.LimitMax, { max = Config.AUTO_FLEET_MAX_PER_LINE })
	elseif limit == "slots" then
		return texts.LimitSlots
	end
	return texts.LimitMoney
end

-- Uygulanan planın özeti: "Kadıköy – Moda hattında artık 4 otobüs çalışıyor (1 garajdan · 2 yeni: $18.000)."
local function summary(player: Player, name: string, plan: FleetPlanner.Plan): string
	local texts = Strings.of(player)
	local lang: Strings.Lang = Strings.lang(player)
	local parts: { string } = {}
	if #plan.assign > 0 then
		table.insert(parts, Strings.fill(texts.AutoFleetFromGarage, { n = #plan.assign }))
	end
	if #plan.buy > 0 then
		table.insert(
			parts,
			Strings.fill(texts.AutoFleetBought, { n = #plan.buy, cost = Format.money(plan.cost, lang) })
		)
	end
	if #plan.release > 0 then
		table.insert(parts, Strings.fill(texts.AutoFleetToGarage, { n = #plan.release }))
	end
	local text = Strings.fill(
		texts.AutoFleetDone,
		{ line = name, buses = busCount(player, plan.target), details = table.concat(parts, " · ") }
	)
	local limit: FleetPlanner.Limit? = plan.limit
	if limit and plan.ideal > plan.target then
		text ..= " " .. Strings.fill(
			texts.AutoFleetMore,
			{ buses = busCount(player, plan.ideal), reason = limitText(player, limit) }
		)
	end
	return text
end

-- Yapılacak bir şey yok: yeterli ya da (para, park yeri, sınır yüzünden) eklenemiyor
local function notifyUnchanged(player: Player, name: string, plan: FleetPlanner.Plan)
	local texts = Strings.of(player)
	local limit: FleetPlanner.Limit? = plan.limit
	if limit then
		State.notify(
			player,
			Strings.fill(
				texts.AutoFleetShort,
				{ line = name, buses = busCount(player, plan.ideal), reason = limitText(player, limit) }
			),
			"info"
		)
	else
		State.notify(
			player,
			Strings.fill(texts.AutoFleetEnough, { line = name, buses = busCount(player, plan.target) }),
			"info"
		)
	end
end

-- Planı tek seferde uygular. Önce her şey denetlenir, sonra bedel bir kerede düşülür: yetmezse hiçbir şey değişmez.
local function apply(player: Player, profile: Types.Profile, line: Types.SavedLine, plan: FleetPlanner.Plan)
	local name = Fleet.lineName(line)
	if not FleetPlanner.changes(plan) then
		notifyUnchanged(player, name, plan)
		return
	end
	if #profile.buses + #plan.buy > Fleet.slots(player, profile) then
		State.notify(player, Strings.of(player).GarageFull, "error")
		return
	end
	for _, modelId in plan.buy do
		local model = Config.busModel(modelId)
		local passKey = if model then model.pass else nil
		if not model or (passKey and not GamePasses.has(player, passKey)) then
			return
		end
	end
	for _, busId in plan.assign do
		local bus = findBus(profile, busId)
		if not bus or bus.line ~= nil then
			return
		end
	end
	for _, busId in plan.release do
		local bus = findBus(profile, busId)
		if not bus or bus.line ~= line.id then
			return
		end
	end
	if plan.cost > 0 and not PlayerData.spend(player, plan.cost) then
		State.notify(
			player,
			Strings.fill(Strings.of(player).NotEnoughMoney, { cost = Format.money(plan.cost, Strings.lang(player)) }),
			"error"
		)
		return
	end

	-- buradan sonra hiçbir adım geri dönmez (bekleme yok: aynı karede, tek seferde)
	for _, busId in plan.assign do
		local bus = findBus(profile, busId) :: Types.SavedBus
		bus.line = line.id
		BusSim.setLine(player, bus.id, line.id)
	end
	for _, busId in plan.release do
		local bus = findBus(profile, busId) :: Types.SavedBus
		bus.line = nil
		BusSim.setLine(player, bus.id, nil)
	end
	for _, modelId in plan.buy do
		local id = PlayerData.newId(player, "b") :: string -- profil yukarıda alındı, arada bekleme yok
		local saved: Types.SavedBus = { id = id, model = modelId, line = line.id }
		table.insert(profile.buses, saved)
		BusSim.addBus(player, saved) -- garajdan sırayla hatta çıkar
	end
	State.notify(player, summary(player, name, plan), "success")
	State.markDirty(player)
end

local function onAutoFleet(player: Player, rawLine: unknown, rawConfirm: unknown, rawBudget: unknown)
	local lineId = Guard.id(rawLine)
	local profile = PlayerData.home(player) -- yolculukta ya da şehir seçerken oyun komutları kapalı (Fleet, Lines gibi)
	if not lineId or not profile or not Garages.indexOf(player) then
		return
	end
	if rawConfirm ~= nil and typeof(rawConfirm) ~= "boolean" then
		return
	end
	local budget: number? = nil
	if rawBudget ~= nil then
		budget = Guard.number(rawBudget, 0, MAX_BUDGET)
		if budget == nil then
			return
		end
	end
	local line = findLine(profile, lineId)
	if not line then
		return
	end
	local snapshot = AutoFleet.snapshot(player, profile)
	if rawConfirm == true and budget then
		snapshot.money = math.min(snapshot.money, budget) -- onay, oyuncunun gördüğü bedeli aşmayan planla
	end
	local plan = FleetPlanner.plan(RULES, snapshot, lineId, weightsFor(profile), sharedWeight)
	if not plan then
		return
	end
	if rawConfirm ~= true then
		planEvent:FireClient(player, plan)
		return
	end
	if budget and plan.cost > budget then
		-- oyuncunun gördüğünden pahalı: uygulama, güncel planı göster
		planEvent:FireClient(player, plan)
		State.notify(player, Strings.of(player).AutoFleetChanged, "info")
		return
	end
	apply(player, profile, line, plan)
end

function AutoFleet.init()
	planEvent = Net.event("AutoFleetPlan")
	Guard.listen("AutoFleet", 2, 4, onAutoFleet)
end

return AutoFleet
