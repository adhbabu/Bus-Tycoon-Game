--!strict
-- Hat istekleri: iki durak arasında hat aç (ruhsat ücreti uzunluğa göre), hattı kapat (araçları garaja döner).
-- Yeni hatta boşta araç varsa biri kendiliğinden atanır.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(ReplicatedStorage.Shared.Util.Economy)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Guard = require(script.Parent.Parent.Lib.Guard)
local BusSim = require(script.Parent.BusSim)
local Fleet = require(script.Parent.Fleet)
local PlayerData = require(script.Parent.PlayerData)
local State = require(script.Parent.State)

local RULES: Economy.Rules = Config :: any

local Lines = {}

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

local function onCreateLine(player: Player, rawA: unknown, rawB: unknown)
	local idA, idB = Guard.id(rawA), Guard.id(rawB)
	local profile = PlayerData.get(player)
	if not idA or not idB or not profile then
		return
	end
	local stopA, stopB = CityLayout.stopById(idA), CityLayout.stopById(idB)
	if not stopA or not stopB then
		return
	end
	if stopA.id == stopB.id then
		State.notify(player, Strings.of(player).LineSameStop, "error")
		return
	end
	if hasLineBetween(profile, stopA.id, stopB.id) then
		State.notify(player, Strings.of(player).LineExists, "error")
		return
	end
	if #profile.lines >= Config.MAX_LINES then
		State.notify(player, Strings.fill(Strings.of(player).TooManyLines, { max = Config.MAX_LINES }), "error")
		return
	end
	local length = BusSim.lineLength(stopA.id, stopB.id)
	if length <= 0 then
		return
	end
	local fee = Economy.lineFee(RULES, length)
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
	State.notify(
		player,
		Strings.fill(
			Strings.of(player).LineCreated,
			{ a = stopA.name, b = stopB.name, fee = Format.money(fee, Strings.lang(player)) }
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
	local profile = PlayerData.get(player)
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
	State.notify(player, Strings.of(player).LineDeleted, "info")
	State.markDirty(player)
end

function Lines.init()
	Guard.listen("CreateLine", 1, 3, onCreateLine)
	Guard.listen("DeleteLine", 2, 4, onDeleteLine)
end

return Lines
