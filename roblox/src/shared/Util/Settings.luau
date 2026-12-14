--!strict
-- Oyuncu ayarlarının saf kuralları (Roblox'suz; CI testleri de okur). Dört anahtar: müzik, efektler, yoğun saat
-- bildirimi ("rush": kapalıysa "Yoğun saat" bildirimi çıkmaz; halka yine görünür) ve otomatik dağıtım ("auto": hatlar
-- panelindeki "Otomatik"; açıkken boştaki otobüsler birkaç dakikada bir kalabalık hatlara geçer, Systems/Dispatch).
-- Ayarlar kayıttadır (Profile.settings, kayıt sürümü 4) ve ömür boyudur: rebirth parayı, araçları ve hatları sıfırlasa
-- da ayarlar korunur. İstemci yalnız SetSetting(anahtar, değer) ile ister; anahtar bu listede ve değer boolean değilse
-- sunucu isteği düşürür. Eski kayıtta (ya da bozuk alanda) sesler ve yoğun saat bildirimi açık, otomatik kapalı başlar.
-- "rush" ve "auto" v6'ya eklenen isteğe bağlı anahtarlardır: canlı (eski) sürümün sanitize'ı yalnız music/sfx'i kopyalar,
-- geri dönülürse bu ikisi varsayılana döner (kayıt reddedilmez).

export type Key = "music" | "sfx" | "rush" | "auto"

export type Settings = {
	music: boolean, -- arka plan müziği
	sfx: boolean, -- ses efektleri (dokunuş, satın alma, gelir…)
	rush: boolean, -- "Yoğun saat" bildirimi
	auto: boolean, -- otomatik dağıtım (boştaki otobüsler kalabalık hatlara)
}

local Settings = {}

local KEYS: { Key } = { "music", "sfx", "rush", "auto" }
Settings.KEYS = table.freeze(KEYS)

--- Yeni oyuncunun (ve eski kaydın) ayarları: sesler ve yoğun saat bildirimi açık, otomatik dağıtım kapalı.
function Settings.default(): Settings
	return { music = true, sfx = true, rush = true, auto = false }
end

--- Bilinen bir anahtar mı? (ağdan gelen değer için)
function Settings.key(value: unknown): Key?
	if value == "music" then
		return "music"
	elseif value == "sfx" then
		return "sfx"
	elseif value == "rush" then
		return "rush"
	elseif value == "auto" then
		return "auto"
	end
	return nil
end

--- Anahtarın değeri (bilinmeyen anahtar → false). Anahtar string alınır: Key de geçer, döngülerde daraltma gerekmez.
function Settings.get(settings: Settings, key: string): boolean
	if key == "music" then
		return settings.music
	elseif key == "sfx" then
		return settings.sfx
	elseif key == "rush" then
		return settings.rush
	elseif key == "auto" then
		return settings.auto
	end
	return false
end

-- Bilinmeyen anahtar hiçbir şey değiştirmez.
local function set(settings: Settings, key: string, value: boolean)
	if key == "music" then
		settings.music = value
	elseif key == "sfx" then
		settings.sfx = value
	elseif key == "rush" then
		settings.rush = value
	elseif key == "auto" then
		settings.auto = value
	end
end

--- Kayıttan ya da ağdan gelen değeri temiz ayarlara çevirir: tablo değilse ya da alan boolean değilse varsayılan.
function Settings.sanitize(raw: unknown): Settings
	local result = Settings.default()
	if typeof(raw) ~= "table" then
		return result
	end
	local data = raw :: { [any]: any }
	for _, key in Settings.KEYS do
		local value = data[key]
		if typeof(value) == "boolean" then
			set(result, key, value)
		end
	end
	return result
end

--- Ayarı yerinde değiştirir; geçersiz anahtar ya da boolean olmayan değer hiçbir şey değiştirmez.
--- Değer gerçekten değiştiyse true.
function Settings.apply(settings: Settings, rawKey: unknown, rawValue: unknown): boolean
	local key = Settings.key(rawKey)
	if not key or typeof(rawValue) ~= "boolean" then
		return false
	end
	local value = rawValue :: boolean
	if Settings.get(settings, key) == value then
		return false
	end
	set(settings, key, value)
	return true
end

return Settings
