--!strict
-- Oyuncu ayarlarının saf kuralları (Roblox'suz; CI testleri de okur). Şimdilik iki ses anahtarı: müzik ve efektler.
-- Ayarlar kayıttadır (Profile.settings, kayıt sürümü 4) ve ömür boyudur: ileride rebirth parayı, araçları ve hatları
-- sıfırlasa da ayarlar korunur. İstemci yalnız SetSetting(anahtar, değer) ile ister; anahtar bu listede ve değer
-- boolean değilse sunucu isteği düşürür. Eski kayıtta (ya da bozuk alanda) bütün sesler açık başlar.

export type Key = "music" | "sfx"

export type Settings = {
	music: boolean, -- arka plan müziği
	sfx: boolean, -- ses efektleri (dokunuş, satın alma, gelir…)
}

local Settings = {}

Settings.KEYS = table.freeze({ "music", "sfx" } :: { Key })

--- Yeni oyuncunun (ve eski kaydın) ayarları: hepsi açık.
function Settings.default(): Settings
	return { music = true, sfx = true }
end

--- Kayıttan ya da ağdan gelen değeri temiz ayarlara çevirir: tablo değilse ya da alan boolean değilse varsayılan.
function Settings.sanitize(raw: unknown): Settings
	local result = Settings.default()
	if typeof(raw) ~= "table" then
		return result
	end
	local data = raw :: { [any]: any }
	if typeof(data.music) == "boolean" then
		result.music = data.music
	end
	if typeof(data.sfx) == "boolean" then
		result.sfx = data.sfx
	end
	return result
end

--- Bilinen bir anahtar mı? (ağdan gelen değer için)
function Settings.key(value: unknown): Key?
	if value == "music" then
		return "music"
	elseif value == "sfx" then
		return "sfx"
	end
	return nil
end

--- Ayarı yerinde değiştirir; geçersiz anahtar ya da boolean olmayan değer hiçbir şey değiştirmez.
--- Değer gerçekten değiştiyse true.
function Settings.apply(settings: Settings, rawKey: unknown, rawValue: unknown): boolean
	local key = Settings.key(rawKey)
	if not key or typeof(rawValue) ~= "boolean" then
		return false
	end
	local value = rawValue :: boolean
	if key == "music" then
		if settings.music == value then
			return false
		end
		settings.music = value
	else
		if settings.sfx == value then
			return false
		end
		settings.sfx = value
	end
	return true
end

return Settings
