--!strict
-- Zemin: şehrin altındaki ve çevresindeki çimen, asfalt taban, ada kaldırımları, çevre yolunun dış kaldırımları
-- (garaj girişlerinde açıklık), şehir dışındaki ağaçlıklar ve uzak tepeler.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Parts = require(script.Parent.Parts)
local Props = require(script.Parent.Props)

local Ground = {}

local EDGE = CityLayout.HALF + CityLayout.ROAD / 2 -- asfaltın dış kenarı
local DRIVEWAY_HALF = 12 -- garaj bağlantı yolunun yarı genişliği

-- Şehir dışındaki küçük ağaçlıklar (garaj arsalarına ve sahile değmez)
local GROVES = {
	{ 470, -470 },
	{ -470, -470 },
	{ 425, 10 },
	{ -425, -10 },
	{ 470, 300 },
	{ -470, 300 },
	{ 0, -425 },
} :: { { number } }

-- Uzak tepeler: x, z, çap (yarıdan fazlası toprağa gömülü)
local HILLS = {
	{ -900, -900, 300 },
	{ -380, -1000, 260 },
	{ 250, -1010, 280 },
	{ 780, -930, 300 },
	{ 1010, -420, 260 },
	{ 1010, 160, 240 },
	{ -1010, -380, 260 },
	{ -1010, 200, 240 },
} :: { { number } }

-- Bir doğru boyunca [from, to] aralığını, garaj girişlerini boş bırakarak kaldırımla döşer.
local function outerStrip(folder: Folder, alongX: boolean, fixed: number, from: number, to: number, gaps: { number })
	table.sort(gaps)
	local width = Parts.SIDEWALK
	local y = Parts.CURB_Y / 2
	local function lay(a: number, b: number)
		if b - a < 0.5 then
			return
		end
		local mid = (a + b) / 2
		local size = if alongX
			then Vector3.new(b - a, Parts.CURB_Y, width)
			else Vector3.new(width, Parts.CURB_Y, b - a)
		local position = if alongX then Vector3.new(mid, y, fixed) else Vector3.new(fixed, y, mid)
		local strip = Parts.block(folder, size, CFrame.new(position), Palette.sidewalk)
		strip.Name = "OuterSidewalk"
	end
	local cursor = from
	for _, gap in gaps do
		lay(cursor, gap - DRIVEWAY_HALF)
		cursor = gap + DRIVEWAY_HALF
	end
	lay(cursor, to)
end

local function sidewalks(folder: Folder)
	-- adalar: kaldırım tabanı (içleri ada kurucuları döşer)
	for bi = 0, CityLayout.GRID - 1 do
		for bj = 0, CityLayout.GRID - 1 do
			local x, z = CityLayout.blockCenter(bi, bj)
			local size = Vector3.new(CityLayout.BLOCK, Parts.CURB_Y, CityLayout.BLOCK)
			local slab = Parts.block(folder, size, CFrame.new(x, Parts.CURB_Y / 2, z), Palette.sidewalk)
			slab.Name = "Sidewalk"
		end
	end

	-- çevre yolunun dışı: kuzey, doğu, batı (güneyde sahil yürüyüş yolu var)
	local north: { number } = {}
	local east: { number } = {}
	local west: { number } = {}
	for _, garage in CityLayout.GARAGES do
		local gx, gz = CityLayout.garageGate(garage)
		if garage.outZ < 0 then
			table.insert(north, gx)
		elseif garage.outX > 0 then
			table.insert(east, gz)
		elseif garage.outX < 0 then
			table.insert(west, gz)
		end
	end
	local outer = EDGE + Parts.SIDEWALK
	local middle = EDGE + Parts.SIDEWALK / 2
	outerStrip(folder, true, -middle, -outer, outer, north)
	outerStrip(folder, false, middle, -EDGE, EDGE, east)
	outerStrip(folder, false, -middle, -EDGE, EDGE, west)
end

local function nature(folder: Folder)
	local rng = Random.new(2024)
	-- uzak orman halkası (garajların ve kıyının dışında)
	for _ = 1, 70 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(640, 960)
		local x, z = math.cos(angle) * radius, math.sin(angle) * radius
		local scale = rng:NextNumber(1.1, 1.8)
		if z < CityLayout.SHORE_Z - 60 and math.abs(x) < 1000 and math.abs(z) < 1000 then
			Props.tree(folder, Vector3.new(x, CityLayout.GROUND_Y, z), scale, rng)
		end
	end
	for _, grove in GROVES do
		for _ = 1, 5 do
			local x = grove[1] + rng:NextNumber(-26, 26)
			local z = grove[2] + rng:NextNumber(-22, 22)
			Props.tree(folder, Vector3.new(x, CityLayout.GROUND_Y, z), rng:NextNumber(1.0, 1.5), rng)
		end
	end
	for _, hill in HILLS do
		local diameter = hill[3]
		local center = Vector3.new(hill[1], CityLayout.GROUND_Y - diameter * 0.35, hill[2])
		local part = Parts.ball(folder, center, diameter, Palette.hill)
		part.Name = "Hill"
	end
end

function Ground.build(city: Folder)
	local folder = Parts.folder(city, "Ground")

	-- çimen: şehrin çevresi, güneyde kumsalın başına kadar
	local north, south = -1024, EDGE + 20
	local grassSize = Vector3.new(2048, 2, south - north)
	local grass = Parts.block(folder, grassSize, CFrame.new(0, CityLayout.GROUND_Y - 1, (north + south) / 2), Palette.grass)
	grass.Name = "Grass"

	-- asfalt taban: bütün yol ızgarası tek parça; adalar kaldırımla üstüne oturur
	local asphaltHeight = CityLayout.ROAD_Y - CityLayout.GROUND_Y
	local asphaltSize = Vector3.new(EDGE * 2, asphaltHeight, EDGE * 2)
	local asphaltY = CityLayout.GROUND_Y + asphaltHeight / 2
	local asphalt = Parts.block(folder, asphaltSize, CFrame.new(0, asphaltY, 0), Palette.asphalt)
	asphalt.Name = "Asphalt"

	sidewalks(folder)
	nature(folder)
end

return Ground
