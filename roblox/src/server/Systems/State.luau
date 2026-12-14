--!strict
-- Oyuncuya giden tam durum (Types.PlayerState): profil + garaj + geçişler + araç durumları + günlük ödül, hedefler,
-- ayarlar ve grup bonusu. Değişiklikler yalnız "kirli" işareti koyar; durum saniyede en çok 5 kez toplanıp yollanır. Toplamadan
-- hemen önce hedefe varan hedefler tamamlanır (Rewards.evaluate): durum hep güncel hedefleri taşır. RequestSync de
-- burada: tam durum ve bütün araçların ayakları buradan gider, sonra syncRequested ateşlenir (Lines hat
-- güzergâhlarını yollar).
-- Şehir ve rebirth: oyuncu kendi şehrinde yerleşik değilse (yolculuk ya da seçim bekliyor) araç ve hat listesi boş
-- gider (öteki şehrin durakları bu haritada yok); seçim kartı, yolculuk ekranı ve rebirth paneli "city" ve
-- "rebirth" alanlarından okur.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local Rebirth = require(ReplicatedStorage.Shared.Util.Rebirth)
local LineLevel = require(ReplicatedStorage.Shared.Util.LineLevel)
local TutorialFlow = require(ReplicatedStorage.Shared.Util.TutorialFlow)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)
local TravelState = require(script.Parent.Parent.Lib.TravelState)
local Boost = require(script.Parent.Boost)
local BusSim = require(script.Parent.BusSim)
local Friends = require(script.Parent.Friends)
local GamePasses = require(script.Parent.GamePasses)
local Group = require(script.Parent.Group)
local Garages = require(script.Parent.Garages)
local Income = require(script.Parent.Income)
local Offline = require(script.Parent.Offline)
local PlayerData = require(script.Parent.PlayerData)
local Quests = require(script.Parent.Quests)
local Rewards = require(script.Parent.Rewards)
local Terminal = require(script.Parent.Terminal)
local Weekly = require(script.Parent.Weekly)

local RULES: Economy.Rules = Rules
local REBIRTH: Rebirth.Rules = Config :: any
local LEVELS: LineLevel.Rules = Config :: any
local FLUSH_INTERVAL = 0.2

local State = {}

--- Durum oyuncuya yollandı: (player, state) — Leaderstats buradan güncellenir.
State.sent = Signal.new() :: Signal.Signal<Player, Types.PlayerState>
--- İstemci RequestSync yolladı; durum ve araç ayakları gittikten sonra ateşlenir. Lines bunu dinler (State, Lines'ı
--- require edemez: döngü olur).
State.syncRequested = Signal.new() :: Signal.Signal<Player>

local dirty: { [Player]: boolean } = {}
local lineKeys: { [Player]: string } = {} -- son yollanan hatların durakları: değişince öbür oyuncular yenilenir
local stateEvent: RemoteEvent

local function cityInfo(player: Player, profile: Types.Profile, settled: boolean): Types.CityInfo
	local travel = TravelState.get(player)
	local choices: { string } = {}
	if profile.pick == "start" then
		choices = table.clone(Cities.START)
	elseif profile.pick == "region" then
		choices = Cities.regionChoices(profile.regions)
	elseif profile.pick == "travel" then
		choices = Cities.available(profile.regions)
	end
	return {
		server = City.ID,
		home = profile.cityId,
		settled = settled,
		pick = profile.pick,
		choices = choices,
		travel = travel.status,
		target = travel.target,
		canStay = travel.canStay,
		seq = travel.seq,
	}
end

local function rebirthInfo(profile: Types.Profile): Types.RebirthInfo
	local region = Cities.nextRegion(profile.regions)
	return {
		count = profile.rebirths,
		multiplier = Rebirth.multiplier(REBIRTH, profile.rebirths),
		nextMultiplier = Rebirth.multiplier(REBIRTH, profile.rebirths + 1),
		required = Rebirth.requirement(REBIRTH, profile.rebirths),
		earned = profile.runEarned,
		ready = Rebirth.ready(REBIRTH, profile.rebirths, profile.runEarned),
		nextRegion = if region then region.id else "",
		regions = table.clone(profile.regions),
		regionChoices = if region then {} else Cities.regionChoices(profile.regions),
	}
end

--- Başka oyuncuların duraklardan geçen hatları (durak → hat sayısı). "Otobüsleri ayarla" ortak durağın yolcusunu
--- ortak haritadaki bütün hatlara böler (Util/FleetPlanner); sunucu ve istemci aynı sayıyı kullanır (LineInfo).
function State.otherLines(player: Player): { [string]: number }
	local counts: { [string]: number } = {}
	for _, other in Players:GetPlayers() do
		-- yalnız bu şehirde yerleşik oyuncular: yolculuktaki ya da seçim bekleyenin hatları başka şehrin duraklarında
		local profile = if other ~= player and PlayerData.isSettled(other) then PlayerData.get(other) else nil
		if profile then
			for _, line in profile.lines do
				counts[line.a] = (counts[line.a] or 0) + 1
				counts[line.b] = (counts[line.b] or 0) + 1
			end
		end
	end
	return counts
end

local function markOthers(except: Player)
	for _, other in Players:GetPlayers() do
		if other ~= except and PlayerData.get(other) then
			dirty[other] = true
		end
	end
end

--- Oyuncunun güncel durumu (profil yüklenmediyse nil).
function State.build(player: Player): Types.PlayerState?
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end

	local settled = PlayerData.isSettled(player)
	local savedBuses: { Types.SavedBus } = if settled then profile.buses else {}
	local savedLines: { Types.SavedLine } = if settled then profile.lines else {}
	local buses: { Types.BusInfo } = table.create(#savedBuses)
	local perLine: { [string]: number } = {}
	local assigned = 0 -- bir hatta atanmış araç (ilk dakika rehberinin adımı için)
	for _, bus in savedBuses do
		local status, passengers = BusSim.status(player, bus.id)
		local info: Types.BusInfo = {
			id = bus.id,
			model = bus.model,
			line = bus.line,
			status = status :: Types.BusStatus,
			passengers = passengers,
		}
		table.insert(buses, info)
		local lineId = bus.line
		if lineId then
			perLine[lineId] = (perLine[lineId] or 0) + 1
			assigned += 1
		end
	end

	local lines: { Types.LineInfo } = table.create(#savedLines)
	local others = State.otherLines(player)
	for _, line in savedLines do
		table.insert(lines, {
			id = line.id,
			a = line.a,
			b = line.b,
			length = math.floor(BusSim.lineLength(line.a, line.b)),
			buses = perLine[line.id] or 0,
			earned = BusSim.lineEarned(player, line.id),
			othersA = others[line.a] or 0,
			othersB = others[line.b] or 0,
			level = LineLevel.clamp(LEVELS, line.level),
			upgradeCost = LineLevel.nextCost(
				LEVELS,
				LineLevel.clamp(LEVELS, line.level),
				Economy.fare(RULES, BusSim.lineLength(line.a, line.b))
			),
		})
	end

	local state: Types.PlayerState = {
		money = profile.money,
		totalEarned = profile.totalEarned,
		garageIndex = Garages.indexOf(player) or 0, -- City.DEPOTS'taki sıra; 0 = henüz yok
		garageLevel = profile.garageLevel,
		slots = Economy.slots(RULES, profile.garageLevel, GamePasses.has(player, "bigGarage")),
		nextUpgradeCost = Economy.upgradeCost(RULES, profile.garageLevel),
		multiplier = Income.multiplier(player), -- geçiş × rebirth × grup × arkadaş × 2x bileti (hat seviyesi hariç)
		passes = GamePasses.all(player),
		buses = buses,
		lines = lines,
		tutorial = profile.tutorial,
		tutorialStep = TutorialFlow.visibleStep(profile.tutorial, #savedBuses, #savedLines, assigned),
		daily = Rewards.daily(profile),
		goals = Rewards.goals(profile),
		settings = table.clone(profile.settings), -- ses ayarları (PlayerSettings)
		city = cityInfo(player, profile, settled),
		rebirth = rebirthInfo(profile),
		-- durak yükseltmeleri (Systems/StopUpgrades); yolculukta ya da seçim beklerken boş
		stopLevels = if settled then table.clone(profile.stopLevels) else {},
		group = Group.info(player), -- grup bonusu (id 0: grup yok, kart gizli)
		boostLeft = Boost.left(player), -- süreli 2x bileti (sn); istemci saniye saniye kendisi sayar
		friends = Friends.count(player), -- sunucudaki arkadaş (bonusa sayılan, en çok Config.FRIEND_MAX)
		friendBonus = Config.FRIEND_BONUS,
		offline = Offline.info(player), -- "sen yokken" kartı (pending 0: gizli)
		quests = Quests.info(player), -- günlük görevler (Hedefler panelinin üstü)
		weekly = Weekly.info(player), -- haftalık sıralama ("Bu hafta" kartı)
		terminal = Terminal.info(player, profile), -- Terminalim: renk, stil, süsler, garajın otomatik rengi
	}
	return state
end

local function flush(player: Player)
	dirty[player] = nil
	if player.Parent ~= Players then
		return
	end
	Rewards.evaluate(player) -- hedefe varan hedefler bu durumda tamamlanmış görünsün
	local state = State.build(player)
	if not state then
		return
	end
	stateEvent:FireClient(player, state)
	-- hatlar değiştiyse öbür oyuncuların durumu da yenilenir (durak başına hat sayıları: LineInfo.othersA/B)
	local stops: { string } = table.create(#state.lines)
	for _, line in state.lines do
		table.insert(stops, `{line.a}>{line.b}`)
	end
	local key = table.concat(stops, ",")
	if lineKeys[player] ~= key then
		lineKeys[player] = key
		markOthers(player)
	end
	-- garaj binası kayıttaki seviyeyi izler (büyütme, yönetici komutu, ileride rebirth); değişmediyse bir şey yapmaz
	Garages.showLevel(player, state.garageLevel)
	State.sent.fire(player, state)
end

--- Durumu bir sonraki toplamada yollanmak üzere işaretler.
function State.markDirty(player: Player)
	dirty[player] = true
end

--- Oyuncuya bildirim.
function State.notify(player: Player, text: string, kind: Types.NotifyKind)
	Notify.send(player, text, kind)
end

local function onRequestSync(player: Player)
	if PlayerData.get(player) then
		flush(player)
	end
	BusSim.sendAllLegsTo(player)
	State.syncRequested.fire(player)
end

function State.init()
	stateEvent = Net.event("State")
	Guard.listen("RequestSync", 0.5, 3, onRequestSync)

	PlayerData.loaded.connect(function(player: Player, _profile: Types.Profile)
		State.markDirty(player)
	end)
	PlayerData.changed.connect(State.markDirty)
	GamePasses.changed.connect(State.markDirty)
	Group.changed.connect(State.markDirty)
	Friends.changed.connect(State.markDirty)
	Boost.changed.connect(State.markDirty)
	Offline.changed.connect(State.markDirty)
	BusSim.changed.connect(State.markDirty)
	Garages.assigned.connect(function(player: Player, _index: number)
		State.markDirty(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		dirty[player] = nil
		if lineKeys[player] and lineKeys[player] ~= "" then
			markOthers(player) -- çıkanın hatları kalktı
		end
		lineKeys[player] = nil
	end)
end

function State.start()
	while true do
		task.wait(FLUSH_INTERVAL)
		if next(dirty) then
			local players: { Player } = {}
			for player in dirty do
				table.insert(players, player)
			end
			for _, player in players do
				flush(player)
			end
		end
	end
end

return State
