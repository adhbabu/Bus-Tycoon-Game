--!strict
-- Dünya haritasının boyası ve yazılarının yeri (saf; Roblox API'si yok, hiçbir şey require etmez: CI'da düz Luau ile
-- test edilir). Sunucuda World/WorldMap ve World/WorldLabels kullanır; istemci (Controllers/MapLabels) yalnız decode ile
-- yazı biçimini (upper, spaced) kullanır. Izgara: dünya özetinin kaba arazi ızgarası (16 stud; RegionLoader.coarseLand,
-- değer 0 deniz / göl, 1 bölgelere ait olmayan kara, 1 + order o bölgenin karası). Satır 0 kuzey, sütun 0 batı.
--   paint         : her kara hücresinin ülkesi (bölgelerin 8 stud'luk hücrelerinin çoğunluğu), göller, ülkelerin alanı,
--                   kutusu ve komşuları; bölgelere ait her ülkeye bir ton: komşu iki ülke hiç aynı tonda değil (büyükten
--                   küçüğe açgözlü boyama; başlangıç tonu ISO koduna göre, harita her açılışta aynı)
--   landKeys      : kara dikdörtgenlerinin anahtarı (bölge + ton): bir dikdörtgen bölge ya da ton sınırını aşmaz
--   shallow       : kıyı boyunca bir hücrelik, köşeleri yumuşatılmış sığlık bandı ve göller (kara da içinde: altında
--                   kalır, dikdörtgen az olur)
--   coastHull     : kıyı basamaklarını dışbükey köşelerinden geçen düz çizgiye tamamlayan dik üçgenler ve köşegen
--                   boğazların köprüsü (kara ve sığlık bandı; komşu renkler üst üste binmez; triangleFrame, pinchFrame)
--   notches       : eski, daha basit düzleme: yalnız bir hücrelik köşegen çentikler (wedgeFrame; testler karşılaştırır)
--   chains        : yol ağının kenarlarını aynı sınıfta, iki kollu düğümlerden geçerek uzun çizgilere bağlar (az parça)
--   dashes        : kesik çizgi (feribot)
--   countryLabels : ülke adlarının yeri, boyu, açısı (ülkenin içinde, şehir simgelerinin uzağında)
--   seaLabels     : deniz adlarının yeri (suyun üstünde; sığmazsa yakında aranır)
--   encode/decode : yazıların sunucudan istemciye nitelik metni

local WorldPaint = {}

export type Grid = { minX: number, minZ: number, cols: number, rows: number, cell: number }

-- Bölge: özet (RegionLoader.Meta + countries listesi) ve 8 stud'luk arazi ızgarası
export type Source = { meta: any, land: buffer }

export type Country = { index: number, iso: string, nameTr: string, nameEn: string, owned: boolean }

export type Box = { r0: number, r1: number, c0: number, c1: number }

export type Paint = {
	countries: { Country },
	country: buffer, -- hücre başına u8: ülkenin numarası (countries'te; 0 yok)
	lake: buffer, -- u8: 1 göl (kaba hücre deniz ama çoğu göl)
	areas: { [number]: number }, -- ülke → bölgelere ait kara hücresi sayısı
	boxes: { [number]: Box }, -- ülke → bölgelere ait karasının kutusu (hücre)
	neighbours: { [number]: { [number]: boolean } },
	tints: { [number]: number }, -- ülke → ton (1'den)
}

export type Notch = { dv: number, dh: number, row: number, column: number, length: number, value: number }

-- Kıyı düzleme üçgeni (köşe koordinatı: sütun, satır): dik köşe (rx, rz), dik kenarların ucu (ax, az), (bx, bz)
export type Tri = { value: number, rx: number, rz: number, ax: number, az: number, bx: number, bz: number }

-- Köşegen boğaz: aynı anahtarlı iki hücre yalnız (x, z) köşesinde değiyor; orada 45° dönük kare köprü
export type Pinch = { value: number, x: number, z: number }

export type Chain = { class: number, trunk: boolean, xs: { number }, zs: { number } }

export type Label = {
	kind: string, -- "country" | "sea"
	x: number,
	z: number,
	width: number,
	height: number,
	angle: number, -- derece: +X'ten +Z'ye (doğudan güneye) dönüş
	spaced: boolean, -- harfler aralıklı (ülke); sığmayan uzun adlar sıkı
	nameTr: string, -- deniz: Text.World.seas anahtarı
	nameEn: string,
}

export type Stop = { x: number, z: number, weight: number }

WorldPaint.SEA = 0
WorldPaint.FOREIGN = 1
WorldPaint.MAX_TINTS = 8
WorldPaint.ATTRIBUTE = "MapLabels" -- workspace.City'nin niteliği: yazıların yeri (encode)

-- Ülke yazıları
local CHAR = 0.46 -- aralıklı büyük harf yazının harf başına eni (yazı boyunun katı; aralar da harf sayılır)
local CHAR_TIGHT = 0.64 -- aralıksız büyük harf
local MIN_CELLS = 100 -- daha küçük ülkenin adı yazılmaz (~1 600 hücre²)
local H_MIN = 24
local H_MAX = 120
local H_PER_ROOT = 0.075 -- yazı boyu = bu × √alan (stud)
local H_SHRINK = 0.88
local ANCHORS = 48 -- ülkenin en iç hücreleri (yazının ortası için adaylar)
local MAX_ANGLE = 32 -- uzun ülkede yazı eğilebilir (derece)
local ELONGATION = 1.6
local FIT_MISS = 0.04 -- yazının en çok bu kadarı ülkenin dışına taşabilir (kıyı girintisi)

-- Deniz yazıları
local SEA_CHAR = 0.52 -- italik küçük harfli yazının harf başına eni
local SEA_MISS = 0.02
local SEA_RINGS = 8
local SEA_STEPS = 12

-- Deniz adları (ad: Text.World.seas anahtarı; letters: TR ve EN adın uzun olanının harf sayısı)
WorldPaint.SEAS =
	table.freeze({
		{ name = "atlantic", lon = -17, lat = 47, height = 90, angle = 0, letters = 17 },
		{ name = "atlantic", lon = -62, lat = 34.5, height = 90, angle = 0, letters = 17 },
		{ name = "pacific", lon = 147, lat = 31.5, height = 90, angle = 0, letters = 16 },
		{ name = "pacific", lon = -131, lat = 34, height = 90, angle = 0, letters = 16 },
		{ name = "northSea", lon = 3.4, lat = 56.2, height = 56, angle = 0, letters = 12 },
		{ name = "baltic", lon = 19.0, lat = 56.4, height = 38, angle = 0, letters = 13 },
		{ name = "mediterranean", lon = 17.5, lat = 34.8, height = 58, angle = 0, letters = 17 },
		{ name = "blackSea", lon = 34.0, lat = 43.3, height = 44, angle = 0, letters = 9 },
		{ name = "biscay", lon = -5.2, lat = 45.3, height = 40, angle = 0, letters = 14 },
		{ name = "adriatic", lon = 15.6, lat = 42.8, height = 26, angle = 38, letters = 16 },
		{ name = "aegean", lon = 25.0, lat = 38.6, height = 26, angle = 0, letters = 10 },
		{ name = "tyrrhenian", lon = 11.8, lat = 40.0, height = 28, angle = 0, letters = 14 },
		{ name = "seaOfJapan", lon = 134.5, lat = 40.5, height = 50, angle = -25, letters = 12 },
		{ name = "eastChinaSea", lon = 125.5, lat = 29.0, height = 48, angle = 0, letters = 15 },
		{ name = "yellowSea", lon = 123.4, lat = 35.6, height = 36, angle = 0, letters = 10 },
		{ name = "southChinaSea", lon = 115.5, lat = 19.6, height = 44, angle = 0, letters = 16 },
		{ name = "gulfOfMexico", lon = -90, lat = 25.8, height = 62, angle = 0, letters = 15 },
	} :: { { name: string, lon: number, lat: number, height: number, angle: number, letters: number } })

-- ---------------------------------------------------------------- ülkeler ve ızgara

--- Bütün bölgelerin ülkeleri (ISO koduna göre tek; ilk görülen sırayla) ve her bölgenin kendi ülke sırası → numara.
function WorldPaint.countries(sources: { Source }): ({ Country }, { { number } })
	local list: { Country } = {}
	local byIso: { [string]: Country } = {}
	local maps: { { number } } = {}
	for index, source in sources do
		local map: { number } = {}
		for position, info in (source.meta.countries or {}) :: { any } do
			local iso = tostring(info.iso)
			local existing = byIso[iso]
			local country: Country
			if existing then
				country = existing
			else
				country = {
					index = #list + 1,
					iso = iso,
					nameTr = tostring(info.nameTr),
					nameEn = tostring(info.nameEn),
					owned = false,
				}
				byIso[iso] = country
				table.insert(list, country)
			end
			if info.owned == true then
				country.owned = true
			end
			map[position] = country.index
		end
		maps[index] = map
	end
	return list, maps
end

local function isoHash(iso: string): number
	local h = 0
	for i = 1, #iso do
		h = (h * 31 + string.byte(iso, i)) % 65536
	end
	return h
end

--- Ülke ızgarası, göller, alanlar, kutular, komşular ve tonlar. `coarse` RegionLoader.coarseLand'in ızgarası, `sources`
--- aynı sırada bölgeler. `pace` verilirse satır aralarında çağrılır (sunucu kare bekler).
function WorldPaint.paint(grid: Grid, coarse: buffer, sources: { Source }, tintCount: number, pace: (() -> ())?): Paint
	assert(tintCount >= 2 and tintCount <= WorldPaint.MAX_TINTS, "WorldPaint.paint: ton sayısı 2–8")
	local countries, maps = WorldPaint.countries(sources)
	local cols, rows, cell = grid.cols, grid.rows, grid.cell
	local country = buffer.create(cols * rows)
	local lake = buffer.create(cols * rows)
	local voteIndex: { number } = table.create(16, 0)
	local voteCount: { number } = table.create(16, 0)
	for index, source in sources do
		local meta = source.meta
		local land = source.land
		local map = maps[index]
		local fine = meta.cell :: number
		local scale = cell // fine
		local owned = 1 + meta.order :: number
		local mcols, mrows = meta.cols :: number, meta.rows :: number
		local c0 = math.max(0, math.floor((meta.minX - grid.minX) / cell))
		local r0 = math.max(0, math.floor((meta.minZ - grid.minZ) / cell))
		local c1 = math.min(cols - 1, math.ceil((meta.maxX - grid.minX) / cell) - 1)
		local r1 = math.min(rows - 1, math.ceil((meta.maxZ - grid.minZ) / cell) - 1)
		local half = scale * scale / 2
		for row = r0, r1 do
			local fineRow = math.floor((grid.minZ + row * cell - meta.minZ) / fine)
			for column = c0, c1 do
				local fineCol = math.floor((grid.minX + column * cell - meta.minX) / fine)
				local landCount, lakeCount, votes = 0, 0, 0
				for dr = 0, scale - 1 do
					local fr = fineRow + dr
					if fr >= 0 and fr < mrows then
						for dc = 0, scale - 1 do
							local fc = fineCol + dc
							if fc >= 0 and fc < mcols then
								local value = buffer.readu8(land, fr * mcols + fc)
								if value >= 2 then
									landCount += 1
									local global = map[value % 128 - 1] or 0
									local found = false
									for k = 1, votes do
										if voteIndex[k] == global then
											voteCount[k] += 1
											found = true
											break
										end
									end
									if not found then
										votes += 1
										voteIndex[votes] = global
										voteCount[votes] = 1
									end
								elseif value == 1 then
									lakeCount += 1
								end
							end
						end
					end
				end
				local at = row * cols + column
				if landCount > half or (landCount == half and landCount > 0) then
					local best, bestCount = 0, 0
					for k = 1, votes do
						local g, n = voteIndex[k], voteCount[k]
						if n > bestCount or (n == bestCount and g < best) then
							best, bestCount = g, n
						end
					end
					if best > 0 and (buffer.readu8(country, at) == 0 or buffer.readu8(coarse, at) == owned) then
						buffer.writeu8(country, at, best)
					end
				elseif
					lakeCount > 0
					and lakeCount * 2 >= scale * scale - landCount
					and buffer.readu8(coarse, at) == WorldPaint.SEA
				then
					buffer.writeu8(lake, at, 1)
				end
			end
			if pace then
				pace()
			end
		end
	end

	-- alanlar, kutular, komşular (yalnız bölgelere ait kara: ton alan ülkeler)
	local areas: { [number]: number } = {}
	local boxes: { [number]: Box } = {}
	local neighbours: { [number]: { [number]: boolean } } = {}
	local function link(a: number, b: number)
		local set = neighbours[a] or {}
		neighbours[a] = set
		set[b] = true
	end
	for row = 0, rows - 1 do
		local base = row * cols
		for column = 0, cols - 1 do
			local at = base + column
			if buffer.readu8(coarse, at) < 2 then
				continue
			end
			local c = buffer.readu8(country, at)
			if c == 0 then
				continue
			end
			areas[c] = (areas[c] or 0) + 1
			local box = boxes[c]
			if box then
				box.r1 = row
				box.c0 = math.min(box.c0, column)
				box.c1 = math.max(box.c1, column)
			else
				boxes[c] = { r0 = row, r1 = row, c0 = column, c1 = column }
			end
			if column + 1 < cols and buffer.readu8(coarse, at + 1) >= 2 then
				local right = buffer.readu8(country, at + 1)
				if right ~= 0 and right ~= c then
					link(c, right)
					link(right, c)
				end
			end
			if row + 1 < rows and buffer.readu8(coarse, at + cols) >= 2 then
				local below = buffer.readu8(country, at + cols)
				if below ~= 0 and below ~= c then
					link(c, below)
					link(below, c)
				end
			end
		end
		if pace and row % 64 == 0 then
			pace()
		end
	end

	-- tonlar: büyükten küçüğe, komşularının kullanmadığı ilk ton
	local order: { number } = {}
	for c in areas do
		table.insert(order, c)
	end
	table.sort(order, function(a: number, b: number): boolean
		if areas[a] ~= areas[b] then
			return areas[a] > areas[b]
		end
		return a < b
	end)
	local tints: { [number]: number } = {}
	for _, c in order do
		local used: { [number]: boolean } = {}
		local near = neighbours[c]
		if near then
			for other in near do
				local t = tints[other]
				if t then
					used[t] = true
				end
			end
		end
		local start = isoHash(countries[c].iso) % tintCount
		local pick = start + 1
		for k = 0, tintCount - 1 do
			local t = (start + k) % tintCount + 1
			if not used[t] then
				pick = t
				break
			end
		end
		tints[c] = pick
	end
	return {
		countries = countries,
		country = country,
		lake = lake,
		areas = areas,
		boxes = boxes,
		neighbours = neighbours,
		tints = tints,
	}
end

--- Kara dikdörtgenlerinin anahtar ızgarası: 0 deniz, 1 yabancı kara, 2 + (order − 1) · 8 + (ton − 1) bölge karası.
function WorldPaint.landKeys(grid: Grid, coarse: buffer, paint: Paint): buffer
	local count = grid.cols * grid.rows
	local keys = buffer.create(count)
	for at = 0, count - 1 do
		local value = buffer.readu8(coarse, at)
		if value == WorldPaint.FOREIGN then
			buffer.writeu8(keys, at, 1)
		elseif value >= 2 then
			local tint = paint.tints[buffer.readu8(paint.country, at)] or 1
			buffer.writeu8(keys, at, 2 + (value - 2) * WorldPaint.MAX_TINTS + (tint - 1))
		end
	end
	return keys
end

--- Anahtarın anlamı: yabancı kara mı, bölgenin order'ı, ton.
function WorldPaint.keyInfo(key: number): (boolean, number, number)
	if key == 1 then
		return true, 0, 0
	end
	local rest = key - 2
	return false, rest // WorldPaint.MAX_TINTS + 1, rest % WorldPaint.MAX_TINTS + 1
end

local SHALLOW_FILL = 4 -- sığlık bandının çoğunluk dolgusu (kaç kez)

-- Çoğunluk dolgusu: boş hücre, 3 × 3 komşuluğunun (kendisi dahil) en az 5'i doluysa dolar (eş zamanlı; ızgara dışı boş)
local function majorityFill(mask: buffer, cols: number, rows: number): buffer
	local out = buffer.create(cols * rows)
	buffer.copy(out, 0, mask, 0, cols * rows)
	local sums = buffer.create(cols) -- satırın her sütununda üç satırın toplamı
	for row = 0, rows - 1 do
		local above, below = row > 0, row < rows - 1
		for column = 0, cols - 1 do
			local at = row * cols + column
			local sum = buffer.readu8(mask, at)
			if above then
				sum += buffer.readu8(mask, at - cols)
			end
			if below then
				sum += buffer.readu8(mask, at + cols)
			end
			buffer.writeu8(sums, column, sum)
		end
		for column = 0, cols - 1 do
			local at = row * cols + column
			if buffer.readu8(mask, at) == 0 then
				local total = buffer.readu8(sums, column)
				if column > 0 then
					total += buffer.readu8(sums, column - 1)
				end
				if column < cols - 1 then
					total += buffer.readu8(sums, column + 1)
				end
				if total >= 5 then
					buffer.writeu8(out, at, 1)
				end
			end
		end
	end
	return out
end

--- Sığlık: karanın 4 komşulu bir hücre genişletilmiş hâli ve göller (1; öteki 0), sonra dört kez çoğunluk dolgusu
--- (3 × 3'ün en az 5'i doluysa boş hücre dolar; hiçbir hücre boşalmaz). Çapraz genişletme bandın dış köşelerini
--- yuvarlar, dolgu tek hücrelik girintileri kapatır: bandın dış kenarı düz basamaklara iner (coastHull düzler).
function WorldPaint.shallow(grid: Grid, coarse: buffer, lake: buffer): buffer
	local cols, rows = grid.cols, grid.rows
	local out = buffer.create(cols * rows)
	for row = 0, rows - 1 do
		local base = row * cols
		for column = 0, cols - 1 do
			local at = base + column
			if buffer.readu8(lake, at) == 1 then
				buffer.writeu8(out, at, 1)
			end
			if buffer.readu8(coarse, at) ~= WorldPaint.SEA then
				buffer.writeu8(out, at, 1)
				if row > 0 then
					buffer.writeu8(out, at - cols, 1)
				end
				if row < rows - 1 then
					buffer.writeu8(out, at + cols, 1)
				end
				if column > 0 then
					buffer.writeu8(out, at - 1, 1)
				end
				if column < cols - 1 then
					buffer.writeu8(out, at + 1, 1)
				end
			end
		end
	end
	for _ = 1, SHALLOW_FILL do
		out = majorityFill(out, cols, rows)
	end
	return out
end

-- ---------------------------------------------------------------- kıyı düzleme

-- Çentik yönleri (dv, dh): karası dikeyde dv (−1 kuzey, 1 güney), yatayda dh (−1 batı, 1 doğu) yanında olan boş hücre
local ORIENTS = { { -1, 1 }, { -1, -1 }, { 1, 1 }, { 1, -1 } }

--- Kıyı çentikleri: boş (empty) hücrenin dikey ve yatay komşusu aynı anahtarlı doluysa hücrenin o köşesi üçgenle
--- doldurulur. Köşegen boyunca art arda gelen çentikler tek büyük üçgende birleşir (aradaki hücreler o anahtarla dolu
--- olmalı). Kenardaki satır ve sütunlar atlanır.
function WorldPaint.notches(keys: buffer, cols: number, rows: number, empty: number, maxRun: number): { Notch }
	local list: { Notch } = {}
	local function at(r: number, c: number): number
		return buffer.readu8(keys, r * cols + c)
	end
	for _, orient in ORIENTS do
		local dv, dh = orient[1], orient[2]
		local sr, sc = -dv, dh -- koşunun köşegen adımı
		local seen = buffer.create(cols * rows)
		local function notch(r: number, c: number, value: number): boolean
			if r < 1 or r >= rows - 1 or c < 1 or c >= cols - 1 then
				return false
			end
			if at(r, c) ~= empty or buffer.readu8(seen, r * cols + c) == 1 then
				return false
			end
			return at(r + dv, c) == value and at(r, c + dh) == value
		end
		for r = 1, rows - 2 do
			for c = 1, cols - 2 do
				if at(r, c) ~= empty or buffer.readu8(seen, r * cols + c) == 1 then
					continue
				end
				local value = at(r + dv, c)
				if value == empty or at(r, c + dh) ~= value then
					continue
				end
				-- koşunun başına dönülür; koşu bu hücreye varmadan biterse kalanı yeni koşudur
				while buffer.readu8(seen, r * cols + c) == 0 do
					local r0, c0 = r, c
					while notch(r0 - sr, c0 - sc, value) do
						r0, c0 = r0 - sr, c0 - sc
					end
					local length = 1
					while length < maxRun and notch(r0 + sr * length, c0 + sc * length, value) do
						local inside = true
						for i = 0, length - 1 do
							local rr, cc = r0 + sr * i, c0 + sc * length
							if rr < 0 or rr >= rows or cc < 0 or cc >= cols or at(rr, cc) ~= value then
								inside = false
								break
							end
						end
						if not inside then
							break
						end
						length += 1
					end
					for i = 0, length - 1 do
						buffer.writeu8(seen, (r0 + sr * i) * cols + c0 + sc * i, 1)
					end
					table.insert(list, { dv = dv, dh = dh, row = r0, column = c0, length = length, value = value })
				end
			end
		end
	end
	return list
end

--- Çentik koşusunun üçgeni (dünya XZ): dik açılı köşe (px, pz), iki dik kenarın yönü (u, v) ve kenar boyu.
function WorldPaint.wedgeFrame(grid: Grid, item: Notch): (number, number, number, number, number, number, number)
	local cell = grid.cell
	local last = item.column + item.dh * (item.length - 1)
	local px = grid.minX + last * cell + (if item.dh > 0 then cell else 0)
	local pz = grid.minZ + item.row * cell + (if item.dv < 0 then 0 else cell)
	return px, pz, -item.dh, 0, 0, -item.dv, cell * item.length
end

-- Hücre kenarı s (0 kuzey, 1 batı, 2 güney, 3 doğu) boyunca yürüyüşün yönü: dolu hücre hep yürüyüşün aynı yanında
-- (yön d ise dolu yan (d.z, −d.x)); dışarı bakan komşu; kenarın sonu (hücrenin sol üst köşesine göre)
local SIDE_DC = { -1, 0, 1, 0 }
local SIDE_DR = { 0, 1, 0, -1 }
local OUT_DC = { 0, -1, 0, 1 }
local OUT_DR = { -1, 0, 1, 0 }
local END_DC = { 0, 0, 1, 1 }
local END_DR = { 0, 1, 1, 0 }

-- Kıyı çizgisi: dolu (aynı anahtar) ile boş hücreler arasındaki kenarlar, köşe köşe (x sütun, z satır; köşe koordinatı)
type Contour = {
	value: number,
	xs: { number },
	zs: { number },
	convex: { boolean }, -- dışbükey köşe (karanın burnu) mı, içbükey (girinti) mi
	sides: { number }, -- köşeye gelen kenarın s'i (0–3)
}

-- Anahtarı `value` olan bölgenin boş hücrelere bakan kenarları zincir zincir (başka anahtar ya da ızgaranın dışı
-- keser). Aynı köşede iki çapraz dolu hücre ayrı sayılır.
local function contours(keys: buffer, cols: number, rows: number): { Contour }
	local function key(c: number, r: number): number
		if c < 0 or r < 0 or c >= cols or r >= rows then
			return -1
		end
		return buffer.readu8(keys, r * cols + c)
	end
	local visited = buffer.create(cols * rows) -- hücre başına kenar bitleri
	local traces: { Contour } = {}
	local starts: { [number]: number } = {} -- izin başladığı kenar (hücre × 4 + s) → iz
	local stops: { number } = {} -- izin durduğu, önceden gezilmiş kenar (yoksa −1)
	for row = 0, rows - 1 do
		for column = 0, cols - 1 do
			local value = buffer.readu8(keys, row * cols + column)
			if value == 0 then
				continue
			end
			for side = 0, 3 do
				local bit = bit32.lshift(1, side)
				if bit32.band(buffer.readu8(visited, row * cols + column), bit) ~= 0 then
					continue
				end
				if key(column + OUT_DC[side + 1], row + OUT_DR[side + 1]) ~= 0 then
					continue
				end
				local contour: Contour = { value = value, xs = {}, zs = {}, convex = {}, sides = {} }
				local c, r, s = column, row, side
				local stop = -1
				while true do
					local at = r * cols + c
					buffer.writeu8(visited, at, bit32.bor(buffer.readu8(visited, at), bit32.lshift(1, s)))
					local wc, wr = c + SIDE_DC[s + 1], r + SIDE_DR[s + 1]
					local dc, dr = wc + OUT_DC[s + 1], wr + OUT_DR[s + 1]
					local kw, kd = key(wc, wr), key(dc, dr)
					local vx, vz = c + END_DC[s + 1], r + END_DR[s + 1]
					local nc: number, nr: number, ns: number = c, r, s
					if kw == value and kd == value then
						nc, nr, ns = dc, dr, (s + 3) % 4 -- içbükey dönüş
						table.insert(contour.xs, vx)
						table.insert(contour.zs, vz)
						table.insert(contour.convex, false)
						table.insert(contour.sides, s)
					elseif kw == value and kd == 0 then
						nc, nr, ns = wc, wr, s -- düz
					elseif kw == 0 then
						nc, nr, ns = c, r, (s + 1) % 4 -- dışbükey dönüş
						table.insert(contour.xs, vx)
						table.insert(contour.zs, vz)
						table.insert(contour.convex, true)
						table.insert(contour.sides, s)
					else
						break -- başka anahtar ya da ızgaranın dışı
					end
					if bit32.band(buffer.readu8(visited, nr * cols + nc), bit32.lshift(1, ns)) ~= 0 then
						stop = (nr * cols + nc) * 4 + ns
						break
					end
					c, r, s = nc, nr, ns
				end
				table.insert(traces, contour)
				starts[(row * cols + column) * 4 + side] = #traces
				table.insert(stops, stop)
			end
		end
	end
	-- Satır sırasıyla başlayan izler açık kıyıyı (başka anahtarda biten) parçalara böler: gezilmiş kenarda duran iz o
	-- kenardan başlamış izle sürer (her kenarın öncülü tek), zincirler uç uca eklenir. Kapalı kıyı tek izdir.
	local after: { [number]: number } = {}
	local joined: { [number]: boolean } = {}
	for index, stop in stops do
		local other = starts[stop]
		if other and other ~= index then
			after[index] = other
			joined[other] = true
		end
	end
	local list: { Contour } = {}
	for index, contour in traces do
		if joined[index] then
			continue
		end
		local follow = after[index]
		while follow do
			local more = traces[follow]
			local n = #contour.xs
			table.move(more.xs, 1, #more.xs, n + 1, contour.xs)
			table.move(more.zs, 1, #more.zs, n + 1, contour.zs)
			table.move(more.convex, 1, #more.convex, n + 1, contour.convex)
			table.move(more.sides, 1, #more.sides, n + 1, contour.sides)
			follow = after[follow]
		end
		if #contour.xs > 0 then
			table.insert(list, contour)
		end
	end
	return list
end

-- Üçgenin (k[i] → k[j] hipotenüsü, dik köşe dolu yanda) hücreleri uygun mu: dolu yandaki hücreler hep `value`, deniz
-- yanında kalan (hipotenüsle basamak arası) hücreler boş ve başka anahtarın üçgenine verilmemiş. `mark` ise deniz yanı
-- hücreler bu anahtara ayrılır.
local function hullCells(
	keys: buffer,
	claims: buffer,
	cols: number,
	rows: number,
	contour: Contour,
	i: number,
	j: number,
	rz: number,
	mark: boolean
): boolean
	local xs, zs, value = contour.xs, contour.zs, contour.value
	local x0, z0, x1, z1 = xs[i], zs[i], xs[j], zs[j]
	local slope = (z1 - z0) / (x1 - x0)
	for m = i, j - 1 do
		local az, bx, ax = zs[m], xs[m + 1], xs[m]
		if az ~= zs[m + 1] then
			continue
		end
		local inward = if bx > ax then -1 else 1 -- dolu yan: +z (1) ya da −z (−1)
		for c = math.min(ax, bx), math.max(ax, bx) - 1 do
			local from, to = if inward > 0 then az else rz, if inward > 0 then rz - 1 else az - 1
			for r = from, to do
				if r < 0 or r >= rows or buffer.readu8(keys, r * cols + c) ~= value then
					return false
				end
			end
			local h0, h1 = z0 + slope * (c - x0), z0 + slope * (c + 1 - x0)
			local seaFrom: number, seaTo: number = az, az - 1
			if inward > 0 then
				seaFrom, seaTo = math.floor(math.min(h0, h1) + 1e-9), az - 1
			else
				seaFrom, seaTo = az, math.ceil(math.max(h0, h1) - 1e-9) - 1
			end
			for r = seaFrom, seaTo do
				if r < 0 or r >= rows then
					return false
				end
				local at = r * cols + c
				local claim = buffer.readu8(claims, at)
				if buffer.readu8(keys, at) ~= 0 or (claim ~= 0 and claim ~= value) then
					return false
				end
				if mark then
					buffer.writeu8(claims, at, value)
				end
			end
		end
	end
	return true
end

--- Kıyı düzleme üçgenleri (anahtar ızgarası; 0 boş, öteki her değer ayrı renk): kıyı çizgisinin basamakları dışbükey
--- köşelerinden geçen düz çizgiye tamamlanır. Tek yönde ilerleyen basamak dizisi (dışbükey ve içbükey köşeler sırayla)
--- bir dik üçgenle kapanır: hipotenüs ilk ve son dışbükey köşeyi bağlar, aradaki dışbükey köşeler doğrunun dolu yanında,
--- içbükey köşeler ona en çok `deviation` hücre uzakta; dik köşe dolu yanda, oradaki hücrelerin hepsi aynı anahtarla
--- dolu (ince karada üçgen öbür yandaki denize taşmaz); dik kenarlar en çok `maxRun` hücre. Hipotenüsle basamak arası
--- deniz hücreleri o anahtara ayrılır: karşı kıyının üçgeni oraya giremez (farklı renkler üst üste binmez). Böyle
--- kapanmayan içbükey köşeye bir hücrelik yarım üçgen (eski çentik). Üçgenler köşe koordinatıyla (sütun, satır):
--- dik köşe (rx, rz), dik kenarların ucu (ax, az) ve (bx, bz); dünya çerçevesi triangleFrame. İkinci liste köşegen
--- boğazlar: aynı anahtarlı iki hücre yalnız köşeden değiyorsa iki boş hücrenin o köşeye bakan yarısı (köşede 45° dönük
--- kare; eski çentiklerin köprüsü); dünya çerçevesi pinchFrame.
function WorldPaint.coastHull(
	keys: buffer,
	cols: number,
	rows: number,
	maxRun: number,
	deviation: number
): ({ Tri }, { Pinch })
	local claims = buffer.create(cols * rows)
	local list: { Tri } = {}
	local all = contours(keys, cols, rows)
	local covered: { { boolean } } = {}
	for index, contour in all do
		local xs, zs, convex = contour.xs, contour.zs, contour.convex
		local n = #xs
		local done: { boolean } = {}
		covered[index] = done
		local i = 1
		while i <= n do
			if not convex[i] then
				i += 1
				continue
			end
			local best: number? = nil
			local bestRz = 0
			local j = i + 2
			while j <= n and not convex[j - 1] and convex[j] do
				local x0, z0 = xs[i], zs[i]
				local lx, lz = xs[j] - x0, zs[j] - z0
				if math.abs(lx) > maxRun or math.abs(lz) > maxRun then
					break
				end
				local nx, nz = lz, -lx -- dolu yanın normali
				local length = math.sqrt(lx * lx + lz * lz)
				local straight = true
				for m = i + 1, j - 1 do
					local d = (xs[m] - x0) * nx + (zs[m] - z0) * nz
					if convex[m] then
						if d < -1e-9 then
							straight = false
							break
						end
					elseif d / length > deviation then
						straight = false
						break
					end
				end
				if not straight then
					break
				end
				-- dik köşe: kutunun dolu yandaki köşesi
				local rz = zs[j]
				if (xs[i] - x0) * nx + (zs[j] - z0) * nz <= 0 then
					rz = z0
				end
				if not hullCells(keys, claims, cols, rows, contour, i, j, rz, false) then
					break
				end
				best, bestRz = j, rz
				j += 2
			end
			local last = best
			if last then
				hullCells(keys, claims, cols, rows, contour, i, last, bestRz, true)
				for m = i + 1, last - 1 do
					done[m] = true
				end
				local rx = if bestRz == zs[last] then xs[i] else xs[last]
				table.insert(list, {
					value = contour.value,
					rx = rx,
					rz = bestRz,
					ax = xs[i],
					az = zs[i],
					bx = xs[last],
					bz = zs[last],
				})
				i = last
			else
				i += 1
			end
		end
	end
	-- kalan içbükey köşeler: köşedeki boş hücrenin yarısı
	for index, contour in all do
		local done = covered[index]
		for m = 1, #contour.xs do
			if contour.convex[m] or done[m] then
				continue
			end
			local s = contour.sides[m]
			local out = (s + 3) % 4
			local ax, az = -SIDE_DC[s + 1], -SIDE_DR[s + 1] -- gelen kenar boyunca geri
			local bx, bz = SIDE_DC[out + 1], SIDE_DR[out + 1] -- giden kenar boyunca ileri
			local x, z = contour.xs[m], contour.zs[m]
			local c = x + (if ax + bx > 0 then 0 else -1)
			local r = z + (if az + bz > 0 then 0 else -1)
			if c < 0 or r < 0 or c >= cols or r >= rows then
				continue
			end
			local at = r * cols + c
			local claim = buffer.readu8(claims, at)
			if buffer.readu8(keys, at) ~= 0 or (claim ~= 0 and claim ~= contour.value) then
				continue
			end
			buffer.writeu8(claims, at, contour.value)
			table.insert(list, {
				value = contour.value,
				rx = x,
				rz = z,
				ax = x + ax,
				az = z + az,
				bx = x + bx,
				bz = z + bz,
			})
		end
	end
	-- köşegen boğazlar: 2 × 2'de aynı anahtarlı iki hücre çaprazda, öbür ikisi boş (ve başka anahtara verilmemiş)
	local pinches: { Pinch } = {}
	for row = 0, rows - 2 do
		for column = 0, cols - 2 do
			local at = row * cols + column
			local nw, ne = buffer.readu8(keys, at), buffer.readu8(keys, at + 1)
			local sw, se = buffer.readu8(keys, at + cols), buffer.readu8(keys, at + cols + 1)
			local value, first, second = 0, 0, 0
			if nw ~= 0 and nw == se and ne == 0 and sw == 0 then
				value, first, second = nw, at + 1, at + cols
			elseif ne ~= 0 and ne == sw and nw == 0 and se == 0 then
				value, first, second = ne, at, at + cols + 1
			else
				continue
			end
			local one, two = buffer.readu8(claims, first), buffer.readu8(claims, second)
			if (one ~= 0 and one ~= value) or (two ~= 0 and two ~= value) then
				continue
			end
			buffer.writeu8(claims, first, value)
			buffer.writeu8(claims, second, value)
			table.insert(pinches, { value = value, x = column + 1, z = row + 1 })
		end
	end
	return list, pinches
end

--- Köşegen köprünün dünya yeri (x, z) ve karenin kenarı: kare 45° dönük, köşeleri dört komşu ızgara köşesinde (kenarı
--- hücre × √2); iki dolu hücrenin yarısı ve iki boş hücrenin köşeye bakan yarısı.
function WorldPaint.pinchFrame(grid: Grid, pinch: Pinch): (number, number, number)
	return grid.minX + pinch.x * grid.cell, grid.minZ + pinch.z * grid.cell, grid.cell * math.sqrt(2)
end

--- Kıyı üçgeninin dünya çerçevesi: dik açılı köşe (px, pz), dik kenarların birim yönü (u, v) ve boyları (a, b).
function WorldPaint.triangleFrame(
	grid: Grid,
	tri: Tri
): (number, number, number, number, number, number, number, number)
	local cell = grid.cell
	local px, pz = grid.minX + tri.rx * cell, grid.minZ + tri.rz * cell
	local ux, uz = (tri.ax - tri.rx) * cell, (tri.az - tri.rz) * cell
	local vx, vz = (tri.bx - tri.rx) * cell, (tri.bz - tri.rz) * cell
	local a = math.sqrt(ux * ux + uz * uz)
	local b = math.sqrt(vx * vx + vz * vz)
	return px, pz, ux / a, uz / a, vx / b, vz / b, a, b
end

-- ---------------------------------------------------------------- yollar

--- Yol ağının kenarları sınıf (bayrak bit 0–1) ve ana hat (bit 4) birlikte aynıysa iki kollu düğümlerden geçerek
--- birleşir. Önce kolu ikiden farklı düğümlerden başlanır; geriye kalanlar halkadır.
function WorldPaint.chains(graph: any): { Chain }
	local edges = graph.edges :: { any }
	local gx, gz = graph.x :: { number }, graph.z :: { number }
	local groups: { [number]: { number } } = {}
	local keyOrder: { number } = {}
	for i, edge in edges do
		local key = (edge.flags % 4) * 2 + (if edge.flags // 16 % 2 == 1 then 1 else 0)
		if not groups[key] then
			table.insert(keyOrder, key)
		end
		local group = groups[key] or {}
		groups[key] = group
		table.insert(group, i)
	end
	table.sort(keyOrder)
	local list: { Chain } = {}
	for _, key in keyOrder do
		local group = groups[key]
		local degree: { [number]: number } = {}
		local around: { [number]: { number } } = {}
		for _, i in group do
			local edge = edges[i]
			for _, node in { edge.a, edge.b } do
				degree[node] = (degree[node] or 0) + 1
				local set = around[node] or {}
				around[node] = set
				table.insert(set, i)
			end
		end
		local used: { [number]: boolean } = {}
		local function walk(start: number, first: number)
			local xs: { number } = {}
			local zs: { number } = {}
			local node, index = start, first
			while true do
				used[index] = true
				local edge = edges[index]
				local forward = edge.a == node
				local nextNode = if forward then edge.b else edge.a
				if #xs == 0 then
					table.insert(xs, gx[node])
					table.insert(zs, gz[node])
				end
				local k = #edge.xs
				for j = 1, k do
					local s = if forward then j else k + 1 - j
					table.insert(xs, edge.xs[s])
					table.insert(zs, edge.zs[s])
				end
				table.insert(xs, gx[nextNode])
				table.insert(zs, gz[nextNode])
				node = nextNode
				if degree[node] ~= 2 or node == start or edge.a == edge.b then
					break
				end
				local following: number? = nil
				for _, j in around[node] do
					if not used[j] then
						following = j
						break
					end
				end
				if not following then
					break
				end
				index = following
			end
			table.insert(list, { class = key // 2, trunk = key % 2 == 1, xs = xs, zs = zs })
		end
		for _, i in group do
			if not used[i] then
				local edge = edges[i]
				if degree[edge.a] ~= 2 then
					walk(edge.a, i)
				elseif degree[edge.b] ~= 2 then
					walk(edge.b, i)
				end
			end
		end
		for _, i in group do
			if not used[i] then
				walk(edges[i].a, i)
			end
		end
	end
	return list
end

--- Kesik çizginin parçaları (x1, z1, x2, z2): `dash` dolu, `gap` boş; çizgi boyunca kesintisiz sürer.
function WorldPaint.dashes(xs: { number }, zs: { number }, dash: number, gap: number): { { number } }
	local out: { { number } } = {}
	local phase = 0
	for i = 1, #xs - 1 do
		local x1, z1, x2, z2 = xs[i], zs[i], xs[i + 1], zs[i + 1]
		local length = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
		if length < 1e-6 then
			continue
		end
		local ux, uz = (x2 - x1) / length, (z2 - z1) / length
		local t = 0
		while t < length - 1e-9 do
			local period = phase % (dash + gap)
			local run: number
			if period < dash then
				-- dönemeçte süren çizgi yeni parçayla sürer (yönü değişir, boşluk kalmaz)
				run = math.min(dash - period, length - t)
				table.insert(out, { x1 + ux * t, z1 + uz * t, x1 + ux * (t + run), z1 + uz * (t + run) })
			else
				run = math.min(dash + gap - period, length - t)
			end
			t += run
			phase += run
		end
	end
	return out
end

-- ---------------------------------------------------------------- yazı biçimi

local TR_LOWER_I = 0x69 -- i → İ (Türkçe)

--- Büyük harf (UTF-8; Türkçede i → İ, ı → I; Latin-1 ve Latin Genişletilmiş-A harfleri).
function WorldPaint.upper(text: string, lang: string): string
	local out: { string } = {}
	for _, code in utf8.codes(text) do
		local upper = code
		if code == TR_LOWER_I and lang == "tr" then
			upper = 0x130
		elseif (code >= 0x61 and code <= 0x7A) or (code >= 0xE0 and code <= 0xFE and code ~= 0xF7) then
			upper = code - 0x20
		elseif code == 0x131 then
			upper = 0x49
		elseif (code >= 0x100 and code <= 0x137) or (code >= 0x14A and code <= 0x177) then
			if code % 2 == 1 then
				upper = code - 1
			end
		elseif (code >= 0x139 and code <= 0x148) or (code >= 0x179 and code <= 0x17E) then
			if code % 2 == 0 then
				upper = code - 1
			end
		end
		table.insert(out, utf8.char(upper))
	end
	return table.concat(out)
end

--- Harfleri aralıklı yazı: harfler arasında bir, kelimeler arasında üç boşluk ("F R A N S A").
function WorldPaint.spaced(text: string): string
	local words: { string } = {}
	for word in string.gmatch(text, "[^ ]+") do
		local letters: { string } = {}
		for _, code in utf8.codes(word) do
			table.insert(letters, utf8.char(code))
		end
		table.insert(words, table.concat(letters, " "))
	end
	return table.concat(words, "   ")
end

--- Yazının ekrandaki metni (istemci de aynısını kullanır).
function WorldPaint.text(label: Label, lang: string): string
	if label.kind ~= "country" then
		return ""
	end
	local name = if lang == "tr" then label.nameTr else label.nameEn
	local upper = WorldPaint.upper(name, lang)
	return if label.spaced then WorldPaint.spaced(upper) else upper
end

local function letterCount(nameTr: string, nameEn: string, spaced: boolean): number
	local function count(name: string, lang: string): number
		local upper = WorldPaint.upper(name, lang)
		return utf8.len(if spaced then WorldPaint.spaced(upper) else upper) or #upper
	end
	return math.max(count(nameTr, "tr"), count(nameEn, "en"))
end

-- ---------------------------------------------------------------- yazıların yeri

-- Kutudaki hücrelerin içten uzaklığı (hücre; 3–4 pahlı uzaklık dönüşümü). own: kutunun hücresi ülkenin mi.
local function chamfer(own: { boolean }, width: number, height: number): { number }
	local INF = 1e9
	local d: { number } = table.create(width * height, 0)
	for i = 1, width * height do
		d[i] = if own[i] then INF else 0
	end
	for r = 0, height - 1 do
		for c = 0, width - 1 do
			local i = r * width + c + 1
			if d[i] == 0 then
				continue
			end
			local v = d[i]
			if r > 0 then
				v = math.min(v, d[i - width] + 3)
				if c > 0 then
					v = math.min(v, d[i - width - 1] + 4)
				end
				if c < width - 1 then
					v = math.min(v, d[i - width + 1] + 4)
				end
			else
				v = math.min(v, 3)
			end
			if c > 0 then
				v = math.min(v, d[i - 1] + 3)
			else
				v = math.min(v, 3)
			end
			d[i] = v
		end
	end
	for r = height - 1, 0, -1 do
		for c = width - 1, 0, -1 do
			local i = r * width + c + 1
			if d[i] == 0 then
				continue
			end
			local v = d[i]
			if r < height - 1 then
				v = math.min(v, d[i + width] + 3)
				if c > 0 then
					v = math.min(v, d[i + width - 1] + 4)
				end
				if c < width - 1 then
					v = math.min(v, d[i + width + 1] + 4)
				end
			else
				v = math.min(v, 3)
			end
			if c < width - 1 then
				v = math.min(v, d[i + 1] + 3)
			else
				v = math.min(v, 3)
			end
			d[i] = v
		end
	end
	return d
end

-- Kutu (merkez, yönler, en, boy) örnek noktalarının en çok `allow` kadarı `inside` dışında mı
local function fits(
	inside: (number, number) -> boolean,
	cell: number,
	px: number,
	pz: number,
	ux: number,
	uz: number,
	width: number,
	height: number,
	allow: number
): boolean
	local vx, vz = -uz, ux
	local along = math.max(3, math.ceil(width / (cell * 0.75)) + 1)
	local total = along * 3
	local limit = allow * total
	local miss = 0
	for i = 0, along - 1 do
		local t = -width / 2 + width * i / (along - 1)
		for _, s in { -0.45, 0, 0.45 } do
			if not inside(px + ux * t + vx * s * height, pz + uz * t + vz * s * height) then
				miss += 1
				if miss > limit then
					return false
				end
			end
		end
	end
	return true
end

-- Kutunun yakınındaki şehirlerin cezası (0: hiçbir şehir simgesine değmez)
local function penalty(
	stops: { Stop },
	px: number,
	pz: number,
	ux: number,
	uz: number,
	width: number,
	height: number
): number
	local vx, vz = -uz, ux
	local margin = 0.3 * height + 10
	local total = 0
	for _, stop in stops do
		local dx, dz = stop.x - px, stop.z - pz
		if math.abs(dx * ux + dz * uz) <= width / 2 + margin and math.abs(dx * vx + dz * vz) <= height / 2 + margin then
			total += 1 + stop.weight
		end
	end
	return total
end

type Candidate = { score: number, x: number, z: number, angle: number }

--- Bölgelere ait ülkelerin adları: ülkenin en iç noktalarından birinde, sığan en büyük boyda (alanla büyür), uzun
--- ülkede eğik; hiçbir şehir simgesine değmeyen yer seçilir, yoksa ad yazılmaz.
function WorldPaint.countryLabels(grid: Grid, coarse: buffer, paint: Paint, stops: { Stop }): { Label }
	local cols, rows, cell = grid.cols, grid.rows, grid.cell
	local minX, minZ = grid.minX, grid.minZ
	local labels: { Label } = {}
	for _, country in paint.countries do
		local index = country.index
		local area = paint.areas[index] or 0
		local box = paint.boxes[index]
		if not country.owned or area < MIN_CELLS or not box then
			continue
		end
		local width, height = box.c1 - box.c0 + 1, box.r1 - box.r0 + 1
		local own: { boolean } = table.create(width * height, false)
		local sx, sz, sxx, szz, sxz, n = 0, 0, 0, 0, 0, 0
		for r = 0, height - 1 do
			for c = 0, width - 1 do
				local at = (box.r0 + r) * cols + box.c0 + c
				if buffer.readu8(coarse, at) >= 2 and buffer.readu8(paint.country, at) == index then
					own[r * width + c + 1] = true
					local x, z = c + 0.5, r + 0.5
					sx += x
					sz += z
					sxx += x * x
					szz += z * z
					sxz += x * z
					n += 1
				end
			end
		end
		local function inside(x: number, z: number): boolean
			local c = math.floor((x - minX) / cell)
			local r = math.floor((z - minZ) / cell)
			if c < 0 or c >= cols or r < 0 or r >= rows then
				return false
			end
			local at = r * cols + c
			return buffer.readu8(coarse, at) >= 2 and buffer.readu8(paint.country, at) == index
		end
		-- ağırlık merkezi ve ana eksen (hücre biriminde)
		local mx, mz = sx / n, sz / n
		local vxx, vzz, vxz = sxx / n - mx * mx, szz / n - mz * mz, sxz / n - mx * mz
		local theta = 0.5 * math.deg(math.atan2(2 * vxz, vxx - vzz))
		local mean = (vxx + vzz) / 2
		local spread = math.sqrt(math.max(0, ((vxx - vzz) / 2) ^ 2 + vxz * vxz))
		local elongation = math.sqrt((mean + spread) / math.max(mean - spread, 1e-6))
		local angles = { 0 }
		if elongation >= ELONGATION and math.abs(theta) > 8 then
			angles = { math.clamp(theta, -MAX_ANGLE, MAX_ANGLE), 0 }
		end
		local cx = minX + (box.c0 + mx) * cell
		local cz = minZ + (box.r0 + mz) * cell
		-- adaylar: en içteki hücreler ve ağırlık merkezi
		local distance = chamfer(own, width, height)
		local cells: { number } = {}
		for i = 1, width * height do
			if distance[i] > 0 then
				table.insert(cells, i)
			end
		end
		table.sort(cells, function(a: number, b: number): boolean
			if distance[a] ~= distance[b] then
				return distance[a] > distance[b]
			end
			return a < b
		end)
		local anchors: { { number } } = {}
		for k = 1, math.min(ANCHORS, #cells) do
			local i = cells[k] - 1
			table.insert(anchors, { i % width, i // width })
		end
		local centreC, centreR = math.floor(mx), math.floor(mz)
		if
			centreC >= 0
			and centreC < width
			and centreR >= 0
			and centreR < height
			and own[centreR * width + centreC + 1]
		then
			table.insert(anchors, { centreC, centreR })
		end
		local hmax = math.clamp(H_PER_ROOT * math.sqrt(area) * cell, H_MIN, H_MAX)
		-- yalnız ülkenin kutusuna en uzun yazı kadar yakın şehirler cezaya bakılır
		local spacedWidth = CHAR * letterCount(country.nameTr, country.nameEn, true)
		local tightWidth = CHAR_TIGHT * letterCount(country.nameTr, country.nameEn, false)
		local reach = hmax * math.max(spacedWidth, tightWidth) / 2 + 0.3 * hmax + 10
		local x0, x1 = minX + box.c0 * cell - reach, minX + (box.c1 + 1) * cell + reach
		local z0, z1 = minZ + box.r0 * cell - reach, minZ + (box.r1 + 1) * cell + reach
		local nearby: { Stop } = {}
		for _, stop in stops do
			if stop.x >= x0 and stop.x <= x1 and stop.z >= z0 and stop.z <= z1 then
				table.insert(nearby, stop)
			end
		end
		local placed: Label? = nil
		for _, spaced in { true, false } do
			local letters = letterCount(country.nameTr, country.nameEn, spaced)
			local perChar = if spaced then CHAR else CHAR_TIGHT
			local h = hmax
			while h >= H_MIN - 1e-6 and not placed do
				local w = h * perChar * letters
				local best: Candidate? = nil
				for _, angle in angles do
					local a = math.rad(angle)
					local ux, uz = math.cos(a), math.sin(a)
					for _, anchor in anchors do
						local px = minX + (box.c0 + anchor[1] + 0.5) * cell
						local pz = minZ + (box.r0 + anchor[2] + 0.5) * cell
						if penalty(nearby, px, pz, ux, uz, w, h) > 0 then
							continue
						end
						if not fits(inside, cell, px, pz, ux, uz, w, h, FIT_MISS) then
							continue
						end
						local score = math.sqrt((px - cx) ^ 2 + (pz - cz) ^ 2) / h + (if angle == 0 then 0 else 0.6)
						if not best or score < best.score then
							best = { score = score, x = px, z = pz, angle = angle }
						end
					end
				end
				if best then
					placed = {
						kind = "country",
						x = best.x,
						z = best.z,
						width = w,
						height = h,
						angle = best.angle,
						spaced = spaced,
						nameTr = country.nameTr,
						nameEn = country.nameEn,
					}
				end
				h *= H_SHRINK
			end
			if placed then
				break
			end
		end
		if placed then
			table.insert(labels, placed)
		end
	end
	return labels
end

--- Mercator izdüşümü (bölge özetlerinin projection'ı): boylam, enlem → (x, z) stud.
function WorldPaint.project(projection: any, lon: number, lat: number): (number, number)
	local scale = projection.studsPerRadian :: number
	local y0 = math.log(math.tan(math.pi / 4 + math.rad(projection.lat0) / 2))
	local x = scale * math.rad(lon - projection.lon0)
	local z = -scale * (math.log(math.tan(math.pi / 4 + math.rad(lat) / 2)) - y0)
	return x, z
end

--- Deniz adları: verilen noktada suyun üstüne sığmazsa çevresinde halka halka (yarım yazı boyu adımla) aranır, sonra
--- biraz küçültülür. Şehir simgesine değen yer seçilmez. Dünyanın dışı deniz sayılır.
function WorldPaint.seaLabels(grid: Grid, coarse: buffer, projection: any, stops: { Stop }): { Label }
	local cols, rows, cell = grid.cols, grid.rows, grid.cell
	local function water(x: number, z: number): boolean
		local c = math.floor((x - grid.minX) / cell)
		local r = math.floor((z - grid.minZ) / cell)
		if c < 0 or c >= cols or r < 0 or r >= rows then
			return true
		end
		return buffer.readu8(coarse, r * cols + c) == WorldPaint.SEA
	end
	local labels: { Label } = {}
	for _, sea in WorldPaint.SEAS do
		local x0, z0 = WorldPaint.project(projection, sea.lon, sea.lat)
		local a = math.rad(sea.angle)
		local ux, uz = math.cos(a), math.sin(a)
		local found: Label? = nil
		for _, factor in { 1, 0.88, 0.77 } do
			local h = sea.height * factor
			local w = h * SEA_CHAR * sea.letters
			for ring = 0, SEA_RINGS do
				local steps = if ring == 0 then 1 else SEA_STEPS
				for step = 0, steps - 1 do
					local turn = 2 * math.pi * step / steps
					local px = x0 + math.cos(turn) * ring * h * 0.5
					local pz = z0 + math.sin(turn) * ring * h * 0.5
					if
						penalty(stops, px, pz, ux, uz, w, h) == 0
						and fits(water, cell, px, pz, ux, uz, w * 1.06, h * 1.2, SEA_MISS)
					then
						found = {
							kind = "sea",
							x = px,
							z = pz,
							width = w,
							height = h,
							angle = sea.angle,
							spaced = false,
							nameTr = sea.name,
							nameEn = sea.name,
						}
						break
					end
				end
				if found then
					break
				end
			end
			if found then
				break
			end
		end
		if found then
			table.insert(labels, found)
		end
	end
	return labels
end

-- ---------------------------------------------------------------- nitelik metni

--- Satır başına bir yazı: tür|x|z|en|boy|açı|aralıklı|adTr|adEn (deniz: tür "s", ad Text.World.seas anahtarı).
function WorldPaint.encode(labels: { Label }): string
	local lines: { string } = {}
	for _, label in labels do
		table.insert(
			lines,
			string.format(
				"%s|%.1f|%.1f|%.1f|%.1f|%.1f|%d|%s|%s",
				if label.kind == "country" then "c" else "s",
				label.x,
				label.z,
				label.width,
				label.height,
				label.angle,
				if label.spaced then 1 else 0,
				label.nameTr,
				label.nameEn
			)
		)
	end
	return table.concat(lines, "\n")
end

function WorldPaint.decode(text: string): { Label }
	local labels: { Label } = {}
	for line in string.gmatch(text, "[^\n]+") do
		local fields = string.split(line, "|")
		if #fields < 9 then
			continue
		end
		local x, z = tonumber(fields[2]), tonumber(fields[3])
		local width, height, angle = tonumber(fields[4]), tonumber(fields[5]), tonumber(fields[6])
		if not (x and z and width and height and angle) or width <= 0 or height <= 0 then
			continue
		end
		table.insert(labels, {
			kind = if fields[1] == "c" then "country" else "sea",
			x = x,
			z = z,
			width = width,
			height = height,
			angle = angle,
			spaced = fields[7] == "1",
			nameTr = fields[8],
			nameEn = fields[9],
		})
	end
	return labels
end

return WorldPaint
