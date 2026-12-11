--!strict
-- Garajlar: City.DEPOTS'taki 16 arsa (yol boyunca 32 × içeri 46 stud). Her biri workspace.City.Depots altında
-- "Depot<n>" modeli (DepotIndex niteliği): asfalt avlu (4 sıra × 7 boyalı park bölmesi), yola bağlantı şeridi,
-- alçak çit, kapı direkleri ve iki köşe lambası ("StreetLight"). Avlunun arka sağ köşesinde garaj binası durur
-- ("Building" modeli, Level niteliği): sahibin garaj seviyesiyle büyür (Config.GARAGE_LEVELS, 6 seviye):
--   1 kulübe (tek kapı, tek eğimli çatı) → 2 atölye (iki kapı, beşik çatı, ofis) → 3 depo (üç kapılı hal, ışıklık,
--   arka şeritte saçaklı peron) → 4 istasyon (beşik çatılı hal, saçak, saat kulesi) → 5 otogar (tonozlu hal, cam cephe,
--   daha uzun kule, kapıda kemer) → 6 büyük otogar (sütunlu giriş, ışıklıklı hal, kubbeli ikiz kule, büyük kemer,
--   bayraklar). Bina hep ana blok (u −22,6…−11,2, v 2,7…15,6), arka şerit (u −22,6…−19,2, peron) ve kapı çizgisi
-- (kemer) içinde kalır: park bölmelerine, yola ve duraklara taşmaz. Çatının ve vurgu parçalarının rengi sahibin
-- rengidir; çatının üstünde kuş bakışı okunan eğik tabela (TextLabel "OwnerLabel") sahibin adını yazar. Seviye
-- değişince (Depots.setLevel) yalnız bina yeniden kurulur; boş garaj 1. seviyede görünür.
--
-- Yerel çerçeve: merkez arsanın ortası (Y = City.ROAD_Y), LookVector yola bakar. u = yola doğru uzaklık,
-- v = yan (yerel +X). Park yerleri ve inPlot yalnız City.DEPOTS'tan hesaplanır: dünya kurulmadan da çalışır.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Style = require(ReplicatedStorage.Shared.Style)
local Parts = require(script.Parent.Parts)

local Depots = {}

-- Sahipsiz garaj tabelası (dünya herkese ortak olduğundan iki dilde)
local EMPTY_SIGN = "BOŞ GARAJ · FREE GARAGE"

local HALF_WIDTH = 16 -- arsanın yarı eni (yol boyunca)
local HALF_DEPTH = 23 -- yarı derinliği (yoldan içeri)
local ROAD_U = 27 -- yol düğümünün arsa merkezine uzaklığı
local SLOT_COUNT = 25
local BAYS = 7 -- sıra başına bölme
local ROWS = 4
local BAY_PITCH = 4.3 -- bölme eni (en geniş otobüs 3,6 stud)
local ROW_PITCH = 10 -- bölme boyu
local FRONT_EDGE = HALF_DEPTH - 1.5 -- ön sıranın yola bakan kenarı (u)
local BAY_ORDER: { number } = { 0, -1, 1, -2, 2, -3, 3 } -- önce ortadaki bölmeler
local LAST_ORDER: { number } = { 0, -1, -2, -3 } -- son sıranın sağ üç bölmesi yok: orada ofis durur
local YARD_TOP = 0.02 -- avlunun üstü yol yüzeyinin bu kadar üstünde: altından geçen mahalle yolunu örter
local SLAB = 0.6 -- döşeme kalınlığı
local FENCE = 0.9 -- çit yüksekliği
local GATE = 12 -- kapı aralığı
local SIDES = { -1, 1 }
local WINDOW = Parts.hex("#F7D08A") -- sıcak pencere (gece istemci yakar)
local BALL = Enum.PartType.Ball
local CYLINDER = Enum.PartType.Cylinder
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)

-- Bina bölgesi (yerel u, v). Ana blok arka sağ köşede: son sıranın sağ üç bölmesi yoktur. Peron arka şeritte, son
-- sıranın arkasında. Kemer kapı çizgisinde, yola bağlantı şeridinin üstünde.
local HALL_U, HALL_V = -17.1, 9.15 -- ana hal ortası
local HALL_W, HALL_D = 12.8, 10.6 -- en (v boyunca) ve derinlik (u boyunca): u −22,4…−11,8, v 2,75…15,55
local FRONT_U = HALL_U + HALL_D / 2 -- halin avluya bakan ön yüzü
local SIDE_V = HALL_V - HALL_W / 2 -- halin park bölmelerine bakan yan yüzü
local PLATFORM_U, PLATFORM_V, PLATFORM_W = -21, -6.45, 18.3 -- peron: u −22,6…−19,4, v −15,6…2,7
local TOWER_U, TOWER_VS = -20.4, { 13.4, 4.9 } -- saat kuleleri (ilki arka sağ köşe; ikincisi yalnız 6. seviyede)
local TOWER_SIZE = 3.6
local ARCH_U, ARCH_V = 22.2, 7 -- kemer direkleri (kapı direklerinin hemen dışında; korniş ve tepe topu arsada)
local LAMP_U, LAMP_V = -10.3, 15.3 -- halin önündeki lamba (3. seviyeden)

-- Tabela dünya eksenine hizalıdır: yüzü yukarı ve güneye eğik, yazının üstü kuzeyde (kuzey yukarı kamera okur)
local SIGN_TILT = math.rad(35)
local SIGN_NORMAL = Vector3.new(0, math.cos(SIGN_TILT), math.sin(SIGN_TILT))
local SIGN_UP = Vector3.new(0, math.sin(SIGN_TILT), -math.cos(SIGN_TILT))

type Plot = { x: number, z: number, ux: number, uz: number } -- arsa merkezi ve yola doğru birim vektör
type Sign = { label: TextLabel, accents: { BasePart } }
type Owner = { name: string?, color: Color3? }
-- Kurulan bina: parçalar `model` altına, yerel çerçeve `frame`; sahibin rengini alacak parçalar `accents`
type Build = { model: Model, frame: CFrame, accents: { BasePart } }

local plots: { Plot } = {}
local signs: { [number]: Sign } = {}
local owners: { [number]: Owner } = {}
local levels: { [number]: number } = {} -- istenen seviye (kurulmadan önce de saklanır)
local shown: { [number]: number } = {} -- kurulu binanın seviyesi
local depotModels: { [number]: Model } = {}
local buildings: { [number]: Model } = {}

for _, depot in City.DEPOTS do
	local length = math.sqrt(depot.dirX * depot.dirX + depot.dirZ * depot.dirZ)
	local ux, uz = 0, -1
	if length > 0.001 then
		ux, uz = depot.dirX / length, depot.dirZ / length
	end
	plots[depot.index] = { x = depot.plotX, z = depot.plotZ, ux = ux, uz = uz }
end

local function plotFrame(index: number): CFrame?
	local plot = plots[index]
	if not plot then
		return nil
	end
	local origin = Vector3.new(plot.x, City.ROAD_Y, plot.z)
	return CFrame.lookAt(origin, origin + Vector3.new(plot.ux, 0, plot.uz))
end

local function at(frame: CFrame, u: number, y: number, v: number): CFrame
	return frame * CFrame.new(v, y, -u)
end

-- Yatay döşeme: ortası (u, v), eni v boyunca, boyu u boyunca; üst yüzü yol yüzeyinden `top` yukarıda
local function slab(
	model: Model,
	frame: CFrame,
	name: string,
	u: number,
	v: number,
	width: number,
	depth: number,
	top: number,
	color: Color3
): Part
	local cframe = at(frame, u, top - SLAB / 2, v)
	return Parts.part(model, name, Vector3.new(width, SLAB, depth), cframe, color)
end

-- Avlunun üstünde duran kutu: ortası (u, v), eni v boyunca, boyu u boyunca
local function block(
	model: Model,
	frame: CFrame,
	name: string,
	u: number,
	v: number,
	width: number,
	height: number,
	depth: number,
	color: Color3
): Part
	local cframe = at(frame, u, YARD_TOP + height / 2, v)
	return Parts.part(model, name, Vector3.new(width, height, depth), cframe, color)
end

-- Sahibi olan garajda neon yanan vurgu parçaları (tabela çerçevesi, saçak ve tente kenarı, bayrak); büyük vurgular
-- (çatı, kubbe, tonoz) sahibinin renginde ama düz malzemede kalır: garaj parlamaya boğulmaz
local NEON_ACCENTS: { [string]: boolean } = { Accent = true, CanopyEdge = true, AwningTrim = true, Flag = true }

-- Avlu lambası: kısa direk, tepesinde neon küre; ışığı gece istemci yakar ("StreetLight")
local function lamp(model: Model, base: CFrame)
	local pole = base * CFrame.new(0, 1.7, 0) * UPRIGHT
	Parts.shaped(model, "LampPole", Vector3.new(3.4, 0.3, 0.3), pole, Palette.ink, CYLINDER)
	local size = Vector3.new(0.9, 0.9, 0.9)
	local head = Parts.shaped(model, "LampHead", size, base * CFrame.new(0, 3.7, 0), Style.neon.lamp, BALL)
	head.Material = Enum.Material.Neon
	local light = Instance.new("PointLight")
	light.Name = "Light"
	light.Enabled = false
	light.Range = 18
	light.Brightness = 1.3
	light.Color = Palette.lightWarm
	light.Shadows = false
	CollectionService:AddTag(light, "StreetLight")
	light.Parent = head
end

-- Tabelayı ve vurgu parçalarını sahibine göre boyar
local function applyOwner(index: number)
	local sign = signs[index]
	if not sign then
		return
	end
	local owner = owners[index]
	local name = if owner then owner.name else nil
	local color = if owner then owner.color else nil
	local accent = Palette.vacant -- boş garaj: sönük "satılık" rengi; sahibinin rengi neon tabelada parlar
	local owned = name ~= nil and name ~= ""
	if owned then
		sign.label.Text = name :: string
		accent = color or Palette.gold
	else
		sign.label.Text = EMPTY_SIGN
	end
	for _, part in sign.accents do
		part.Color = accent
		if NEON_ACCENTS[part.Name] then
			part.Material = if owned then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
end

-- ---------------------------------------------------------------- bina parçaları (yerel u, v; yükseklik avludan)

-- Kutu: ortası (u, v), eni v boyunca, boyu u boyunca, tabanı avludan `base` yukarıda
local function box(
	b: Build,
	name: string,
	u: number,
	v: number,
	width: number,
	height: number,
	depth: number,
	color: Color3,
	base: number?
): Part
	local cframe = at(b.frame, u, YARD_TOP + (base or 0) + height / 2, v)
	return Parts.part(b.model, name, Vector3.new(width, height, depth), cframe, color)
end

-- Sahibin rengini alacak parça (rengi applyOwner verir)
local function accent(b: Build, part: BasePart): BasePart
	table.insert(b.accents, part)
	return part
end

-- Tek eğimli çatı (vurgu): arka kenar yüksek, yola doğru iner
local function leanRoof(b: Build, u: number, v: number, width: number, depth: number, rise: number, base: number)
	local cframe = at(b.frame, u, YARD_TOP + base + rise / 2, v)
	local roof = Parts.wedge(b.model, "Roof", Vector3.new(width, rise, depth), cframe, Palette.vacant)
	accent(b, Parts.shadow(roof))
end

-- Beşik çatı (vurgu), iki kama: mahya v boyunca (alongU false: yola ve arkaya iner) ya da u boyunca (yanlara iner)
local function gable(
	b: Build,
	name: string,
	u: number,
	v: number,
	width: number,
	depth: number,
	rise: number,
	base: number,
	alongU: boolean
)
	local y = YARD_TOP + base + rise / 2
	-- alongU: dönmüş kamanın X'i u boyunca, Z'si v boyunca; iki durumda da yüksek kenar ortada (mahyada)
	local size = if alongU then Vector3.new(depth, rise, width / 2) else Vector3.new(width, rise, depth / 2)
	for _, side in SIDES do
		local cframe = if alongU
			then at(b.frame, u, y, v + side * width / 4) * CFrame.Angles(0, -side * math.pi / 2, 0)
			else at(b.frame, u + side * depth / 4, y, v) * CFrame.Angles(0, if side > 0 then 0 else math.pi, 0)
		accent(b, Parts.shadow(Parts.wedge(b.model, name, size, cframe, Palette.vacant)))
	end
end

-- Dik silindir (sütun, kule tabanı, kubbe): tabanı avludan `base` yukarıda
local function column(b: Build, name: string, u: number, v: number, diameter: number, height: number, base: number)
	local cframe = at(b.frame, u, YARD_TOP + base + height / 2, v) * UPRIGHT
	local size = Vector3.new(height, diameter, diameter)
	return Parts.shaped(b.model, name, size, cframe, Palette.trim, CYLINDER)
end

local function ball(b: Build, name: string, u: number, v: number, diameter: number, y: number, color: Color3): Part
	local size = Vector3.new(diameter, diameter, diameter)
	return Parts.shaped(b.model, name, size, at(b.frame, u, YARD_TOP + y, v), color, BALL)
end

-- Gece yanan pencere: duvar yüzünde ince cam. alongU true: yüz yana (±v) bakar, pencere u boyunca uzanır
local function window(b: Build, u: number, v: number, width: number, height: number, base: number, alongU: boolean)
	local size = if alongU then Vector3.new(0.2, height, width) else Vector3.new(width, height, 0.2)
	local cframe = at(b.frame, u, YARD_TOP + base + height / 2, v)
	CollectionService:AddTag(Parts.part(b.model, "Window", size, cframe, WINDOW), "Window")
end

-- Saat: kadran ve iki ibre (saat üç). facesU true: yola (+u) bakar; değilse park bölmelerine (−v) bakar
local function clock(b: Build, u: number, v: number, y: number, diameter: number, facesU: boolean)
	local disc = at(b.frame, u, YARD_TOP + y, v)
	if facesU then
		disc *= CFrame.Angles(0, math.pi / 2, 0) -- silindirin ekseni u boyunca
	end
	local discSize = Vector3.new(0.2, diameter, diameter)
	Parts.shaped(b.model, "ClockFace", discSize, disc, Palette.cream, CYLINDER)
	local hu, hv = if facesU then u + 0.14 else u, if facesU then v else v - 0.14
	local long, thin = diameter * 0.4, 0.14
	local minute = if facesU then Vector3.new(thin, long, 0.06) else Vector3.new(0.06, long, thin)
	Parts.part(b.model, "ClockHand", minute, at(b.frame, hu, YARD_TOP + y + long / 2, hv), Palette.ink)
	local short = long * 0.75
	local hour = if facesU then Vector3.new(short, thin, 0.06) else Vector3.new(0.06, thin, short)
	local au, av = if facesU then hu else hu + short / 2, if facesU then hv + short / 2 else hv
	Parts.part(b.model, "ClockHand", hour, at(b.frame, au, YARD_TOP + y, av), Palette.ink)
end

-- Sahibin adını yazan eğik tabela (ortası avludan `height` yukarıda), arkasında vurgu çerçeve, kuzey yanında destek.
-- Tabela dünya eksenine hizalıdır, arsa ise her yöne dönük olabilir: eni en çok 12 stud (her yönde arsada kalır)
local function ownerSign(b: Build, u: number, v: number, height: number, width: number): TextLabel
	local centre = at(b.frame, u, YARD_TOP + height, v).Position
	local signFrame = CFrame.lookAt(centre, centre + SIGN_NORMAL, SIGN_UP)
	local board = Parts.part(b.model, "OwnerSign", Vector3.new(width, 3, 0.3), signFrame, Palette.ink)
	local label = Parts.sign(board, Enum.NormalId.Front, EMPTY_SIGN, Palette.cream, "OwnerLabel")
	local borderSize = Vector3.new(width + 0.8, 3.8, 0.3)
	accent(b, Parts.part(b.model, "Accent", borderSize, signFrame * CFrame.new(0, 0, 0.2), Palette.vacant))
	local stand = CFrame.new(centre + Vector3.new(0, -0.45, -0.8))
	Parts.part(b.model, "SignStand", Vector3.new(width - 2, 1.3, 0.4), stand, Palette.ink)
	return label
end

-- Ana bloğun zemini (beton)
local function pad(b: Build)
	box(b, "Pad", HALL_U, HALL_V, HALL_W + 0.4, 0.06, HALL_D + 0.4, Palette.paving)
end

-- Hal gövdesi: taş kaide, duvarlar ve (cornice > 0 ise) üstte açık renk korniş
local function hall(b: Build, height: number, color: Color3, cornice: number)
	box(b, "Plinth", HALL_U, HALL_V, HALL_W + 0.2, 0.7, HALL_D + 0.2, Palette.stone)
	Parts.shadow(box(b, "Hall", HALL_U, HALL_V, HALL_W, height, HALL_D, color))
	if cornice > 0 then
		box(b, "Cornice", HALL_U, HALL_V, HALL_W + 0.4, cornice, HALL_D + 0.4, Palette.trim, height)
	end
	for _, du in { 0.5, 3.5 } do -- kule kaidesinin önünde kalır
		window(b, HALL_U + du, SIDE_V - 0.02, 1.8, 1.2, 1.8, true)
	end
end

-- Arka şeritte peron: kaldırım, sarı kenar çizgisi, direkli saçak (ön kenarı vurgu rengi), banklar
local function platform(b: Build, posts: number, benches: number, ridge: boolean)
	box(b, "Platform", PLATFORM_U, PLATFORM_V, PLATFORM_W, 0.35, 3.2, Palette.paving)
	box(b, "PlatformEdge", PLATFORM_U + 1.55, PLATFORM_V, PLATFORM_W, 0.37, 0.15, Palette.markingYellow)
	local top = 4.4
	-- saçak direkleri arka kenarda: son sıraya uzun (körüklü) araç park edince ön kenara taşabilir
	Parts.shadow(box(b, "Canopy", PLATFORM_U + 0.05, PLATFORM_V, PLATFORM_W, 0.3, 3.4, Palette.trim, top))
	accent(b, box(b, "CanopyEdge", PLATFORM_U + 1.65, PLATFORM_V, PLATFORM_W, 0.45, 0.3, Palette.vacant, top - 0.1))
	if ridge then
		local cap =
			box(b, "CanopyRidge", PLATFORM_U - 0.2, PLATFORM_V, PLATFORM_W - 1, 0.5, 1, Palette.vacant, top + 0.3)
		accent(b, cap)
	end
	local span = PLATFORM_W - 2.4
	for k = 0, posts - 1 do
		local v = PLATFORM_V - span / 2 + k * span / (posts - 1)
		box(b, "CanopyPost", PLATFORM_U - 1.2, v, 0.35, top, 0.35, Palette.metal)
	end
	for k = 1, benches do
		local v = PLATFORM_V - PLATFORM_W / 2 + k * PLATFORM_W / (benches + 1)
		box(b, "Bench", PLATFORM_U - 0.9, v, 2.4, 0.45, 0.7, Palette.wood, 0.35)
	end
end

-- Saat kulesi: taş kaide, gövde, korniş, saat (yola bakan yüzde; full ise park bölmelerine bakan yüzde de) ve tepe:
-- beşik çatı ya da (dome) kubbe; ucunda altın top
local function tower(b: Build, v: number, height: number, full: boolean, dome: boolean)
	local u, size = TOWER_U, TOWER_SIZE
	box(b, "TowerBase", u, v, size + 0.5, 1.2, size + 0.5, Palette.stone)
	Parts.shadow(box(b, "Tower", u, v, size, height, size, Palette.wall))
	if dome then
		box(b, "Belfry", u, v, size + 0.12, 1.4, size + 0.12, Palette.woodDark, height - 2.2)
	end
	box(b, "TowerCornice", u, v, size + 0.5, 0.4, size + 0.5, Palette.trim, height)
	local top: number
	if dome then
		local diameter = size - 0.2
		accent(b, Parts.shadow(ball(b, "Dome", u, v, diameter, height + 0.4, Palette.vacant)))
		top = height + 0.4 + diameter / 2
	else
		gable(b, "TowerRoof", u, v, size + 0.6, size + 0.6, 2.2, height + 0.4, true)
		top = height + 2.6
	end
	ball(b, "Finial", u, v, 0.7, top + 0.3, Palette.gold)
	local clockY = height - (if dome then 3.6 else 1.9)
	clock(b, u + size / 2 + 0.1, v, clockY, 2.4, true)
	if full then
		clock(b, u, v - size / 2 - 0.1, clockY, 2.4, false)
	end
end

-- Kapı çizgisinde kemer: iki taş direk, vurgu renginde kiriş, direklerin üstünde altın toplar (grand: korniş ve
-- ortada büyük top). Direkler kapı direklerinin dışında, otobüsler altından geçer.
local function arch(b: Build, height: number, grand: boolean)
	for _, side in SIDES do
		Parts.shadow(box(b, "ArchPylon", ARCH_U, side * ARCH_V, 1, height, 1, Palette.stone))
	end
	local beamWidth = ARCH_V * 2 + 1
	accent(b, Parts.shadow(box(b, "ArchBeam", ARCH_U, 0, beamWidth, 1.1, 1, Palette.vacant, height - 0.1)))
	local top = height + 1
	if grand then
		box(b, "ArchCornice", ARCH_U, 0, beamWidth + 0.6, 0.35, 1.3, Palette.trim, top)
		top += 0.35
		ball(b, "ArchStar", ARCH_U, 0, 1.2, top + 0.6, Palette.gold)
	end
	for _, side in SIDES do
		ball(b, "ArchFinial", ARCH_U, side * ARCH_V, 0.7, top + 0.35, Palette.gold)
	end
end

-- Giriş yanında çiçeklik ve yuvarlak çalı
local function planters(b: Build)
	for _, side in SIDES do
		local v = HALL_V + side * 2.6
		box(b, "Planter", FRONT_U + 0.8, v, 1.1, 0.6, 1.1, Palette.stone)
		ball(b, "Shrub", FRONT_U + 0.8, v, 1, 1, Palette.grassDark)
	end
end

-- Yola bakan yüzde saçak (açık renk) ve altında vurgu şeridi
local function awning(b: Build, base: number)
	box(b, "Awning", FRONT_U + 0.7, HALL_V, 8, 0.25, 1.4, Palette.trim, base)
	accent(b, box(b, "AwningTrim", FRONT_U + 1.35, HALL_V, 8, 0.4, 0.12, Palette.vacant, base - 0.15))
end

-- ---------------------------------------------------------------- seviyeler (her biri sahibin tabelasını döndürür)

-- 1 · Kulübe: ahşap baraka, tek eğimli çatı, sürgülü kapı, sandık ve lamba (10 parça)
local function buildShed(b: Build): TextLabel
	local u, v = -17.4, 10.4 -- u −20,4…−14,4, v 6,9…13,9
	Parts.shadow(box(b, "Shed", u, v, 7, 2.6, 6, Palette.wood))
	leanRoof(b, u, v, 7.8, 6.8, 1.1, 2.6)
	box(b, "Door", u + 3.07, v - 0.6, 3.4, 2.2, 0.15, Palette.metal)
	window(b, u, v - 3.52, 1.4, 0.9, 1.2, true)
	box(b, "Crate", -13.2, 14.4, 1.1, 1.1, 1.1, Palette.woodDark)
	lamp(b.model, at(b.frame, -12.4, YARD_TOP, 4.2))
	return ownerSign(b, u, v, 4.7, 9)
end

-- 2 · Atölye: krem iki kapılı garaj, beşik çatı, yanda küçük ofis, yakıt pompası (17 parça)
local function buildGarage(b: Build): TextLabel
	pad(b)
	local u, v, width, depth, height = -17.2, 10.1, 10.8, 8.4, 3.4 -- u −21,4…−13, v 4,7…15,5
	Parts.shadow(box(b, "Garage", u, v, width, height, depth, Palette.wall))
	gable(b, "Roof", u, v, width + 0.8, depth + 0.8, 1.6, height, false)
	local front = u + depth / 2 + 0.07
	for _, dv in SIDES do
		box(b, "BayDoor", front, v + dv * 2.4, 3.6, 2.8, 0.15, Palette.metal)
	end
	box(b, "DoorBand", front + 0.02, v, width, 0.3, 0.12, Palette.trim, 3)
	local officeU, officeV = -19.2, 3.75 -- yan duvara yaslı: v 2,8…4,7
	Parts.shadow(box(b, "Office", officeU, officeV, 1.9, 2.4, 3.4, Palette.walls[2]))
	box(b, "OfficeRoof", officeU, officeV, 2.3, 0.25, 3.8, Palette.trim, 2.4)
	window(b, officeU, officeV - 0.97, 1.6, 0.9, 1.2, true)
	window(b, -15, v - width / 2 - 0.02, 1.8, 1, 1.5, true)
	box(b, "Pump", -12.2, 14.6, 0.8, 1.6, 0.6, Palette.terracotta)
	lamp(b.model, at(b.frame, -12.2, YARD_TOP, 3.4))
	return ownerSign(b, u, v, height + 1.6 + 1, 10)
end

-- 3 · Depo: üç kapılı geniş hal, düz çatıda cam ışıklık, arka şeritte saçaklı peron (26 parça)
local function buildHall(b: Build): TextLabel
	pad(b)
	platform(b, 3, 2, false)
	local height = 4.2
	hall(b, height, Palette.walls[8], 0)
	accent(b, Parts.shadow(box(b, "Roof", HALL_U, HALL_V, HALL_W + 0.6, 0.4, HALL_D + 0.6, Palette.vacant, height)))
	box(b, "Clerestory", HALL_U, HALL_V, HALL_W - 1.8, 1.1, 3.6, Palette.glass, height + 0.4)
	accent(b, box(b, "ClerestoryCap", HALL_U, HALL_V, HALL_W - 1.4, 0.3, 4.2, Palette.vacant, height + 1.5))
	local front = FRONT_U + 0.07
	for _, dv in { -4, 0, 4 } do
		box(b, "BayDoor", front, HALL_V + dv, 3.2, 3.2, 0.15, Palette.metal)
	end
	box(b, "Lintel", front + 0.03, HALL_V, HALL_W, 0.35, 0.12, Palette.trim, 3.45)
	lamp(b.model, at(b.frame, LAMP_U, YARD_TOP, LAMP_V))
	return ownerSign(b, HALL_U, HALL_V, height + 1.8 + 1.2, 11)
end

-- 4 · İstasyon: beşik çatılı yolcu hali, giriş saçağı, çiçeklikler, saat kulesi, peron (43 parça)
local function buildStation(b: Build): TextLabel
	pad(b)
	platform(b, 3, 2, false)
	local height = 4.8
	hall(b, height, Palette.walls[2], 0.4)
	gable(b, "Roof", HALL_U, HALL_V, HALL_W + 0.6, HALL_D + 0.6, 2.6, height + 0.4, false)
	local front = FRONT_U + 0.07
	box(b, "Entrance", front, HALL_V, 2.8, 3.2, 0.15, Palette.woodDark)
	for _, side in SIDES do
		window(b, front + 0.02, HALL_V + side * 4.2, 2.2, 2.4, 1.4, false)
	end
	awning(b, 3.6)
	planters(b)
	tower(b, TOWER_VS[1], 11, true, false)
	lamp(b.model, at(b.frame, LAMP_U, YARD_TOP, LAMP_V))
	return ownerSign(b, HALL_U + 0.6, HALL_V, height + 0.4 + 2.6 + 1.2, 11.5)
end

-- 5 · Otogar: tonoz çatılı hal (vurgu rengi, açık renk kaburgalar), cam cephe, uzun saat kulesi, kapıda kemer,
-- sırtlı peron saçağı (52 parça)
local function buildTerminal(b: Build): TextLabel
	pad(b)
	platform(b, 4, 3, true)
	local height = 5.2
	hall(b, height, Palette.walls[5], 0.45)
	-- tonoz: yarısı halin içinde kalan yatık silindir (ekseni v boyunca); kule köşesine varmadan biter
	local radius, crown = 4.8, height + 0.45 + 3.8
	local vaultV, vaultLength = 7.25, 8.2
	local axis = at(b.frame, HALL_U, YARD_TOP + crown - radius, vaultV)
	local vaultSize = Vector3.new(vaultLength, radius * 2, radius * 2)
	accent(b, Parts.shadow(Parts.shaped(b.model, "Vault", vaultSize, axis, Palette.vacant, CYLINDER)))
	for _, dv in { -3.25, 0, 3.25 } do
		local rib = at(b.frame, HALL_U, YARD_TOP + crown - radius, vaultV + dv)
		local ribSize = Vector3.new(0.35, radius * 2 + 0.3, radius * 2 + 0.3)
		Parts.shaped(b.model, "VaultRib", ribSize, rib, Palette.trim, CYLINDER)
	end
	local front = FRONT_U + 0.07
	box(b, "GlassFront", front, HALL_V, 9.4, 3.6, 0.18, Palette.glassBright, 0.9)
	box(b, "Entrance", front + 0.05, HALL_V, 2.6, 2.8, 0.15, Palette.woodDark)
	awning(b, 4)
	planters(b)
	tower(b, TOWER_VS[1], 14, true, false)
	arch(b, 7, false)
	lamp(b.model, at(b.frame, LAMP_U, YARD_TOP, LAMP_V))
	return ownerSign(b, HALL_U + 0.6, HALL_V, crown + 1.2, 12)
end

-- 6 · Büyük otogar: sütunlu giriş ve alınlık, cam cephe, ışıklıklı düz çatı, kubbeli ikiz saat kulesi, büyük kemer,
-- yan çitlerde iki bayrak, sırtlı peron saçağı (64 parça)
local function buildGrand(b: Build): TextLabel
	pad(b)
	platform(b, 4, 3, true)
	local height = 6.2
	hall(b, height, Palette.trim, 0.45)
	local attic = height + 0.45
	box(b, "Attic", HALL_U, HALL_V, HALL_W - 0.8, 0.8, HALL_D - 0.8, Palette.stone, attic)
	local roofTop = attic + 0.8
	box(b, "Skylight", HALL_U + 0.5, HALL_V, 7.4, 1, 3.2, Palette.glassBright, roofTop)
	accent(b, box(b, "SkylightCap", HALL_U + 0.5, HALL_V, 7.8, 0.3, 3.6, Palette.vacant, roofTop + 1))
	-- sütunlu giriş: dört sütun, üstünde düz saçak ve vurgu renginde alınlık
	local porchU = FRONT_U + 1
	for _, v in { 4, 7.4, 10.9, 14.3 } do
		column(b, "Column", porchU, v, 0.8, 5.4, 0)
	end
	Parts.shadow(box(b, "Portico", porchU - 0.2, HALL_V, HALL_W - 0.2, 0.5, 2, Palette.trim, 5.4))
	gable(b, "Pediment", porchU - 0.2, HALL_V, 6, 2, 1.3, 5.9, true)
	local front = FRONT_U + 0.07
	box(b, "GlassFront", front, HALL_V, 10, 4.2, 0.18, Palette.glassBright, 1)
	box(b, "Entrance", front + 0.05, HALL_V, 2.6, 3, 0.15, Palette.woodDark)
	for _, v in TOWER_VS do
		tower(b, v, 15, false, true)
	end
	arch(b, 8.4, true)
	for _, side in SIDES do
		local v = side * (HALF_WIDTH - 0.45)
		box(b, "FlagPole", 16, v, 0.2, 6.5, 0.2, Palette.metal)
		accent(b, box(b, "Flag", 15, v, 0.08, 1.1, 1.8, Palette.vacant, 5.2))
	end
	lamp(b.model, at(b.frame, LAMP_U, YARD_TOP, LAMP_V))
	return ownerSign(b, HALL_U + 0.6, HALL_V, roofTop + 1.3 + 1.2, 12)
end

-- Seviye sırasıyla (Config.GARAGE_LEVELS ile aynı sayı)
local BUILDERS: { (Build) -> TextLabel } = {
	buildShed,
	buildGarage,
	buildHall,
	buildStation,
	buildTerminal,
	buildGrand,
}

local function clampLevel(level: number): number
	return math.clamp(math.floor(if level == level then level else 1), 1, #BUILDERS)
end

-- Garajın binasını (yeniden) kurar: eskisi kalkar, yenisi "Building" modeli olarak gelir; tabela sahibine boyanır
local function raise(index: number)
	local depotModel = depotModels[index]
	local frame = plotFrame(index)
	if not depotModel or not frame then
		return
	end
	local level = clampLevel(levels[index] or 1)
	local old = buildings[index]
	if old then
		old:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = "Building"
	model:SetAttribute("Level", level)
	local b: Build = { model = model, frame = frame, accents = {} }
	local label = BUILDERS[level](b)
	model.Parent = depotModel
	buildings[index] = model
	shown[index] = level
	signs[index] = { label = label, accents = b.accents }
	applyOwner(index)
end

local function buildYard(folder: Folder, depot: City.Depot, frame: CFrame): Model
	local model = Instance.new("Model")
	model.Name = `Depot{depot.index}`
	model:SetAttribute("DepotIndex", depot.index)
	model:SetAttribute("DepotName", depot.name)

	-- bordür, avlu ve yola bağlantı şeridi (şerit yol yüzeyinin altında kalır: yalnız aradaki boşluk görünür)
	slab(model, frame, "Kerb", 0, 0, HALF_WIDTH * 2 + 1.2, HALF_DEPTH * 2 + 1.2, -0.08, Palette.curb)
	local yard = slab(model, frame, "Yard", 0, 0, HALF_WIDTH * 2, HALF_DEPTH * 2, YARD_TOP, Palette.yard)
	local driveU = (HALF_DEPTH + ROAD_U) / 2
	slab(model, frame, "Driveway", driveU, 0, GATE - 1, ROAD_U - HALF_DEPTH + 0.6, -0.1, Palette.asphalt)

	-- park bölmeleri: bölme çizgileri ve sıra çizgileri
	local lineTop = YARD_TOP + 0.04
	for k = 0, BAYS do
		local rows = if k <= #LAST_ORDER then ROWS else ROWS - 1
		local length = rows * ROW_PITCH
		local lineV = (k - BAYS / 2) * BAY_PITCH
		slab(model, frame, "BayLine", FRONT_EDGE - length / 2, lineV, 0.2, length, lineTop, Palette.marking)
	end
	for row = 0, ROWS do
		local bays = if row < ROWS then BAYS else #LAST_ORDER
		local lineU = FRONT_EDGE - row * ROW_PITCH
		local lineV = (bays - BAYS) / 2 * BAY_PITCH
		slab(model, frame, "BayLine", lineU, lineV, bays * BAY_PITCH, 0.2, lineTop, Palette.marking)
	end

	-- alçak çit (arka, iki yan, kapı aralığı bırakan ön parçalar), kapı direkleri ve ön köşe lambaları
	local edgeU, edgeV = HALF_DEPTH - 0.15, HALF_WIDTH - 0.15
	local wing = HALF_WIDTH - GATE / 2
	block(model, frame, "Fence", -edgeU, 0, HALF_WIDTH * 2, FENCE, 0.3, Palette.trim)
	for _, side in SIDES do
		block(model, frame, "Fence", 0, side * edgeV, 0.3, FENCE, HALF_DEPTH * 2, Palette.trim)
		block(model, frame, "Fence", edgeU, side * (GATE + wing) / 2, wing, FENCE, 0.3, Palette.trim)
		block(model, frame, "GatePost", edgeU, side * GATE / 2, 0.8, 1.9, 0.8, Palette.ink)
		lamp(model, at(frame, edgeU - 1.2, YARD_TOP, side * (edgeV - 1.2)))
	end

	model.PrimaryPart = yard
	model.Parent = folder
	return model
end

--- 25 park yeri: ön sıradan (yola en yakın) başlar, sıra içinde ortadaki bölmeler önce. Konum otobüsün taban
--- ortası (Y = City.ROAD_Y), LookVector yola bakar. Bilinmeyen garajda boş liste.
function Depots.parkingSlots(index: number): { CFrame }
	local slots: { CFrame } = {}
	local frame = plotFrame(index)
	if not frame then
		return slots
	end
	for row = 0, ROWS - 1 do
		local u = FRONT_EDGE - (row + 0.5) * ROW_PITCH
		local order: { number } = if row == ROWS - 1 then LAST_ORDER else BAY_ORDER
		for _, bay in order do
			if #slots < SLOT_COUNT then
				table.insert(slots, at(frame, u, 0, bay * BAY_PITCH))
			end
		end
	end
	return slots
end

--- Nokta bir garaj arsasının (avlu + yola bağlantı) içinde ya da `margin` stud yakınında mı?
function Depots.inPlot(x: number, z: number, margin: number?): boolean
	local m = margin or 0
	local reach = ROAD_U + HALF_WIDTH + m
	for _, plot in plots do
		local dx, dz = x - plot.x, z - plot.z
		if math.abs(dx) < reach and math.abs(dz) < reach then
			local u = dx * plot.ux + dz * plot.uz
			local v = dx * plot.uz - dz * plot.ux
			if u >= -HALF_DEPTH - m and u <= ROAD_U + m and math.abs(v) <= HALF_WIDTH + m then
				return true
			end
		end
	end
	return false
end

--- Tabela: sahip adı (yoksa "BOŞ GARAJ · FREE GARAGE") ve vurgu rengi (sahipsiz: nötr; renk verilmezse altın).
--- Dünya kurulmadan çağrılırsa saklanır, kurulunca uygulanır.
function Depots.setOwner(index: number, ownerName: string?, color: Color3?)
	owners[index] = { name = ownerName, color = color }
	applyOwner(index)
end

--- Garaj binasının seviyesi (1..Depots.LEVELS; aralık dışı değer kırpılır). Bina yalnız seviye değişince yeniden
--- kurulur. Dünya kurulmadan çağrılırsa saklanır, kurulunca o seviyede kurulur.
function Depots.setLevel(index: number, level: number)
	if not plots[index] then
		return
	end
	local clamped = clampLevel(level)
	levels[index] = clamped
	if depotModels[index] and shown[index] ~= clamped then
		raise(index)
	end
end

--- Kurulu binanın seviyesi (dünya kurulmadıysa istenen seviye; bilinmeyen garajda 1).
function Depots.levelOf(index: number): number
	return shown[index] or levels[index] or 1
end

--- Bina seviyesi sayısı (Config.GARAGE_LEVELS ile aynı olmalı; testler denetler).
Depots.LEVELS = #BUILDERS

--- Garajları `parent` altındaki Depots klasörüne kurar.
function Depots.build(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Depots"
	local pace = Parts.pacer(1)
	for _, depot in City.DEPOTS do
		local frame = plotFrame(depot.index)
		if frame then
			depotModels[depot.index] = buildYard(folder, depot, frame)
			raise(depot.index)
		end
		pace()
	end
	folder.Parent = parent
end

return Depots
