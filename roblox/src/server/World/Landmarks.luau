--!strict
-- Ünlü mekânlar: City.LANDMARKS'taki 25 simge, türüne ve adına göre elle kurulmuş düşük poligon özgün modeller
-- (cami, saray, hisar, stadyum, sarnıç, kule, gar, meydan, çarşı, üniversite, park, kilise). Her biri
-- workspace.City.Landmarks altında adını taşıyan Model; parçaları gölge düşürür, kuş bakışı siluetiyle seçilir.
--
-- Yerleşim: simge verideki noktaya konur; ayak izi yola, durağa ya da başka bir simgeye değiyorsa en yakın boş
-- yere kaydırılır, gerekirse döndürülür ya da küçültülür. Kıyıdaki yapıların ön cephesi (yerel −Z) suya, camilerin
-- arka duvarı kıbleye (güneydoğu) döner.
-- Landmarks.near bu ayak izlerinden yanıt verir (yapılar ve ağaçlar simgelerin üstüne konmaz).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local CityStore = require(script.Parent.Parent.Lib.CityStore)
local Depots = require(script.Parent.Depots)
local Parts = require(script.Parent.Parts)
local Roads = require(script.Parent.Roads)
local Stops = require(script.Parent.Stops)

local Landmarks = {}

local PLINTH = 0.5 -- taban döşemesinin üstü: yapılar bunun üstüne oturur (yerel birim)
local PROBE = 2 -- ayak izini yoklayan noktaların aralığı (stud)
local ROAD_GAP = 1 -- yoklama noktasının çevresinde yol aranan pay (aralığın yarısı: arada boşluk kalmaz)
local STOP_GAP = 3 -- yoklama noktasının çevresinde durak platformu aranan pay
local NODE_GAP = 7.5 -- ayak izinin durak düğümüne uzaklığı: yerdeki altın halka açıkta kalır
local PLAZA_GAP = 4 -- meydan anıtının durak düğümüne uzaklığı (meydanın döşemesi durağın altına uzanabilir)
local MIN_SIZE = 14 -- küçültülen simgenin uzun kenarı bundan kısa olmaz
local QIBLA = math.rad(28) -- camilerin duruşu: arka duvar güneydoğuya bakar
local GROUND_PAD = 0.05 -- yer döşemelerinin üstü: yolların ve durak halkalarının altında kalır
local SIDES = { -1, 1 }
local CYLINDER = Enum.PartType.Cylinder
local BALL = Enum.PartType.Ball
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)
local HALF_TURN = CFrame.Angles(0, math.pi, 0)

local STONE = Palette.stone
local LIMESTONE = Parts.hex("#EAE2CF")
local MARBLE = Parts.hex("#F4EFE6")
local SANDSTONE = Parts.hex("#DCC6A2")
local RAMPART = Parts.hex("#C6B99F")
local BRICK = Parts.hex("#D9A08A")
local ROSE_STONE = Parts.hex("#C9A58E")
local BRONZE = Parts.hex("#6D5B45")
local LEAD = Parts.hex("#9FB2BE")
local LEAD_BLUE = Parts.hex("#86A6C6")
local SLATE = Parts.hex("#5F6B78")
-- çimenler gece yeşili (taş gövdeler açık kalır: ışıklandırılmış gibi; altın süsler World'ün neon aşamasında parlar);
-- sahalar projektör altında biraz daha açık
local LAWN = Parts.hex("#245C3A")
local PARK_LAWN = Parts.hex("#1F5236")
local PITCH = Parts.hex("#2F7A40")
local PITCH_LIGHT = Parts.hex("#3A8A4A")
local CANOPY = Parts.hex("#F2F0EA")
local FLAG = Parts.hex("#D8343A")
local WINDOW = Parts.hex("#F7D08A") -- sıcak pencere (gece istemci yakar)
local WATER = Palette.seaLight

type Kit = {
	model: Model,
	frame: CFrame, -- zemindeki (Y = 0) yerel çerçeve; ön cephe −Z
	scale: number, -- yerel birimler bununla çarpılır
	rng: () -> number,
}

type Spec = {
	build: (Kit) -> (),
	w: number, -- ayak izi (ölçeksiz): en × derinlik
	d: number,
	scale: number,
	yaw: number, -- duruş (radyan); kıyı yapılarında suyun yönü kullanılır
	shore: boolean, -- ön cephe en yakın suya döner
	fixed: boolean, -- yerinden oynatılmaz
	round: boolean, -- ayak izi oval: köşeler yoklanmaz
	apron: number, -- ayak izinin çevresinde boş bırakılan ek pay (meydan)
}

type Area = { x: number, z: number, halfW: number, halfD: number, cos: number, sin: number, reach: number }
type Try = { shift: number, shrink: number, cost: number }

local areas: { Area } = {} -- yerleşmiş simgelerin ayak izleri

-- Yer arama sırası: az kaydırma ve az küçültme önce. Uzak kaydırmalar, verideki noktası nehrin ya da gölün
-- üstüne düşen simgeyi (köprü, kıyıdaki dönme dolap) karaya taşımak için
local TRIES: { Try } = {}
for _, shift in { 0, 3, 6, 9, 12, 16, 20, 24, 30, 36, 44, 52 } do
	for _, shrink in { 1, 0.85, 0.72, 0.62, 0.55 } do
		table.insert(TRIES, { shift = shift, shrink = shrink, cost = shift + (1 - shrink) * 40 })
	end
end
table.sort(TRIES, function(p: Try, q: Try): boolean
	return p.cost < q.cost
end)

-- ---------------------------------------------------------------- parça yardımcıları
-- Konumlar yerel ve ölçeksizdir: (x, z) taban ortası, y tabanın yüksekliği (kürede merkezin yüksekliği).

local function box(
	kit: Kit,
	name: string,
	w: number,
	h: number,
	d: number,
	x: number,
	y: number,
	z: number,
	color: Color3
): BasePart
	local s = kit.scale
	local cframe = kit.frame * CFrame.new(x * s, (y + h / 2) * s, z * s)
	return Parts.shadow(Parts.part(kit.model, name, Vector3.new(w * s, h * s, d * s), cframe, color))
end

-- Dik silindir
local function tube(
	kit: Kit,
	name: string,
	dia: number,
	h: number,
	x: number,
	y: number,
	z: number,
	color: Color3
): BasePart
	local s = kit.scale
	local cframe = kit.frame * CFrame.new(x * s, (y + h / 2) * s, z * s) * UPRIGHT
	local size = Vector3.new(h * s, dia * s, dia * s)
	return Parts.shadow(Parts.shaped(kit.model, name, size, cframe, color, CYLINDER))
end

local function ball(kit: Kit, name: string, dia: number, x: number, y: number, z: number, color: Color3): BasePart
	local s = kit.scale
	local size = Vector3.new(dia * s, dia * s, dia * s)
	return Parts.shadow(Parts.shaped(kit.model, name, size, kit.frame * CFrame.new(x * s, y * s, z * s), color, BALL))
end

-- Yerde ince döşeme (gölgesiz): üst yüzü `top`, yaw derece
local function flat(
	kit: Kit,
	name: string,
	w: number,
	d: number,
	x: number,
	top: number,
	z: number,
	yaw: number,
	color: Color3
): Part
	local s = kit.scale
	local cframe = kit.frame * CFrame.new(x * s, top * s - 0.06, z * s) * CFrame.Angles(0, math.rad(yaw), 0)
	return Parts.part(kit.model, name, Vector3.new(w * s, 0.12, d * s), cframe, color)
end

-- Beşik çatı: mahya yerel X boyunca (yaw derece döndürülür); w mahya boyu, d iki eğimin toplam eni
local function gable(
	kit: Kit,
	name: string,
	w: number,
	h: number,
	d: number,
	x: number,
	y: number,
	z: number,
	yaw: number,
	color: Color3
)
	local s = kit.scale
	local centre = kit.frame * CFrame.new(x * s, (y + h / 2) * s, z * s) * CFrame.Angles(0, math.rad(yaw), 0)
	local size = Vector3.new(w * s, h * s, d * s / 2)
	local shift = d * s / 4
	Parts.shadow(Parts.wedge(kit.model, name, size, centre * CFrame.new(0, 0, -shift), color))
	Parts.shadow(Parts.wedge(kit.model, name, size, centre * CFrame.new(0, 0, shift) * HALF_TURN, color))
end

-- Külah: daralan silindir basamakları
local function cone(
	kit: Kit,
	name: string,
	dia: number,
	h: number,
	x: number,
	y: number,
	z: number,
	steps: number,
	color: Color3
)
	for step = 1, steps do
		local share = 1 - (step - 1) / steps
		tube(kit, name, dia * share, h / steps, x, y + (step - 1) * h / steps, z, color)
	end
end

-- Gece yanan pencere
local function glow(part: BasePart)
	CollectionService:AddTag(part, "Window")
end

-- Taban döşemesi: üstü PLINTH'te, altı zemine (kıyıda suya) iner; modelin PrimaryPart'ı
local function plinth(kit: Kit, w: number, d: number, color: Color3)
	local sunk = 3 / kit.scale
	kit.model.PrimaryPart = box(kit, "Plinth", w, PLINTH + sunk, d, 0, -sunk, 0, color)
end

-- Yerde yuvarlak döşeme (gölgesiz): üst yüzü zeminden `top` stud yukarıda
local function pad(kit: Kit, dia: number, top: number, color: Color3)
	local size = Vector3.new(0.3, dia * kit.scale, dia * kit.scale)
	local cframe = kit.frame * CFrame.new(0, top - 0.15, 0) * UPRIGHT
	kit.model.PrimaryPart = Parts.shaped(kit.model, "Ground", size, cframe, color, CYLINDER)
end

local function minaret(kit: Kit, x: number, z: number, h: number, stone: Color3, cap: Color3)
	tube(kit, "Minaret", 1.1, h, x, PLINTH, z, stone)
	tube(kit, "MinaretBalcony", 1.8, 0.35, x, PLINTH + h * 0.64, z, stone)
	cone(kit, "MinaretCap", 1.3, 2.4, x, PLINTH + h, z, 2, cap)
end

local function tree(kit: Kit, x: number, z: number, dia: number, y: number)
	local leaves = Palette.leaves
	local color = leaves[1 + math.floor(kit.rng() * (#leaves - 1))] -- son renk (sonbahar) hariç
	ball(kit, "Tree", dia, x, y + dia * 0.4, z, color)
end

-- Sur: iki nokta arasında duvar, üstünde mazgal dişleri
local function rampart(kit: Kit, x1: number, z1: number, x2: number, z2: number, h: number, color: Color3)
	local s = kit.scale
	local from = Vector3.new(x1 * s, 0, z1 * s)
	local to = Vector3.new(x2 * s, 0, z2 * s)
	local length = (to - from).Magnitude
	local along = kit.frame * CFrame.lookAt(from, to)
	local wall = along * CFrame.new(0, (PLINTH + h / 2) * s, -length / 2)
	Parts.shadow(Parts.part(kit.model, "Rampart", Vector3.new(1.2 * s, h * s, length), wall, color))
	local count = math.max(1, math.floor(length / (2.6 * s)))
	for i = 1, count do
		local merlon = along * CFrame.new(0, (PLINTH + h + 0.35) * s, -(i - 0.5) * length / count)
		Parts.part(kit.model, "Merlon", Vector3.new(1.5 * s, 0.7 * s, 1.1 * s), merlon, color)
	end
end

-- ---------------------------------------------------------------- cami

type MosqueLook = { wall: Color3, dome: Color3, minarets: number, court: boolean, buttress: boolean }

-- Merkez kubbe (kasnak üstünde), dört yarım kubbe, köşe kubbeleri, ince minareler; istenirse önde revaklı avlu
local function mosque(kit: Kit, look: MosqueLook)
	local hz = if look.court then 4.5 else 0 -- ibadet salonunun ortası: avlu varsa arkaya kayar
	plinth(kit, 20, if look.court then 26 else 18, Palette.paving)
	box(kit, "Hall", 13, 5, 13, 0, PLINTH, hz, look.wall)
	tube(kit, "Drum", 9.4, 1.4, 0, PLINTH + 5, hz, look.wall)
	ball(kit, "Dome", 9, 0, PLINTH + 6.4, hz, look.dome)
	ball(kit, "Finial", 0.7, 0, PLINTH + 11.1, hz, Palette.gold)
	for _, side in SIDES do
		ball(kit, "HalfDome", 6, side * 4.2, PLINTH + 5, hz, look.dome)
		ball(kit, "HalfDome", 6, 0, PLINTH + 5, hz + side * 4.2, look.dome)
		for _, face in SIDES do
			ball(kit, "CornerDome", 3, side * 5, PLINTH + 5, hz + face * 5, look.dome)
		end
		if look.buttress then
			box(kit, "Buttress", 2.4, 4, 3, side * 7.4, PLINTH, hz - 3, look.wall)
			box(kit, "Buttress", 2.4, 4, 3, side * 7.4, PLINTH, hz + 3, look.wall)
		end
	end
	if look.court then
		for _, side in SIDES do
			box(kit, "Arcade", 1.2, 2.2, 9.6, side * 5.9, PLINTH, -6.8, look.wall)
		end
		box(kit, "Arcade", 13, 2.2, 1.2, 0, PLINTH, -11.6, look.wall)
		tube(kit, "Fountain", 2.4, 1.1, 0, PLINTH, -6.8, look.wall)
		ball(kit, "FountainDome", 2, 0, PLINTH + 1.1, -6.8, look.dome)
	end
	local spots: { { number } } = {}
	local front, back = hz - 7.2, hz + 7.2
	if look.minarets == 1 then
		table.insert(spots, { 7.4, front })
	end
	if look.minarets >= 2 then
		table.insert(spots, { -7.4, front })
		table.insert(spots, { 7.4, front })
	end
	if look.minarets >= 4 then
		table.insert(spots, { -7.4, back })
		table.insert(spots, { 7.4, back })
	end
	if look.minarets >= 6 and look.court then
		table.insert(spots, { -7.4, -12 })
		table.insert(spots, { 7.4, -12 })
	end
	for _, spot in spots do
		minaret(kit, spot[1], spot[2], 14, MARBLE, look.dome)
	end
end

local function ayasofya(kit: Kit)
	mosque(kit, { wall = BRICK, dome = LEAD, minarets = 4, court = false, buttress = true })
end

local function sultanAhmet(kit: Kit)
	mosque(kit, { wall = LIMESTONE, dome = LEAD_BLUE, minarets = 6, court = true, buttress = false })
end

local function suleymaniye(kit: Kit)
	mosque(kit, { wall = STONE, dome = LEAD, minarets = 4, court = true, buttress = false })
end

local function courtMosque(kit: Kit)
	mosque(kit, { wall = LIMESTONE, dome = LEAD, minarets = 2, court = true, buttress = false })
end

local function shoreMosque(kit: Kit)
	mosque(kit, { wall = MARBLE, dome = LEAD, minarets = 2, court = false, buttress = false })
end

local function brickMosque(kit: Kit)
	mosque(kit, { wall = BRICK, dome = LEAD, minarets = 1, court = false, buttress = false })
end

-- ---------------------------------------------------------------- saray ve hisar

type PalaceLook = { wall: Color3, roof: Color3, wing: number, ends: boolean, clock: boolean, kiosks: boolean }

-- Uzun, simetrik sahil sarayı: orta blok, iki kanat, istenirse uç köşkleri, saat kulesi ya da deniz köşkleri
local function palace(kit: Kit, look: PalaceLook)
	local wing = look.wing
	local half = 4.5 + wing + (if look.ends then 3.6 else 0)
	plinth(kit, half * 2 + 2, 13, Palette.paving)
	flat(kit, "Garden", half * 2, 2.4, 0, PLINTH + 0.12, -4.8, 0, LAWN)
	box(kit, "Centre", 9, 5, 7.6, 0, PLINTH, 1, look.wall)
	box(kit, "CentreRoof", 9.6, 0.5, 8.2, 0, PLINTH + 5, 1, look.roof)
	box(kit, "Lantern", 5, 1.2, 4, 0, PLINTH + 5.5, 1, look.wall)
	box(kit, "LanternRoof", 5.6, 0.4, 4.6, 0, PLINTH + 6.7, 1, look.roof)
	box(kit, "Portico", 6, 0.5, 1.6, 0, PLINTH + 3.4, -3.5, MARBLE)
	for i = 0, 3 do
		tube(kit, "Column", 0.5, 3.4, -2.25 + i * 1.5, PLINTH, -3.9, MARBLE)
	end
	for _, side in SIDES do
		local wx = side * (4.5 + wing / 2)
		box(kit, "Wing", wing, 3.6, 6.2, wx, PLINTH, 1, look.wall)
		box(kit, "WingRoof", wing + 0.5, 0.45, 6.8, wx, PLINTH + 3.6, 1, look.roof)
		glow(box(kit, "Window", wing - 1.2, 0.7, 0.12, wx, PLINTH + 1.8, -2.16, WINDOW))
		if look.ends then
			local ex = side * (4.5 + wing + 1.8)
			box(kit, "Pavilion", 3.6, 4.6, 7.4, ex, PLINTH, 1, look.wall)
			box(kit, "PavilionRoof", 4.2, 0.5, 8, ex, PLINTH + 4.6, 1, look.roof)
		end
		if look.kiosks then
			local kx = side * (half - 0.6)
			box(kit, "Kiosk", 2.2, 2, 2.2, kx, PLINTH, -4.8, look.wall)
			cone(kit, "KioskRoof", 2.8, 1.4, kx, PLINTH + 2, -4.8, 2, look.roof)
		end
	end
	if look.clock then
		local cx, cz = -half + 0.2, -4.9
		box(kit, "ClockTower", 1.8, 8, 1.8, cx, PLINTH, cz, MARBLE)
		box(kit, "ClockCornice", 2.4, 0.4, 2.4, cx, PLINTH + 8, cz, look.wall)
		cone(kit, "ClockSpire", 1.6, 1.8, cx, PLINTH + 8.4, cz, 2, look.roof)
	end
end

local function dolmabahce(kit: Kit)
	local roof = Parts.hex("#8E9BA6")
	palace(kit, { wall = Parts.hex("#EFEADF"), roof = roof, wing = 9, ends = true, clock = true, kiosks = false })
end

local function ciragan(kit: Kit)
	local roof = Parts.hex("#9A8F84")
	palace(kit, { wall = Parts.hex("#F1E3C6"), roof = roof, wing = 8, ends = false, clock = false, kiosks = false })
end

local function beylerbeyi(kit: Kit)
	local roof = Parts.hex("#A79B8C")
	palace(kit, { wall = Parts.hex("#F4EBD8"), roof = roof, wing = 5, ends = false, clock = false, kiosks = true })
end

-- Topkapı: surlarla çevrili avlu, iki kuleli kapı, kubbeli harem, adalet kulesi, köşkler, bacalı mutfaklar
local function topkapi(kit: Kit)
	plinth(kit, 30, 24, Palette.paving)
	flat(kit, "Court", 25, 19.5, 0, PLINTH + 0.12, 0, 0, LAWN)
	box(kit, "Wall", 28, 2.2, 1, 0, PLINTH, 11, STONE)
	for _, side in SIDES do
		box(kit, "Wall", 1, 2.2, 22, side * 13.5, PLINTH, 0, STONE)
		box(kit, "Wall", 10.5, 2.2, 1, side * 8.75, PLINTH, -11, STONE)
		tube(kit, "GateTower", 2.2, 5, side * 2.6, PLINTH, -11, STONE)
		cone(kit, "GateCap", 2.6, 2.4, side * 2.6, PLINTH + 5, -11, 3, LEAD)
	end
	box(kit, "Gate", 3.2, 1.4, 1, 0, PLINTH + 2.2, -11, STONE)
	box(kit, "Harem", 9, 3, 5, -7.5, PLINTH, 6.5, LIMESTONE)
	box(kit, "HaremRoof", 9.4, 0.4, 5.4, -7.5, PLINTH + 3, 6.5, LEAD)
	for i = 0, 2 do
		ball(kit, "HaremDome", 2.2, -10 + i * 2.5, PLINTH + 3.2, 6.5, LEAD)
	end
	box(kit, "JusticeTower", 2, 9.5, 2, -2.2, PLINTH, 5, LIMESTONE)
	cone(kit, "JusticeCap", 2.5, 3, -2.2, PLINTH + 9.5, 5, 3, SLATE)
	box(kit, "Chamber", 5, 2.4, 4, 3, PLINTH, 2, MARBLE)
	box(kit, "ChamberRoof", 6.4, 0.4, 5.4, 3, PLINTH + 2.4, 2, LEAD)
	ball(kit, "ChamberDome", 2, 3, PLINTH + 2.7, 2, LEAD)
	tube(kit, "Kiosk", 3.4, 2.6, 5.5, PLINTH, 8.2, MARBLE)
	ball(kit, "KioskDome", 3.3, 5.5, PLINTH + 2.6, 8.2, LEAD)
	box(kit, "Kitchens", 3.6, 2.4, 13, 10.8, PLINTH, 0.5, LIMESTONE)
	for i = 0, 4 do
		local kz = -4.7 + i * 2.6
		ball(kit, "KitchenDome", 2, 10.4, PLINTH + 2.4, kz, LEAD)
		tube(kit, "Chimney", 0.6, 1.8, 11.8, PLINTH + 2.4, kz, STONE)
	end
	for _, spot in { { -8, -4 }, { -3.5, -6.5 }, { 4, -5.5 }, { 6.5, -2 }, { -10, 0.5 } } do
		tree(kit, spot[1], spot[2], 2.2 + kit.rng() * 0.6, PLINTH)
	end
end

-- Hisar: üç büyük kule, aralarında mazgallı surlar, yeşil yamaç; öndeki kule suya bakar
local function fortress(kit: Kit)
	plinth(kit, 26, 24, Palette.grassDark)
	local towers = { { -8.5, 7.5, 6 }, { 8.5, 7.5, 5.4 }, { 0, -7.5, 6 } } -- x, z, çap
	for index, tower in towers do
		local following = towers[index % #towers + 1]
		rampart(kit, tower[1], tower[2], following[1], following[2], 3.6, RAMPART)
	end
	for _, tower in towers do
		local x, z, dia = tower[1], tower[2], tower[3]
		tube(kit, "Tower", dia, 8, x, PLINTH, z, RAMPART)
		tube(kit, "Battlement", dia + 1, 0.9, x, PLINTH + 8, z, RAMPART)
		cone(kit, "TowerRoof", dia - 0.6, 2.6, x, PLINTH + 8.9, z, 3, LEAD)
	end
	tube(kit, "Flagpole", 0.2, 3, 0, PLINTH + 11.5, -7.5, MARBLE)
	box(kit, "Flag", 0.1, 0.9, 1.5, 0, PLINTH + 13.4, -6.7, FLAG)
	for _, spot in { { -2, 3.5 }, { 2.5, 1 }, { -1, -1.5 } } do
		tree(kit, spot[1], spot[2], 2.4, PLINTH)
	end
end

-- ---------------------------------------------------------------- stadyum

-- Oval tribün halkası (takım renkleri sırayla), üstünde beyaz çatı, ortada çizgili yeşil saha
local function stadium(kit: Kit, first: Color3, second: Color3)
	plinth(kit, 26, 21, Palette.pavingDark)
	box(kit, "Pitch", 11.6, 0.2, 7, 0, PLINTH, 0, PITCH)
	for i = -1, 1 do
		flat(kit, "PitchStripe", 1.9, 7, i * 3.8, PLINTH + 0.26, 0, 0, PITCH_LIGHT)
	end
	flat(kit, "PitchLine", 0.18, 7, 0, PLINTH + 0.29, 0, 0, MARBLE)
	local s = kit.scale
	local a, b = 9.6, 7.3 -- tribün ortasından geçen elipsin yarıçapları
	local count = 14
	local half = math.pi / count
	for i = 1, count do
		local t = (i - 0.5) * 2 * half
		local x0, z0 = a * math.cos(t - half), b * math.sin(t - half)
		local x1, z1 = a * math.cos(t + half), b * math.sin(t + half)
		local chord = math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2)
		local outward = Vector3.new(math.cos(t) / a, 0, math.sin(t) / b).Unit
		local centre = Vector3.new(a * math.cos(t), PLINTH + 1.6, b * math.sin(t)) * s
		local cframe = kit.frame * CFrame.lookAt(centre, centre - outward)
		local seats = Vector3.new((chord + 0.7) * s, 3.2 * s, 3.4 * s)
		Parts.shadow(Parts.wedge(kit.model, "Stand", seats, cframe, if i % 2 == 0 then first else second))
		local canopy = Vector3.new((chord + 1) * s, 0.3 * s, 2 * s)
		Parts.shadow(Parts.part(kit.model, "Canopy", canopy, cframe * CFrame.new(0, 2.1 * s, 0.9 * s), CANOPY))
	end
end

local function navyYellowStadium(kit: Kit)
	stadium(kit, Parts.hex("#1F2F66"), Parts.hex("#F5D547"))
end

local function blackWhiteStadium(kit: Kit)
	stadium(kit, Parts.hex("#2E2E32"), Parts.hex("#F2F2F2"))
end

local function redYellowStadium(kit: Kit)
	stadium(kit, Parts.hex("#B5202A"), Parts.hex("#F6A21B"))
end

local function plainStadium(kit: Kit)
	stadium(kit, Palette.terracotta, Palette.cream)
end

-- ---------------------------------------------------------------- müze / sarnıç

-- Sütunlu salon: basamaklı taban, ön ve yan sütun sıraları, alınlıklı kiremit çatı, önünde su aynası
local function cistern(kit: Kit)
	plinth(kit, 14, 12, Palette.paving)
	box(kit, "Steps", 11.6, 0.4, 9.6, 0, PLINTH, 0, LIMESTONE)
	box(kit, "Cella", 7.6, 3.2, 5.4, 0, PLINTH + 0.4, 0.9, LIMESTONE)
	for i = 0, 5 do
		tube(kit, "Column", 0.7, 3.2, -4.75 + i * 1.9, PLINTH + 0.4, -3.9, MARBLE)
	end
	for _, side in SIDES do
		for j = 0, 2 do
			tube(kit, "Column", 0.7, 3.2, side * 4.75, PLINTH + 0.4, -1.6 + j * 2.3, MARBLE)
		end
	end
	box(kit, "Entablature", 10.8, 0.6, 9, 0, PLINTH + 3.6, 0, LIMESTONE)
	gable(kit, "Roof", 9.4, 1.5, 11.2, 0, PLINTH + 4.2, 0, 90, Palette.terracotta)
	flat(kit, "Pool", 5, 1.1, 0, PLINTH + 0.12, -5.4, 0, WATER)
end

-- ---------------------------------------------------------------- kule ve simgeler

-- Yuvarlak taş kule: kaide, gövde, seyir balkonu, ışıklı üst kat, külah çatı
local function roundTower(kit: Kit)
	local sunk = 3 / kit.scale
	kit.model.PrimaryPart = tube(kit, "Plinth", 14, PLINTH + sunk, 0, -sunk, 0, Palette.paving)
	tube(kit, "Base", 7.6, 1.2, 0, PLINTH, 0, RAMPART)
	tube(kit, "Shaft", 6.4, 11, 0, PLINTH + 1.2, 0, STONE)
	tube(kit, "Cornice", 7.4, 0.5, 0, PLINTH + 12.2, 0, LIMESTONE)
	tube(kit, "Gallery", 5.6, 2.4, 0, PLINTH + 12.7, 0, STONE)
	glow(tube(kit, "Window", 5.75, 0.8, 0, PLINTH + 13.5, 0, WINDOW))
	cone(kit, "Roof", 6.4, 5, 0, PLINTH + 15.1, 0, 4, SLATE)
	tube(kit, "Spire", 0.25, 1.8, 0, PLINTH + 20.1, 0, Palette.gold)
end

-- Sudaki küçük kule: kayalık, rıhtım, kiremit çatılı ev, fenerli kule, bayrak, iskele
local function islandTower(kit: Kit)
	kit.model.PrimaryPart = tube(kit, "Rock", 13.5, 4.4, 0, -4, 0, Palette.rock)
	tube(kit, "Quay", 10.5, 0.4, 0, 0.4, 0, STONE)
	box(kit, "House", 6.4, 2.4, 5.4, 0, 0.8, 0.6, MARBLE)
	box(kit, "HouseRoof", 7, 0.4, 6, 0, 3.2, 0.6, Palette.terracotta)
	box(kit, "Tower", 2.8, 7, 2.8, 0, 0.8, -1.2, MARBLE)
	box(kit, "TowerBalcony", 3.6, 0.3, 3.6, 0, 7.6, -1.2, LIMESTONE)
	box(kit, "Lantern", 2.1, 1.5, 2.1, 0, 7.9, -1.2, MARBLE)
	glow(box(kit, "Window", 2.2, 0.6, 2.2, 0, 8.3, -1.2, WINDOW))
	ball(kit, "Dome", 2.3, 0, 9.4, -1.2, LEAD)
	tube(kit, "Spire", 0.2, 2, 0, 10.4, -1.2, Palette.gold)
	box(kit, "Flag", 0.1, 0.7, 1.1, 0, 11.6, -0.6, FLAG)
	box(kit, "Jetty", 1.6, 0.3, 3.4, 0, 0.3, 6.2, Palette.wood)
end

-- Gar: suya bakan U biçimli taş bina, dik koyu çatılar, ön köşelerde külahlı kuleler, alınlıkta saat
local function station(kit: Kit)
	plinth(kit, 26, 16, Palette.paving)
	box(kit, "Main", 21, 5, 5, 0, PLINTH, -2.5, SANDSTONE)
	gable(kit, "MainRoof", 21.6, 2.6, 5.8, 0, PLINTH + 5, -2.5, 0, SLATE)
	for _, side in SIDES do
		box(kit, "Wing", 5, 5, 7.5, side * 8, PLINTH, 3.75, SANDSTONE)
		gable(kit, "WingRoof", 7.9, 2.6, 5.8, side * 8, PLINTH + 5, 3.95, 90, SLATE)
		tube(kit, "Turret", 2.6, 8.4, side * 10.6, PLINTH, -5.2, SANDSTONE)
		cone(kit, "TurretCap", 3, 3.2, side * 10.6, PLINTH + 8.4, -5.2, 3, SLATE)
		glow(box(kit, "Window", 7.4, 0.8, 0.12, side * 5.2, PLINTH + 2.1, -5.06, WINDOW))
	end
	box(kit, "Frontispiece", 5, 6.6, 1, 0, PLINTH, -5.3, SANDSTONE)
	ball(kit, "Clock", 1.7, 0, PLINTH + 5.4, -5.7, MARBLE)
	box(kit, "Quay", 14, 0.3, 2.4, 0, PLINTH, -6.8, STONE)
end

-- Meydan: yolların altında kalan yuvarlak taş döşeme, ortasında kemerli anıt, çiçekler ve bayrak direği
local function plaza(kit: Kit)
	local y = GROUND_PAD
	pad(kit, 26, y, Palette.paving)
	tube(kit, "MonumentBase", 5.4, 0.6, 0, y, 0, MARBLE)
	box(kit, "Monument", 2.4, 4.4, 1.3, 0, y + 0.6, 0, ROSE_STONE)
	for _, side in SIDES do
		box(kit, "MonumentWing", 0.9, 3, 1.3, side * 1.65, y + 0.6, 0, ROSE_STONE)
		box(kit, "Statue", 1, 1.7, 0.4, 0, y + 0.6, side * 0.9, BRONZE)
	end
	box(kit, "MonumentCap", 3, 0.45, 1.7, 0, y + 5, 0, MARBLE)
	for k = 0, 7 do
		local angle = k * math.pi / 4
		local color = if k % 2 == 0 then FLAG else MARBLE
		ball(kit, "Flowers", 0.8, math.cos(angle) * 2.2, y + 0.8, math.sin(angle) * 2.2, color)
	end
	tube(kit, "Flagpole", 0.2, 8, 3.6, y, 0, MARBLE)
	box(kit, "Flag", 0.1, 1.2, 1.9, 3.6, y + 6.6, 1, FLAG)
end

-- ---------------------------------------------------------------- çarşı

-- Kapalı çarşı: kiremit damın üstünde sıra sıra küçük kubbeler, ortada yüksek bedesten, iki kapı
local function grandBazaar(kit: Kit)
	plinth(kit, 26, 20, Palette.paving)
	box(kit, "Hall", 24, 2.2, 18, 0, PLINTH, 0, STONE)
	box(kit, "Roof", 24.5, 0.35, 18.5, 0, PLINTH + 2.2, 0, Palette.terracotta)
	box(kit, "Bedesten", 6, 3.6, 5, 0, PLINTH, 0, LIMESTONE)
	for i = 0, 5 do
		for j = 0, 3 do
			local central = (i == 2 or i == 3) and (j == 1 or j == 2)
			if not central then
				ball(kit, "Dome", 2.4, -9.5 + i * 3.8, PLINTH + 2.5, -6.3 + j * 4.2, LEAD)
			end
		end
	end
	for _, side in SIDES do
		ball(kit, "BedestenDome", 2.6, side * 1.5, PLINTH + 3.6, 0, LEAD)
		box(kit, "Gate", 3, 3.4, 1.2, 0, PLINTH, side * 9.4, LIMESTONE)
	end
end

-- Baharat çarşısı: L biçimli iki kanat, kurşun kubbe sıraları, köşede kubbeli kapı, avluda tezgâhlar
local function spiceBazaar(kit: Kit)
	local wall = Parts.hex("#D9B79A")
	plinth(kit, 20, 16, Palette.paving)
	box(kit, "LongWing", 18, 2.6, 5, 0, PLINTH, -4.5, wall)
	box(kit, "LongRoof", 18.4, 0.3, 5.4, 0, PLINTH + 2.6, -4.5, SLATE)
	box(kit, "ShortWing", 5, 2.6, 9, -6.5, PLINTH, 2.5, wall)
	box(kit, "ShortRoof", 5.4, 0.3, 9.4, -6.5, PLINTH + 2.6, 2.5, SLATE)
	for i = 0, 4 do
		ball(kit, "Dome", 2.6, -7.5 + i * 3, PLINTH + 2.8, -4.5, LEAD)
	end
	for j = 0, 2 do
		ball(kit, "Dome", 2.6, -6.5, PLINTH + 2.8, j * 3, LEAD)
	end
	box(kit, "Gate", 4, 4.4, 5.4, 7, PLINTH, -4.5, LIMESTONE)
	ball(kit, "GateDome", 3.4, 7, PLINTH + 4.4, -4.5, LEAD)
	for index, spot in { { 1, 1.5 }, { 4.5, 3.5 }, { 1.5, 5.5 } } do
		local awning = Palette.awnings[index % #Palette.awnings + 1]
		box(kit, "Stall", 2.2, 1.2, 1.6, spot[1], PLINTH, spot[2], awning)
	end
end

-- ---------------------------------------------------------------- üniversite

-- Anıtsal kapı (iki kuleli kemer), arkada ana bina, yanda ince yangın kulesi, önde çimen
local function gateCampus(kit: Kit)
	plinth(kit, 24, 20, Palette.paving)
	flat(kit, "Lawn", 20, 7, 0, PLINTH + 0.12, -2.5, 0, LAWN)
	box(kit, "GateArch", 5.6, 5.6, 2.2, 0, PLINTH, -8.2, LIMESTONE)
	box(kit, "GateOpening", 2.2, 3.6, 2.4, 0, PLINTH, -8.2, Palette.ink)
	tube(kit, "Flagpole", 0.2, 3, 0, PLINTH + 5.6, -8.2, MARBLE)
	box(kit, "Flag", 0.1, 0.9, 1.4, 0, PLINTH + 7.6, -7.4, FLAG)
	box(kit, "Hall", 20, 4.2, 6.4, 0, PLINTH, 5.2, STONE)
	box(kit, "HallRoof", 20.6, 0.5, 7, 0, PLINTH + 4.2, 5.2, SLATE)
	box(kit, "HallCentre", 6, 5.4, 7.4, 0, PLINTH, 5.2, STONE)
	box(kit, "HallCentreRoof", 6.6, 0.5, 8, 0, PLINTH + 5.4, 5.2, SLATE)
	for _, side in SIDES do
		box(kit, "GateTower", 2.6, 7.2, 2.6, side * 4.1, PLINTH, -8.2, LIMESTONE)
		box(kit, "GateCrown", 3.1, 0.6, 3.1, side * 4.1, PLINTH + 7.2, -8.2, STONE)
		box(kit, "GateWall", 5.5, 2.4, 1, side * 8.1, PLINTH, -8.2, LIMESTONE)
		glow(box(kit, "Window", 6, 0.8, 0.12, side * 6.5, PLINTH + 2.1, 1.94, WINDOW))
	end
	tube(kit, "FireTower", 2, 12, 9.6, PLINTH, -1.5, MARBLE)
	tube(kit, "FireTowerBalcony", 3, 0.4, 9.6, PLINTH + 12, -1.5, STONE)
	tube(kit, "FireTowerTop", 1.5, 2.6, 9.6, PLINTH + 12.4, -1.5, MARBLE)
	cone(kit, "FireTowerCap", 1.9, 2, 9.6, PLINTH + 15, -1.5, 2, SLATE)
	for _, spot in { { -7, -2.5 }, { -3.5, -1 }, { 3.5, -3.5 }, { 6, -1 } } do
		tree(kit, spot[1], spot[2], 2.4 + kit.rng() * 0.6, PLINTH)
	end
end

-- Yerleşke: çimenli avlunun üç yanında kiremit çatılı taş binalar, önde küçük kapı
local function quadCampus(kit: Kit)
	local wall = Parts.hex("#CFC6B4")
	plinth(kit, 22, 18, LAWN)
	box(kit, "Hall", 12, 3.4, 4.4, 0, PLINTH, 5.6, wall)
	gable(kit, "HallRoof", 12.6, 1.6, 5, 0, PLINTH + 3.4, 5.6, 0, Palette.terracottaDark)
	for _, side in SIDES do
		box(kit, "Wing", 4.4, 3.4, 9, side * 7.6, PLINTH, -1.2, wall)
		gable(kit, "WingRoof", 9.6, 1.6, 5, side * 7.6, PLINTH + 3.4, -1.2, 90, Palette.terracottaDark)
		glow(box(kit, "Window", 0.12, 0.7, 7, side * 5.36, PLINTH + 1.9, -1.2, WINDOW))
		box(kit, "GatePost", 0.8, 2.4, 0.8, side * 1.6, PLINTH, -8, STONE)
	end
	box(kit, "GateLintel", 4.4, 0.5, 0.9, 0, PLINTH + 2.4, -8, STONE)
	flat(kit, "Path", 1.4, 11, 0, PLINTH + 0.12, -2.5, 0, Palette.path)
	for _, spot in { { -3, 1.5 }, { 3, 1.5 }, { -3, -4 }, { 3, -4 } } do
		tree(kit, spot[1], spot[2], 2.2 + kit.rng() * 0.6, PLINTH)
	end
end

-- ---------------------------------------------------------------- park

type ParkLook = { pavilion: Color3, pond: boolean, beds: { Color3 } }

-- Koru: açık çimen, artı biçiminde yollar, ortada çeşme ve çiçek tarhları, köşk, gölet, çevrede ağaç halkası
local function park(kit: Kit, look: ParkLook)
	local y = GROUND_PAD
	pad(kit, 30, y, PARK_LAWN)
	flat(kit, "Path", 27, 1.6, 0, y + 0.1, 0, 0, Palette.path)
	flat(kit, "Path", 1.6, 27, 0, y + 0.1, 0, 0, Palette.path)
	tube(kit, "Fountain", 3.4, 0.5, 0, y, 0, STONE)
	tube(kit, "FountainWater", 2.8, 0.15, 0, y + 0.45, 0, WATER)
	ball(kit, "FountainJet", 0.7, 0, y + 0.9, 0, MARBLE)
	for k = 0, 7 do
		local angle = (k + 0.5) * math.pi / 4
		local color = look.beds[k % #look.beds + 1]
		tube(kit, "FlowerBed", 3, 0.35, math.cos(angle) * 5.4, y, math.sin(angle) * 5.4, color)
	end
	box(kit, "Pavilion", 5.6, 2.6, 4.2, -6.5, y, -6.5, look.pavilion)
	box(kit, "PavilionRoof", 6.8, 0.4, 5.4, -6.5, y + 2.6, -6.5, Palette.terracotta)
	box(kit, "PavilionRoofTop", 3.6, 0.5, 2.4, -6.5, y + 3, -6.5, Palette.terracottaDark)
	if look.pond then
		tube(kit, "PondRim", 8, 0.3, 8.5, y, 8, STONE)
		tube(kit, "Pond", 7, 0.12, 8.5, y + 0.25, 8, WATER)
	end
	for k = 0, 15 do
		local angle = (k + 0.5 + (kit.rng() - 0.5) * 0.4) * math.pi / 8
		local radius = 11 + kit.rng() * 2.6
		local dia = 2.8 + kit.rng() * 1.8
		local tx, tz = math.cos(angle) * radius, math.sin(angle) * radius
		local byPavilion = math.abs(tx + 6.5) < 4.8 and math.abs(tz + 6.5) < 4.2
		local byPond = look.pond and (tx - 8.5) ^ 2 + (tz - 8) ^ 2 < 32
		if not byPavilion and not byPond then
			tree(kit, tx, tz, dia, y)
		end
	end
	for _, spot in { { 8, -8 }, { 10.5, -5.5 }, { -9, 6.5 }, { -6, 9.5 } } do
		tree(kit, spot[1], spot[2], 3 + kit.rng() * 1.4, y)
	end
end

local function tulipPark(kit: Kit)
	local beds = { Parts.hex("#E8504A"), Parts.hex("#F7C948"), Parts.hex("#F28CB0"), Parts.hex("#FFFFFF") }
	park(kit, { pavilion = Parts.hex("#F0CF6A"), pond = true, beds = beds })
end

local function gardenPark(kit: Kit)
	park(kit, { pavilion = Parts.hex("#F1D9C9"), pond = true, beds = Palette.flowers })
end

-- ---------------------------------------------------------------- kilise

-- Uzun nef, beşik çatı, önde sivri külahlı çan kulesi, arkada kubbeli apsis
local function church(kit: Kit)
	plinth(kit, 14, 20, Palette.paving)
	box(kit, "Nave", 6.4, 5, 12, 0, PLINTH, 1, STONE)
	gable(kit, "NaveRoof", 12.6, 2.4, 7, 0, PLINTH + 5, 1, 90, Palette.terracottaDark)
	box(kit, "BellTower", 3.4, 9.5, 3.4, 0, PLINTH, -6.6, STONE)
	cone(kit, "Spire", 3.4, 4.4, 0, PLINTH + 9.5, -6.6, 4, SLATE)
	box(kit, "CrossPost", 0.2, 1.4, 0.2, 0, PLINTH + 13.9, -6.6, Palette.gold)
	box(kit, "CrossArm", 0.9, 0.2, 0.2, 0, PLINTH + 14.6, -6.6, Palette.gold)
	tube(kit, "Apse", 5.4, 4, 0, PLINTH, 7, STONE)
	ball(kit, "ApseDome", 5.2, 0, PLINTH + 4, 7, LEAD)
	glow(box(kit, "Window", 1.4, 1.4, 0.12, 0, PLINTH + 5.2, -8.36, WINDOW))
end

-- ---------------------------------------------------------------- tür ve ada göre seçim

-- flags: "s" kıyı, "f" sabit, "r" oval ayak izi, "q" kıbleye dönük
local function spec(build: (Kit) -> (), w: number, d: number, scale: number, flags: string, apron: number): Spec
	return {
		build = build,
		w = w,
		d = d,
		scale = scale,
		yaw = if string.find(flags, "q", 1, true) then QIBLA else 0,
		shore = string.find(flags, "s", 1, true) ~= nil,
		fixed = string.find(flags, "f", 1, true) ~= nil,
		round = string.find(flags, "r", 1, true) ~= nil,
		apron = apron,
	}
end

local function has(name: string, piece: string): boolean
	return string.find(name, piece, 1, true) ~= nil
end

-- Kıyıda olmayan simgenin ayak izinde izin verilen su payı (verideki yeri daha ıslaksa bile)
local DRY_WET = 0.2

-- Nokta her yandan suyla çevrili mi (denizin ortasındaki kule)
local function afloat(x: number, z: number): boolean
	for k = 0, 7 do
		local angle = k * math.pi / 4
		if CityStore.classAt(x + math.cos(angle) * 10, z + math.sin(angle) * 10) ~= CityStore.WATER then
			return false
		end
	end
	return true
end

-- Ad parçaları yalnız ASCII: Türkçe harflerin yazımından etkilenmez
local function specFor(landmark: City.Landmark): Spec
	local name, kind = landmark.name, landmark.kind
	if kind == 0 then
		if has(name, "Topkap") then
			return spec(topkapi, 30, 24, 1, "", 0)
		elseif has(name, "Hisar") then
			return spec(fortress, 26, 24, 1, "s", 0)
		elseif has(name, "Dolmabah") then
			return spec(dolmabahce, 36.2, 13, 0.93, "s", 0)
		elseif has(name, "Beylerbeyi") then
			return spec(beylerbeyi, 21, 13, 1, "s", 0)
		end
		return spec(ciragan, 27, 13, 0.95, "s", 0)
	elseif kind == 1 then
		if has(name, "Ayasofya") then
			return spec(ayasofya, 20, 18, 0.94, "q", 0)
		elseif has(name, "Sultan Ahmet") then
			return spec(sultanAhmet, 20, 26, 1.1, "q", 0)
		elseif has(name, "leymaniye") then
			return spec(suleymaniye, 20, 26, 1.05, "q", 0)
		elseif has(name, "Ortak") then
			return spec(shoreMosque, 20, 18, 0.75, "s", 0)
		elseif has(name, "Kariye") then
			return spec(brickMosque, 20, 18, 0.75, "q", 0)
		end
		return spec(courtMosque, 20, 26, 0.85, "q", 0)
	elseif kind == 2 then
		if has(name, "Saraco") then
			return spec(navyYellowStadium, 26, 21, 1, "r", 0)
		elseif has(name, "ikta") then
			return spec(blackWhiteStadium, 26, 21, 1, "r", 0)
		elseif has(name, "Ali Sami") then
			return spec(redYellowStadium, 26, 21, 1, "r", 0)
		end
		return spec(plainStadium, 26, 21, 1, "r", 0)
	elseif kind == 3 then
		return spec(cistern, 14, 12, 1, "", 0)
	elseif kind == 4 then
		if has(name, "Meydan") then
			return spec(plaza, 7, 7, 1, "r", 9.5)
		elseif has(name, "Gar") then
			return spec(station, 26, 16, 1, "s", 0)
		elseif has(name, "Kulesi") and afloat(landmark.x, landmark.z) then
			-- yalnız adı kule olan ada kulesi suyun ortasında kalır; köprü ya da kıyı simgesi karaya taşınır
			return spec(islandTower, 14, 14, 1, "fr", 0)
		end
		return spec(roundTower, 14, 14, 1, "r", 0)
	elseif kind == 5 then
		if has(name, "Kapal") then
			return spec(grandBazaar, 26, 20, 1, "", 0)
		end
		return spec(spiceBazaar, 20, 16, 1, "", 0)
	elseif kind == 6 then
		if has(name, "stanbul") then
			return spec(gateCampus, 24, 20, 1, "", 0)
		end
		return spec(quadCampus, 22, 18, 1, "", 0)
	elseif kind == 7 then
		if has(name, "Emirgan") then
			return spec(tulipPark, 30, 30, 1.05, "r", 0)
		end
		return spec(gardenPark, 30, 30, 1, "r", 0)
	end
	return spec(church, 14, 20, 1, "", 0)
end

-- ---------------------------------------------------------------- yerleşim

local function footprint(x: number, z: number, item: Spec, scale: number, yaw: number): Area
	local halfW = item.w * scale / 2 + item.apron
	local halfD = item.d * scale / 2 + item.apron
	local reach = math.max(halfW, halfD)
	return { x = x, z = z, halfW = halfW, halfD = halfD, cos = math.cos(yaw), sin = math.sin(yaw), reach = reach }
end

-- Kıyı yapıları için en yakın suyun yönüne bakan açı (ön cephe −Z oraya döner); yakında su yoksa 0
local function shoreYaw(x: number, z: number): number
	local sumX, sumZ, count = 0, 0, 0
	for _, radius in { 10, 16, 22, 28 } do
		for k = 0, 15 do
			local angle = k * math.pi / 8
			local dx, dz = math.cos(angle), math.sin(angle)
			if CityStore.classAt(x + dx * radius, z + dz * radius) == CityStore.WATER then
				sumX += dx
				sumZ += dz
				count += 1
			end
		end
	end
	if count < 3 or sumX * sumX + sumZ * sumZ < 1 then
		return 0
	end
	return math.atan2(-sumX, -sumZ)
end

-- Ayak izini PROBE aralıklı noktalarla yoklar. `strict` ise yola ya da durak platformuna değen ilk noktada false
-- döner; değmiyorsa true ve noktaların suya düşen payı
local function survey(
	x: number,
	z: number,
	halfW: number,
	halfD: number,
	yaw: number,
	round: boolean,
	strict: boolean
): (boolean, number)
	local cos, sin = math.cos(yaw), math.sin(yaw)
	local nx = math.max(1, math.ceil(2 * halfW / PROBE))
	local nz = math.max(1, math.ceil(2 * halfD / PROBE))
	local total, wet = 0, 0
	for i = 0, nx do
		local lx = -halfW + i * 2 * halfW / nx
		for j = 0, nz do
			local lz = -halfD + j * 2 * halfD / nz
			if not round or (lx / halfW) ^ 2 + (lz / halfD) ^ 2 <= 1.25 then
				local qx, qz = x + lx * cos + lz * sin, z - lx * sin + lz * cos
				if strict and (Roads.isRoad(qx, qz, ROAD_GAP) or Stops.near(qx, qz, STOP_GAP)) then
					return false, 0
				end
				total += 1
				if CityStore.classAt(qx, qz) == CityStore.WATER then
					wet += 1
				end
			end
		end
	end
	return true, wet / math.max(1, total)
end

-- Simge bu konumda durabilir mi: ortası karada; başka simgeye, garaja, yola ve durağa değmez; verideki yerinden
-- fazla suya girmez (kıyı yapısı değilse verideki yeri ne kadar ıslak olursa olsun en çok DRY_WET + 0,1)
local function free(x: number, z: number, scale: number, yaw: number, item: Spec, baseline: number): boolean
	if CityStore.classAt(x, z) == CityStore.WATER then
		return false
	end
	local halfW, halfD = item.w * scale / 2, item.d * scale / 2
	local reach = math.max(halfW, halfD) + item.apron
	for _, other in areas do
		local dx, dz = x - other.x, z - other.z
		local gap = reach + other.reach + 0.5
		if dx * dx + dz * dz < gap * gap then
			return false
		end
	end
	if Depots.inPlot(x, z, reach) then
		return false
	end
	local cos, sin = math.cos(yaw), math.sin(yaw)
	local nodeGap = if item.apron > 0 then PLAZA_GAP else NODE_GAP
	for _, stop in City.STOPS do
		local dx, dz = stop.x - x, stop.z - z
		local lx, lz = dx * cos - dz * sin, dx * sin + dz * cos
		if math.abs(lx) < halfW + nodeGap and math.abs(lz) < halfD + nodeGap then
			return false
		end
	end
	local clear, wet = survey(x, z, halfW, halfD, yaw, item.round, true)
	local allowed = if item.shore then baseline else math.min(baseline, DRY_WET)
	return clear and wet <= allowed + 0.1
end

-- Simgenin yeri: x, z, ölçek, açı (radyan). Az kaydırma ve az küçültme önce denenir; kare olmayan ayak izi
-- sığmazsa çeyrek tur döndürülmüş hâli de denenir
local function place(landmark: City.Landmark, item: Spec): (number, number, number, number)
	local yaws = { item.yaw }
	if item.shore then
		yaws[1] = shoreYaw(landmark.x, landmark.z)
	elseif item.w ~= item.d then
		table.insert(yaws, item.yaw + math.pi / 2)
	end
	if item.fixed then
		return landmark.x, landmark.z, item.scale, yaws[1]
	end
	local halfW, halfD = item.w * item.scale / 2, item.d * item.scale / 2
	local _, baseline = survey(landmark.x, landmark.z, halfW, halfD, yaws[1], item.round, false)
	local smallest = item.scale
	for _, try in TRIES do
		local scale = item.scale * try.shrink
		if try.shrink == 1 or math.max(item.w, item.d) * scale >= MIN_SIZE then
			smallest = math.min(smallest, scale)
			local steps = if try.shift == 0 then 1 else 12
			for _, yaw in yaws do
				for k = 0, steps - 1 do
					local angle = k * math.pi / 6
					local x = landmark.x + math.cos(angle) * try.shift
					local z = landmark.z + math.sin(angle) * try.shift
					if free(x, z, scale, yaw, item, baseline) then
						return x, z, scale, yaw
					end
				end
			end
		end
	end
	-- boş yer yok: verideki yerinde, en küçük hâliyle
	return landmark.x, landmark.z, smallest, yaws[1]
end

-- Dünya kurulmadan sorulursa: verideki yerler ve tam ölçek
local function seed()
	for _, landmark in City.LANDMARKS do
		local item = specFor(landmark)
		table.insert(areas, footprint(landmark.x, landmark.z, item, item.scale, item.yaw))
	end
end

--- (x, z) bir simgenin ayak izinin içinde ya da `radius` stud yakınında mı?
function Landmarks.near(x: number, z: number, radius: number): boolean
	if #areas == 0 then
		seed()
	end
	for _, area in areas do
		local dx, dz = x - area.x, z - area.z
		local reach = area.reach * 1.42 + radius
		if math.abs(dx) < reach and math.abs(dz) < reach then
			local lx, lz = dx * area.cos - dz * area.sin, dx * area.sin + dz * area.cos
			if math.abs(lx) <= area.halfW + radius and math.abs(lz) <= area.halfD + radius then
				return true
			end
		end
	end
	return false
end

--- Simgeleri `parent` altındaki Landmarks klasörüne kurar.
function Landmarks.build(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Landmarks"
	table.clear(areas)
	local pace = Parts.pacer(1)
	for index, landmark in City.LANDMARKS do
		local item = specFor(landmark)
		local x, z, scale, yaw = place(landmark, item)
		local model = Instance.new("Model")
		model.Name = landmark.name
		model:SetAttribute("Kind", landmark.kind)
		model:SetAttribute("Fame", landmark.fame)
		local kit: Kit = {
			model = model,
			frame = CFrame.new(x, City.GROUND_Y, z) * CFrame.Angles(0, yaw, 0),
			scale = scale,
			rng = Parts.rng(4100 + index),
		}
		item.build(kit)
		model.WorldPivot = kit.frame -- dayanak noktası: simgenin yerleştiği ayak izi merkezi
		model.Parent = folder
		table.insert(areas, footprint(x, z, item, scale, yaw))
		pace()
	end
	folder.Parent = parent
end

return Landmarks
