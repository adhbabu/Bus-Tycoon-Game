--!strict
-- Hat demeti (saf modül; Roblox API'si yok, CI'da düz Luau ile test edilir): aynı yol parçasından geçen hatlar
-- ulaşım haritasındaki gibi yan yana paralel bantlar olarak çizilsin diye her hattın noktalarını yana kaydırır.
-- Güzergâhlar yol ağının düğümlerinden geçer: iki hat aynı yolu kullanıyorsa o bölümde ardışık nokta çiftleri
-- aynıdır (ters yönde de olabilir). Noktalar 0,01 stud'a yuvarlanarak anahtarlanır; her yol parçası (yönsüz uç
-- çifti) onu kullanan hatları toplar.
-- Şerit: parçada n hat varsa sağdan k. hat (0'dan) parçanın çerçeve yönünün soluna (k − (n − 1) / 2) × aralık
-- kayar (demet yolun ortasında kalır); parçayı çerçevenin tersine geçen hatta işaret döner.
-- Sıra: iki hat parçanın çerçeve yönünde birlikte ilerletilir; ayrıldıkları ilk köşede daha sola dönen solda durur
-- (biten hat düz gidiyor sayılır). İleride ayrılmıyorlarsa aynısı geriye doğru yapılır (geride sola dönen sağda
-- durur); orada da ayrılmıyorlarsa girdi sırası (önce gelen çerçevenin solunda). Bu sözlük sırası geçişlidir: bir
-- hat çifti birlikte geçtiği bütün parçalarda aynı yanda kalır, ayrılırken birbirini kesmez (iki ucu çelişiyorsa
-- kesişme kaçınılmazdır ve bölümün geri ucunda olur).
-- Çerçeve yönü: iki hat ardışık iki ortak parçayı birlikte geçiyorsa bu parçaların çerçevesi o hatlara göre aynı
-- yöndedir (eşlikli birlik-bul; çelişen bağ atlanır, önce gelen hat önceliklidir): "ileri" ortak bölüm boyunca
-- değişmez.
-- Köşe: gelen ve giden parçaların kaydırılmış çizgileri kesiştirilir (gönye). Kesişim uzak düşerse (neredeyse düz
-- devam ederken şerit değişimi ya da çok keskin dönüş) iki kaydırmanın ortalaması açıortay boyunca uygulanır:
-- ayrılan hat yerine yumuşakça kayar. Köşe noktası kaydırmanın MITER_LIMIT katından uzağa gitmez.
-- Bozuk girdi hata vermez: NaN / sonsuz noktalar yerinde kalır, üst üste noktalar aynı yere kayar, ikiden az
-- noktalı hat ve aynı parçadan iki kez geçen hat da işlenir; çıktı dizisi hep girdiyle aynı uzunluktadır.

--- Bir hattın demet hesabı için hazırlanmış güzergâhı (LineBundle.path).
export type Path = {
	flat: { number }, -- girdi dizisi (değiştirilmez)
	xs: { number }, -- köşeler: bozuk noktalar atılmış, üst üste noktalar birleştirilmiş
	zs: { number },
	keys: { string }, -- köşe anahtarı (0,01 stud'a yuvarlanmış konum)
	source: { number }, -- girdinin i. noktası → köşe sırası (0: bozuk nokta, yerinde kalır)
}

export type Line = {
	id: string,
	flat: { number }, -- düz XZ dizisi {x1, z1, x2, z2, ...}
}

-- Yol parçası (iki köşe anahtarı arası, yönsüz)
type Edge = {
	index: number,
	low: string, -- küçük uç anahtarı
	high: string,
	from: string, -- çerçevenin başladığı uç (çerçeve yönü: from → öbür uç)
	members: { number }, -- parçayı kullanan hatlar (girdi sırasıyla)
	at: { [number]: number }, -- hat → parçayı ilk geçtiği nokta sırası (j: j. köşeden j + 1. köşeye)
	lane: { [number]: number }, -- hat → çerçevenin soluna şerit (aralık birimi)
}

local QUANTUM = 100 -- köşe anahtarı: konum × 100 yuvarlanır (0,01 stud)
local MITER_LIMIT = 2 -- köşe noktası kaydırmanın en çok bu katı uzağa düşer (keskin dönüşte sivri uç olmasın)
local PARALLEL = 1e-3 -- iki parçanın dönüş sinüsü bundan küçükse paralel sayılır

local LineBundle = {}

local function finite(value: number): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function vertexKey(x: number, z: number): string
	-- "+ 0": -0 ile 0 aynı anahtarı versin
	return `{math.round(x * QUANTUM) + 0},{math.round(z * QUANTUM) + 0}`
end

-- (ux, uz) yönünden (wx, wz) yönüne dönüş açısı (radyan): sola artı. Sol normal: (dz, −dx) (yukarıdan bakınca;
-- -Z'ye giden için -X).
local function turn(ux: number, uz: number, wx: number, wz: number): number
	return math.atan2(wx * uz - wz * ux, wx * ux + wz * uz)
end

-- Köşeden köşeye birim yön; bozuksa (0, 0)
local function direction(path: Path, from: number, to: number): (number, number)
	local dx, dz = path.xs[to] - path.xs[from], path.zs[to] - path.zs[from]
	local length = math.sqrt(dx * dx + dz * dz)
	if not finite(length) or length <= 0 then
		return 0, 0
	end
	return dx / length, dz / length
end

-- Köşe noktası: gelen (ux, uz) ve giden (vx, vz) birim yönlü parçaların before / after kadar sola kaydırılmış
-- çizgilerinin kesişimi; kesişim uzaksa ortalama kaydırma açıortay boyunca. Sonuç bozuksa köşe yerinde kalır.
local function join(
	x: number,
	z: number,
	ux: number,
	uz: number,
	vx: number,
	vz: number,
	before: number,
	after: number
): (number, number)
	if before == 0 and after == 0 then
		return x, z
	end
	local limit = MITER_LIMIT * math.max(math.abs(before), math.abs(after))
	local sine = ux * vz - uz * vx
	if math.abs(sine) > PARALLEL then
		-- x + before · solGelen + t · u = x + after · solGiden + s · v
		local rx, rz = after * vz - before * uz, before * ux - after * vx
		local t = (rx * vz - rz * vx) / sine
		local mx, mz = before * uz + t * ux, t * uz - before * ux
		if mx * mx + mz * mz <= limit * limit then
			return x + mx, z + mz
		end
	end
	-- geri dönüşte (açıortay yok) iki kaydırmanın ortalaması
	local px, pz = x + (before * uz + after * vz) / 2, z - (before * ux + after * vx) / 2
	local bx, bz = uz + vz, -ux - vx -- iki sol normalin toplamı: açıortay
	local length = math.sqrt(bx * bx + bz * bz)
	if length > 1e-6 then
		local miter = math.max(-limit, math.min(limit, (before + after) / length))
		px, pz = x + bx / length * miter, z + bz / length * miter
	end
	if finite(px) and finite(pz) then
		return px, pz
	end
	return x, z
end

-- İki hat aynı köşeden (a'da ia., b'de ib. köşe) adım yönünde (sa / sb: +1 ya da −1) birlikte ilerler; ayrıldıkları
-- ilk köşede gelen yöne göre dönüşleri karşılaştırılır. 1: a daha solda, −1: b daha solda, 0: birlikte biterler.
-- Birlikte geçtikleri parçaların sırası (a'nınki, b'ninki) visited'a eklenir.
local function walk(a: Path, ia: number, sa: number, b: Path, ib: number, sb: number, visited: { number }): number
	local countA, countB = #a.keys, #b.keys
	for _ = 1, countA do
		local na, nb = ia + sa, ib + sb
		local endA = na < 1 or na > countA
		local endB = nb < 1 or nb > countB
		if endA and endB then
			return 0
		end
		if not endA and not endB and a.keys[na] == b.keys[nb] then
			table.insert(visited, math.min(ia, na))
			table.insert(visited, math.min(ib, nb))
			ia, ib = na, nb
		else
			local ux, uz = a.xs[ia] - a.xs[ia - sa], a.zs[ia] - a.zs[ia - sa]
			local turnA = if endA then 0 else turn(ux, uz, a.xs[na] - a.xs[ia], a.zs[na] - a.zs[ia])
			local turnB = if endB then 0 else turn(ux, uz, b.xs[nb] - b.xs[ib], b.zs[nb] - b.zs[ib])
			if turnA ~= turnB then
				return if turnA > turnB then 1 else -1
			end
			if endA ~= endB then
				return if endA then -1 else 1 -- aynı açıda biten hat, düz devam edenin sağında
			end
			return 0
		end
	end
	return 0
end

-- Hattın ardışık iki parçasını başka bir hat da art arda geçiyor mu (iki parça bir ortak bölümün içinde)
local function linked(first: Edge, second: Edge, line: number): boolean
	for _, other in first.members do
		local a, b = first.at[other], second.at[other]
		if other ~= line and b and math.abs(a - b) == 1 then
			return true
		end
	end
	return false
end

-- Parçaların çerçeve yönü (eşlikli birlik-bul): ortak bölüm boyunca çerçeve hatlara göre hep aynı yönde
local function orient(paths: { Path }, segments: { { Edge } }, list: { Edge })
	local parent: { number } = {}
	local flipped: { boolean } = {} -- çerçeve ebeveyninkine göre ters mi
	local size: { number } = {}
	for i = 1, #list do
		parent[i], flipped[i], size[i] = i, false, 1
	end
	local function find(start: number): (number, boolean)
		local node, flip = start, false
		while parent[node] ~= node do
			flip = flip ~= flipped[node]
			node = parent[node]
		end
		return node, flip
	end
	for line, row in segments do
		local keys = paths[line].keys
		for j = 1, #row - 1 do
			local first, second = row[j], row[j + 1]
			if first ~= second and #first.members > 1 and #second.members > 1 and linked(first, second, line) then
				local rootA, flipA = find(first.index)
				local rootB, flipB = find(second.index)
				if rootA ~= rootB then
					-- hat iki parçayı çerçeveye göre aynı yönde geçsin: çerçeve farkı = geçiş yönü farkı
					local differ = (keys[j] == first.low) ~= (keys[j + 1] == second.low)
					if size[rootA] < size[rootB] then
						rootA, rootB, flipA, flipB = rootB, rootA, flipB, flipA
					end
					parent[rootB] = rootA
					flipped[rootB] = differ ~= (flipA ~= flipB)
					size[rootA] += size[rootB]
				end
			end
		end
	end
	for _, edge in list do
		local _, flip = find(edge.index)
		edge.from = if flip then edge.high else edge.low
	end
end

--- Düz XZ dizisini demet hesabına hazırlar (bozuk noktalar atılır, üst üste noktalar birleşir; girdi değişmez).
function LineBundle.path(flat: { number }): Path
	local xs: { number } = {}
	local zs: { number } = {}
	local keys: { string } = {}
	local source: { number } = {}
	for i = 1, #flat // 2 do
		local x, z = flat[i * 2 - 1], flat[i * 2]
		if finite(x) and finite(z) then
			local key = vertexKey(x, z)
			local last = #keys
			if last == 0 or keys[last] ~= key then
				last += 1
				xs[last], zs[last], keys[last] = x, z, key
			end
			source[i] = last
		else
			source[i] = 0
		end
	end
	return { flat = flat, xs = xs, zs = zs, keys = keys, source = source }
end

--- Demetteki şeritler: her hattın her parçası için kendi gidiş yönünün soluna kaç aralık kayacağı (yalnız geçtiği
--- parçada 0). Liste sırası önceliktir (eşitlikte ve çerçeve bağı çelişince önce gelen kazanır). i. hattın dizisi
--- #köşe − 1 uzunlukta (j. eleman: j. köşeden j + 1. köşeye giden parça).
function LineBundle.lanes(paths: { Path }): { { number } }
	local edges: { [string]: Edge } = {}
	local list: { Edge } = {}
	local segments: { { Edge } } = {} -- hat → j. parçasının yol parçası
	for line, path in paths do
		local keys = path.keys
		local row: { Edge } = {}
		for j = 1, #keys - 1 do
			local a, b = keys[j], keys[j + 1]
			local low, high = a, b
			if b < a then
				low, high = b, a
			end
			local name = `{low}|{high}`
			local found = edges[name]
			local edge: Edge
			if found then
				edge = found
			else
				edge = { index = #list + 1, low = low, high = high, from = low, members = {}, at = {}, lane = {} }
				edges[name] = edge
				table.insert(list, edge)
			end
			if not edge.at[line] then
				edge.at[line] = j
				table.insert(edge.members, line)
			end
			row[j] = edge
		end
		segments[line] = row
	end
	orient(paths, segments, list)

	-- Çift karşılaştırması: bir ortak bölümün bütün parçalarında sonuç aynıdır; bölüm bir kez yürünür, çerçevesi
	-- aynı yöndeki parçaları için not edilir
	local count = #paths
	local memo: { [number]: boolean } = {}
	local function slot(edge: Edge, low: number, high: number): number
		return ((edge.index - 1) * count + low - 1) * count + high
	end
	-- low < high (girdi sırası): low, parçanın çerçevesine göre high'ın solunda mı
	local function decide(edge: Edge, low: number, high: number): boolean
		local a, b = paths[low], paths[high]
		local ja, jb = edge.at[low], edge.at[high]
		local sa = if a.keys[ja] == edge.from then 1 else -1
		local sb = if b.keys[jb] == edge.from then 1 else -1
		local visited: { number } = { ja, jb }
		local ahead = walk(a, if sa > 0 then ja + 1 else ja, sa, b, if sb > 0 then jb + 1 else jb, sb, visited)
		local behind = walk(a, if sa > 0 then ja else ja + 1, -sa, b, if sb > 0 then jb else jb + 1, -sb, visited)
		-- geride sola dönen, çerçeveye göre sağdadır
		local result = if ahead ~= 0 then ahead > 0 elseif behind ~= 0 then behind < 0 else true
		for k = 1, #visited, 2 do
			local ka, kb = visited[k], visited[k + 1]
			local other = segments[low][ka]
			local same = (a.keys[ka] == other.from) == (sa > 0)
			if same and other.at[low] == ka and other.at[high] == kb then
				memo[slot(other, low, high)] = result
			end
		end
		return result
	end
	local function leftOf(edge: Edge, x: number, y: number): boolean
		local low, high = math.min(x, y), math.max(x, y)
		local known: boolean? = memo[slot(edge, low, high)]
		local result: boolean
		if known == nil then
			result = decide(edge, low, high)
		else
			result = known
		end
		return if x == low then result else not result
	end

	for _, edge in list do
		local members = edge.members
		local size = #members
		if size > 1 then
			-- sağdan sola eklemeli sıralama: karşılaştırma bozuk girdide tutarsız olsa da hata vermez
			local order = table.clone(members)
			for i = 2, size do
				local line = order[i]
				local k = i - 1
				while k >= 1 and leftOf(edge, order[k], line) do
					order[k + 1] = order[k]
					k -= 1
				end
				order[k + 1] = line
			end
			for i, line in order do
				edge.lane[line] = i - 1 - (size - 1) / 2
			end
		end
	end

	local result: { { number } } = {}
	for line, row in segments do
		local keys = paths[line].keys
		local lanes: { number } = table.create(#row, 0)
		for j, edge in row do
			local lane = edge.lane[line]
			if lane and lane ~= 0 then
				lanes[j] = if keys[j] == edge.from then lane else -lane
			end
		end
		result[line] = lanes
	end
	return result
end

--- Şeritlerden biri sıfırdan farklı mı (hat bir demette mi).
function LineBundle.shifted(lanes: { number }): boolean
	for _, lane in lanes do
		if lane ~= 0 then
			return true
		end
	end
	return false
end

--- Hattın kaydırılmış noktaları: lanes (LineBundle.lanes'in bu hat için verdiği) × spacing (stud). Girdiyle aynı
--- uzunlukta yeni dizi; bozuk noktalar yerinde kalır, demette olmayan hat aynen döner.
function LineBundle.offset(path: Path, lanes: { number }, spacing: number): { number }
	local out = table.clone(path.flat)
	local count = #path.xs
	if count < 2 or #lanes < count - 1 or not finite(spacing) or spacing <= 0 or not LineBundle.shifted(lanes) then
		return out
	end
	local xs: { number } = table.create(count, 0)
	local zs: { number } = table.create(count, 0)
	for k = 1, count do
		local x, z = path.xs[k], path.zs[k]
		local before = if k > 1 then lanes[k - 1] * spacing else 0
		local after = if k < count then lanes[k] * spacing else 0
		if k == 1 then
			local vx, vz = direction(path, 1, 2)
			x, z = x + after * vz, z - after * vx
		elseif k == count then
			local ux, uz = direction(path, k - 1, k)
			x, z = x + before * uz, z - before * ux
		else
			local ux, uz = direction(path, k - 1, k)
			local vx, vz = direction(path, k, k + 1)
			x, z = join(x, z, ux, uz, vx, vz, before, after)
		end
		xs[k], zs[k] = x, z
	end
	for i, vertex in path.source do
		if vertex > 0 then
			out[i * 2 - 1], out[i * 2] = xs[vertex], zs[vertex]
		end
	end
	return out
end

--- Kısayol: hatların (liste sırası önceliktir) kaydırılmış noktaları, kimliğe göre. Her dizi girdisiyle aynı
--- uzunlukta; hiçbir parçayı paylaşmayan hat aynen döner.
function LineBundle.bundle(lines: { Line }, spacing: number): { [string]: { number } }
	local paths: { Path } = {}
	for i, line in lines do
		paths[i] = LineBundle.path(line.flat)
	end
	local lanes = LineBundle.lanes(paths)
	local result: { [string]: { number } } = {}
	for i, line in lines do
		result[line.id] = LineBundle.offset(paths[i], lanes[i], spacing)
	end
	return result
end

return LineBundle
