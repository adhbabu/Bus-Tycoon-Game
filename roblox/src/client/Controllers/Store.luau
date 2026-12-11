--!strict
-- İstemci durum deposu: sunucudan gelen son PlayerState, değişim sinyali ve istek gönderme kapısı.
-- İstemci yalnız İSTER (Store.send); kararı sunucu verir ve yeni State yollar. Hat önizlemesi de buradan geçer:
-- Store.requestPreview sorar, sunucunun yanıtı (LinePreview) doğrulanıp Store.linePreview ile yayılır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Config = require(Shared:WaitForChild("Config"))
local DailyReward = require(Shared:WaitForChild("Util"):WaitForChild("DailyReward"))
local Economy = require(Shared:WaitForChild("Util"):WaitForChild("Economy"))
local Net = require(Shared:WaitForChild("Net"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Settings = require(Shared:WaitForChild("Util"):WaitForChild("Settings"))
local StopUpgrade = require(Shared:WaitForChild("Util"):WaitForChild("StopUpgrade"))
local Types = require(Shared:WaitForChild("Types"))
local TutorialFlow = require(Shared:WaitForChild("Util"):WaitForChild("TutorialFlow"))

local Signal = require(script.Parent.Parent.Ui.Signal)

local Store = {}

-- Ekonomi kuralları (istemcide yalnız tahmin için)
Store.RULES = (Config :: any) :: Economy.Rules

-- Durum her değiştiğinde (yeni State geldiğinde) yeni durumla ateşlenir
local changed: Signal.Signal<Types.PlayerState> = Signal.new()
Store.changed = changed

-- Sunucu bir hat önizlemesi yolladığında (PreviewLine'ın yanıtı) ateşlenir
local linePreview: Signal.Signal<Types.LinePreview> = Signal.new()
Store.linePreview = linePreview

-- Şehrin durakları (ortak veri; sunucuya sormadan)
Store.stops = City.STOPS

local current: Types.PlayerState? = nil

--- Son durum (henüz gelmediyse nil).
function Store.get(): Types.PlayerState?
	return current
end

--- Sunucuya istek gönderir.
function Store.send(name: Remotes.Name, ...: any)
	Net.event(name):FireServer(...)
end

--- İki durak arası hattın önizlemesini ister (güzergâh, uzunluk, ruhsat); yanıt Store.linePreview ile gelir.
function Store.requestPreview(stopA: string, stopB: string)
	Net.event("PreviewLine"):FireServer(stopA, stopB)
end

function Store.stopName(id: string): string
	local stop = City.stopById(id)
	return if stop then stop.name else id
end

--- "Kadıköy – Moda" gibi kısa hat adı.
function Store.lineName(line: Types.LineInfo): string
	return `{Store.stopName(line.a)} – {Store.stopName(line.b)}`
end

function Store.findLine(state: Types.PlayerState, lineId: string?): Types.LineInfo?
	if not lineId or lineId == "" then
		return nil
	end
	for _, line in state.lines do
		if line.id == lineId then
			return line
		end
	end
	return nil
end

--- Hatsız ilk araç: önce garajda bekleyen, yoksa garaja dönmekte olan.
function Store.idleBus(state: Types.PlayerState): Types.BusInfo?
	local returning: Types.BusInfo? = nil
	for _, bus in state.buses do
		if bus.line == nil or bus.line == "" then
			if bus.status == "garage" then
				return bus
			elseif not returning then
				returning = bus
			end
		end
	end
	return returning
end

function Store.countModel(state: Types.PlayerState, modelId: string): number
	local count = 0
	for _, bus in state.buses do
		if bus.model == modelId then
			count += 1
		end
	end
	return count
end

function Store.ownsPass(state: Types.PlayerState?, key: string): boolean
	return state ~= nil and state.passes[key] == true
end

--- Bu oyuncunun araç anahtarı mı ("<UserId>:<busId>")?
local ownPrefix = tostring(Players.LocalPlayer.UserId) .. ":"
function Store.isOwnKey(key: string): boolean
	return string.sub(key, 1, #ownPrefix) == ownPrefix
end

-- Sonlu sayı değilse (yanlış tür, NaN) varsayılan
local function num(value: any, default: number): number
	return if typeof(value) == "number" and value == value then value else default
end

-- Günlük ödül kartı: bozuksa alınamaz ve 1. gün (kart açılmaz); tutarlar yedi tane, sayı
local function normalizeDaily(raw: any): Types.DailyInfo
	local data = if typeof(raw) == "table" then raw else {}
	local amounts: { number } = {}
	local list = if typeof(data.amounts) == "table" then data.amounts else {}
	for day = 1, DailyReward.CYCLE do
		table.insert(amounts, math.max(num(list[day], 0), 0))
	end
	return {
		today = num(data.today, 0),
		day = math.clamp(math.floor(num(data.day, 1)), 1, DailyReward.CYCLE),
		claimable = data.claimable == true,
		amounts = amounts,
	}
end

-- Hedefler: yalnız kimliği metin, ilerlemesi sayı olan satırlar; bilinmeyen durum "sürüyor" sayılır
local function normalizeGoals(raw: any): { Types.GoalInfo }
	local goals: { Types.GoalInfo } = {}
	if typeof(raw) ~= "table" then
		return goals
	end
	for _, goal in raw do
		if typeof(goal) == "table" and typeof(goal.id) == "string" then
			local status: Types.GoalStatus = "active"
			if goal.status == "done" then
				status = "done"
			elseif goal.status == "claimed" then
				status = "claimed"
			end
			table.insert(goals, { id = goal.id, progress = math.max(num(goal.progress, 0), 0), status = status })
		end
	end
	return goals
end

-- Gelen durumu sağlamlaştır: eksik alanlar boş/varsayılan olsun (arayüz hiç patlamasın)
local function normalize(raw: any): Types.PlayerState?
	if typeof(raw) ~= "table" then
		return nil
	end
	local buses: { Types.BusInfo } = {}
	if typeof(raw.buses) == "table" then
		for _, bus in raw.buses do
			if typeof(bus) == "table" and typeof(bus.id) == "string" and typeof(bus.model) == "string" then
				table.insert(buses, bus :: Types.BusInfo)
			end
		end
	end
	local lines: { Types.LineInfo } = {}
	if typeof(raw.lines) == "table" then
		for _, line in raw.lines do
			local valid = typeof(line) == "table" and typeof(line.id) == "string"
			if valid and typeof(line.a) == "string" and typeof(line.b) == "string" then
				table.insert(lines, line :: Types.LineInfo)
			end
		end
	end
	local passes: { [string]: boolean } = {}
	if typeof(raw.passes) == "table" then
		for key, owned in raw.passes do
			if typeof(key) == "string" then
				passes[key] = owned == true
			end
		end
	end
	local upgrade = raw.nextUpgradeCost
	-- ilk dakika rehberi: bozuk durum "bitti" sayılır (kart görünmez), adım 1..STEPS aralığında
	local tutorial: Types.TutorialStatus = "done"
	if raw.tutorial == "active" then
		tutorial = "active"
	elseif raw.tutorial == "skipped" then
		tutorial = "skipped"
	end
	local tutorialStep = 0
	if tutorial == "active" then
		tutorialStep = math.clamp(math.floor(num(raw.tutorialStep, 1)), 1, TutorialFlow.STEPS)
	end
	return {
		money = num(raw.money, 0),
		totalEarned = num(raw.totalEarned, 0),
		garageIndex = num(raw.garageIndex, 0),
		garageLevel = num(raw.garageLevel, 1),
		slots = num(raw.slots, 0),
		nextUpgradeCost = if typeof(upgrade) == "number" then upgrade else nil,
		multiplier = num(raw.multiplier, 1),
		passes = passes,
		buses = buses,
		lines = lines,
		tutorial = tutorial,
		tutorialStep = tutorialStep,
		daily = normalizeDaily(raw.daily),
		goals = normalizeGoals(raw.goals),
		settings = Settings.sanitize(raw.settings), -- bozuk ya da eksikse bütün sesler açık
		stopLevels = StopUpgrade.sanitize(Config :: any, raw.stopLevels), -- kendi durak yükseltmelerin
	}
end

-- Önizleme yanıtını doğrula: biçimi bozuksa nil; yol yoksa ok = false ve boş güzergâh
local function normalizePreview(raw: any): Types.LinePreview?
	if typeof(raw) ~= "table" or typeof(raw.a) ~= "string" or typeof(raw.b) ~= "string" then
		return nil
	end
	local points: { number } = {}
	if typeof(raw.points) == "table" then
		for _, value in raw.points do
			if typeof(value) ~= "number" or value ~= value then
				return nil
			end
			table.insert(points, value)
		end
	end
	if #points % 2 ~= 0 then
		return nil -- düz XZ dizisi: çift sayıda olmalı
	end
	local length = num(raw.length, 0)
	local ok = raw.ok == true and length > 0 and #points >= 4
	if not ok then
		length = 0
		table.clear(points)
	end
	return {
		a = raw.a,
		b = raw.b,
		ok = ok,
		length = length,
		fee = math.max(num(raw.fee, 0), 0),
		fare = math.max(num(raw.fare, 0), 0),
		points = points,
	}
end

function Store.start()
	Net.event("State").OnClientEvent:Connect(function(raw: any)
		local state = normalize(raw)
		if not state then
			return
		end
		current = state
		Store.changed.fire(state)
	end)
	Net.event("LinePreview").OnClientEvent:Connect(function(raw: any)
		local preview = normalizePreview(raw)
		if preview then
			Store.linePreview.fire(preview)
		end
	end)
end

return Store
