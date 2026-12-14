--!strict
-- Dünya haritasının boyası ve yazılarının yeri (saf; Roblox API'si yok, hiçbir şey require etmez: CI'da düz Luau ile
-- test edilir). Sunucuda World/WorldMap ve World/WorldLabels kullanır; istemci (Controllers/MapLabels) yalnız decode ile
-- yazı biçimini (upper, spaced) kullanır. Izgara: dünya özetinin kaba arazi ızgarası (16 stud; RegionLoader.coarseLand,
-- değer 0 deniz / göl, 1 bölgelere ait olmayan kara, 1 + order o bölgenin karası). Satır 0 kuzey, sütun 0 batı.
--   paint         : her kara hücresinin ülkesi (bölgelerin 8 stud'luk hücrelerinin çoğunluğu), göller, ülkelerin alanı,
--                   kutusu ve komşuları; bölgelere ait her ülkeye bir ton: komşu iki ülke hiç aynı tonda değil (büyükten
--                   küçüğe açgözlü boyama; başlangıç tonu ISO koduna göre, harita her açılışta aynı)
--   landKeys      : kara dikdörtgenlerinin anahtarı (bölge + ton): bir dikdörtgen bölge ya da ton sınırını aşmaz
--   shallow       : kıyı boyunca bir hücrelik sığlık bandı ve göller (kara da içinde: altında kalır, dikdörtgen az olur)
--   notches       : kıyı basamaklarını düzleyen dik üçgenler (köşegen boyunca birleşmiş "çentik" koşuları; wedgeFrame)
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

--- Sığlık: karanın 8 komşulu bir hücre genişletilmiş hâli ve göller (1; öteki 0).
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
				for dr = -1, 1 do
					local r = row + dr
					if r >= 0 and r < rows then
						for dc = -1, 1 do
							local c = column + dc
							if c >= 0 and c < cols then
								buffer.writeu8(out, r * cols + c, 1)
							end
						end
					end
				end
			end
		end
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
