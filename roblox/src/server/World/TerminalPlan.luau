--!strict
-- Terminalin saf kuralları (Roblox'suz: tests/run.luau doğrudan dener; World/TerminalBuilding, World/Depots,
-- World/WorldDepots, Systems/World ve Lib/WorldApi kullanır):
--   · cephe stillerinin renk rolleri ("#RRGGBB") ve çatı biçimi: 1 Klasik bugünkü renkler (Shared/Models/Palette ile
--     aynı; vurgu rengi çatıda), 2 Modern serin açık cephe, düz çatı, ince koyu pencere bandı, 3 Tarihî sıcak taş /
--     tuğla cephe, kiremit çatı, kemer süsü (vurgu rengi saçak, kapı, bayrak ve kubbede)
--   · süslerin seçimi: katalog sırasında, tekrarsız, bilinmeyen anahtar atılır (Shared/TerminalCatalog anahtarları
--     parametre olarak verilir) ve "Decor" niteliğinin metni ("agaclar,cicekler")
--   · saat kulesi süsü: kulesi olmayan seviyelerde (1–3) ayrı küçük kule, kuleli seviyelerde (4–6) büyük süslü kadran
--   · park düzenleri: şehir garajı (4 sıra × 7 bölme, son sıranın sağ üç bölmesi yok; World/Depots) ve dünya haritası
--     terminali (2 sıra × 13 bölme, koçlar için; World/WorldDepots). Yerel çerçeve: u arsanın ortasından yola doğru,
--     v yan. İkisi de 25 yer verir, ön sıra (yola en yakın) önce, sıra içinde ortadaki bölmeler önce.

local TerminalPlan = {}

TerminalPlan.LEVELS = 6 -- bina seviyesi sayısı (Config.GARAGE_LEVELS ile aynı; denemeler denetler)
TerminalPlan.STYLE_COUNT = 3 -- Shared/TerminalCatalog.STYLES ile aynı
TerminalPlan.TOWER_LEVEL = 4 -- bu seviyeden binanın kendi saat kulesi var
TerminalPlan.SLOT_COUNT = 25

export type Roof = "accent" | "flat" | "tile"
export type ClockMode = "none" | "tower" | "face"
export type Slot = { u: number, v: number }

-- Renk rolleri. Klasik bugünkü Palette renkleridir (görünüm değişmez); öteki stiller yalnız boya ve süs çizgisini
-- değiştirir. "band": Modern'de pencere bandı, Tarihî'de tuğla şerit; "tile": Tarihî'nin kiremit çatısı.
TerminalPlan.ROLES = table.freeze({
	"shed", -- 1. seviye baraka
	"garage", -- 2. seviye atölye
	"office", -- 2. seviyenin ofisi
	"depot", -- 3. seviyenin hali
	"station", -- 4. seviyenin hali
	"terminal", -- 5. seviyenin hali
	"grand", -- 6. seviyenin hali
	"tower", -- saat kulesi gövdesi
	"trim", -- korniş, saçak, sütun
	"stone", -- kaide, kemer direği
	"paving", -- zemin, peron
	"edge", -- peron kenar çizgisi
	"glass",
	"glassBright",
	"metal", -- kapı, direk
	"wood", -- bank
	"woodDark", -- giriş kapısı, çan katı
	"window", -- pencere (gece istemci yakar)
	"cream", -- saat kadranı
	"ink", -- ibre, tabela
	"gold", -- tepe topları
	"shrub",
	"pump",
	"band",
	"tile",
} :: { string })

-- 1 · Klasik (Palette: wood, wall, walls[2], walls[8], walls[2], walls[5], trim, wall, …)
local KLASIK: { [string]: string } = {
	shed = "#B98552",
	garage = "#F7EBD0",
	office = "#F6C9A8",
	depot = "#EBD8B7",
	station = "#F6C9A8",
	terminal = "#F8E3A1",
	grand = "#FFF7E6",
	tower = "#F7EBD0",
	trim = "#FFF7E6",
	stone = "#D9CBB0",
	paving = "#EADBB9",
	edge = "#F4C548",
	glass = "#8DB6C7",
	glassBright = "#BFE3EE",
	metal = "#4A4448",
	wood = "#B98552",
	woodDark = "#8A5A3C",
	window = "#F7D08A",
	cream = "#FFF3D6",
	ink = "#3A2A1E",
	gold = "#F4B63E",
	shrub = "#84B65F",
	pump = "#D46A4C",
	band = "#FFF7E6",
	tile = "#D46A4C",
}

-- 2 · Modern: serin açık gri / gök cephe, beyaz korniş, beton kaide, koyu arduvaz pencere bandı
local MODERN: { [string]: string } = {
	shed = "#CBD3DA",
	garage = "#EEF2F5",
	office = "#D6E3EC",
	depot = "#E4EAEF",
	station = "#E8EEF3",
	terminal = "#DDE7EF",
	grand = "#F3F6F8",
	tower = "#E6ECF1",
	trim = "#FAFCFD",
	stone = "#C5CCD3",
	paving = "#E1E5E8",
	edge = "#F2C94C",
	glass = "#93AEBF",
	glassBright = "#C6DAE5",
	metal = "#3E4650",
	wood = "#8E99A3",
	woodDark = "#4F5964",
	window = "#56636F",
	cream = "#F7F9FA",
	ink = "#2E343B",
	gold = "#C9D3DC",
	shrub = "#7FB27A",
	pump = "#5C8DB8",
	band = "#4E5A66",
	tile = "#B8C2CB",
}

-- 3 · Tarihî: sıcak kum taşı ve tuğla, bronz kapı, kiremit çatı
local TARIHI: { [string]: string } = {
	shed = "#C69466",
	garage = "#EBD2AC",
	office = "#E3B08A",
	depot = "#E7CBA0",
	station = "#E9C49A",
	terminal = "#EDD3A6",
	grand = "#F1E0C2",
	tower = "#E6C9A0",
	trim = "#F5E8CF",
	stone = "#CFB088",
	paving = "#E4CDA4",
	edge = "#E3B45A",
	glass = "#8EADB5",
	glassBright = "#BED5D6",
	metal = "#5B4636",
	wood = "#A8784C",
	woodDark = "#784C30",
	window = "#F3CA84",
	cream = "#FBEFD4",
	ink = "#3A2A1E",
	gold = "#DFA647",
	shrub = "#7DAA58",
	pump = "#B5543C",
	band = "#C7876A",
	tile = "#CC6A4E",
}

TerminalPlan.STYLE_COLORS = table.freeze({
	table.freeze(KLASIK),
	table.freeze(MODERN),
	table.freeze(TARIHI),
})

local ROOFS: { Roof } = { "accent", "flat", "tile" }

--- Kayıttaki stil numarası 1..STYLE_COUNT aralığında; değilse 1 (Klasik). (TerminalCatalog.style ile aynı kural.)
function TerminalPlan.styleOf(value: any): number
	if typeof(value) ~= "number" or value ~= value then
		return 1
	end
	local style = math.floor(value)
	return if style >= 1 and style <= TerminalPlan.STYLE_COUNT then style else 1
end

--- Bina seviyesi 1..LEVELS aralığında (NaN ve sayı olmayan → 1).
function TerminalPlan.levelOf(value: any): number
	if typeof(value) ~= "number" or value ~= value then
		return 1
	end
	return math.clamp(math.floor(value), 1, TerminalPlan.LEVELS)
end

--- Stilin renk rolleri ("#RRGGBB").
function TerminalPlan.colors(style: number): { [string]: string }
	return TerminalPlan.STYLE_COLORS[TerminalPlan.styleOf(style)]
end

--- Stilin çatı biçimi: "accent" (vurgu renginde eğimli çatı), "flat" (düz çatı, vurgu renginde), "tile" (kiremit).
function TerminalPlan.roofOf(style: number): Roof
	return ROOFS[TerminalPlan.styleOf(style)]
end

--- Süs listesi: yalnız `known` içindeki anahtarlar, `known` sırasında ve tekrarsız. Tablo olmayan giriş boş liste.
function TerminalPlan.normalizeDecor(decor: any, known: { string }): { string }
	local wanted: { [string]: boolean } = {}
	if typeof(decor) == "table" then
		for _, key in decor :: { any } do
			if typeof(key) == "string" then
				wanted[key] = true
			end
		end
	end
	local list: { string } = {}
	for _, key in known do
		if wanted[key] then
			table.insert(list, key)
		end
	end
	return list
end

--- "Decor" niteliğinin metni: anahtarlar virgülle ("" süs yoksa).
function TerminalPlan.encodeDecor(decor: { string }): string
	return table.concat(decor, ",")
end

--- Süs listede mi?
function TerminalPlan.has(decor: { string }, key: string): boolean
	return table.find(decor, key) ~= nil
end

--- Saat kulesi süsünün bu seviyedeki biçimi: süs yoksa "none"; kulesiz seviyede (1–3) ayrı küçük kule ("tower");
--- binanın kendi kulesi varsa (4–6) kule biraz yükselir ve büyük süslü kadran alır ("face").
function TerminalPlan.clockMode(level: number, decor: { string }): ClockMode
	if not TerminalPlan.has(decor, "saatkulesi") then
		return "none"
	end
	return if TerminalPlan.levelOf(level) >= TerminalPlan.TOWER_LEVEL then "face" else "tower"
end

--- Binanın ve süslerin yapısını belirleyen imza (renk hariç): aynıysa yeniden kurulmaz.
function TerminalPlan.signature(level: number, style: number, decor: { string }): string
	return `{TerminalPlan.levelOf(level)}|{TerminalPlan.styleOf(style)}|{TerminalPlan.encodeDecor(decor)}`
end

-- ---------------------------------------------------------------- park düzenleri

-- Şehir garajı (arsa yol boyunca 32 × içeri 46): 4 sıra × 7 bölme (4,3 × 10), son sıranın sağ üç bölmesinde bina
TerminalPlan.CITY = table.freeze({
	bays = 7,
	rows = 4,
	bayPitch = 4.3,
	rowPitch = 10,
	frontEdge = 21.5, -- ön sıranın yola bakan kenarı
})
local CITY_ORDER: { number } = { 0, -1, 1, -2, 2, -3, 3 }
local CITY_LAST: { number } = { 0, -1, -2, -3 }

-- Dünya terminali: 2 sıra × 13 bölme (7 × 36; en geniş koç 3,6 × 1,4 = 5,04, en uzun 24 × 1,4 = 33,6). Ön sıra arsa
-- merkezinde: burun 16,8 stud önde, kapı (Systems/BusSim GATE_DISTANCE) 23 stud önde.
TerminalPlan.WORLD = table.freeze({
	columns = 13,
	rows = 2,
	columnPitch = 7,
	rowPitch = 36,
	frontU = 0,
	coachLength = 33.6,
	coachWidth = 5.04,
	coachHeight = 8, -- en yüksek koç (iki katlı) ≈ 7,8
	gate = 23,
})
local WORLD_ORDER: { number } = { 0, -1, 1, -2, 2, -3, 3, -4, 4, -5, 5, -6, 6 }

--- Şehir garajının 25 park yeri (u, v): ön sıradan başlar, sıra içinde ortadaki bölmeler önce.
function TerminalPlan.citySlots(): { Slot }
	local plan = TerminalPlan.CITY
	local slots: { Slot } = {}
	for row = 0, plan.rows - 1 do
		local u = plan.frontEdge - (row + 0.5) * plan.rowPitch
		local order: { number } = if row == plan.rows - 1 then CITY_LAST else CITY_ORDER
		for _, bay in order do
			if #slots < TerminalPlan.SLOT_COUNT then
				table.insert(slots, { u = u, v = bay * plan.bayPitch })
			end
		end
	end
	return slots
end

--- Dünya terminalinin 25 park yeri (u, v): ön sıra 13, arka sıra 12 (en sağdaki bölme boş kalır).
function TerminalPlan.worldSlots(): { Slot }
	local plan = TerminalPlan.WORLD
	local slots: { Slot } = {}
	for row = 0, plan.rows - 1 do
		local u = plan.frontU - row * plan.rowPitch
		for _, column in WORLD_ORDER do
			if #slots < TerminalPlan.SLOT_COUNT then
				table.insert(slots, { u = u, v = column * plan.columnPitch })
			end
		end
	end
	return slots
end

--- Haritanın park düzeni: dünya haritasında (City.IS_WORLD) terminal, şehirde garaj.
function TerminalPlan.slots(world: boolean): { Slot }
	return if world then TerminalPlan.worldSlots() else TerminalPlan.citySlots()
end

--- Park yerlerinin dünya konumu (x, z): arsa merkezi (plotX, plotZ), yola doğru yön (dirX, dirZ; birim olmayabilir,
--- sıfırsa kuzey). u yola doğru, v sağa: (−uz, ux). World/Depots ve World/WorldDepots aynı yerleri CFrame ile verir;
--- Systems/World ve Lib/WorldApi yedekleri bunu kullanır.
function TerminalPlan.slotPositions(
	plotX: number,
	plotZ: number,
	dirX: number,
	dirZ: number,
	world: boolean
): { { x: number, z: number } }
	local length = math.sqrt(dirX * dirX + dirZ * dirZ)
	local ux, uz = 0, -1
	if length > 1e-3 then
		ux, uz = dirX / length, dirZ / length
	end
	local positions: { { x: number, z: number } } = {}
	for _, slot in TerminalPlan.slots(world) do
		table.insert(positions, { x = plotX + ux * slot.u - uz * slot.v, z = plotZ + uz * slot.u + ux * slot.v })
	end
	return positions
end

return table.freeze(TerminalPlan)
