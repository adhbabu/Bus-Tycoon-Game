--!strict
-- Oyuncu ayarlarının saf kuralları (Roblox'suz; CI testleri de okur). İki ses anahtarı (müzik ve ses efektleri,
-- boolean) ve görsel efektlerin düzeyi ("effects": "full" tam, "low" az, "off" kapalı; yoksa istemci cihaza göre
-- seçer: Util/Fx.defaultLevel). Ayarlar kayıttadır (Profile.settings, kayıt sürümü 4; "effects" alanı sürüm
-- değiştirmeden eklendi: eski kayıtta yoktur, yani "cihaza göre") ve ömür boyudur: rebirth parayı, araçları ve
-- hatları sıfırlasa da ayarlar korunur. İstemci yalnız SetSetting(anahtar, değer) ile ister; anahtar bilinmiyorsa ya
-- da değer o anahtarın türünde değilse sunucu isteği düşürür. Eski kayıtta (ya da bozuk alanda) bütün sesler açık
-- başlar.

export type Key = "music" | "sfx" -- ses anahtarları (boolean)

export type EffectLevel = "full" | "low" | "off"

export type Settings = {
	music: boolean, -- arka plan müziği
	sfx: boolean, -- ses efektleri (dokunuş, satın alma, gelir…)
	effects: EffectLevel?, -- görsel efektler; nil: oyuncu seçmedi (istemci cihaza göre seçer)
}

local Settings = {}

Settings.KEYS = table.freeze({ "music", "sfx" } :: { Key })
Settings.EFFECTS = "effects" -- görsel efekt düzeyinin anahtarı
Settings.LEVELS = table.freeze({ "full", "low", "off" } :: { EffectLevel })

--- Geçerli bir görsel efekt düzeyi mi? (ağdan ve kayıttan gelen değer için)
function Settings.level(value: unknown): EffectLevel?
	if value == "full" then
		return "full"
	elseif value == "low" then
		return "low"
	elseif value == "off" then
		return "off"
	end
	return nil
end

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
	result.effects = Settings.level(data.effects)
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

--- Ayarı yerinde değiştirir; geçersiz anahtar ya da anahtarın türünde olmayan değer (ses: boolean, efektler: düzey
--- adı) hiçbir şey değiştirmez. Değer gerçekten değiştiyse true.
function Settings.apply(settings: Settings, rawKey: unknown, rawValue: unknown): boolean
	if rawKey == Settings.EFFECTS then
		local level: EffectLevel? = Settings.level(rawValue)
		if not level or settings.effects == level then
			return false
		end
		settings.effects = level
		return true
	end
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
