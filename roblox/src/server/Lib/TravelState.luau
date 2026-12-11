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
}

local TravelState = {}

--- Bir oyuncunun yolculuk durumu değişti: (player)
TravelState.changed = Signal.new() :: Signal.Signal<Player>

local IDLE: Entry = table.freeze({ status = "idle", target = "", canStay = false } :: Entry)

local entries: { [Player]: Entry } = {}

--- Oyuncunun yolculuk durumu (yolculuk yoksa "idle").
function TravelState.get(player: Player): Entry
	return entries[player] or IDLE
end

function TravelState.set(player: Player, status: Types.TravelStatus, target: string, canStay: boolean)
	entries[player] = { status = status, target = target, canStay = canStay }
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
end

return TravelState
