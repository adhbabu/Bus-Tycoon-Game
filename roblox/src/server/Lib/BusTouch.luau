--!strict
-- Oyuncunun elle dokunduğu otobüsler: satın alma, hatta verme / garaja çekme, "Otobüsleri ayarla" ve "Hepsini ayarla".
-- "Otomatik" dağıtım (Systems/Dispatch) son Config.AUTO_DISPATCH.HOLD_SECONDS içinde dokunulan otobüsü taşımaz:
-- oyuncunun kararı hemen bozulmasın. Saat os.clock (sunucunun oyun saati). Kayda yazılmaz.

local Players = game:GetService("Players")

local BusTouch = {}

local touched: { [Player]: { [string]: number } } = {}
local cleanupConnected = false

local function ensureCleanup()
	if cleanupConnected then
		return
	end
	cleanupConnected = true
	Players.PlayerRemoving:Connect(function(player: Player)
		touched[player] = nil
	end)
end

--- Oyuncu bu otobüse şimdi elle dokundu.
function BusTouch.mark(player: Player, busId: string)
	ensureCleanup()
	local list = touched[player]
	if not list then
		list = {}
		touched[player] = list
	end
	list[busId] = os.clock()
end

--- Son `seconds` içinde elle dokunulan otobüsler (kimlik → true); eskiler listeden düşer.
function BusTouch.held(player: Player, seconds: number): { [string]: boolean }
	local result: { [string]: boolean } = {}
	local list = touched[player]
	if not list then
		return result
	end
	local now = os.clock()
	for busId, at in list do
		if now - at < seconds then
			result[busId] = true
		else
			list[busId] = nil
		end
	end
	return result
end

--- Oyuncunun bütün dokunuşlarını unutur (QA).
function BusTouch.clear(player: Player)
	touched[player] = nil
end

return BusTouch
