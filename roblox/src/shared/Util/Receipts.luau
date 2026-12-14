--!strict
-- İşlenmiş satın alma numaraları (saf): ProcessReceipt aynı alımı iki kez vermesin diye kayıtta tutulan sınırlı liste
-- (Profile.receipts; en yeni sonda, en çok RECEIPTS_KEPT). Roblox aynı alımı yalnız onaylanana dek yeniden sorar:
-- onay kayıt yazıldıktan sonra verildiği için son birkaç numara yeter. Modül hiçbir şey require etmez.

export type Rules = { RECEIPTS_KEPT: number }

local Receipts = {}

local MAX_ID = 64

local function valid(id: unknown): boolean
	return typeof(id) == "string" and #(id :: string) > 0 and #(id :: string) <= MAX_ID
end

--- Kayıttan okunan liste → geçerli, tekrarsız, en çok RECEIPTS_KEPT numara (en yeniler kalır).
function Receipts.sanitize(rules: Rules, raw: unknown): { string }
	local list: { string } = {}
	if typeof(raw) ~= "table" then
		return list
	end
	local seen: { [string]: boolean } = {}
	for _, id in raw :: { any } do
		if valid(id) and not seen[id] then
			seen[id] = true
			table.insert(list, id)
		end
	end
	while #list > math.max(rules.RECEIPTS_KEPT, 1) do
		table.remove(list, 1)
	end
	return list
end

--- Kayıtta tutulacak biçim: çok uzun numaranın son MAX_ID karakteri (Roblox'un numaraları kısa; bu yalnız güvence).
function Receipts.key(id: string): string
	return if #id > MAX_ID then string.sub(id, -MAX_ID) else id
end

--- Bu numara işlendi mi?
function Receipts.has(list: { string }, id: string): boolean
	return table.find(list, id) ~= nil
end

--- Numarayı ekler (yerinde); liste doluysa en eskisi düşer. Geçersiz ya da zaten varsa false.
function Receipts.add(rules: Rules, list: { string }, id: string): boolean
	if not valid(id) or table.find(list, id) then
		return false
	end
	table.insert(list, id)
	while #list > math.max(rules.RECEIPTS_KEPT, 1) do
		table.remove(list, 1)
	end
	return true
end

return Receipts
