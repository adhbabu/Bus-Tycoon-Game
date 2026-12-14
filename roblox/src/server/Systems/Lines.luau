--!strict
-- Hat istekleri: iki durak arasında hat aç (ruhsat ücreti uzunluğa göre), hattı kapat (araçları garaja döner),
-- hat açmadan önce önizleme (PreviewLine → LinePreview: güzergâh, uzunluk, ruhsat, bilet).
-- Yeni hatta boşta araç varsa biri kendiliğinden atanır. Hattın güzergâhı (yol ortası, düz XZ dizisi) sahibine
-- LineRoute ile gider: hat açılınca, RequestSync'te bütün hatlar için, hat kapanınca nil. Güzergâh hep o hattı
-- içeren State'ten SONRA yollanır: istemci güzergâhı aldığında hat durumunda zaten vardır.
-- Dünya haritasında hat yalnız oyuncunun açtığı bölgelerin şehirleri arasında açılır (LineLocked).
-- Hat seviyesi (UpgradeLine; Util/LineLevel): Normal → Hızlı → Ekspres → Süper Ekspres, bileti çarpar. Bedel hattın
-- biletiyle ölçeklenir; seviye hatla kaydedilir, hat kapanınca ve rebirth'te gider.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local LineLevel = require(ReplicatedStorage.Shared.Util.LineLevel)
local RoadGraph = require(ReplicatedStorage.Shared.Util.RoadGraph)
local Activity = require(script.Parent.Parent.Lib.Activity)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Network = require(script.Parent.Parent.Lib.Network)
local BusSim = require(script.Parent.BusSim)
local Fleet = require(script.Parent.Fleet)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local RULES: Economy.Rules = Rules
local LEVELS: LineLevel.Rules = Config :: any

local Lines = {}

local previewEvent: RemoteEvent
local routeEvent: RemoteEvent

-- Bir sonraki State'in ardından yollanacak güzergâhlar: yeni açılan hatlar (kimlik listesi) ve, RequestSync profil
-- yüklenmeden geldiyse, bütün hatlar
local pendingLines: { [Player]: { string } } = {}
local pendingAll: { [Player]: boolean } = {}

local function lineIndex(profile: Types.Profile, lineId: string): number?
	for index, line in profile.lines do
		if line.id == lineId then
			return index
		end
	end
	return nil
end

local function hasLineBetween(profile: Types.Profile, a: string, b: string): boolean
	for _, line in profile.lines do
		if (line.a == a and line.b == b) or (line.a == b and line.b == a) then
			return true
		end
	end
	return false
end

-- İki durak arası güzergâh (yol ortası), uzaktan gönderim için düz XZ dizisi. Yol yoksa nil.
local function flatRoute(stopA: string, stopB: string): { number }?
	local a, b = Network.stopNode(stopA), Network.stopNode(stopB)
	if not a or not b then
		return nil
	end
	local centre = Network.centreline(a, b)
	if not centre then
		return nil
	end
	return RoadGraph.flatten(centre)
end

--- Oyuncunun bütün hatlarının güzergâhını yollar (LineRoute; her hat için bir olay).
function Lines.sendRoutesTo(player: Player)
	local profile = PlayerData.home(player) -- başka şehrin hatları bu haritada çizilmez
	if not profile or player.Parent ~= Players then
		return
	end
	for _, line in profile.lines do
		routeEvent:FireClient(player, line.id, flatRoute(line.a, line.b))
	end
end

-- RequestSync (State durumu ve araç ayaklarını yolladıktan sonra haber verir)
local function onSyncRequested(player: Player)
	if PlayerData.get(player) then
		pendingAll[player] = nil
		pendingLines[player] = nil
		Lines.sendRoutesTo(player)
	elseif player.Parent == Players then
		pendingAll[player] = true
	end
end

-- State yollandı: bekleyen güzergâhlar ardından gider
local function onStateSent(player: Player, _state: Types.PlayerState)
	if pendingAll[player] then
		pendingAll[player] = nil
		pendingLines[player] = nil
		Lines.sendRoutesTo(player)
		return
	end
	local ids = pendingLines[player]
	if not ids then
		return
	end
	pendingLines[player] = nil
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	for _, lineId in ids do
		local index = lineIndex(profile, lineId)
		if index then
			local line = profile.lines[index]
			routeEvent:FireClient(player, line.id, flatRoute(line.a, line.b))
		end
	end
end

local function onPreviewLine(player: Player, rawA: unknown, rawB: unknown)
	local idA, idB = Guard.id(rawA), Guard.id(rawB)
	if not idA or not idB then
		return
	end
	local preview: Types.LinePreview = { a = idA, b = idB, ok = false, length = 0, fee = 0, fare = 0, points = {} }
	if idA ~= idB and City.stopById(idA) and City.stopById(idB) then
		local length = Network.lineLength(idA, idB)
		local points = if length > 0 then flatRoute(idA, idB) else nil
		if points then
			preview.ok = true
			preview.length = math.floor(length)
			preview.fee = Economy.lineFee(RULES, length)
			preview.fare = math.round(Economy.fare(RULES, length) * 100) / 100
			preview.points = points
		end
	end
	previewEvent:FireClient(player, preview)
end

local function onCreateLine(player: Player, rawA: unknown, rawB: unknown)
	local idA, idB = Guard.id(rawA), Guard.id(rawB)
	local profile = PlayerData.home(player)
	if not idA or not idB or not profile then
		return
	end
	local stopA, stopB = City.stopById(idA), City.stopById(idB)
	if not stopA or not stopB then
		return
	end
	if stopA.id == stopB.id then
		State.notify(player, Strings.of(player).LineSameStop, "error")
		return
	end
	local lang: Strings.Lang = Strings.lang(player)
	-- dünya haritası: iki şehir de oyuncunun açtığı bölgelerde olmalı
	if City.IS_WORLD then
		for _, stop in { stopA, stopB } do
			if not table.find(profile.regions, stop.region or "") then
				local text = Strings.fill(Strings.of(player).LineLocked, { city = City.stopName(stop, lang) })
				State.notify(player, text, "error")
				return
			end
		end
	end
	if hasLineBetween(profile, stopA.id, stopB.id) then
		State.notify(player, Strings.of(player).LineExists, "error")
		return
	end
	if #profile.lines >= Config.MAX_LINES then
		State.notify(player, Strings.fill(Strings.of(player).TooManyLines, { max = Config.MAX_LINES }), "error")
		return
	end
	local length = Network.lineLength(stopA.id, stopB.id)
	if length <= 0 then
		return
	end
	local fee = Economy.lineFee(RULES, length)
	-- aracı yokken ruhsat ilk aracın parasını yemesin (silinen hat iade edilmez: oyuncu kilitlenirdi)
	if Economy.strandsFleet(profile.money, fee, #profile.buses, Config.starterPrice(City.KIND)) then
		State.notify(player, Strings.of(player).LineBusFirst, "error")
		return
	end
	if not PlayerData.spend(player, fee) then
		State.notify(
			player,
			Strings.fill(Strings.of(player).NotEnoughMoney, { cost = Format.money(fee, Strings.lang(player)) }),
			"error"
		)
		return
	end
	local id = PlayerData.newId(player, "h")
	if not id then
		return
	end
	local line: Types.SavedLine = { id = id, a = stopA.id, b = stopB.id }
	table.insert(profile.lines, line)
	Activity.record(player, "lineOpen", 1) -- günlük görev
	local queued = pendingLines[player] or {}
	table.insert(queued, line.id)
	pendingLines[player] = queued
	State.notify(
		player,
		Strings.fill(
			Strings.of(player).LineCreated,
			{ a = City.stopName(stopA, lang), b = City.stopName(stopB, lang), fee = Format.money(fee, lang) }
		),
		"success"
	)

	-- boşta araç varsa birini yeni hatta çıkar
	for _, bus in profile.buses do
		if bus.line == nil then
			Fleet.assign(player, bus, line)
			break
		end
	end
	State.markDirty(player)
end

local function onDeleteLine(player: Player, rawLine: unknown)
	local lineId = Guard.id(rawLine)
	local profile = PlayerData.home(player)
	if not lineId or not profile then
		return
	end
	local index = lineIndex(profile, lineId)
	if not index then
		return
	end
	table.remove(profile.lines, index)
	for _, bus in profile.buses do
		if bus.line == lineId then
			bus.line = nil
		end
	end
	BusSim.lineChanged(player, lineId)
	routeEvent:FireClient(player, lineId, nil)
	State.notify(player, Strings.of(player).LineDeleted, "info")
	State.markDirty(player)
end

--- Hattın bir sonraki seviyesinin bedeli (en üstteyse ya da hat yoksa nil).
function Lines.upgradeCost(line: Types.SavedLine): number?
	local length = Network.lineLength(line.a, line.b)
	if length <= 0 then
		return nil
	end
	return LineLevel.nextCost(LEVELS, LineLevel.clamp(LEVELS, line.level), Economy.fare(RULES, length))
end

-- Hat seviyesi: istemci istenen seviyeyi yollar (şimdiki + 1); çift dokunuş iki kez yükseltmesin diye eşleşmeli
local function onUpgradeLine(player: Player, rawLine: unknown, rawLevel: unknown)
	local lineId, level = Guard.id(rawLine), Guard.integer(rawLevel, 1, LineLevel.max(LEVELS))
	local profile = PlayerData.home(player)
	if not lineId or not level or not profile then
		return
	end
	local index = lineIndex(profile, lineId)
	if not index then
		return
	end
	local line = profile.lines[index]
	local current = LineLevel.clamp(LEVELS, line.level)
	if current >= LineLevel.max(LEVELS) then
		State.notify(player, Strings.of(player).LineLevelMax, "info")
		return
	end
	if level ~= current + 1 then
		return -- eski durumdan gelen istek (zaten yükseltildi)
	end
	local cost = Lines.upgradeCost(line)
	if not cost then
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
	line.level = level
	Activity.record(player, "lineUp", 1) -- günlük görev
	local lang: Strings.Lang = Strings.lang(player)
	local stopA, stopB = City.stopById(line.a), City.stopById(line.b)
	local name = if stopA and stopB then `{City.stopName(stopA, lang)} – {City.stopName(stopB, lang)}` else line.id
	State.notify(
		player,
		Strings.fill(Strings.of(player).LineUpgraded, {
			line = name,
			level = LineLevel.name(LEVELS, level, lang),
			p = math.floor(LineLevel.bonus(LEVELS, level) * 100 + 0.5),
		}),
		"success"
	)
	State.markDirty(player)
end

function Lines.init()
	previewEvent = Net.event("LinePreview")
	routeEvent = Net.event("LineRoute")

	Guard.listen("CreateLine", 1, 3, onCreateLine)
	Guard.listen("DeleteLine", 2, 4, onDeleteLine)
	Guard.listen("PreviewLine", 4, 8, onPreviewLine)
	Guard.listen("UpgradeLine", 2, 4, onUpgradeLine)

	-- RequestSync'i State dinler; durum ve araç ayakları gittikten sonra buraya haber verir
	State.syncRequested.connect(onSyncRequested)
	State.sent.connect(onStateSent)
	Players.PlayerRemoving:Connect(function(player: Player)
		pendingLines[player] = nil
		pendingAll[player] = nil
	end)
end

return Lines
