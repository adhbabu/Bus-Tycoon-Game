--!strict
-- Oyuncuya giden tam durum (Types.PlayerState): profil + garaj + geçişler + araç durumları + günlük ödül, hedefler
-- ve ayarlar. Değişiklikler yalnız "kirli" işareti koyar; durum saniyede en çok 5 kez toplanıp yollanır. Toplamadan
-- hemen önce hedefe varan hedefler tamamlanır (Rewards.evaluate): durum hep güncel hedefleri taşır. RequestSync de
-- burada: tam durum ve bütün araçların ayakları buradan gider, sonra syncRequested ateşlenir (Lines hat
-- güzergâhlarını yollar).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local TutorialFlow = require(ReplicatedStorage.Shared.Util.TutorialFlow)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)
local BusSim = require(script.Parent.BusSim)
local GamePasses = require(script.Parent.GamePasses)
local Garages = require(script.Parent.Garages)
local PlayerData = require(script.Parent.PlayerData)
local Rewards = require(script.Parent.Rewards)

local RULES: Economy.Rules = Config :: any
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

--- Başka oyuncuların duraklardan geçen hatları (durak → hat sayısı). "Otobüsleri ayarla" ortak durağın yolcusunu
--- ortak haritadaki bütün hatlara böler (Util/FleetPlanner); sunucu ve istemci aynı sayıyı kullanır (LineInfo).
function State.otherLines(player: Player): { [string]: number }
	local counts: { [string]: number } = {}
	for _, other in Players:GetPlayers() do
		local profile = if other ~= player then PlayerData.get(other) else nil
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

	local buses: { Types.BusInfo } = table.create(#profile.buses)
	local perLine: { [string]: number } = {}
	local assigned = 0 -- bir hatta atanmış araç (ilk dakika rehberinin adımı için)
	for _, bus in profile.buses do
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

	local lines: { Types.LineInfo } = table.create(#profile.lines)
	local others = State.otherLines(player)
	for _, line in profile.lines do
		table.insert(lines, {
			id = line.id,
			a = line.a,
			b = line.b,
			length = math.floor(BusSim.lineLength(line.a, line.b)),
			buses = perLine[line.id] or 0,
			earned = BusSim.lineEarned(player, line.id),
			othersA = others[line.a] or 0,
			othersB = others[line.b] or 0,
		})
	end

	local state: Types.PlayerState = {
		money = profile.money,
		totalEarned = profile.totalEarned,
		garageIndex = Garages.indexOf(player) or 0, -- City.DEPOTS'taki sıra; 0 = henüz yok
		garageLevel = profile.garageLevel,
		slots = Economy.slots(RULES, profile.garageLevel, GamePasses.has(player, "bigGarage")),
		nextUpgradeCost = Economy.upgradeCost(RULES, profile.garageLevel),
		multiplier = if GamePasses.has(player, "doubleIncome") then 2 else 1,
		passes = GamePasses.all(player),
		buses = buses,
		lines = lines,
		tutorial = profile.tutorial,
		tutorialStep = TutorialFlow.visibleStep(profile.tutorial, #profile.buses, #profile.lines, assigned),
		daily = Rewards.daily(profile),
		goals = Rewards.goals(profile),
		settings = table.clone(profile.settings), -- ses ayarları (PlayerSettings)
		stopLevels = table.clone(profile.stopLevels), -- durak yükseltmeleri (Systems/StopUpgrades)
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
