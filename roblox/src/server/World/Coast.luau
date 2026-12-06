--!strict
-- Güney sahili: sahil yolunun güneyinde yürüyüş yolu (lambalar, banklar, alçak duvar), kumsal (şemsiyeler),
-- kıyıdan aşağı inen kum eğimi, yarı saydam deniz ve deniz tabanı, iskele, yanaşmış küçük vapur ve deniz feneri.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Parts = require(script.Parent.Parts)
local Props = require(script.Parent.Props)

local Coast = {}

local EDGE = CityLayout.HALF + CityLayout.ROAD / 2 -- sahil yolunun güney kenarı
local PROMENADE_END = EDGE + 20 -- yürüyüş yolunun denize bakan kenarı
local OUTER = EDGE + Parts.SIDEWALK -- yürüyüş yolunun doğu / batı ucu
local SAND_TOP = CityLayout.GROUND_Y + 0.15
local SEA_TOP = CityLayout.GROUND_Y - 1.0
local SLOPE_START = CityLayout.SHORE_Z - 4 -- kum eğimi buradan başlar; su çizgisi yaklaşık SHORE_Z
local WORLD = 2048 -- en büyük parça boyu

local function promenade(folder: Folder)
	local width = PROMENADE_END - EDGE
	local walk = Parts.block(
		folder,
		Vector3.new(OUTER * 2, Parts.CURB_Y, width),
		CFrame.new(0, Parts.CURB_Y / 2, (EDGE + PROMENADE_END) / 2),
		Palette.paving
	)
	walk.Name = "Promenade"
	-- denize bakan alçak duvar (iskele girişinde açıklık)
	local wallZ = PROMENADE_END - 0.4
	for _, s in { -1, 1 } do
		local from, to = Parts.PIER_X + s * 6, s * OUTER
		local length = math.abs(to - from)
		local cframe = CFrame.new((from + to) / 2, Parts.CURB_Y + 0.6, wallZ)
		Parts.block(folder, Vector3.new(length, 1.2, 0.8), cframe, Palette.stone)
	end
	-- lambalar ve denize bakan banklar
	for k = 0, 11 do
		local x = -OUTER + 42 + k * 60
		Props.postLamp(folder, Vector3.new(x, Parts.CURB_Y, PROMENADE_END - 2.5))
	end
	for _, x in { -300, -240, -180, -120, -60, 60, 120, 180, 240, 300 } do
		local seat = Vector3.new(x, Parts.CURB_Y, PROMENADE_END - 5)
		Props.bench(folder, CFrame.lookAt(seat, seat + Vector3.new(0, 0, 1)))
	end
end

local function beach(folder: Folder)
	local sandDepth = SLOPE_START - PROMENADE_END
	local sandCFrame = CFrame.new(0, SAND_TOP - 0.5, (PROMENADE_END + SLOPE_START) / 2)
	local sand = Parts.block(folder, Vector3.new(WORLD, 1, sandDepth), sandCFrame, Palette.sand)
	sand.Name = "Sand"
	-- kıyı eğimi: üst kenar karada, alt kenar deniz tabanında (eğik yüz güneye bakar)
	local slopeDepth, bottom = 30, CityLayout.GROUND_Y - 8
	local slopeHeight = SAND_TOP - bottom
	local slopeCFrame = CFrame.new(0, (SAND_TOP + bottom) / 2, SLOPE_START + slopeDepth / 2)
		* CFrame.Angles(0, math.pi, 0)
	local slope = Parts.wedge(folder, Vector3.new(WORLD, slopeHeight, slopeDepth), slopeCFrame, Palette.sandWet)
	slope.Name = "Shore"

	local rng = Random.new(5)
	for _, x in { -300, -220, -150, -90, 90, 160, 230, 310 } do
		local base = Vector3.new(x + rng:NextNumber(-6, 6), SAND_TOP, PROMENADE_END + rng:NextNumber(10, 24))
		Props.umbrella(folder, base, Parts.pick(rng, Palette.awnings), Parts.pick(rng, Palette.flowers))
	end
end

local function sea(folder: Folder)
	local far = SLOPE_START + 1600
	local depth = far - SLOPE_START
	local water = Parts.block(
		folder,
		Vector3.new(WORLD, 1, depth),
		CFrame.new(0, SEA_TOP - 0.5, (SLOPE_START + far) / 2),
		Palette.sea,
		"soft"
	)
	water.Name = "Sea"
	water.Transparency = 0.25
	water.Reflectance = 0.05
	water.CastShadow = false
	-- deniz tabanı: kıyıda açık, açıkta koyu
	local shallowFrom, shallowTo = SLOPE_START + 24, SLOPE_START + 160
	local shallow = CFrame.new(0, CityLayout.GROUND_Y - 6.5, (shallowFrom + shallowTo) / 2)
	Parts.block(folder, Vector3.new(WORLD, 1, shallowTo - shallowFrom), shallow, Palette.seabedShallow)
	local deep = CFrame.new(0, CityLayout.GROUND_Y - 14.5, (shallowTo + far) / 2)
	Parts.block(folder, Vector3.new(WORLD, 1, far - shallowTo), deep, Palette.seabed)
end

local function pier(folder: Folder): number
	local x = Parts.PIER_X
	local from, to = PROMENADE_END, PROMENADE_END + 120
	local deckY = Parts.CURB_Y - 0.3
	local length = to - from
	local deck = Parts.block(folder, Vector3.new(10, 0.6, length), CFrame.new(x, deckY, (from + to) / 2), Palette.wood)
	deck.Name = "Pier"
	local headZ = to + 4
	Parts.block(folder, Vector3.new(24, 0.6, 16), CFrame.new(x, deckY + 0.05, headZ), Palette.wood)
	for _, s in { -1, 1 } do
		Parts.block(
			folder,
			Vector3.new(0.3, 1.0, length - 4),
			CFrame.new(x + s * 4.85, Parts.CURB_Y + 0.5, (from + to) / 2 - 2),
			Palette.woodDark
		)
	end
	-- ayaklar
	local postBottom = CityLayout.GROUND_Y - 9
	for z = from + 16, to, 20 do
		for _, s in { -1, 1 } do
			Parts.column(folder, Vector3.new(x + s * 4.6, postBottom, z), 9.2, 0.9, Palette.woodDark)
		end
	end
	for _, offset in { { -11, -6 }, { 11, -6 }, { -11, 6 }, { 11, 6 } } do
		Parts.column(folder, Vector3.new(x + offset[1], postBottom, headZ + offset[2]), 9.2, 0.9, Palette.woodDark)
	end
	-- iskele başında lambalar ve babalar
	for _, s in { -1, 1 } do
		Props.postLamp(folder, Vector3.new(x + s * 10, Parts.CURB_Y + 0.05, headZ + 5))
		Parts.column(folder, Vector3.new(x + s * 10.5, Parts.CURB_Y + 0.05, headZ - 5), 1.0, 0.9, Palette.ink)
	end
	return headZ
end

-- Küçük yolcu vapuru (özgün tasarım): krem gövde, kiremit şerit, iki katlı köşk, baca. Baş güneye (+Z).
local function ferry(folder: Folder, x: number, z: number)
	local model = Parts.model(folder, "Ferry")
	Parts.block(model, Vector3.new(12, 3.4, 30), CFrame.new(x, -1.0, z - 3), Palette.trim, "soft")
	-- baş: ters çevrilmiş kama (güverte öne uzar, alt kenar öne doğru yükselir)
	local bow = CFrame.new(x, -1.0, z + 15) * CFrame.Angles(0, math.pi, 0) * CFrame.Angles(0, 0, math.pi)
	Parts.wedge(model, Vector3.new(12, 3.4, 6), bow, Palette.trim, "soft")
	Parts.block(model, Vector3.new(12.2, 0.5, 30.2), CFrame.new(x, 0.1, z - 3), Palette.terracotta, "decor")
	Parts.block(model, Vector3.new(11.4, 0.3, 33), CFrame.new(x, 0.85, z - 1.5), Palette.teal, "soft")
	-- alt köşk ve pencereleri
	Parts.block(model, Vector3.new(9, 3.2, 15), CFrame.new(x, 2.6, z - 5), Palette.wall, "soft")
	for _, s in { -1, 1 } do
		Parts.window(model, Vector3.new(0.2, 1.3, 13), CFrame.new(x + s * 4.55, 2.9, z - 5))
		Parts.block(model, Vector3.new(0.2, 0.8, 26), CFrame.new(x + s * 5.6, 1.4, z - 2), Palette.trim, "decor")
		Parts.cylinder(model, 0.3, 1.4, CFrame.new(x + s * 4.7, 2.0, z + 1), Palette.orange, "decor")
	end
	Parts.window(model, Vector3.new(7, 1.2, 0.2), CFrame.new(x, 2.9, z + 2.55))
	Parts.block(model, Vector3.new(9.6, 0.4, 15.6), CFrame.new(x, 4.4, z - 5), Palette.terracotta, "soft")
	-- kaptan köşkü
	Parts.block(model, Vector3.new(7, 2.6, 6), CFrame.new(x, 5.5, z - 1), Palette.wall, "soft")
	Parts.window(model, Vector3.new(6, 1, 0.2), CFrame.new(x, 5.7, z + 2.05))
	Parts.block(model, Vector3.new(7.6, 0.4, 6.6), CFrame.new(x, 7.0, z - 1), Palette.terracotta, "soft")
	-- baca, direk, flama
	Parts.column(model, Vector3.new(x, 4.6, z - 10), 4, 2.2, Palette.terracotta, "soft")
	Parts.column(model, Vector3.new(x, 8.6, z - 10), 0.8, 2.3, Palette.ink, "soft")
	Parts.column(model, Vector3.new(x, 7.2, z - 1), 4, 0.25, Palette.ink, "decor")
	Parts.block(model, Vector3.new(0.1, 1.2, 2), CFrame.new(x, 10.4, z - 2), Palette.taillight, "decor")
end

-- Kayalık adacıkta deniz feneri (fener küresi hep hafif parlar; gece ışığı yanar)
local function lighthouse(folder: Folder, x: number, z: number)
	local model = Parts.model(folder, "Lighthouse")
	Parts.ball(model, Vector3.new(x, -4, z), 26, Palette.rock)
	Parts.ball(model, Vector3.new(x + 10, -3, z - 10), 18, Palette.rock)
	Parts.ball(model, Vector3.new(x - 10, -5, z + 12), 16, Palette.rock)
	local base = Vector3.new(x, 5, z)
	Parts.column(model, base, 20, 5, Palette.wall)
	for _, y in { 5, 13 } do
		Parts.column(model, base + Vector3.new(0, y, 0), 2.5, 5.3, Palette.terracotta, "soft")
	end
	Parts.column(model, base + Vector3.new(0, 20, 0), 0.6, 6.4, Palette.ink, "soft")
	local lantern = Parts.column(model, base + Vector3.new(0, 20.6, 0), 3, 4, Palette.glassBright, "soft")
	lantern.Material = Enum.Material.Glass
	lantern.Transparency = 0.4
	local lamp = Parts.ball(model, base + Vector3.new(0, 22.1, 0), 2.2, Palette.gold, "decor")
	lamp.Material = Enum.Material.Neon
	Parts.light(lamp, 40, 2)
	Parts.column(model, base + Vector3.new(0, 23.6, 0), 1, 4.8, Palette.terracotta, "soft")
	Parts.ball(model, base + Vector3.new(0, 25.2, 0), 1.2, Palette.gold, "decor")
end

function Coast.build(city: Folder)
	local folder = Parts.folder(city, "Coast")
	promenade(folder)
	beach(folder)
	sea(folder)
	local headZ = pier(folder)
	ferry(folder, Parts.PIER_X + 20, headZ)
	lighthouse(folder, 230, CityLayout.SHORE_Z + 180)
end

return Coast
