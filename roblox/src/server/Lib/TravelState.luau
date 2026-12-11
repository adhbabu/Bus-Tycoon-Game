--!strict
-- Oyuncu başına şehir yolculuğu durumu (Systems/Travel yazar, Systems/State okuyup istemciye yollar). Ayrı modül:
-- Travel, State'i require eder; State de bu durumu okuyabilsin diye döngü kurulmaz.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Signal = require(script.Parent.Signal)

export type Entry = {
	status: Types.TravelStatus,
	target: string, -- gidilen şehir ("" yolculuk yoksa)
	canStay: boolean, -- başarısız yolculukta "burada devam et" seçeneği
	seq: number, -- her set'te artar: istemci aynı içerikli yeni durumu da tanır (ör. Studio'da hemen yine "olmadı")
}

local TravelState = {}

--- Bir oyuncunun yolculuk durumu değişti: (player)
TravelState.changed = Signal.new() :: Signal.Signal<Player>

local IDLE: Entry = table.freeze({ status = "idle", target = "", canStay = false, seq = 0 } :: Entry)

local entries: { [Player]: Entry } = {}
local counters: { [Player]: number } = {} -- oyuncunun son seq'i (clear'dan sonra da sürer)

--- Oyuncunun yolculuk durumu (yolculuk yoksa "idle").
function TravelState.get(player: Player): Entry
	return entries[player] or IDLE
end

function TravelState.set(player: Player, status: Types.TravelStatus, target: string, canStay: boolean)
	local seq = (counters[player] or 0) + 1
	counters[player] = seq
	entries[player] = { status = status, target = target, canStay = canStay, seq = seq }
	TravelState.changed.fire(player)
end

function TravelState.clear(player: Player)
	if entries[player] then
		entries[player] = nil
		TravelState.changed.fire(player)
	end
end

--- Oyuncu çıktı: durum silinir (sinyal ateşlenmez).
function TravelState.forget(player: Player)
	entries[player] = nil
	counters[player] = nil
end

return TravelState
