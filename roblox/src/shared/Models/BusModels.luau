--!strict
-- Otobüs ve yolcu modelleri: yalnız Part'lardan (mesh/varlık yok), düşük poligon, sıcak renkler. İstemcideki
-- çizici ve galeri önizlemeleri kullanır; sunucu da galerinin vitrin araçları için. Her model "Root" adlı görünmez
-- parçayla konumlanır: Root aracın tabanının ortasında (yere değdiği nokta), ön yüz Root'un −Z yönünde
-- (LookVector), sağ yan (kapılar) +X. Bütün parçalar sabit, çarpışmasız, sorgusuz ve dokunmasız: yalnız görüntü.

local Config = require(script.Parent.Parent.Config)
local Palette = require(script.Parent.Palette)

local BusModels = {}

local WIDTH = 8 -- standart gövde genişliği
local BOTTOM = 0.9 -- gövdenin yerden yüksekliği
local FALLBACK = "sehir"

-- Model başına toplam yükseklik (çatı ayrıntıları dahil) ve genişlik; boundsSize için
local HEIGHTS: { [string]: number } = {
	dolmus = 7.6,
	midibus = 8.4,
	sehir = 8.8,
	koruklu = 8.8,
	elektrik = 8.9,
	vip_altin = 12.4,
	coach_regional = 8.4,
	coach_intercity = 8.9,
	coach_double = 12.4,
}

-- ---------------------------------------------------------------- parça yardımcıları

local function setup(
	part: BasePart,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
)
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = size.X * size.Y * size.Z > 8 -- küçük ayrıntılar gölge düşürmez
	part.Material = material or Enum.Material.SmoothPlastic
	part.Color = color
	part.Size = size
	part.CFrame = cframe
end

local function add(
	model: Model,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
): Part
	local part = Instance.new("Part")
	setup(part, name, size, cframe, color, material)
	part.Parent = model
	return part
end

local function addShaped(
	model: Model,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	shape: Enum.PartType
): Part
	local part = Instance.new("Part")
	part.Shape = shape
	setup(part, name, size, cframe, color, nil)
	part.Parent = model
	return part
end

-- Kama: eğik yüz yerel −Z'ye (öne) iner, yüksek kenar arkada (+Z)
local function addWedge(model: Model, name: string, size: Vector3, cframe: CFrame, color: Color3): WedgePart
	local part = Instance.new("WedgePart")
	setup(part, name, size, cframe, color, nil)
	part.Parent = model
	return part
end

-- İki yanda aynı parça (x = ±x)
local function pair(
	model: Model,
	name: string,
	size: Vector3,
	x: number,
	y: number,
	z: number,
	color: Color3,
	material: Enum.Material?
)
	add(model, name, size, CFrame.new(x, y, z), color, material)
	add(model, name, size, CFrame.new(-x, y, z), color, material)
end

-- Teker ve jant: silindirin ekseni X (aks yönü)
local function wheel(model: Model, x: number, z: number, radius: number, tire: number)
	local diameter = radius * 2
	addShaped(
		model,
		"Wheel",
		Vector3.new(tire, diameter, diameter),
		CFrame.new(x, radius, z),
		Palette.tire,
		Enum.PartType.Cylinder
	)
	local side = if x > 0 then 1 else -1
	local hubSize = Vector3.new(0.15, diameter * 0.55, diameter * 0.55)
	local hubX = x + side * (tire / 2 + 0.05)
	addShaped(model, "Hub", hubSize, CFrame.new(hubX, radius, z), Palette.hub, Enum.PartType.Cylinder)
end

local function axles(model: Model, positions: { number }, radius: number, tire: number, halfWidth: number)
	local x = halfWidth - tire / 2 + 0.15
	for _, z in positions do
		wheel(model, x, z, radius, tire)
		wheel(model, -x, z, radius, tire)
	end
end

-- Sağ yandaki (kaldırım tarafı) kapı
local function rightDoor(model: Model, z0: number, z1: number, y0: number, y1: number, halfWidth: number)
	local size = Vector3.new(0.14, y1 - y0, z1 - z0)
	add(model, "Door", size, CFrame.new(halfWidth + 0.09, (y0 + y1) / 2, (z0 + z1) / 2), Palette.busDoor)
end

-- Cam şeridinin üstündeki gövde renkli dikmeler
local function pillars(model: Model, positions: { number }, y0: number, y1: number, color: Color3)
	for _, z in positions do
		pair(model, "Pillar", Vector3.new(0.14, y1 - y0, 0.45), WIDTH / 2 + 0.07, (y0 + y1) / 2, z, color)
	end
end

-- Kapı aralıklarına düşmeyen dikme konumları
local function pillarSpots(from: number, to: number, step: number, doors: { { number } }): { number }
	local spots: { number } = {}
	local z = from
	while z <= to + 1e-6 do
		local free = true
		for _, door in doors do
			if z > door[1] - 0.6 and z < door[2] + 0.6 then
				free = false
			end
		end
		if free then
			table.insert(spots, z)
		end
		z += step
	end
	return spots
end

-- Gövde kesiti: kutu, çatı, iki yan cam şeridi, iki yan çizgi
local function section(model: Model, color: Color3, z0: number, z1: number, top: number)
	local length = z1 - z0
	local mid = (z0 + z1) / 2
	add(model, "Body", Vector3.new(WIDTH, top - BOTTOM, length), CFrame.new(0, (top + BOTTOM) / 2, mid), color)
	add(model, "Roof", Vector3.new(WIDTH - 0.6, 0.5, length - 0.8), CFrame.new(0, top + 0.25, mid), color)
	local g0, g1 = top - 4.1, top - 1.0
	local glass = Vector3.new(0.12, g1 - g0, length - 2.2)
	pair(model, "Window", glass, WIDTH / 2 + 0.04, (g0 + g1) / 2, mid, Palette.busGlass)
	pair(model, "Stripe", Vector3.new(0.12, 0.5, length - 0.4), WIDTH / 2 + 0.05, BOTTOM + 1.65, mid, Palette.cream)
end

-- Ön yüz: ön cam, hat tabelası, farlar, tampon, aynalar
local function frontEnd(model: Model, front: number, top: number)
	local z = front - 0.06
	local windshield = Vector3.new(WIDTH - 1, top - 3.7, 0.12)
	add(model, "Windshield", windshield, CFrame.new(0, (2.6 + top - 1.1) / 2, z), Palette.busGlass)
	local display = Vector3.new(WIDTH - 2.4, 0.6, 0.14)
	add(model, "Display", display, CFrame.new(0, top - 0.65, z), Palette.display, Enum.Material.Neon)
	local light = Vector3.new(1.3, 0.6, 0.14)
	pair(model, "Headlight", light, WIDTH / 2 - 1.2, BOTTOM + 1.0, z, Palette.headlight, Enum.Material.Neon)
	add(model, "Bumper", Vector3.new(WIDTH + 0.1, 0.7, 0.5), CFrame.new(0, BOTTOM + 0.25, front - 0.1), Palette.bumper)
	pair(model, "Mirror", Vector3.new(0.25, 1.0, 0.5), WIDTH / 2 + 0.35, top - 1.8, front + 0.6, Palette.ink)
end

-- Arka yüz: arka cam, stop lambaları, tampon
local function rearEnd(model: Model, rear: number, top: number)
	local z = rear + 0.06
	add(model, "RearWindow", Vector3.new(WIDTH - 2, 2.2, 0.12), CFrame.new(0, top - 2.2, z), Palette.busGlass)
	local light = Vector3.new(0.8, 1.4, 0.14)
	pair(model, "Taillight", light, WIDTH / 2 - 0.7, BOTTOM + 1.7, z, Palette.taillight, Enum.Material.Neon)
	add(model, "Bumper", Vector3.new(WIDTH + 0.1, 0.7, 0.5), CFrame.new(0, BOTTOM + 0.25, rear + 0.1), Palette.bumper)
end

local function roofUnit(model: Model, top: number, z: number, length: number)
	add(model, "RoofUnit", Vector3.new(WIDTH - 3, 0.7, length), CFrame.new(0, top + 0.85, z), Palette.trim)
end

-- ---------------------------------------------------------------- modeller

-- Standart tek katlı otobüs (şehir otobüsü; Config'de olup çizimi olmayan araçlar da bununla çizilir)
local function buildCityBus(model: Model, length: number, color: Color3)
	local half = length / 2
	local top = 7.6
	section(model, color, -half, half, top)
	local doors = { { -half + 0.6, -half + 2.6 }, { 0.2, 2.4 } }
	for _, door in doors do
		rightDoor(model, door[1], door[2], BOTTOM + 0.3, top - 1.0, WIDTH / 2)
	end
	pillars(model, pillarSpots(-half + 5.6, half - 2, 3, doors), top - 4.1, top - 1.0, color)
	frontEnd(model, -half, top)
	rearEnd(model, half, top)
	roofUnit(model, top, 2, 4)
	axles(model, { -half + 4.4, half - 4.6 }, 1.4, 1.2, WIDTH / 2)
end

-- Midibüs: kısa, biraz alçak
local function buildMidibus(model: Model, length: number, color: Color3)
	local half = length / 2
	local top = 7.2
	section(model, color, -half, half, top)
	local doors = { { -half + 0.5, -half + 2.5 }, { -0.4, 1.8 } }
	for _, door in doors do
		rightDoor(model, door[1], door[2], BOTTOM + 0.3, top - 1.0, WIDTH / 2)
	end
	pillars(model, pillarSpots(-half + 4.4, half - 2, 3, doors), top - 4.1, top - 1.0, color)
	frontEnd(model, -half, top)
	rearEnd(model, half, top)
	roofUnit(model, top, 1, 3)
	axles(model, { -half + 3.5, half - 3.3 }, 1.25, 1.1, WIDTH / 2)
end

-- Dolmuş: kaputlu, kutu gibi küçük minibüs; çatıda küçük tabela
local function buildDolmus(model: Model, length: number, color: Color3)
	local half = length / 2
	local hw = 3.7 -- yarı genişlik
	local top, bottom = 6.4, 0.8
	local nose = 2.6 -- kaput boyu
	local cabinFront = -half + nose
	local cabinLength = half - cabinFront
	local cabinMid = (cabinFront + half) / 2
	add(
		model,
		"Body",
		Vector3.new(hw * 2, top - bottom, cabinLength),
		CFrame.new(0, (top + bottom) / 2, cabinMid),
		color
	)
	add(model, "Hood", Vector3.new(hw * 2, 2.4, nose), CFrame.new(0, bottom + 1.2, -half + nose / 2), color)
	local shieldBottom = bottom + 2.4
	local shield = Vector3.new(hw * 2 - 0.4, top - 0.2 - shieldBottom, 1.8)
	local shieldY = (shieldBottom + top - 0.2) / 2
	addWedge(model, "Windshield", shield, CFrame.new(0, shieldY, cabinFront - 0.9), Palette.busGlass)
	add(model, "Roof", Vector3.new(hw * 2 - 0.4, 0.4, cabinLength - 0.4), CFrame.new(0, top + 0.2, cabinMid), color)
	add(model, "RoofSign", Vector3.new(2.4, 0.8, 1.0), CFrame.new(0, top + 0.8, cabinFront + 1.0), Palette.cream)
	local g0, g1 = 3.6, 5.9
	local glass = Vector3.new(0.12, g1 - g0, cabinLength - 1.0)
	pair(model, "Window", glass, hw + 0.04, (g0 + g1) / 2, cabinMid + 0.2, Palette.busGlass)
	for _, z in { cabinFront + 3.0, cabinFront + 6.0 } do
		pair(model, "Pillar", Vector3.new(0.14, g1 - g0, 0.5), hw + 0.07, (g0 + g1) / 2, z, color)
	end
	rightDoor(model, cabinFront + 0.6, cabinFront + 2.8, bottom + 0.3, g1, hw)
	pair(model, "Stripe", Vector3.new(0.12, 0.5, length - 0.3), hw + 0.05, bottom + 1.7, 0, Palette.ink)
	-- ön
	local front = -half - 0.06
	local light = Vector3.new(1.1, 0.6, 0.14)
	pair(model, "Headlight", light, hw - 1.0, bottom + 1.5, front, Palette.headlight, Enum.Material.Neon)
	add(model, "Grille", Vector3.new(2.6, 0.8, 0.12), CFrame.new(0, bottom + 1.1, front), Palette.metal)
	add(model, "Bumper", Vector3.new(hw * 2 + 0.2, 0.6, 0.4), CFrame.new(0, bottom + 0.2, -half - 0.1), Palette.bumper)
	pair(model, "Mirror", Vector3.new(0.25, 0.8, 0.4), hw + 0.3, bottom + 3.2, cabinFront - 0.2, Palette.ink)
	-- arka
	local rear = half + 0.06
	add(model, "RearWindow", Vector3.new(hw * 2 - 1.6, 2.0, 0.12), CFrame.new(0, top - 1.6, rear), Palette.busGlass)
	local tail = Vector3.new(0.7, 1.2, 0.14)
	pair(model, "Taillight", tail, hw - 0.5, bottom + 1.8, rear, Palette.taillight, Enum.Material.Neon)
	add(model, "Bumper", Vector3.new(hw * 2 + 0.2, 0.6, 0.4), CFrame.new(0, bottom + 0.2, half + 0.1), Palette.bumper)
	axles(model, { -half + 2.0, half - 2.2 }, 1.15, 1.0, hw)
end

-- Körüklü: iki gövde, aradaki körük (katı çizilir), üç aks
local function buildKoruklu(model: Model, length: number, color: Color3)
	local half = length / 2
	local top = 7.6
	local joint = half * 0.17 -- körüğün ortası (ön gövde uzun)
	local j0, j1 = joint - 0.8, joint + 0.8
	section(model, color, -half, j0, top)
	section(model, color, j1, half, top)
	-- körük: koyu, kırımlı dilimler
	for k = 0, 2 do
		local shade = if k == 1 then Palette.metal else Palette.ink
		local slice = Vector3.new(WIDTH - 0.6, top - BOTTOM - 0.4, 0.45)
		add(model, "Bellow", slice, CFrame.new(0, (top + BOTTOM) / 2, j0 + 0.27 + k * 0.53), shade)
	end
	local doorMid = -half * 0.33
	local doors = { { -half + 0.6, -half + 2.6 }, { doorMid, doorMid + 2.2 }, { j1 + 2.6, j1 + 4.8 } }
	for _, door in doors do
		rightDoor(model, door[1], door[2], BOTTOM + 0.3, top - 1.0, WIDTH / 2)
	end
	pillars(model, pillarSpots(-half + 5.6, j0 - 1.2, 2.8, doors), top - 4.1, top - 1.0, color)
	pillars(model, pillarSpots(j1 + 1.0, half - 2, 3, doors), top - 4.1, top - 1.0, color)
	frontEnd(model, -half, top)
	rearEnd(model, half, top)
	roofUnit(model, top, (-half + j0) / 2, 4)
	roofUnit(model, top, (j1 + half) / 2, 3)
	axles(model, { -half + 4.6, j0 - 2.2, half - 3.4 }, 1.4, 1.2, WIDTH / 2)
end

-- Elektrikli: düz, şık çizgiler; tek parça cam şerit, LED ön şerit, çatıda batarya paketi
local function buildElektrik(model: Model, length: number, color: Color3)
	local half = length / 2
	local top = 7.4
	add(model, "Body", Vector3.new(WIDTH, top - BOTTOM, length), CFrame.new(0, (top + BOTTOM) / 2, 0), color)
	add(model, "Roof", Vector3.new(WIDTH - 0.4, 0.5, length - 0.8), CFrame.new(0, top + 0.25, 0), color)
	local skirt = color:Lerp(Palette.ink, 0.45)
	add(model, "Skirt", Vector3.new(WIDTH + 0.12, 1.3, length + 0.12), CFrame.new(0, BOTTOM + 0.65, 0), skirt)
	pair(model, "Line", Vector3.new(0.12, 0.25, length - 0.6), WIDTH / 2 + 0.07, BOTTOM + 1.45, 0, Palette.trim)
	local g0, g1 = top - 4.2, top - 0.8
	local glass = Vector3.new(0.12, g1 - g0, length - 2)
	pair(model, "Window", glass, WIDTH / 2 + 0.04, (g0 + g1) / 2, 0, Palette.busGlass)
	pillars(model, { -half * 0.3, half * 0.4 }, g0, g1, color)
	rightDoor(model, -half + 1.2, -half + 3.2, BOTTOM + 0.3, g1, WIDTH / 2)
	rightDoor(model, -0.6, 1.6, BOTTOM + 0.3, g1, WIDTH / 2)
	-- ön: geniş cam ve LED şerit
	local front = -half - 0.06
	add(model, "Windshield", Vector3.new(WIDTH - 0.4, 4.4, 0.12), CFrame.new(0, 4.8, front), Palette.busGlass)
	local display = Vector3.new(WIDTH - 3, 0.5, 0.16)
	add(model, "Display", display, CFrame.new(0, top - 0.75, front - 0.02), Palette.display, Enum.Material.Neon)
	local bar = Vector3.new(WIDTH - 1.4, 0.25, 0.14)
	add(model, "LightBar", bar, CFrame.new(0, BOTTOM + 1.35, front - 0.01), Palette.headlight, Enum.Material.Neon)
	local light = Vector3.new(1.2, 0.5, 0.16)
	pair(model, "Headlight", light, WIDTH / 2 - 1.0, BOTTOM + 0.85, front - 0.02, Palette.headlight, Enum.Material.Neon)
	add(model, "Bumper", Vector3.new(WIDTH + 0.1, 0.6, 0.4), CFrame.new(0, BOTTOM + 0.2, -half - 0.12), Palette.bumper)
	pair(model, "Mirror", Vector3.new(0.2, 0.7, 0.6), WIDTH / 2 + 0.3, top - 1.6, -half + 0.5, Palette.ink)
	-- arka
	local rear = half + 0.06
	add(model, "RearWindow", Vector3.new(WIDTH - 1.6, 2.6, 0.12), CFrame.new(0, top - 2.0, rear), Palette.busGlass)
	local tail = Vector3.new(0.5, 2.4, 0.14)
	pair(model, "Taillight", tail, WIDTH / 2 - 0.5, BOTTOM + 2.6, rear + 0.01, Palette.taillight, Enum.Material.Neon)
	add(model, "Bumper", Vector3.new(WIDTH + 0.1, 0.6, 0.4), CFrame.new(0, BOTTOM + 0.2, half + 0.12), Palette.bumper)
	-- çatı bataryası: kutu + önde ve arkada eğimli kapaklar
	local batteryY = top + 1.0
	local batteryLength = length * 0.45
	local batteryZ = 0.5
	add(model, "Battery", Vector3.new(6.4, 1.0, batteryLength), CFrame.new(0, batteryY, batteryZ), Palette.battery)
	local noseZ = batteryZ - batteryLength / 2 - 1.2
	addWedge(model, "BatteryNose", Vector3.new(6.4, 1.0, 2.4), CFrame.new(0, batteryY, noseZ), Palette.battery)
	local tailCFrame = CFrame.new(0, batteryY, batteryZ + batteryLength / 2 + 0.8) * CFrame.Angles(0, math.pi, 0)
	addWedge(model, "BatteryTail", Vector3.new(6.4, 1.0, 1.6), tailCFrame, Palette.battery)
	axles(model, { -half + 4.2, half - 4.4 }, 1.3, 1.1, WIDTH / 2)
end

-- Altın iki katlı (VIP): iki sıra cam, katlar arasında mürekkep rengi VIP şeridi, çatıda ön ışıklar
local function buildVip(model: Model, length: number, color: Color3)
	local half = length / 2
	local top = 11.6
	local body =
		add(model, "Body", Vector3.new(WIDTH, top - BOTTOM, length), CFrame.new(0, (top + BOTTOM) / 2, 0), color)
	body.Reflectance = 0.08
	add(model, "Roof", Vector3.new(WIDTH - 0.6, 0.5, length - 0.8), CFrame.new(0, top + 0.25, 0), color)
	local side = WIDTH / 2
	pair(model, "Window", Vector3.new(0.12, 2.6, length - 2.6), side + 0.04, 4.7, 0.3, Palette.busGlass)
	pair(model, "UpperWindow", Vector3.new(0.12, 3.0, length - 1.6), side + 0.04, 9.1, 0, Palette.busGlass)
	pair(model, "VipStripe", Vector3.new(0.12, 0.9, length - 0.2), side + 0.05, 6.75, 0, Palette.ink)
	pair(model, "Pinstripe", Vector3.new(0.12, 0.2, length - 0.2), side + 0.06, 7.35, 0, Palette.cream)
	pillars(model, { -half * 0.36, half * 0.35, half * 0.65 }, 3.4, 6.0, color)
	pillars(model, { -half * 0.5, -half * 0.05, half * 0.4 }, 7.6, 10.6, color)
	rightDoor(model, -half + 0.6, -half + 2.6, BOTTOM + 0.3, 6.0, side)
	rightDoor(model, -1.4, 0.8, BOTTOM + 0.3, 6.0, side)
	-- ön
	local front = -half - 0.06
	add(model, "Windshield", Vector3.new(WIDTH - 0.8, 3.2, 0.12), CFrame.new(0, 4.4, front), Palette.busGlass)
	add(model, "UpperWindshield", Vector3.new(WIDTH - 0.8, 3.0, 0.12), CFrame.new(0, 9.2, front), Palette.busGlass)
	local display = Vector3.new(WIDTH - 2.4, 0.6, 0.14)
	add(model, "Display", display, CFrame.new(0, 6.85, front), Palette.display, Enum.Material.Neon)
	local light = Vector3.new(1.3, 0.6, 0.14)
	pair(model, "Headlight", light, side - 1.2, BOTTOM + 1.0, front, Palette.headlight, Enum.Material.Neon)
	add(model, "Bumper", Vector3.new(WIDTH + 0.1, 0.7, 0.5), CFrame.new(0, BOTTOM + 0.25, -half - 0.1), Palette.bumper)
	pair(model, "Mirror", Vector3.new(0.25, 1.0, 0.5), side + 0.35, 5.0, -half + 0.6, Palette.ink)
	-- arka
	local rear = half + 0.06
	add(model, "RearWindow", Vector3.new(WIDTH - 2, 2.2, 0.12), CFrame.new(0, 4.6, rear), Palette.busGlass)
	add(model, "UpperRearWindow", Vector3.new(WIDTH - 1.6, 2.6, 0.12), CFrame.new(0, 9.2, rear), Palette.busGlass)
	local tail = Vector3.new(0.8, 1.4, 0.14)
	pair(model, "Taillight", tail, side - 0.7, BOTTOM + 1.7, rear, Palette.taillight, Enum.Material.Neon)
	add(model, "Bumper", Vector3.new(WIDTH + 0.1, 0.7, 0.5), CFrame.new(0, BOTTOM + 0.25, half + 0.1), Palette.bumper)
	-- çatının ön kenarında üç küçük ışık
	for k = -1, 1 do
		local marker = Vector3.new(0.6, 0.3, 0.3)
		add(model, "Marker", marker, CFrame.new(k * 1.6, top + 0.65, -half + 0.6), Palette.display, Enum.Material.Neon)
	end
	axles(model, { -half + 4.2, half - 6.4, half - 3.2 }, 1.4, 1.2, side)
end

local BUILDERS: { [string]: (Model, number, Color3) -> () } = {
	dolmus = buildDolmus,
	midibus = buildMidibus,
	sehir = buildCityBus,
	koruklu = buildKoruklu,
	elektrik = buildElektrik,
	vip_altin = buildVip,
	-- şehirlerarası otobüsler (Config.COACHES): aynı gövdeler, kendi boy ve renkleriyle
	coach_regional = buildMidibus,
	coach_intercity = buildElektrik,
	coach_double = buildVip,
}

--- Config.BUSES / Config.COACHES[modelId] için yeni bir otobüs modeli (Parent'ı boş). Bilinmeyen kimlik → şehir otobüsü.
function BusModels.build(modelId: string): Model
	local definition = Config.busModel(modelId)
	if not definition then
		definition = Config.busModel(FALLBACK)
	end
	assert(definition, "BusModels: yedek model (sehir) Config'de yok")
	local builder: (Model, number, Color3) -> () = BUILDERS[definition.id] or buildCityBus

	local model = Instance.new("Model")
	model.Name = definition.id
	local root = add(model, "Root", Vector3.new(1, 1, 1), CFrame.new(), Palette.ink)
	root.Transparency = 1
	root.CastShadow = false
	model.PrimaryPart = root
	builder(model, definition.length, Color3.fromHex(definition.color))
	model:SetAttribute("BusModel", definition.id)
	return model
end

--- Modelin kabaca boyutu (genişlik, yükseklik, boy); kamera ve önizleme çerçevesi için.
function BusModels.boundsSize(modelId: string): Vector3
	local definition = Config.busModel(modelId) or Config.busModel(FALLBACK)
	assert(definition, "BusModels: yedek model (sehir) Config'de yok")
	local width = if definition.id == "dolmus" then 7.4 else WIDTH
	return Vector3.new(width, HEIGHTS[definition.id] or HEIGHTS[FALLBACK], definition.length)
end

-- ---------------------------------------------------------------- yolcu

local SKINS = {
	Color3.fromHex("#F6D7BE"),
	Color3.fromHex("#F1C9A5"),
	Color3.fromHex("#E0AC84"),
	Color3.fromHex("#C68863"),
	Color3.fromHex("#8D5A3B"),
} :: { Color3 }

local SHIRTS = {
	Color3.fromHex("#D46A4C"),
	Color3.fromHex("#3F8F8C"),
	Color3.fromHex("#F4B63E"),
	Color3.fromHex("#5EA6C4"),
	Color3.fromHex("#E07A7A"),
	Color3.fromHex("#8CC66A"),
	Color3.fromHex("#C9A0DC"),
	Color3.fromHex("#F7EBD0"),
} :: { Color3 }

local PANTS = {
	Color3.fromHex("#4A5D7A"),
	Color3.fromHex("#3B4A5E"),
	Color3.fromHex("#6B5A4A"),
	Color3.fromHex("#7A6A58"),
	Color3.fromHex("#2F3A48"),
} :: { Color3 }

local HAIR = {
	Color3.fromHex("#3A2A1E"),
	Color3.fromHex("#5A3A22"),
	Color3.fromHex("#8A5A2B"),
	Color3.fromHex("#D9B36A"),
	Color3.fromHex("#2A2624"),
	Color3.fromHex("#B8B0A8"),
} :: { Color3 }

local function pick(rng: Random, list: { Color3 }): Color3
	return list[rng:NextInteger(1, #list)]
end

--- Küçük, düşük poligon yolcu (~3 stud). Renkler tohumdan (aynı tohum → aynı kişi). Root ayakların ortasında,
--- yüz −Z yönünde.
function BusModels.passenger(seed: number): Model
	local rng = Random.new(seed)
	local skin = pick(rng, SKINS)
	local shirt = pick(rng, SHIRTS)
	local pants = pick(rng, PANTS)
	local hair = pick(rng, HAIR)
	local hat = rng:NextNumber() < 0.25

	local model = Instance.new("Model")
	model.Name = "Passenger"
	local root = add(model, "Root", Vector3.new(1, 1, 1), CFrame.new(), skin)
	root.Transparency = 1
	root.CastShadow = false
	model.PrimaryPart = root
	add(model, "Legs", Vector3.new(0.85, 1.1, 0.5), CFrame.new(0, 0.55, 0), pants)
	add(model, "Torso", Vector3.new(1.25, 1.05, 0.6), CFrame.new(0, 1.62, 0), shirt)
	addShaped(model, "Head", Vector3.new(0.95, 0.95, 0.95), CFrame.new(0, 2.6, 0), skin, Enum.PartType.Ball)
	for _, x in { -0.17, 0.17 } do
		add(model, "Eye", Vector3.new(0.11, 0.15, 0.05), CFrame.new(x, 2.66, -0.45), Palette.ink)
	end
	if hat then
		add(model, "HatBrim", Vector3.new(1.25, 0.1, 1.25), CFrame.new(0, 2.98, 0), shirt)
		add(model, "Hat", Vector3.new(0.85, 0.45, 0.85), CFrame.new(0, 3.2, 0), shirt)
	else
		add(model, "Hair", Vector3.new(0.98, 0.32, 0.98), CFrame.new(0, 3.0, 0.04), hair)
	end
	return model
end

return BusModels
