--!strict
-- Arayüzün ses kapısı: düğmeler ve paneller ses denetleyicisini (Controllers/SoundController) require etmeden efekt
-- çalabilsin diye (Router gibi). SoundController açılışta kendi çalma işlevini buraya bağlar; bağlanmadıysa
-- (deneme, ses kapalı) çağrılar hiçbir şey yapmaz.

local Sfx = {}

local handler: ((name: string) -> ())? = nil

--- Yalnız SoundController çağırır.
function Sfx.bind(play: ((name: string) -> ())?)
	handler = play
end

--- Efekt çalar (Shared/Sounds: "tap", "open", "close", "purchase", "cash", "arrival", "fanfare", "error").
function Sfx.play(name: string)
	local play = handler
	if play then
		play(name)
	end
end

return Sfx
