--!strict
-- Yönetici (oyun sahibi) yetkisinin tek kuralı; sunucu da istemci de bunu okur. İzinli olan: Studio, OWNER_IDS'teki
-- hesaplar ya da deneyim bir kullanıcınınsa (grup değil) onun sahibi (game.CreatorId). Asıl kapı sunucudadır
-- (Systems/Cheats her istekte denetler); istemci yalnız yönetici düğmesini ve panelini kurup kurmayacağına bakar.
-- Admin.allowed saftır (Roblox'suz; CI testleri de okur); Admin.place yalnız Roblox'ta çağrılır.

export type Place = {
	studio: boolean, -- RunService:IsStudio()
	creatorIsUser: boolean, -- game.CreatorType == Enum.CreatorType.User
	creatorId: number, -- game.CreatorId (yayımlanmamış yerde 0)
}

local Admin = {}

-- Canlı oyunda her zaman yetkili hesaplar (UserId → true): oyunun sahibi
Admin.OWNER_IDS = table.freeze({ [12013472490] = true } :: { [number]: boolean })

--- Bu UserId yönetici komutlarını kullanabilir mi?
function Admin.allowed(userId: number, place: Place): boolean
	if place.studio == true then
		return true
	end
	if typeof(userId) ~= "number" or userId ~= userId or userId <= 0 or userId == math.huge then
		return false
	end
	if Admin.OWNER_IDS[userId] == true then
		return true
	end
	local creatorId = place.creatorId
	return place.creatorIsUser == true and creatorId > 0 and userId == creatorId
end

--- Bu sunucunun ya da istemcinin yeri (yalnız Roblox'ta).
function Admin.place(): Place
	return {
		studio = game:GetService("RunService"):IsStudio(),
		creatorIsUser = game.CreatorType == Enum.CreatorType.User,
		creatorId = game.CreatorId,
	}
end

return Admin
