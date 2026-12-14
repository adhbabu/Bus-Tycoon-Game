--!strict
-- Kod kutusunun saf kuralları (Roblox'suz; CI testleri de okur). Kodlar Config.CODES'tadır, parametreyle verilir.
-- Sunucu tek yetkilidir (Systems/Codes); istemci yalnız metni yollar ve sonucu gösterir.
--
-- Kod büyük-küçük harf duyarsızdır; boşluklar atılır, Türkçe "İ/ı/i" hepsi "I" sayılır ("imparator", "İMPARATOR"
-- ve "ımparator" aynı koddur). Yalnız A–Z ve 0–9, en çok MAX_LENGTH karakter. Her kod hesap başına bir kez kullanılır:
-- kullanılanlar kayıttaki sınırlı listede tutulur (Profile.codes, en çok CODES_KEPT; doluysa en eskisi düşer).
-- Sonuçlar: "ok", "used" (zaten kullanıldı), "expired" (süresi doldu), "unknown" (böyle kod yok), "full" (2x bileti
-- dolu: kod kullanılmış sayılmaz, sonra yeniden denenebilir).

export type Def = {
	money: number?, -- $ (seferden kazanılmış sayılmaz)
	boostMinutes: number?, -- süreli 2x gelir bileti (dakika; ücretsiz süre, en çok BOOST_CAP_MINUTES'e dek)
	expires: number?, -- bu andan sonra geçersiz (os.time, UTC); nil = süresiz
}

export type Status = "ok" | "used" | "expired" | "unknown" | "full"

local Codes = {}

Codes.MAX_LENGTH = 20
Codes.STATUSES = table.freeze({ "ok", "used", "expired", "unknown", "full" })

--- Oyuncunun yazdığı metin → kayıttaki kod biçimi (büyük harf, boşluksuz); geçersizse nil.
function Codes.normalize(raw: unknown): string?
	if typeof(raw) ~= "string" then
		return nil
	end
	local text = raw :: string
	if #text == 0 or #text > Codes.MAX_LENGTH * 4 then
		return nil
	end
	text = string.gsub(text, "%s+", "")
	text = string.gsub(text, "\u{130}", "I") -- İ
	text = string.gsub(text, "\u{131}", "I") -- ı
	text = string.upper(text)
	if #text == 0 or #text > Codes.MAX_LENGTH or not string.match(text, "^[A-Z0-9]+$") then
		return nil
	end
	return text
end

--- Ayarlardaki kodun tanımı (anahtarlar da normalize edilerek karşılaştırılır); yoksa nil.
function Codes.find(codes: { [string]: Def }, code: string): Def?
	local exact = codes[code]
	if exact then
		return exact
	end
	for key, def in codes do
		if Codes.normalize(key) == code then
			return def
		end
	end
	return nil
end

--- Kodun durumu: (sonuç, tanım). "ok" ise tanım dolu; kayıt ve ödül çağıranda.
function Codes.check(codes: { [string]: Def }, used: { string }, code: string, now: number): (Status, Def?)
	local def = Codes.find(codes, code)
	if not def then
		return "unknown", nil
	end
	if table.find(used, code) then
		return "used", nil
	end
	local expires = def.expires
	if expires and now > expires then
		return "expired", nil
	end
	return "ok", def
end

--- Kullanılan kodu listeye ekler (yerinde); liste doluysa en eskisi düşer.
function Codes.remember(used: { string }, code: string, max: number)
	if table.find(used, code) then
		return
	end
	table.insert(used, code)
	while #used > math.max(max, 1) do
		table.remove(used, 1)
	end
end

--- Kayıttan okunan liste → geçerli, tekrarsız, en çok `max` kod (en yeniler kalır).
function Codes.sanitize(raw: unknown, max: number): { string }
	local list: { string } = {}
	if typeof(raw) ~= "table" then
		return list
	end
	for _, value in raw :: { any } do
		local code = Codes.normalize(value)
		if code and not table.find(list, code) then
			table.insert(list, code)
		end
	end
	while #list > math.max(max, 1) do
		table.remove(list, 1)
	end
	return list
end

--- Bilinen sonuç mu? (istemci sunucudan geleni doğrular)
function Codes.status(value: unknown): Status?
	if value == "ok" then
		return "ok"
	elseif value == "used" then
		return "used"
	elseif value == "expired" then
		return "expired"
	elseif value == "unknown" then
		return "unknown"
	elseif value == "full" then
		return "full"
	end
	return nil
end

return Codes
