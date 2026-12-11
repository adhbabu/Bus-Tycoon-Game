--!strict
-- Ortak harita hatları (saf modül; Roblox API'si yok, CI'da düz Luau ile test edilir): başka oyuncuların hatları
-- sunucudan istemciye LineMap uzak olayıyla tek bir küçük buffer olarak gider. Güzergâh konum değil, yol ağının
-- düğüm numaralarıdır (düğüm başına 2 bayt). İstemcinin henüz bilmediği düğümlerin konumu aynı iletide bir kez gelir
-- (düğüm başına 10 bayt) ve istemcide saklanır; sunucu her izleyiciye hangi düğümleri yolladığını tutar.
--
-- Biçim (küçük uçlu):
--   u8  FORMAT
--   u16 konum sayısı;  her biri: u16 düğüm, i32 x·4, i32 z·4  (yol ağının düğümleri 0,25 stud ızgarasında: kayıpsız;
--                      dünya haritası ±19 000 stud'a uzanır)
--   u16 sahip sayısı;  her biri: f64 UserId, u8 bayrak (1: tam liste), u16 hat sayısı;
--                      her hat: u8 kimlik boyu, kimlik, u8 renk sırası, u16 düğüm sayısı (0: hat kalktı), u16 × düğüm
-- "Tam liste": sahibin bütün hatları bu kayıttadır, istemcide olup listede olmayanlar kalkar (ilk eşitleme; boş tam
-- liste = oyuncu çıktı, bütün hatları kalkar). Tam olmayan kayıt yalnız değişen hatları taşır.
-- Çözücü bozuk girdide hata vermez, nil döner: boy, aralık, kimlik biçimi ve artan bayt denetlenir.
--
-- Çizim sınırı (pick): çok hat varsa bakılan noktaya en yakın olanlar (eşitlikte en yeni) seçilir.

--- Bir hattın kaydı.
export type Route = {
	id: string, -- hat kimliği (sahibinin içinde benzersiz, ör. "h3")
	color: number, -- renk sırası (Style.lineColor)
	nodes: { number }, -- güzergâh düğümleri, yol ortası boyunca sırayla; boş: hat kalktı
}

--- Bir oyuncunun kayıtları.
export type Owner = {
	owner: number, -- UserId
	full: boolean, -- true: sahibin bütün hatları (listede olmayan kalkar)
	routes: { Route },
}

--- Bir ileti: yeni düğüm konumları ve sahip kayıtları.
export type Message = {
	positions: { number }, -- üçlü düz dizi {düğüm, x, z, düğüm, x, z, ...}
	owners: { Owner },
}

--- Çizilecek hat seçiminde bir aday (pick).
export type Candidate = {
	key: string,
	minX: number, -- güzergâhın sınır kutusu
	minZ: number,
	maxX: number,
	maxZ: number,
	order: number, -- geliş sırası (büyük: daha yeni)
}

local LineMapCodec = {}

LineMapCodec.FORMAT = 2
LineMapCodec.MAX_ID = 24 -- hat kimliğinin en uzun boyu (sunucunun Guard.MAX_ID_LENGTH'i ile aynı)
LineMapCodec.MAX_NODE = 65535 -- düğüm numarası u16 (şehir verisinin kenar biçimi de u16)
LineMapCodec.HEADER_SIZE = 5 -- biçim + konum sayısı + sahip sayısı
LineMapCodec.POSITION_SIZE = 10

local FULL = 1
local SCALE = 4 -- konum × 4: yol ağı düğümleri 0,25 stud ızgarasında
local MAX_COUNT = 65535
local MAX_USER_ID = 2 ^ 53

local function u16(value: number): number
	if value ~= value then
		return 0
	end
	return math.clamp(math.floor(value), 0, MAX_COUNT)
end

local MAX_POSITION = 2 ^ 31 - 1

local function i32(value: number): number
	if value ~= value then
		return 0
	end
	return math.clamp(math.round(value * SCALE), -MAX_POSITION - 1, MAX_POSITION)
end

-- Gönderilecek kimlik: en çok 255 bayt (çözücü yalnız MAX_ID'ye kadarını kabul eder)
local function idOf(route: Route): string
	return string.sub(route.id, 1, 255)
end

local function routeSize(route: Route): number
	return 1 + #idOf(route) + 1 + 2 + 2 * math.min(#route.nodes, MAX_COUNT)
end

--- Sahip kaydının ileti içindeki boyu (bayt; düğüm konumları hariç).
function LineMapCodec.ownerSize(owner: Owner): number
	local size = 8 + 1 + 2
	for r = 1, math.min(#owner.routes, MAX_COUNT) do
		size += routeSize(owner.routes[r])
	end
	return size
end

--- İletiyi buffer'a yazar. Aralık dışı değerler kırpılır (düğüm 0..65535, konum ±536 milyon stud, renk 1..255).
function LineMapCodec.encode(message: Message): buffer
	local positionCount = math.min(#message.positions // 3, MAX_COUNT)
	local ownerCount = math.min(#message.owners, MAX_COUNT)
	local size = LineMapCodec.HEADER_SIZE + positionCount * LineMapCodec.POSITION_SIZE
	for i = 1, ownerCount do
		size += LineMapCodec.ownerSize(message.owners[i])
	end
	local data = buffer.create(size)
	local at = 0
	buffer.writeu8(data, at, LineMapCodec.FORMAT)
	buffer.writeu16(data, at + 1, positionCount)
	at += 3
	local positions = message.positions
	for i = 1, positionCount do
		local base = i * 3 - 2
		buffer.writeu16(data, at, u16(positions[base]))
		buffer.writei32(data, at + 2, i32(positions[base + 1]))
		buffer.writei32(data, at + 6, i32(positions[base + 2]))
		at += LineMapCodec.POSITION_SIZE
	end
	buffer.writeu16(data, at, ownerCount)
	at += 2
	for i = 1, ownerCount do
		local owner = message.owners[i]
		local routeCount = math.min(#owner.routes, MAX_COUNT)
		buffer.writef64(data, at, owner.owner)
		buffer.writeu8(data, at + 8, if owner.full then FULL else 0)
		buffer.writeu16(data, at + 9, routeCount)
		at += 11
		for r = 1, routeCount do
			local route = owner.routes[r]
			local id = idOf(route)
			buffer.writeu8(data, at, #id)
			buffer.writestring(data, at + 1, id)
			at += 1 + #id
			buffer.writeu8(data, at, math.clamp(math.floor(route.color), 1, 255))
			local count = math.min(#route.nodes, MAX_COUNT)
			buffer.writeu16(data, at + 1, count)
			at += 3
			for k = 1, count do
				buffer.writeu16(data, at, u16(route.nodes[k]))
				at += 2
			end
		end
	end
	return data
end

--- Buffer'ı çözer. Biçim bozuksa (yanlış tür, kısa ya da fazla bayt, geçersiz düğüm, kimlik ya da UserId) nil.
function LineMapCodec.decode(raw: unknown): Message?
	if typeof(raw) ~= "buffer" then
		return nil
	end
	local data = raw :: buffer
	local length = buffer.len(data)
	local at = 0
	local function has(bytes: number): boolean
		return at + bytes <= length
	end
	if not has(3) or buffer.readu8(data, 0) ~= LineMapCodec.FORMAT then
		return nil
	end
	local positionCount = buffer.readu16(data, 1)
	at = 3
	if not has(positionCount * LineMapCodec.POSITION_SIZE + 2) then
		return nil
	end
	local positions: { number } = table.create(positionCount * 3)
	for _ = 1, positionCount do
		local node = buffer.readu16(data, at)
		if node < 1 then
			return nil
		end
		table.insert(positions, node)
		table.insert(positions, buffer.readi32(data, at + 2) / SCALE)
		table.insert(positions, buffer.readi32(data, at + 6) / SCALE)
		at += LineMapCodec.POSITION_SIZE
	end
	local ownerCount = buffer.readu16(data, at)
	at += 2
	local owners: { Owner } = table.create(ownerCount)
	for _ = 1, ownerCount do
		if not has(11) then
			return nil
		end
		local userId = buffer.readf64(data, at)
		local flags = buffer.readu8(data, at + 8)
		local routeCount = buffer.readu16(data, at + 9)
		at += 11
		if userId ~= userId or math.abs(userId) > MAX_USER_ID or userId % 1 ~= 0 or flags > FULL then
			return nil
		end
		local routes: { Route } = {}
		for _ = 1, routeCount do
			if not has(1) then
				return nil
			end
			local idLength = buffer.readu8(data, at)
			at += 1
			if idLength < 1 or idLength > LineMapCodec.MAX_ID or not has(idLength + 3) then
				return nil
			end
			local id = buffer.readstring(data, at, idLength)
			if not string.match(id, "^[%w_]+$") then
				return nil
			end
			local color = buffer.readu8(data, at + idLength)
			local count = buffer.readu16(data, at + idLength + 1)
			at += idLength + 3
			if color < 1 or not has(count * 2) then
				return nil
			end
			local nodes: { number } = table.create(count)
			for _ = 1, count do
				local node = buffer.readu16(data, at)
				if node < 1 then
					return nil
				end
				table.insert(nodes, node)
				at += 2
			end
			table.insert(routes, { id = id, color = color, nodes = nodes })
		end
		table.insert(owners, { owner = userId, full = flags == FULL, routes = routes })
	end
	if at ~= length then
		return nil -- artan bayt: biçim uyuşmuyor
	end
	return { positions = positions, owners = owners }
end

--- Başka oyuncunun hattının istemcideki anahtarı: "<UserId>:<hat kimliği>" (araç anahtarıyla aynı biçim). Hat
--- kimlikleri iki nokta içermez: kendi hat kimlikleriyle hiç çakışmaz.
function LineMapCodec.key(owner: number, id: string): string
	return `{owner}:{id}`
end

--- Düğüm numaralarından düz XZ dizisi (xs / zs: bilinen düğüm konumları). Konumu bilinmeyen düğüm varsa ya da
--- ikiden az düğüm varsa nil. Art arda aynı konum tek nokta sayılır.
function LineMapCodec.flat(nodes: { number }, xs: { [number]: number }, zs: { [number]: number }): { number }?
	local flat: { number } = table.create(#nodes * 2)
	for _, node in nodes do
		local x, z = xs[node], zs[node]
		if x == nil or z == nil then
			return nil
		end
		local count = #flat
		if count == 0 or flat[count - 1] ~= x or flat[count] ~= z then
			table.insert(flat, x)
			table.insert(flat, z)
		end
	end
	if #flat < 4 then
		return nil
	end
	return flat
end

type Ranked = {
	candidate: Candidate,
	distance: number, -- bakılan noktanın sınır kutusuna uzaklığının karesi
}

-- Noktanın kutuya uzaklığının karesi (içindeyse 0)
local function boxDistance(candidate: Candidate, x: number, z: number): number
	local dx = math.max(candidate.minX - x, 0, x - candidate.maxX)
	local dz = math.max(candidate.minZ - z, 0, z - candidate.maxZ)
	local squared = dx * dx + dz * dz
	return if squared == squared then squared else 0
end

--- Çizilecek en çok cap hattın anahtarları. Aday cap'ten azsa hepsi (girdi sırasıyla); fazlaysa (x, z) noktasına en
--- yakın olanlar, eşitlikte en yeni, sonra anahtar sırası. Nokta bozuksa (NaN) yalnız yenilik sayılır.
function LineMapCodec.pick(candidates: { Candidate }, x: number, z: number, cap: number): { string }
	local keys: { string } = {}
	if #candidates <= cap then
		for _, candidate in candidates do
			table.insert(keys, candidate.key)
		end
		return keys
	end
	local valid = x == x and z == z and math.abs(x) ~= math.huge and math.abs(z) ~= math.huge
	local ranked: { Ranked } = table.create(#candidates)
	for _, candidate in candidates do
		table.insert(ranked, { candidate = candidate, distance = if valid then boxDistance(candidate, x, z) else 0 })
	end
	table.sort(ranked, function(a: Ranked, b: Ranked): boolean
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		if a.candidate.order ~= b.candidate.order then
			return a.candidate.order > b.candidate.order
		end
		return a.candidate.key < b.candidate.key
	end)
	for i = 1, math.max(math.floor(cap), 0) do
		table.insert(keys, ranked[i].candidate.key)
	end
	return keys
end

return LineMapCodec
