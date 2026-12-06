--!strict
-- Yol üstü: kesikli orta çizgiler, birkaç yaya geçidi (meydan çevresi ve sahil) ve yol lambaları (her yol
-- parçasına bir tane, kaldırımda, kavşak dışında; taraf parçadan parçaya değişir).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Parts = require(script.Parent.Parts)
local Props = require(script.Parent.Props)

local Roads = {}

local DASH = 8
local DASH_GAP = 6
local DASH_MARGIN = 24 -- kavşak ortasından ilk çizginin başına
local MARK_Y = CityLayout.ROAD_Y + 0.025
local CROSS_NEAR = CityLayout.ROAD / 2 + 4 -- yaya geçidinin kavşak ortasına uzaklığı

type Crosswalk = {
	x: number,
	z: number,
	alongX: boolean, -- yol X ekseni boyunca mı uzanıyor
}

local function spawnBlock(): (number, number)
	for _, landmark in CityLayout.LANDMARKS do
		if landmark.kind == "spawn" then
			return landmark.block[1], landmark.block[2]
		end
	end
	return 2, 2
end

-- Yaya geçitleri: merkez meydanın dört yanı + sahil yolunda iskeleye inen geçit ve iki yan sokak
local function crosswalks(): { Crosswalk }
	local list: { Crosswalk } = {}
	local bi, bj = spawnBlock()
	local x0, x1 = CityLayout.roadLine(bi), CityLayout.roadLine(bi + 1)
	local z0, z1 = CityLayout.roadLine(bj), CityLayout.roadLine(bj + 1)
	for _, z in { z0, z1 } do
		table.insert(list, { x = x0 + CROSS_NEAR, z = z, alongX = true })
		table.insert(list, { x = x1 - CROSS_NEAR, z = z, alongX = true })
	end
	for _, x in { x0, x1 } do
		table.insert(list, { x = x, z = z0 + CROSS_NEAR, alongX = false })
		table.insert(list, { x = x, z = z1 - CROSS_NEAR, alongX = false })
	end
	local coast = CityLayout.roadLine(CityLayout.GRID)
	table.insert(list, { x = Parts.PIER_X, z = coast, alongX = true })
	table.insert(list, { x = x0, z = coast - CROSS_NEAR, alongX = false })
	table.insert(list, { x = x1, z = coast - CROSS_NEAR, alongX = false })
	return list
end

local function blocked(list: { Crosswalk }, x: number, z: number, alongX: boolean): boolean
	for _, crossing in list do
		if crossing.alongX == alongX then
			local along = if alongX then math.abs(crossing.x - x) else math.abs(crossing.z - z)
			local across = if alongX then math.abs(crossing.z - z) else math.abs(crossing.x - x)
			if across < 1 and along < DASH / 2 + 4 then
				return true
			end
		end
	end
	return false
end

local function drawCrosswalk(folder: Instance, crossing: Crosswalk)
	for k = 0, 5 do
		local offset = (k - 2.5) * 4.5
		if crossing.alongX then
			local cframe = CFrame.new(crossing.x, MARK_Y, crossing.z + offset)
			Parts.block(folder, Vector3.new(6, 0.05, 2.2), cframe, Palette.marking, "decor")
		else
			local cframe = CFrame.new(crossing.x + offset, MARK_Y, crossing.z)
			Parts.block(folder, Vector3.new(2.2, 0.05, 6), cframe, Palette.marking, "decor")
		end
	end
end

local function dashes(folder: Instance, list: { Crosswalk })
	local count = math.floor((CityLayout.PITCH - 2 * DASH_MARGIN + DASH_GAP) / (DASH + DASH_GAP))
	local used = count * DASH + (count - 1) * DASH_GAP
	local first = (CityLayout.PITCH - used) / 2 + DASH / 2
	local alongXSize = Vector3.new(DASH, 0.05, 0.5)
	local alongZSize = Vector3.new(0.5, 0.05, DASH)
	for line = 0, CityLayout.GRID do
		local fixed = CityLayout.roadLine(line)
		for segment = 0, CityLayout.GRID - 1 do
			local start = CityLayout.roadLine(segment)
			for k = 0, count - 1 do
				local t = start + first + k * (DASH + DASH_GAP)
				if not blocked(list, t, fixed, true) then
					Parts.block(folder, alongXSize, CFrame.new(t, MARK_Y, fixed), Palette.marking, "decor")
				end
				if not blocked(list, fixed, t, false) then
					Parts.block(folder, alongZSize, CFrame.new(fixed, MARK_Y, t), Palette.marking, "decor")
				end
			end
		end
	end
end

local function lamps(folder: Instance)
	local offset = CityLayout.ROAD / 2 + 1.5 -- kaldırımda, bordürden 1.5 stud içeride
	local index = 0
	for line = 0, CityLayout.GRID do
		local fixed = CityLayout.roadLine(line)
		for segment = 0, CityLayout.GRID - 1 do
			local s0, s1 = CityLayout.roadLine(segment), CityLayout.roadLine(segment + 1)
			index += 1
			-- parça ortası durak ve garaj girişine ayrılmış: lamba üçte birlik noktalarda
			local side = if index % 2 == 0 then 1 else -1
			local t = if index % 4 < 2 then 0.3 else 0.7
			local along = s0 + (s1 - s0) * t
			local baseX = Vector3.new(along, Parts.CURB_Y, fixed + side * offset)
			Props.streetLamp(folder, baseX, Vector3.new(0, 0, -side))
			local baseZ = Vector3.new(fixed - side * offset, Parts.CURB_Y, along)
			Props.streetLamp(folder, baseZ, Vector3.new(side, 0, 0))
		end
	end
end

function Roads.build(city: Folder)
	local markings = Parts.folder(city, "Markings")
	local list = crosswalks()
	for _, crossing in list do
		drawCrosswalk(markings, crossing)
	end
	dashes(markings, list)
	lamps(Parts.folder(city, "StreetLamps"))
end

return Roads
