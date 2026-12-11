--!strict
-- Konfeti kuralları (saf: Roblox servisi kullanmaz; istemci Controllers/Confetti kullanır, saf testler de okur).
-- Konfeti yalnız büyük anlarda atılır: rebirth yapılınca ya da yeni bölge açılınca (sunucunun onayladığı durumun
-- öncekiyle farkı). Otobüs, hat, garaj, durak, hedef, günlük ödül ya da başka bir eylem konfeti atmaz.

local Confetti = {}

Confetti.COUNT = 28 -- bir patlamadaki parça (havuz da bu kadar)
Confetti.DURATION = 1.8 -- en uzun parça ömrü (sn)
Confetti.MIN_GAP = 1 -- iki patlama arası en az (sn): aynı anda gelen rebirth ve bölge tek patlama olur

-- Konfeti için durumun özeti: rebirth sayısı ve açık bölge sayısı (istemci PlayerState.rebirth'ten kurar)
export type Progress = {
	rebirths: number,
	regions: number,
}

--- Önceki durumdan yeni duruma geçişte konfeti atılır mı? İlk durumda (previous nil) atılmaz.
function Confetti.fires(previous: Progress?, state: Progress): boolean
	if not previous then
		return false
	end
	return state.rebirths > previous.rebirths or state.regions > previous.regions
end

return table.freeze(Confetti)
