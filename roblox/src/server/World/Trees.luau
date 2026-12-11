--!strict
-- Ağaçlar: parklara, korulara ve çimenlere serpilmiş düşük poligon ağaçlar (workspace.City.Trees altında düz
-- parçalar, "Tree"). Parkta ve çimende bir ya da iki yeşil top; koruda iri taç kümeleri ve basamaklı çamlar.
-- Gövde yok: kuş bakışı yalnız taçlar ve gölgeleri görünür. Yola, suya, yapılaşmış hücrelere, duraklara,
-- garajlara ve simgelere ağaç dikilmez.
--
-- Bütçe kesindir: en çok 3 000 parça. Önce bütün adaylar sayılır (16 studluk karo başına bir nokta), sonra her
-- biri arazi sınıfının ağırlığıyla orantılı olasılıkla dikilir: ağaçlar tarama sırasıyla haritanın bir ucunda
-- yığılmaz, bütün yeşil alanlara dağılır. Zarlar tohumludur: her sunucuda aynı ağaçlar çıkar.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Style = require(ReplicatedStorage.Shared.Style)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Depots = require(script.Parent.Depots)
local Landmarks = require(script.Parent.Landmarks)
local Parts = require(script.Parent.Parts)
local Roads = require(script.Parent.Roads)
local Stops = require(script.Parent.Stops)

local Trees = {}

local BUDGET = 3000 -- en çok parça
local TARGET = 2750 -- beklenen parça sayısı (bütçenin altında pay bırakır)
local TILE = 16 -- karo kenarı (stud): karo başına bir aday nokta
local GRASS, PARK, WOOD = 2, 3, 4 -- arazi sınıfları
local WEIGHTS = { [GRASS] = 0.12, [PARK] = 1, [WOOD] = 0.4 } -- sınıfın dikilme olasılığının çarpanı
local BUILT_LIMIT = 2 -- çevredeki 3 × 3 hücrenin yoğunluk toplamı bunu aşarsa orası yapılaşmıştır
local SIDES = { -1, 1 }
local BALL = Enum.PartType.Ball
local CYLINDER = Enum.PartType.Cylinder
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)

-- Gece yeşilleri: park ve çimen, sonbahar dokunuşu (koyu kehribar), koru ve çam. Çift taçlı park ağaçlarının bir
-- kısmında küçük taç yerine neon bir park lambası yanar (parça sayısı aynı).
local GREENS = { Style.map.tree, Style.map.treeDark, Parts.hex("#2A6B45"), Parts.hex("#1B4F3A") }
local AUTUMN = Parts.hex("#8C5A2B")
local WOODS = { Parts.hex("#1A4A33"), Parts.hex("#1F553A"), Parts.hex("#174230"), Parts.hex("#225C40") }
local PINES = { Parts.hex("#143D2E"), Parts.hex("#18452F"), Parts.hex("#1C4C36") }
local LAMP_SHARE = 0.35 -- çift taçlı park ağaçlarının bu kadarında ikinci taç yerine lamba
local LAMP_SIZE = 1.1
local LAMP_HEIGHT = 2.6

type Spot = {
	x: number,
	z: number,
	kind: number, -- arazi sınıfı
	form: number, -- 0 tek top, 1 çift top, 2 çam
	size: number, -- taç çapı
	parts: number,
	weight: number, -- dikilme olasılığının çarpanı
	roll: number, -- dikilme zarı
	seed: number, -- görünüm tohumu
}

-- Taç (yarıçapı radius) yola, suya, yapıya, durağa, garaja ya da simgeye değmiyor mu
local function clear(cells: buffer, x: number, z: number, radius: number): boolean
	if Roads.isRoad(x, z, radius + 0.5) then
		return false
	end
	for _, side in SIDES do
		local east = CityStore.classAt(x + side * radius, z)
		local south = CityStore.classAt(x, z + side * radius)
		if east == CityStore.WATER or south == CityStore.WATER then
			return false
		end
	end
	if Stops.near(x, z, radius + 3.5) or Landmarks.near(x, z, radius + 1) or Depots.inPlot(x, z, radius + 1) then
		return false
	end
	local column, row = CityStore.cellAt(x, z)
	if not column or not row then
		return false
	end
	local built = 0
	for r = math.max(row - 1, 0), math.min(row + 1, City.ROWS - 1) do
		for c = math.max(column - 1, 0), math.min(column + 1, City.COLS - 1) do
			built += buffer.readu8(cells, r * City.COLS + c) % 4
		end
	end
	return built <= BUILT_LIMIT
end

-- Birinci geçiş: her karoda rastgele bir nokta; yeşil alana düşen ve yeri boş olanlar aday olur
local function survey(): { Spot }
	local cells = CityStore.buildings()
	local rng = Parts.rng(9107)
	local pace = Parts.pacer(64)
	local spots: { Spot } = {}
	for tileRow = 0, math.ceil((City.MAX_Z - City.MIN_Z) / TILE) - 1 do
		for tileColumn = 0, math.ceil((City.MAX_X - City.MIN_X) / TILE) - 1 do
			-- zarlar her karoda aynı sayıda atılır
			local x = City.MIN_X + (tileColumn + rng()) * TILE
			local z = City.MIN_Z + (tileRow + rng()) * TILE
			local roll, shape, scale, seed = rng(), rng(), rng(), rng()
			local kind = CityStore.classAt(x, z)
			local weight = WEIGHTS[kind]
			if weight then
				local form, parts, size = 0, 1, 2.6 + scale * 1.4
				if kind == WOOD then
					size = 5.5 + scale * 4
					if shape < 0.25 then
						form, parts, size = 2, 2, 4.5 + scale * 2.5
					elseif shape < 0.5 then
						form, parts = 1, 2
					end
				elseif kind == PARK then
					size = 3 + scale * 1.6
					if shape >= 0.65 then
						form, parts = 1, 2
					end
				end
				if clear(cells, x, z, size * (if form == 1 then 0.75 else 0.5)) then
					local spot: Spot = {
						x = x,
						z = z,
						kind = kind,
						form = form,
						size = size,
						parts = parts,
						weight = weight,
						roll = roll,
						seed = math.floor(seed * 1000000),
					}
					table.insert(spots, spot)
				end
			end
			pace()
		end
	end
	return spots
end

local function colour(list: { Color3 }, rng: () -> number): Color3
	return list[1 + math.floor(rng() * #list)]
end

-- Yuvarlak taç: ortası çapın üçte biri kadar yukarıda, altı zemine gömülü
local function crown(folder: Folder, x: number, z: number, size: number, color: Color3)
	local cframe = CFrame.new(x, City.GROUND_Y + size * 0.3, z)
	Parts.shadow(Parts.shaped(folder, "Tree", Vector3.new(size, size, size), cframe, color, BALL))
end

-- Çamın bir basamağı: tabanı zeminden y yukarıda duran dik silindir
local function tier(folder: Folder, x: number, y: number, z: number, dia: number, height: number, color: Color3)
	local cframe = CFrame.new(x, City.GROUND_Y + y + height / 2, z) * UPRIGHT
	Parts.shadow(Parts.shaped(folder, "Tree", Vector3.new(height, dia, dia), cframe, color, CYLINDER))
end

local function plant(folder: Folder, spot: Spot, rng: () -> number)
	local size = spot.size
	if spot.form == 2 then
		-- çam: iki basamaklı külah
		local color = colour(PINES, rng)
		tier(folder, spot.x, 0, spot.z, size, size * 0.55, color)
		tier(folder, spot.x, size * 0.55, spot.z, size * 0.55, size * 0.5, color)
		return
	end
	local greens = if spot.kind == WOOD then WOODS else GREENS
	local autumn = spot.kind ~= WOOD and rng() < 0.06
	crown(folder, spot.x, spot.z, size, if autumn then AUTUMN else colour(greens, rng))
	if spot.form == 1 then
		local angle = rng() * 2 * math.pi
		local small = size * (0.6 + rng() * 0.2)
		local reach = size * 0.5
		local x, z = spot.x + math.cos(angle) * reach, spot.z + math.sin(angle) * reach
		if spot.kind ~= WOOD and rng() < LAMP_SHARE then
			-- park lambası: ağacın yanında havada sıcak neon küre (gece parlaması parka ışık saçar)
			local lamp = CFrame.new(x, City.GROUND_Y + LAMP_HEIGHT, z)
			local size3 = Vector3.new(LAMP_SIZE, LAMP_SIZE, LAMP_SIZE)
			Parts.shaped(folder, "Lamp", size3, lamp, Style.neon.lamp, BALL, Enum.Material.Neon)
			return
		end
		crown(folder, x, z, small, colour(greens, rng))
	end
end

--- Ağaçları `parent` altındaki Trees klasörüne diker.
function Trees.build(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Trees"
	local spots = survey()

	-- dikilme oranı: beklenen parça sayısı hedefi tutsun (olasılık 1'i aşamadığı için birkaç adımda düzeltilir)
	local keep = 1
	for _ = 1, 4 do
		local expected = 0
		for _, spot in spots do
			expected += math.min(1, keep * spot.weight) * spot.parts
		end
		if expected > 0 then
			keep *= TARGET / expected
		end
	end

	-- ikinci geçiş: zarı tutan adaylar dikilir; bütçe dolarsa durulur
	local count = 0
	local pace = Parts.pacer(8)
	for _, spot in spots do
		if spot.roll < keep * spot.weight then
			if count + spot.parts > BUDGET then
				break
			end
			plant(folder, spot, Parts.rng(spot.seed))
			count += spot.parts
			pace()
		end
	end
	folder:SetAttribute("PartCount", count)
	folder.Parent = parent
end

return Trees
