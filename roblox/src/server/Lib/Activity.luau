--!strict
-- Oyuncu eylemleri için küçük olay kanalı: hat açıldı, hat ya da durak yükseltildi, yolcu taşındı. Eylemi yapan
-- sistem (Lines, StopUpgrades, PlayerData) yalnız haber verir; dinleyen (Systems/Quests) kendisi karar verir. Böylece
-- sistemler birbirini require etmez (döngü olmaz).
--   kind: "lineOpen" | "lineUp" | "stopUp" (bir eylem, amount 1) ya da "pax" (inen yolcu sayısı)

local Signal = require(script.Parent.Signal)

local Activity = {}

--- Eylem oldu: (oyuncu, tür, miktar).
Activity.done = Signal.new() :: Signal.Signal<Player, string, number>

function Activity.record(player: Player, kind: string, amount: number)
	Activity.done.fire(player, kind, amount)
end

return Activity
