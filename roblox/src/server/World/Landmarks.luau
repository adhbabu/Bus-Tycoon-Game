--!strict
-- Simge adalar: merkez meydan (çeşme + doğuş noktası), Otobüs Galerisi (vitrin salonu, sergi araçları, galeri
-- düğmesi), park (yollar, gölet, çardak, saat kulesi) ve ince seyir kulesi.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BusModels = require(ReplicatedStorage.Shared.Models.BusModels)
local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Parts = require(script.Parent.Parts)
local Props = require(script.Parent.Props)

local Landmarks = {}

local LOT = CityLayout.BLOCK - 2 * Parts.SIDEWALK
local LOT_Y = Parts.LOT_Y
local SPAWN_OFFSET = 16 -- doğuş diskinin çeşmeye (meydan ortası) uzaklığı, doğuya (galeriye) doğru

local function centerOf(kind: string): (number, number)
	for _, landmark in CityLayout.LANDMARKS do
		if landmark.kind == kind then
			return CityLayout.blockCenter(landmark.block[1], landmark.block[2])
		end
	end
	error(`Landmarks: şehir planında "{kind}" yok`)
end

local function lot(model: Model, cx: number, cz: number, color: Color3): Part
	local size = Vector3.new(LOT, LOT_Y - Parts.CURB_Y, LOT)
	local part = Parts.block(model, size, CFrame.new(cx, (LOT_Y + Parts.CURB_Y) / 2, cz), color)
	part.Name = "Lot"
	return part
end

-- ---------------------------------------------------------------- merkez meydan

--- Meydandaki doğuş noktası: ayakta durma yüksekliği, galeriye (doğuya) bakar.
function Landmarks.spawnCFrame(): CFrame
	local cx, cz = centerOf("spawn")
	local position = Vector3.new(cx + SPAWN_OFFSET, LOT_Y + 3.5, cz)
	return CFrame.lookAt(position, position + Vector3.new(1, 0, 0))
end

local function plaza(folder: Folder)
	local cx, cz = centerOf("spawn")
	local model = Parts.model(folder, "Plaza")
	lot(model, cx, cz, Palette.paving)
	Parts.disc(model, cx, cz, LOT_Y + 0.05, 0.1, 54, Palette.pavingDark, "soft")
	Parts.disc(model, cx, cz, LOT_Y + 0.08, 0.1, 30, Palette.paving, "soft")

	-- çeşme: havuz, su, orta sütun, üst çanak, altın topuz
	local base = Vector3.new(cx, LOT_Y, cz)
	local basin = Parts.column(model, base, 1.6, 18, Palette.stone)
	basin.Name = "Fountain"
	local water = Parts.disc(model, cx, cz, LOT_Y + 1.65, 0.2, 16.4, Palette.seaLight, "decor")
	water.Transparency = 0.15
	water.Reflectance = 0.1
	Parts.column(model, base + Vector3.new(0, 1.3, 0), 4.2, 2.2, Palette.stone)
	Parts.column(model, base + Vector3.new(0, 5.4, 0), 0.8, 7, Palette.stone, "soft")
	local bowl = Parts.disc(model, cx, cz, LOT_Y + 6.25, 0.1, 6.2, Palette.seaLight, "decor")
	bowl.Transparency = 0.15
	Parts.column(model, base + Vector3.new(0, 6.2, 0), 1.6, 0.8, Palette.stone, "soft")
	Parts.ball(model, base + Vector3.new(0, 8.3, 0), 1.2, Palette.gold, "decor")

	-- doğuş diski (yarı saydam altın, çıkartmasız)
	local spawnPad = Instance.new("SpawnLocation")
	spawnPad.Name = "PlazaSpawn"
	spawnPad.Shape = Enum.PartType.Cylinder
	spawnPad.Anchored = true
	spawnPad.Neutral = true
	spawnPad.Duration = 0
	spawnPad.Material = Enum.Material.SmoothPlastic
	spawnPad.Color = Palette.gold
	spawnPad.Transparency = 0.35
	spawnPad.Size = Vector3.new(0.3, 8, 8)
	spawnPad.CFrame = CFrame.new(cx + SPAWN_OFFSET, LOT_Y - 0.03, cz) * Parts.UPRIGHT
	for _, child in spawnPad:GetChildren() do
		if child:IsA("Decal") then
			child:Destroy()
		end
	end
	spawnPad.Parent = model

	-- çeşmeye bakan banklar
	for k = 0, 7 do
		local angle = (k + 0.5) * math.pi / 4
		local seat = Vector3.new(cx + math.cos(angle) * 20, LOT_Y, cz + math.sin(angle) * 20)
		Props.bench(model, CFrame.lookAt(seat, Vector3.new(cx, LOT_Y, cz)))
	end

	local rng = Random.new(77)
	-- köşelerde ağaçlar (doğu ortası boş: doğuşta galeri görünsün)
	for _, spot in { { -38, -38 }, { 38, -38 }, { -38, 38 }, { 38, 38 }, { -38, 0 }, { 0, -38 }, { 0, 38 } } do
		Props.tree(model, Vector3.new(cx + spot[1], LOT_Y, cz + spot[2]), 1.15, rng)
	end
	for _, spot in { { 28, 0 }, { -28, 0 }, { 0, -28 }, { 0, 28 } } do
		Props.planter(model, Vector3.new(cx + spot[1], LOT_Y, cz + spot[2]), rng)
	end
	for _, spot in { { -24, -24 }, { 24, -24 }, { -24, 24 }, { 24, 24 } } do
		Props.postLamp(model, Vector3.new(cx + spot[1], LOT_Y, cz + spot[2]))
	end

	-- çay ve simit arabası
	local cart = Vector3.new(cx - 30, LOT_Y, cz - 20)
	Parts.block(model, Vector3.new(4, 2.4, 2.4), CFrame.new(cart + Vector3.new(0, 1.6, 0)), Palette.terracotta)
	for _, x in { -1.4, 1.4 } do
		local wheelCFrame = CFrame.new(cart + Vector3.new(x, 0.5, 1.25)) * CFrame.Angles(0, math.pi / 2, 0)
		Parts.cylinder(model, 0.3, 1.0, wheelCFrame, Palette.ink, "decor")
	end
	Props.umbrella(model, cart + Vector3.new(0, 2.8, 0), Palette.gold, nil)
end

-- ---------------------------------------------------------------- otobüs galerisi

local function gallery(folder: Folder)
	local cx, cz = centerOf("gallery")
	local model = Parts.model(folder, "Gallery")
	lot(model, cx, cz, Palette.paving)

	-- yerel çerçeve: vitrin (−Z) merkez meydana, batıya bakar
	local origin = Vector3.new(cx, LOT_Y, cz)
	local frame = CFrame.lookAt(origin, origin + Vector3.new(-1, 0, 0))
	local function at(x: number, y: number, z: number): CFrame
		return frame * CFrame.new(x, y, z)
	end

	-- vitrin salonu: içi boş kutu, önü cam
	local width, depth, height = 80, 58, 16
	local glassZ = -14
	local midZ = glassZ + depth / 2
	Parts.block(model, Vector3.new(width, 0.3, depth), at(0, 0.15, midZ), Palette.trim)
	Parts.block(model, Vector3.new(width, height, 1), at(0, height / 2, glassZ + depth - 0.5), Palette.wall)
	for _, s in { -1, 1 } do
		Parts.block(model, Vector3.new(1, height, depth), at(s * (width / 2 - 0.5), height / 2, midZ), Palette.wall)
		for _, z in { 0, 15, 30 } do
			Parts.window(model, Vector3.new(0.3, 3, 6), at(s * (width / 2 + 0.1), 10, z))
		end
	end
	Parts.block(model, Vector3.new(width + 2, 1.2, depth + 2), at(0, height + 0.6, midZ), Palette.trim)

	local glassHeight = height - 1.7
	local glass = Parts.block(
		model,
		Vector3.new(width - 2, glassHeight, 0.4),
		at(0, glassHeight / 2, glassZ),
		Palette.glassBright
	)
	glass.Name = "ShowroomGlass"
	glass.Material = Enum.Material.Glass
	glass.Transparency = 0.55
	for _, x in { -26, -13, -5, 5, 13, 26 } do
		Parts.block(model, Vector3.new(0.6, glassHeight, 0.7), at(x, glassHeight / 2, glassZ), Palette.ink, "soft")
	end
	Parts.block(model, Vector3.new(10, 0.6, 0.7), at(0, 8, glassZ), Palette.ink, "soft")
	Parts.block(model, Vector3.new(width + 2, 2.2, 1.2), at(0, height - 0.6, glassZ - 0.2), Palette.gold, "soft")
	Parts.block(model, Vector3.new(16, 0.6, 6), at(0, 10.5, glassZ - 3), Palette.gold, "soft")
	Parts.block(model, Vector3.new(8, 0.06, 3), at(0, 0.03, glassZ - 2), Palette.terracotta, "decor")

	-- çatıda tabela
	local signY = height + 1.2 + 2.5
	local sign = Parts.block(model, Vector3.new(44, 5, 0.8), at(0, signY, glassZ + 1), Palette.ink, "soft")
	sign.Name = "GallerySign"
	Parts.sign(sign, Enum.NormalId.Front, "BUS GALLERY · OTOBÜS GALERİSİ", Palette.gold)
	Parts.block(model, Vector3.new(45, 5.8, 0.6), at(0, signY, glassZ + 1.5), Palette.gold, "soft")

	-- tavan lambaları (gece yanar)
	for _, x in { -18, 18 } do
		local lamp = Parts.cylinder(model, 0.3, 3, at(x, height - 0.3, 15) * Parts.UPRIGHT, Palette.lampGlow, "decor")
		Parts.light(lamp, 30, 1.2)
	end

	-- sergi araçları: içeride iki, önde iki (döner platformlarda)
	local function display(id: string, x: number, z: number, yaw: number, size: number)
		local base = at(x, 0, z)
		Parts.cylinder(model, 0.4, size, base * CFrame.new(0, 0.2, 0) * Parts.UPRIGHT, Palette.stone)
		local bus = BusModels.build(id)
		bus:PivotTo(base * CFrame.new(0, 0.4, 0) * CFrame.Angles(0, yaw, 0))
		bus.Parent = model
	end
	display("sehir", -18, 15, 0.3, 24)
	display("elektrik", 18, 15, -0.3, 24)
	display("vip_altin", -25, -32, 0.35, 26)
	display("dolmus", 26, -31, -0.4, 18)

	-- önde bayrak direkleri
	local rng = Random.new(31)
	for _, x in { -40, -14, 14, 40 } do
		local base = at(x, 0, -46).Position
		Parts.column(model, base, 12, 0.3, Palette.trim)
		Parts.block(model, Vector3.new(0.1, 2, 3.2), at(x, 10.8, -44.4), Parts.pick(rng, Palette.awnings), "decor")
	end

	-- girişte galeri düğmesi (görünmez parça + ProximityPrompt)
	local entrance = Parts.block(model, Vector3.new(6, 6, 1), at(0, 3, glassZ - 2), Palette.gold, "decor")
	entrance.Name = "GalleryEntrance"
	entrance.Transparency = 1
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "GalleryPrompt"
	prompt.ActionText = "Galeriyi aç / Open gallery" -- istemci oyuncunun dilinde yeniden yazar (Prompts)
	prompt.ObjectText = "Bus Gallery"
	prompt.HoldDuration = 0
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 16
	CollectionService:AddTag(prompt, "GalleryPrompt")
	prompt.Parent = entrance
end

-- ---------------------------------------------------------------- park ve saat kulesi

local function clockTower(model: Model, cx: number, cz: number)
	local base = Vector3.new(cx, LOT_Y, cz)
	Parts.block(model, Vector3.new(9, 2, 9), CFrame.new(base + Vector3.new(0, 1, 0)), Palette.stone)
	Parts.block(model, Vector3.new(6, 22, 6), CFrame.new(base + Vector3.new(0, 13, 0)), Palette.orange)
	local room = CFrame.new(base + Vector3.new(0, 27.2, 0))
	Parts.block(model, Vector3.new(7.4, 6.4, 7.4), room, Palette.wall)
	for k = 0, 3 do
		local turn = CFrame.Angles(0, k * math.pi / 2, 0)
		local face = room * turn * CFrame.new(0, 0, -3.75)
		Parts.cylinder(model, 0.25, 5, face * CFrame.Angles(0, math.pi / 2, 0), Palette.trim, "decor")
		-- akrep 10'da, yelkovan 2'de
		local hour = face * CFrame.new(0, 0, -0.18) * CFrame.Angles(0, 0, math.rad(-60)) * CFrame.new(0, 0.6, 0)
		Parts.block(model, Vector3.new(0.3, 1.5, 0.1), hour, Palette.ink, "decor")
		local minute = face * CFrame.new(0, 0, -0.2) * CFrame.Angles(0, 0, math.rad(60)) * CFrame.new(0, 0.9, 0)
		Parts.block(model, Vector3.new(0.22, 2.1, 0.1), minute, Palette.ink, "decor")
		-- gövdede küçük pencere
		local window = CFrame.new(base + Vector3.new(0, 15, 0)) * turn * CFrame.new(0, 0, -3.1)
		Parts.window(model, Vector3.new(1.6, 2.6, 0.3), window)
	end
	Parts.block(model, Vector3.new(8, 0.8, 8), CFrame.new(base + Vector3.new(0, 30.8, 0)), Palette.trim, "soft")
	local steps = { { 6.6, 31.9 }, { 4.6, 33.3 }, { 2.6, 34.7 } }
	for _, step in steps do
		local size = Vector3.new(step[1], 1.4, step[1])
		Parts.block(model, size, CFrame.new(base + Vector3.new(0, step[2], 0)), Palette.terracotta, "soft")
	end
	Parts.column(model, base + Vector3.new(0, 35.4, 0), 3, 0.4, Palette.ink, "decor")
	Parts.ball(model, base + Vector3.new(0, 38.6, 0), 1.2, Palette.gold, "decor")
end

local function duck(model: Model, position: Vector3, facing: number)
	local turn = CFrame.new(position) * CFrame.Angles(0, facing, 0)
	Parts.ball(model, position, 1.4, Palette.trim, "decor")
	Parts.ball(model, (turn * CFrame.new(0, 0.6, -0.55)).Position, 0.8, Palette.trim, "decor")
	Parts.block(model, Vector3.new(0.3, 0.15, 0.4), turn * CFrame.new(0, 0.55, -1.05), Palette.gold, "decor")
end

local function park(folder: Folder)
	local cx, cz = centerOf("park")
	local model = Parts.model(folder, "Park")
	lot(model, cx, cz, Palette.grassLight)
	local rng = Random.new(11)

	-- artı biçiminde yollar ve kule çevresinde meydancık
	Parts.block(model, Vector3.new(LOT, 0.08, 6), CFrame.new(cx, LOT_Y + 0.04, cz), Palette.path, "soft")
	Parts.block(model, Vector3.new(6, 0.07, LOT), CFrame.new(cx, LOT_Y + 0.035, cz), Palette.path, "soft")
	Parts.disc(model, cx, cz, LOT_Y + 0.1, 0.1, 22, Palette.path, "soft")
	clockTower(model, cx, cz)
	for _, spot in { { -9.5, -9.5 }, { 9.5, -9.5 }, { -9.5, 9.5 }, { 9.5, 9.5 } } do
		Props.postLamp(model, Vector3.new(cx + spot[1], LOT_Y, cz + spot[2]))
	end

	-- gölet (kuzeydoğu çeyreği): taş kenar, su, nilüferler, ördekler
	local px, pz = cx + 24, cz - 24
	Parts.disc(model, px, pz, LOT_Y + 0.35, 0.4, 30, Palette.stone)
	local pond = Parts.disc(model, px, pz, LOT_Y + 0.42, 0.1, 27, Palette.sea, "decor")
	pond.Name = "Pond"
	pond.Reflectance = 0.1
	for _, spot in { { -6, 3 }, { 5, 6 }, { 7, -5 } } do
		Parts.disc(model, px + spot[1], pz + spot[2], LOT_Y + 0.46, 0.05, 1.8, Palette.grassDark, "decor")
	end
	duck(model, Vector3.new(px - 2, LOT_Y + 0.9, pz - 3), 0.6)
	duck(model, Vector3.new(px + 3, LOT_Y + 0.9, pz + 1), 2.4)

	-- çardak (güneybatı çeyreği)
	local gx, gz = cx - 24, cz + 24
	Parts.disc(model, gx, gz, LOT_Y + 0.5, 0.5, 13, Palette.wood)
	for _, spot in { { -4, -4 }, { 4, -4 }, { -4, 4 }, { 4, 4 } } do
		Parts.column(model, Vector3.new(gx + spot[1], LOT_Y + 0.5, gz + spot[2]), 6.5, 0.6, Palette.trim)
	end
	local roofSize = Vector3.new(11, 3, 5.5)
	local roofY = LOT_Y + 7 + 1.5
	Parts.wedge(model, roofSize, CFrame.new(gx, roofY, gz - 2.75), Palette.terracotta, "soft")
	Parts.wedge(
		model,
		roofSize,
		CFrame.new(gx, roofY, gz + 2.75) * CFrame.Angles(0, math.pi, 0),
		Palette.terracotta,
		"soft"
	)

	-- ağaçlar, banklar, çiçekler
	local trees = {
		{ -30, -30 },
		{ -18, -36 },
		{ -36, -16 },
		{ -20, -20 },
		{ 28, 30 },
		{ 36, 18 },
		{ 18, 38 },
		{ 40, -40 },
		{ -40, 40 },
		{ 40, 8 },
		{ -8, 42 },
		{ 8, -42 },
	} :: { { number } }
	for _, spot in trees do
		Props.tree(model, Vector3.new(cx + spot[1], LOT_Y, cz + spot[2]), rng:NextNumber(1.0, 1.4), rng)
	end
	local benches = { { 14, 5, 0, -1 }, { -14, -5, 0, 1 }, { -5, 14, 1, 0 }, { 5, -14, -1, 0 } } :: { { number } }
	for _, b in benches do
		local seat = Vector3.new(cx + b[1], LOT_Y, cz + b[2])
		Props.bench(model, CFrame.lookAt(seat, seat + Vector3.new(b[3], 0, b[4])))
	end
	for _ = 1, 8 do
		local position = Vector3.new(cx + rng:NextNumber(12, 40), LOT_Y + 0.4, cz + rng:NextNumber(12, 40))
		Parts.ball(model, position, 1.0, Parts.pick(rng, Palette.flowers), "decor")
	end
end

-- ---------------------------------------------------------------- seyir kulesi

local function tower(folder: Folder)
	local cx, cz = centerOf("tower")
	local model = Parts.model(folder, "Tower")
	lot(model, cx, cz, Palette.grassLight)
	Parts.disc(model, cx, cz, LOT_Y + 0.06, 0.1, 44, Palette.paving, "soft")

	local base = Vector3.new(cx, LOT_Y, cz)
	Parts.column(model, base, 8, 16, Palette.stone)
	Parts.block(model, Vector3.new(3, 5, 0.6), CFrame.new(cx, LOT_Y + 2.5, cz + 7.9), Palette.woodDark, "decor")
	Parts.column(model, base + Vector3.new(0, 8, 0), 71, 6.5, Palette.wall)
	for k = 1, 3 do
		Parts.column(model, base + Vector3.new(0, 8 + k * 17.5, 0), 2, 7, Palette.terracotta, "soft")
	end
	Parts.column(model, base + Vector3.new(0, 78, 0), 1.2, 21, Palette.trim)
	local ring = Parts.column(model, base + Vector3.new(0, 79.2, 0), 5, 19.5, Palette.glassBright, "soft")
	ring.Name = "Window"
	Parts.tag(ring, "Window")
	Parts.column(model, base + Vector3.new(0, 84.2, 0), 1.6, 22, Palette.terracotta, "soft")
	Parts.column(model, base + Vector3.new(0, 85.8, 0), 4, 8, Palette.wall, "soft")
	Parts.column(model, base + Vector3.new(0, 89.8, 0), 12, 0.6, Palette.metal, "decor")
	local beacon = Parts.ball(model, base + Vector3.new(0, 102, 0), 1.4, Palette.taillight, "decor")
	beacon.Material = Enum.Material.Neon

	local rng = Random.new(53)
	for k = 0, 5 do
		local angle = k * math.pi / 3 + 0.3
		local spot = Vector3.new(cx + math.cos(angle) * 34, LOT_Y, cz + math.sin(angle) * 34)
		Props.tree(model, spot, rng:NextNumber(1.0, 1.3), rng)
	end
	for k = 0, 3 do
		local angle = k * math.pi / 2 + math.pi / 4
		local seat = Vector3.new(cx + math.cos(angle) * 16, LOT_Y, cz + math.sin(angle) * 16)
		Props.bench(model, CFrame.lookAt(seat, Vector3.new(cx, LOT_Y, cz)))
	end
end

function Landmarks.build(city: Folder)
	local folder = Parts.folder(city, "Landmarks")
	plaza(folder)
	gallery(folder)
	park(folder)
	tower(folder)
end

return Landmarks
