--!strict
-- "Terminalim"in saf kuralları (Roblox'suz; CI testleri de okur). Katalog (Shared/TerminalCatalog) parametreyle
-- verilir: Terminal.catalog(#COLORS, #STYLES, DECOR) düz bir özet kurar (renk ve stil sayısı, süs anahtarı → bedel).
-- Sunucu tek yetkilidir (Systems/Terminal); istemci yalnız seçimi yollar ve sonucu gösterir.
--
-- Kayıt (Profile.terminal; v6'ya ek alan, ömür boyu: rebirth'te gitmez):
--   color : 0 = otomatik (garajın sırasına göre Systems/Garages'ın rengi), 1..#COLORS seçilmiş renk
--   style : 1..#STYLES cephe stili (bozuksa 1, Klasik)
--   decor : alınmış süs anahtarları; tekrarsız, yalnız katalogdakiler, katalog sırasıyla, en çok #DECOR
-- Renk ve stil ücretsiz değişir. Süs bir kez satın alınır: para ÖNCE harcanır (spend true dönerse) sonra verilir;
-- zaten alınmışsa ya da para yetmezse hiçbir şey değişmez ve para alınmaz.

export type Saved = { color: number, style: number, decor: { string } }
export type Item = { key: string, cost: number }
export type Catalog = { colors: number, styles: number, decor: { Item } }
-- Değişikliğin sonucu: "ok" kaydedildi, "same" zaten böyleydi (bir şey değişmedi), "invalid" geçersiz değer
export type SetStatus = "ok" | "same" | "invalid"
-- Süs alımının sonucu: "ok" alındı, "owned" zaten var (para alınmadı), "unknown" böyle süs yok, "money" para yetmedi
export type BuyStatus = "ok" | "owned" | "unknown" | "money"

local Terminal = {}

Terminal.READ_LIMIT = 64 -- bozuk kayıtta okunacak en çok süs girdisi (sınırlı döngü)

-- Tam sayı mı (NaN, sonsuz ve kesirli değerler değil)
local function integer(value: unknown): number?
	if typeof(value) ~= "number" then
		return nil
	end
	local number = value :: number
	if number ~= number or number == math.huge or number == -math.huge or math.floor(number) ~= number then
		return nil
	end
	return number
end

--- Katalogdan düz özet: renk ve stil sayısı, süslerin anahtarı ve bedeli (sıra korunur). Süs listesi
--- TerminalCatalog.DECOR ya da aynı biçimde düz tablolar ({ key, cost, ... }) olabilir; bozuk öğe atlanır.
function Terminal.catalog(colors: number, styles: number, decor: { any }): Catalog
	local items: { Item } = {}
	local seen: { [string]: boolean } = {}
	for _, item in decor do
		if typeof(item) == "table" and typeof(item.key) == "string" and typeof(item.cost) == "number" then
			local key = item.key :: string
			local cost = item.cost :: number
			if not seen[key] and cost == cost and cost >= 0 and cost < math.huge then
				seen[key] = true
				table.insert(items, { key = key, cost = math.floor(cost) })
			end
		end
	end
	return {
		colors = math.max(0, math.floor(colors)),
		styles = math.max(1, math.floor(styles)),
		decor = items,
	}
end

--- Varsayılan kayıt: otomatik renk, Klasik stil, süs yok.
function Terminal.default(): Saved
	return { color = 0, style = 1, decor = {} }
end

--- Süsün katalogdaki sırası; yoksa nil.
function Terminal.decorIndex(catalog: Catalog, key: string): number?
	for index, item in catalog.decor do
		if item.key == key then
			return index
		end
	end
	return nil
end

--- Süsün bedeli; bilinmeyen anahtar nil.
function Terminal.decorCost(catalog: Catalog, key: string): number?
	local index = Terminal.decorIndex(catalog, key)
	return if index then catalog.decor[index].cost else nil
end

--- Süs alınmış mı.
function Terminal.owns(saved: Saved, key: string): boolean
	return table.find(saved.decor, key) ~= nil
end

-- Anahtar kümesini katalog sırasıyla listeler (kayıt her zaman aynı sırada tutulur)
local function ordered(catalog: Catalog, keys: { [string]: boolean }): { string }
	local list: { string } = {}
	for _, item in catalog.decor do
		if keys[item.key] then
			table.insert(list, item.key)
		end
	end
	return list
end

--- Kayıttan (ya da istemciye giden durumdan) gelen değeri doğrular: bozuk alanlar varsayılana döner, bilinmeyen ve
--- tekrar eden süsler düşer, liste en çok #DECOR. Hiçbir zaman hata vermez.
function Terminal.sanitize(catalog: Catalog, raw: unknown): Saved
	local saved = Terminal.default()
	if typeof(raw) ~= "table" then
		return saved
	end
	local data = raw :: any
	local color = integer(data.color)
	if color and color >= 0 and color <= catalog.colors then
		saved.color = color
	end
	local style = integer(data.style)
	if style and style >= 1 and style <= catalog.styles then
		saved.style = style
	end
	if typeof(data.decor) == "table" then
		local keys: { [string]: boolean } = {}
		for index = 1, Terminal.READ_LIMIT do
			local key = (data.decor :: any)[index]
			if key == nil then
				break
			end
			if typeof(key) == "string" and Terminal.decorIndex(catalog, key) then
				keys[key] = true
			end
		end
		saved.decor = ordered(catalog, keys)
	end
	return saved
end

--- Derin kopya (kayıt anlık görüntüsü için).
function Terminal.copy(saved: Saved): Saved
	return { color = saved.color, style = saved.style, decor = table.clone(saved.decor) }
end

--- Renk değiştirir (0 = otomatik). Ücretsiz.
function Terminal.applyColor(catalog: Catalog, saved: Saved, value: unknown): SetStatus
	local color = integer(value)
	if not color or color < 0 or color > catalog.colors then
		return "invalid"
	end
	if saved.color == color then
		return "same"
	end
	saved.color = color
	return "ok"
end

--- Cephe stilini değiştirir (1..#STYLES). Ücretsiz.
function Terminal.applyStyle(catalog: Catalog, saved: Saved, value: unknown): SetStatus
	local style = integer(value)
	if not style or style < 1 or style > catalog.styles then
		return "invalid"
	end
	if saved.style == style then
		return "same"
	end
	saved.style = style
	return "ok"
end

--- Süs alınabilir mi: (olur mu, sonuç, bedel). Bilinmeyen süsün bedeli 0; alınmışsa sonuç "owned".
function Terminal.canBuyDecor(catalog: Catalog, saved: Saved, key: unknown, money: number): (boolean, BuyStatus, number)
	if typeof(key) ~= "string" then
		return false, "unknown", 0
	end
	local cost = Terminal.decorCost(catalog, key :: string)
	if not cost then
		return false, "unknown", 0
	end
	if Terminal.owns(saved, key :: string) then
		return false, "owned", cost
	end
	if not (money >= cost) then -- NaN para da yetmez
		return false, "money", cost
	end
	return true, "ok", cost
end

--- Süs satın alır: önce spend(bedel) çağrılır (tam bir kez; parayı o düşer), true dönerse süs kayda eklenir.
--- Zaten alınmışsa ya da süs yoksa spend hiç çağrılmaz. Dönüş: (sonuç, bedel).
function Terminal.buyDecor(
	catalog: Catalog,
	saved: Saved,
	key: unknown,
	spend: (cost: number) -> boolean
): (BuyStatus, number)
	if typeof(key) ~= "string" then
		return "unknown", 0
	end
	local cost = Terminal.decorCost(catalog, key :: string)
	if not cost then
		return "unknown", 0
	end
	if Terminal.owns(saved, key :: string) then
		return "owned", cost
	end
	if not spend(cost) then
		return "money", cost
	end
	local keys: { [string]: boolean } = { [key :: string] = true }
	for _, owned in saved.decor do
		keys[owned] = true
	end
	saved.decor = ordered(catalog, keys)
	return "ok", cost
end

--- Garajın görünümü (Lib/WorldApi.GarageLook biçimi): seçilmiş renk (0 ise nil: otomatik), stil ve süslerin kopyası.
--- Renkler katalogdan parametreyle verilir (TerminalCatalog.COLORS); düz Luau testleri sayı listesiyle çağırır.
function Terminal.look<C>(saved: Saved, colors: { C }): { color: C?, style: number, decor: { string } }
	local color: C? = if saved.color >= 1 then colors[saved.color] else nil
	local style = saved.style
	return { color = color, style = style, decor = table.clone(saved.decor) }
end

--- Görünen renk: seçilmişse o, otomatikse (0) ya da geçersizse auto.
function Terminal.colorOf<C>(saved: Saved, colors: { C }, auto: C): C
	local chosen = if saved.color >= 1 then colors[saved.color] else nil
	return if chosen ~= nil then chosen else auto
end

return Terminal
