--!strict
-- "Otobüsleri ayarla" (istemci): hattın otobüs planı, sunucuyla aynı kural ve aynı girdiyle (Util/FleetPlanner;
-- PlayerState'teki para, park yeri, garaj seviyesi, geçişler, araçlar ve hat uzunlukları). Hatlar paneli planı
-- düğmenin yanında yazar ("Önerilen: 4 otobüs (+2, $18.000)"); ilk dokunuş sunucudan önizleme ister (AutoFleet,
-- confirm false → AutoFleetPlan), ikinci dokunuş onaylar. Onayla birlikte oyuncunun gördüğü bedel gider: sunucu
-- planı yeniden kurar, daha pahalıysa uygulamaz (güncel planı gösterir). Kararı ve bedeli hep sunucu verir.
-- Yeni bir hat açılınca (rehber sürmüyorsa ve plan bir şey değiştiriyorsa) üstte düğmeli kısa bir bildirim önerir:
-- "Ayarla" tek dokunuşla planı onaylar. Rehber sürerken öneri çıkmaz (rehberin adımları bozulmasın).
-- "Hepsini ayarla" (hatlar panelinin üstü): bütün hatların planı sırayla, sunucunun uygulayacağı kuralla
-- (FleetPlanner.planAll ↔ sunucuda runAll). Onayla oyuncunun gördüğü toplam bedel gider (AutoFleetAll); sunucu
-- yeniden hesaplar ve bundan fazla harcamaz.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Config = require(Shared:WaitForChild("Config"))
local Rules = require(Shared:WaitForChild("Rules"))
local FleetPlanner = require(Shared:WaitForChild("Util"):WaitForChild("FleetPlanner"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Net = require(Shared:WaitForChild("Net"))
local StopUpgrade = require(Shared:WaitForChild("Util"):WaitForChild("StopUpgrade"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local Signal = require(Ui.Signal)
local Text = require(Ui.Text)

local Notifications = require(script.Parent.Notifications)
local Store = require(script.Parent.Store)

local RULES: FleetPlanner.Rules = Rules
local UPGRADES: StopUpgrade.Rules = Rules

local AutoFleet = {}

--- Sunucunun önizlemesi geldi (hat kimliği).
local planned: Signal.Signal<string> = Signal.new()
AutoFleet.planned = planned

local serverPlans: { [string]: FleetPlanner.Plan } = {} -- hat → son önizleme
local knownLines: { [string]: boolean }? = nil -- yeni hattı tanımak için (ilk durumda kurulur)

-- Durağın bu oyuncudaki ağırlığı: yükselttiği durakta kendi ek yolcu akışı da sayılır (sunucuyla aynı kural)
local function weightsFor(state: Types.PlayerState): (string) -> number
	return function(stopId: string): number
		local stop = City.stopById(stopId)
		if not stop then
			return 0
		end
		return StopUpgrade.effectiveWeight(UPGRADES, stop.weight, state.stopLevels[stopId] or 0)
	end
end

-- Durağın ortak ağırlığı (sunucuyla aynı): başka oyuncuların hatlarıyla bölünen yolcu
local function sharedWeight(stopId: string): number
	local stop = City.stopById(stopId)
	return if stop then stop.weight else 0
end

--- Planın girdisi: sunucunun kayıttan kurduğuyla aynı değerler (başka oyuncuların duraklardan geçen hat sayıları
--- LineInfo.othersA/B'den).
function AutoFleet.snapshot(state: Types.PlayerState): FleetPlanner.Snapshot
	local buses: { FleetPlanner.BusEntry } = table.create(#state.buses)
	for _, bus in state.buses do
		local line = bus.line
		table.insert(buses, { id = bus.id, model = bus.model, line = if line == "" then nil else line })
	end
	local lines: { FleetPlanner.LineEntry } = table.create(#state.lines)
	for _, line in state.lines do
		local length = line.length
		table.insert(lines, {
			id = line.id,
			a = line.a,
			b = line.b,
			length = if typeof(length) == "number" then length else 0,
			othersA = line.othersA,
			othersB = line.othersB,
		})
	end
	return {
		money = state.money,
		slots = state.slots,
		garageLevel = state.garageLevel,
		passes = state.passes,
		buses = buses,
		lines = lines,
	}
end

--- Hattın planı (hat yoksa nil). Birden çok hat için aynı `snapshot` verilebilir.
function AutoFleet.planFor(
	state: Types.PlayerState,
	lineId: string,
	snapshot: FleetPlanner.Snapshot?
): FleetPlanner.Plan?
	return FleetPlanner.plan(RULES, snapshot or AutoFleet.snapshot(state), lineId, weightsFor(state), sharedWeight)
end

local function busCount(n: number): string
	return Text.fill(if n == 1 then Text.Lines.busOne else Text.Lines.busMany, { n = n })
end

local function reason(limit: FleetPlanner.Limit): string
	if limit == "max" then
		return Text.fill(Text.Lines.autoReasonMax, { max = Config.AUTO_FLEET_MAX_PER_LINE })
	elseif limit == "slots" then
		return Text.Lines.autoReasonSlots
	end
	return Text.Lines.autoReasonMoney
end

-- Değişimin kısa yazısı: "+2, $18.000", "+1 garajdan", "2 garaja"
local function change(plan: FleetPlanner.Plan): string
	local parts: { string } = {}
	local added = #plan.assign + #plan.buy
	if added > 0 then
		if plan.cost > 0 then
			table.insert(parts, Text.fill(Text.Lines.autoAdd, { n = added, cost = Format.money(plan.cost) }))
		else
			table.insert(parts, Text.fill(Text.Lines.autoAddFree, { n = added }))
		end
	end
	if #plan.release > 0 then
		table.insert(parts, Text.fill(Text.Lines.autoRemove, { n = #plan.release }))
	end
	return table.concat(parts, " · ")
end

--- Plan bir şey değiştiriyor mu?
function AutoFleet.hasChanges(plan: FleetPlanner.Plan): boolean
	return FleetPlanner.changes(plan)
end

--- Düğmenin yanındaki kısa yazı: "Önerilen: 4 otobüs (+2, $18.000)", "Yeterli: 3 otobüs ✓",
--- "Gereken: 5 otobüs · para yetmiyor".
function AutoFleet.summary(plan: FleetPlanner.Plan): string
	local limit: FleetPlanner.Limit? = plan.limit
	if not FleetPlanner.changes(plan) then
		if limit then
			return Text.fill(Text.Lines.autoNeed, { buses = busCount(plan.ideal), reason = reason(limit) })
		end
		return Text.fill(Text.Lines.autoEnough, { buses = busCount(plan.target) })
	end
	local text = Text.fill(Text.Lines.autoSuggest, { buses = busCount(plan.target), change = change(plan) })
	if limit and plan.ideal > plan.target then
		text ..= " · " .. reason(limit)
	end
	return text
end

--- Onay bekleyen planın ayrıntısı: "1 garajdan · 2 × Midibüs · toplam $18.000" (düğme "Onayla" yazar; dar
--- telefon satırına sığsın diye "yeniden dokun" eki yok).
function AutoFleet.details(plan: FleetPlanner.Plan): string
	local parts: { string } = {}
	if #plan.assign > 0 then
		table.insert(parts, Text.fill(Text.Lines.autoPlanGarage, { n = #plan.assign }))
	end
	-- satın alınacaklar modele göre: "2 × Midibüs"
	local counts: { [string]: number } = {}
	local order: { string } = {}
	for _, modelId in plan.buy do
		if not counts[modelId] then
			table.insert(order, modelId)
		end
		counts[modelId] = (counts[modelId] or 0) + 1
	end
	for _, modelId in order do
		local model = Config.busModel(modelId)
		local name = if model then Config.busName(model, Text.lang) else modelId
		table.insert(parts, Text.fill(Text.Lines.autoPlanBuy, { n = counts[modelId], model = name }))
	end
	if #plan.release > 0 then
		table.insert(parts, Text.fill(Text.Lines.autoPlanRelease, { n = #plan.release }))
	end
	if plan.cost > 0 then
		table.insert(parts, Text.fill(Text.Lines.autoPlanCost, { cost = Format.money(plan.cost) }))
	end
	if #parts == 0 then
		return AutoFleet.summary(plan)
	end
	return table.concat(parts, " · ")
end

--- "Hepsini ayarla"nın önizlemesi: bütün hatların planları (sırayla) ve özeti. Hiçbir şey değişmez.
function AutoFleet.planAll(state: Types.PlayerState): ({ FleetPlanner.Plan }, FleetPlanner.AllSummary)
	return FleetPlanner.planAll(RULES, AutoFleet.snapshot(state), weightsFor(state), sharedWeight)
end

--- Toplu değişimin kısa yazısı: "+4, $18.000 · 2 garaja", "+2 garajdan".
function AutoFleet.allChange(summary: FleetPlanner.AllSummary): string
	local parts: { string } = {}
	if summary.added > 0 then
		if summary.cost > 0 then
			table.insert(parts, Text.fill(Text.Lines.autoAdd, { n = summary.added, cost = Format.money(summary.cost) }))
		else
			table.insert(parts, Text.fill(Text.Lines.autoAddFree, { n = summary.added }))
		end
	end
	if summary.released > 0 then
		table.insert(parts, Text.fill(Text.Lines.autoRemove, { n = summary.released }))
	end
	return table.concat(parts, " · ")
end

--- "Hepsini ayarla"yı onaylar: sunucu bütün hatları yeniden hesaplayıp uygular, `budget`tan fazla harcamaz.
function AutoFleet.confirmAll(budget: number)
	table.clear(serverPlans)
	Store.send("AutoFleetAll", math.max(budget, 0))
end

--- Sunucudan hattın planını ister (hiçbir şey değişmez; yanıt AutoFleet.planned ile gelir).
function AutoFleet.preview(lineId: string)
	serverPlans[lineId] = nil
	Store.send("AutoFleet", lineId, false)
end

--- Planı onaylar: sunucu o anki duruma göre yeniden hesaplayıp uygular. budget: oyuncunun gördüğü bedel (sunucu
--- bundan pahalı bir planı uygulamaz).
function AutoFleet.confirm(lineId: string, budget: number)
	serverPlans[lineId] = nil
	Store.send("AutoFleet", lineId, true, math.max(budget, 0))
end

--- Sunucunun bu hat için son önizlemesi (yoksa nil).
function AutoFleet.serverPlan(lineId: string): FleetPlanner.Plan?
	return serverPlans[lineId]
end

-- ---------------------------------------------------------------- sunucunun önizlemesi

local function ids(raw: any): { string }?
	if typeof(raw) ~= "table" then
		return nil
	end
	local list: { string } = {}
	for _, value in raw do
		if typeof(value) ~= "string" then
			return nil
		end
		table.insert(list, value)
	end
	return list
end

local function count(raw: any): number
	return if typeof(raw) == "number" and raw == raw and raw >= 0 and raw < math.huge then raw else 0
end

-- Önizlemeyi doğrula: biçimi bozuksa nil
local function normalize(raw: any): FleetPlanner.Plan?
	if typeof(raw) ~= "table" or typeof(raw.line) ~= "string" then
		return nil
	end
	local assign, buy, release = ids(raw.assign), ids(raw.buy), ids(raw.release)
	if not assign or not buy or not release then
		return nil
	end
	local limit: FleetPlanner.Limit? = nil
	if raw.limit == "money" then
		limit = "money"
	elseif raw.limit == "slots" then
		limit = "slots"
	elseif raw.limit == "max" then
		limit = "max"
	end
	return {
		line = raw.line,
		demand = count(raw.demand),
		current = count(raw.current),
		target = count(raw.target),
		ideal = count(raw.ideal),
		assign = assign,
		buy = buy,
		release = release,
		cost = count(raw.cost),
		limit = limit,
	}
end

-- ---------------------------------------------------------------- yeni hat önerisi

local function onState(state: Types.PlayerState)
	local known = knownLines
	local fresh: { string } = {}
	local now: { [string]: boolean } = {}
	for _, line in state.lines do
		now[line.id] = true
		if known and not known[line.id] then
			table.insert(fresh, line.id)
		end
	end
	knownLines = now
	if not known or #fresh == 0 or state.tutorial == "active" then
		return -- ilk durum (giriş) ya da rehber sürüyor: öneri yok
	end
	local snapshot = AutoFleet.snapshot(state)
	for _, lineId in fresh do
		local plan = AutoFleet.planFor(state, lineId, snapshot)
		if plan and FleetPlanner.changes(plan) then
			local message = Text.fill(Text.Lines.autoPrompt, { buses = busCount(plan.target), change = change(plan) })
			local cost = plan.cost
			Notifications.action(message, Text.Lines.autoPromptButton, function()
				AutoFleet.confirm(lineId, cost)
			end)
		end
	end
end

function AutoFleet.start()
	Net.event("AutoFleetPlan").OnClientEvent:Connect(function(raw: any)
		local plan = normalize(raw)
		if plan then
			serverPlans[plan.line] = plan
			planned.fire(plan.line)
		end
	end)
	Store.changed.connect(onState)
	local state = Store.get()
	if state then
		onState(state)
	end
end

return AutoFleet
