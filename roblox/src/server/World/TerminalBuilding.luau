--!strict
-- Terminal binası (oyuncunun garaj binası): şehir garajı (World/Depots) ve dünya haritası terminali (World/WorldDepots)
-- aynı kurucuyu kullanır. Bina sahibin garaj seviyesiyle büyür (Config.GARAGE_LEVELS, 6 seviye):
--   1 kulübe (tek kapı, tek eğimli çatı) → 2 atölye (iki kapı, beşik çatı, ofis) → 3 depo (üç kapılı hal, ışıklık,
--   arka şeritte saçaklı peron) → 4 istasyon (beşik çatılı hal, saçak, saat kulesi) → 5 otogar (tonozlu hal, cam cephe,
--   daha uzun kule, kapıda kemer) → 6 büyük otogar (sütunlu giriş, ışıklıklı hal, kubbeli ikiz kule, büyük kemer,
--   bayraklar).
-- Ölçüler şehir garajının yerel çerçevesindedir (u yola doğru, v yan; ana blok u −22,6…−10, v 2,7…15,6): şehirde
-- yer = arsa (ölçek 1, bugünkü görünüm), dünyada aynı bina kaydırılmış çerçevede ölçekle büyür. Peron, kapı kemeri,
-- 6. seviyenin bayrakları ve süslerin yerleri yerin (Site) alanlarıdır: her harita kendi avlusuna göre verir.
--
-- Görünüm (Shared/TerminalCatalog, kuralları World/TerminalPlan): cephe stili renk rollerini ve süs çizgisini
-- değiştirir, yapı aynı kalır. 1 Klasik bugünkü görünümdür (vurgu rengi çatıda). 2 Modern serin açık cephe, düz çatı
-- (vurgu renginde), koyu pencere bandı. 3 Tarihî sıcak taş / tuğla cephe, kiremit çatı, kapıda kemer süsü, tuğla şerit;
-- vurgu rengi kapılarda, saçak şeridinde, bayrakta, kubbe ve tonozda. Vurgu parçalarını (Result.accents) çağıran
-- sahibin rengine boyar. Süsler ayrı "Decor" modelinde, sabit yerlerde (park bölmelerine, kapıya, yola girmez):
-- ağaçlar, çiçek tarhları, bayraklar, çeşme, bekleme saçağı, saat kulesi (kuleli seviyelerde kule yükselir ve büyük
-- süslü kadran alır). Neon / cam malzeme yok, ışık yalnız lambada (gece istemci yakar).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local TerminalCatalog = require(ReplicatedStorage.Shared.TerminalCatalog)
local Parts = require(script.Parent.Parts)
local TerminalPlan = require(script.Parent.TerminalPlan)

local TerminalBuilding = {}

export type Point = { u: number, v: number }
-- Terminalin görünümü (Lib/WorldApi.GarageLook'un doğrulanmış biçimi): renk nil = sahibin otomatik rengi
export type Look = { color: Color3?, style: number, decor: { string } }
-- Süslerin yerleri (yerin birimiyle: şehir garajının çerçevesi)
export type Spots = {
	trees: { { u: number, v: number, size: number } }, -- size: tacın çapı
	beds: { { u: number, v: number, length: number, depth: number } }, -- length v boyunca, depth u boyunca
	flags: { Point },
	fountain: { u: number, v: number, size: number },
	canopy: { u: number, v: number, length: number, depth: number },
	tower: Point, -- kulesiz seviyelerdeki saat kulesi
}
-- Binanın kurulacağı yer. Parçanın yeri: frame * (v·scale, top + y·scale, −u·scale); boyutlar × scale.
export type Site = {
	frame: CFrame,
	scale: number,
	top: number, -- avlu yüzeyinin çerçeveye göre yüksekliği (stud)
	tint: (Color3) -> Color3, -- maket boyası (vurgu parçaları hariç)
	platform: { u: number, v: number, width: number }, -- peronun ortası ve eni (3. seviyeden)
	arch: { u: number, v: number, half: number }, -- kapı kemeri: ortası ve direklerin yarı aralığı (5. seviyeden)
	flags: { Point }, -- 6. seviyenin bayrak direkleri
	spots: Spots,
}
export type Result = {
	building: Model, -- "Building" (Level niteliği)
	decor: Model?, -- "Decor" (süs yoksa nil)
	label: TextLabel, -- sahibin adını yazan eğik tabela ("OwnerLabel")
	accents: { BasePart }, -- sahibin / görünümün rengini alacak parçalar
	focus: BasePart, -- binanın ana gövdesi (kamera odağı: Depot<n>.PrimaryPart)
}

type Build = {
	model: Model,
	site: Site,
	accents: { BasePart },
	colors: { [string]: Color3 },
	roof: TerminalPlan.Roof,
	style: number,
	clock: TerminalPlan.ClockMode,
	focus: BasePart?,
}

local SIDES = { -1, 1 }
local BALL = Enum.PartType.Ball
local CYLINDER = Enum.PartType.Cylinder
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)
local FACING_U = CFrame.Angles(0, math.pi / 2, 0) -- silindirin ekseni u boyunca
local WATER = Color3.fromHex("#A9D3E6") -- çeşmenin suyu (açık mavi, düz)
local SPRAY = Color3.fromHex("#DCEFF7")

-- Bina bölgesi (yerel u, v). Ana blok arka sağ köşede (şehirde son sıranın sağ üç bölmesi yoktur).
local HALL_U, HALL_V = -17.1, 9.15 -- ana hal ortası
local HALL_W, HALL_D = 12.8, 10.6 -- en (v boyunca) ve derinlik (u boyunca): u −22,4…−11,8, v 2,75…15,55
local FRONT_U = HALL_U + HALL_D / 2 -- halin avluya bakan ön yüzü
local SIDE_V = HALL_V - HALL_W / 2 -- halin park bölmelerine bakan yan yüzü
local TOWER_U, TOWER_VS = -20.4, { 13.4, 4.9 } -- saat kuleleri (ilki arka sağ köşe; ikincisi yalnız 6. seviyede)
local TOWER_SIZE = 3.6
local LAMP_U, LAMP_V = -10.3, 15.3 -- halin önündeki lamba (3. seviyeden)

-- Tabela dünya eksenine hizalıdır: yüzü yukarı ve güneye eğik, yazının üstü kuzeyde (kuzey yukarı kamera okur)
local SIGN_TILT = math.rad(35)
local SIGN_NORMAL = Vector3.new(0, math.cos(SIGN_TILT), math.sin(SIGN_TILT))
local SIGN_UP = Vector3.new(0, math.sin(SIGN_TILT), -math.cos(SIGN_TILT))

local TAG = "Terminal" -- her terminal modelinin etiketi (istemci işaretleri ve kamera bunu arar)

-- Katalog sırasıyla süs anahtarları
local DECOR_KEYS: { string } = {}
for _, item in TerminalCatalog.DECOR do
	table.insert(DECOR_KEYS, item.key)
end

-- Stillerin renkleri (TerminalPlan'ın "#RRGGBB" rolleri bir kez çevrilir)
local STYLE_COLORS: { { [string]: Color3 } } = {}
for index, roles in TerminalPlan.STYLE_COLORS do
	local converted: { [string]: Color3 } = {}
	for role, value in roles do
		converted[role] = Color3.fromHex(value)
	end
	STYLE_COLORS[index] = converted
end

-- ---------------------------------------------------------------- yardımcılar (yerel u, v; yükseklik avludan)

local function at(b: Build, u: number, y: number, v: number): CFrame
	local scale = b.site.scale
	return b.site.frame * CFrame.new(v * scale, b.site.top + y * scale, -u * scale)
end

local function role(b: Build, name: string): Color3
	return b.colors[name] or Palette.trim
end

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
	local cframe = at(b, u, (base or 0) + height / 2, v)
	local size = Vector3.new(width, height, depth) * b.site.scale
	return Parts.part(b.model, name, size, cframe, b.site.tint(color))
end

-- Sahibin rengini alacak parça (rengini çağıran verir)
local function accent(b: Build, part: BasePart): BasePart
	table.insert(b.accents, part)
	return part
end

-- Çatı parçası: Klasik ve Modern'de vurgu, Tarihî'de kiremit
local function roofPart(b: Build, part: BasePart): BasePart
	if b.roof == "tile" then
		part.Color = b.site.tint(role(b, "tile"))
		return part
	end
	return accent(b, part)
end

-- Dik silindir (sütun, kule tabanı, çeşme): tabanı avludan `base` yukarıda
local function column(
	b: Build,
	name: string,
	u: number,
	v: number,
	diameter: number,
	height: number,
	base: number,
	color: Color3
): Part
	local cframe = at(b, u, base + height / 2, v) * UPRIGHT
	local size = Vector3.new(height, diameter, diameter) * b.site.scale
	return Parts.shaped(b.model, name, size, cframe, b.site.tint(color), CYLINDER)
end

local function ball(b: Build, name: string, u: number, v: number, diameter: number, y: number, color: Color3): Part
	local size = Vector3.new(diameter, diameter, diameter) * b.site.scale
	return Parts.shaped(b.model, name, size, at(b, u, y, v), b.site.tint(color), BALL)
end

-- Tek eğimli çatı: arka kenar yüksek, yola doğru iner (Modern'de düz)
local function leanRoof(b: Build, u: number, v: number, width: number, depth: number, rise: number, base: number)
	if b.roof == "flat" then
		accent(b, Parts.shadow(box(b, "Roof", u, v, width, 0.45, depth, Palette.vacant, base)))
		return
	end
	local cframe = at(b, u, base + rise / 2, v)
	local size = Vector3.new(width, rise, depth) * b.site.scale
	roofPart(b, Parts.shadow(Parts.wedge(b.model, "Roof", size, cframe, Palette.vacant)))
end

-- Beşik çatı, iki kama: mahya v boyunca (alongU false: yola ve arkaya iner) ya da u boyunca (yanlara iner).
-- Modern'de düz çatı levhası.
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
	if b.roof == "flat" then
		accent(b, Parts.shadow(box(b, name, u, v, width, 0.45, depth, Palette.vacant, base)))
		return
	end
	local y = base + rise / 2
	-- alongU: dönmüş kamanın X'i u boyunca, Z'si v boyunca; iki durumda da yüksek kenar ortada (mahyada)
	local size = (if alongU then Vector3.new(depth, rise, width / 2) else Vector3.new(width, rise, depth / 2))
		* b.site.scale
	for _, side in SIDES do
		local cframe = if alongU
			then at(b, u, y, v + side * width / 4) * CFrame.Angles(0, -side * math.pi / 2, 0)
			else at(b, u + side * depth / 4, y, v) * CFrame.Angles(0, if side > 0 then 0 else math.pi, 0)
		roofPart(b, Parts.shadow(Parts.wedge(b.model, name, size, cframe, Palette.vacant)))
	end
end

-- Gece yanan pencere: duvar yüzünde ince cam. alongU true: yüz yana (±v) bakar, pencere u boyunca uzanır
local function window(b: Build, u: number, v: number, width: number, height: number, base: number, alongU: boolean)
	local size = if alongU then Vector3.new(0.2, height, width) else Vector3.new(width, height, 0.2)
	local cframe = at(b, u, base + height / 2, v)
	local part = Parts.part(b.model, "Window", size * b.site.scale, cframe, b.site.tint(role(b, "window")))
	CollectionService:AddTag(part, "Window")
end

-- Saat: kadran ve iki ibre (saat üç). facesU true: yola (+u) bakar; değilse park bölmelerine (−v) bakar.
-- ring: kadranın arkasında vurgu renginde halka (saat kulesi süsü)
local function clock(b: Build, u: number, v: number, y: number, diameter: number, facesU: boolean, ring: boolean)
	local scale = b.site.scale
	local disc = at(b, u, y, v)
	if facesU then
		disc *= FACING_U
	end
	if ring then
		local back = if facesU then at(b, u - 0.08, y, v) * FACING_U else at(b, u, y, v + 0.08)
		local ringSize = Vector3.new(0.2, diameter + 0.6, diameter + 0.6) * scale
		accent(b, Parts.shaped(b.model, "ClockRing", ringSize, back, Palette.vacant, CYLINDER))
	end
	local discSize = Vector3.new(0.2, diameter, diameter) * scale
	Parts.shaped(b.model, "ClockFace", discSize, disc, b.site.tint(role(b, "cream")), CYLINDER)
	local hu, hv = if facesU then u + 0.14 else u, if facesU then v else v - 0.14
	local long, thin = diameter * 0.4, 0.14
	local ink = b.site.tint(role(b, "ink"))
	local minute = if facesU then Vector3.new(thin, long, 0.06) else Vector3.new(0.06, long, thin)
	Parts.part(b.model, "ClockHand", minute * scale, at(b, hu, y + long / 2, hv), ink)
	local short = long * 0.75
	local hour = if facesU then Vector3.new(short, thin, 0.06) else Vector3.new(0.06, thin, short)
	local au, av = if facesU then hu else hu + short / 2, if facesU then hv + short / 2 else hv
	Parts.part(b.model, "ClockHand", hour * scale, at(b, au, y, av), ink)
end

-- Avlu lambası: kısa direk, tepesinde küre; ışığı gece istemci yakar ("StreetLight")
local function lamp(b: Build, u: number, v: number)
	local scale = b.site.scale
	local base = at(b, u, 0, v)
	local pole = base * CFrame.new(0, 1.7 * scale, 0) * UPRIGHT
	Parts.shaped(b.model, "LampPole", Vector3.new(3.4, 0.3, 0.3) * scale, pole, b.site.tint(role(b, "ink")), CYLINDER)
	local size = Vector3.new(0.9, 0.9, 0.9) * scale
	local headFrame = base * CFrame.new(0, 3.7 * scale, 0)
	local head = Parts.shaped(b.model, "LampHead", size, headFrame, b.site.tint(Palette.lampGlow), BALL)
	local light = Instance.new("PointLight")
	light.Name = "Light"
	light.Enabled = false
	light.Range = 18 * scale
	light.Brightness = 1.3
	light.Color = Palette.lightWarm
	light.Shadows = false
	CollectionService:AddTag(light, "StreetLight")
	light.Parent = head
end

-- Sahibin adını yazan eğik tabela (ortası avludan `height` yukarıda), arkasında vurgu çerçeve, kuzey yanında destek.
-- Tabela dünya eksenine hizalıdır, arsa ise her yöne dönük olabilir: eni en çok 12 (her yönde arsada kalır)
local function ownerSign(b: Build, u: number, v: number, height: number, width: number): TextLabel
	local scale = b.site.scale
	local centre = at(b, u, height, v).Position
	local signFrame = CFrame.lookAt(centre, centre + SIGN_NORMAL, SIGN_UP)
	local ink = b.site.tint(role(b, "ink"))
	local board = Parts.part(b.model, "OwnerSign", Vector3.new(width, 3, 0.3) * scale, signFrame, ink)
	local label = Parts.sign(board, Enum.NormalId.Front, "", Palette.cream, "OwnerLabel")
	local borderSize = Vector3.new(width + 0.8, 3.8, 0.3) * scale
	local border = signFrame * CFrame.new(0, 0, 0.2 * scale)
	accent(b, Parts.part(b.model, "Accent", borderSize, border, Palette.vacant))
	local stand = CFrame.new(centre + Vector3.new(0, -0.45, -0.8) * scale)
	Parts.part(b.model, "SignStand", Vector3.new(width - 2, 1.3, 0.4) * scale, stand, ink)
	return label
end

-- Ana bloğun zemini (beton)
local function pad(b: Build)
	box(b, "Pad", HALL_U, HALL_V, HALL_W + 0.4, 0.06, HALL_D + 0.4, role(b, "paving"))
end

-- Hal gövdesi: taş kaide, duvarlar ve (cornice > 0 ise) üstte açık renk korniş
local function hall(b: Build, height: number, color: Color3, cornice: number): Part
	box(b, "Plinth", HALL_U, HALL_V, HALL_W + 0.2, 0.7, HALL_D + 0.2, role(b, "stone"))
	local body = box(b, "Hall", HALL_U, HALL_V, HALL_W, height, HALL_D, color)
	Parts.shadow(body)
	if cornice > 0 then
		box(b, "Cornice", HALL_U, HALL_V, HALL_W + 0.4, cornice, HALL_D + 0.4, role(b, "trim"), height)
	end
	for _, du in { 0.5, 3.5 } do -- kule kaidesinin önünde kalır
		window(b, HALL_U + du, SIDE_V - 0.02, 1.8, 1.2, 1.8, true)
	end
	return body
end

-- Stil şeridi (Klasik'te yok): Modern'de koyu pencere bandı, Tarihî'de tuğla şerit. Halin park bölmelerine bakan
-- yan yüzünde pencerelerin üstünden; `front` verilirse ön yüzde de o yükseklikte.
local function styleBand(b: Build, base: number, front: number?)
	if b.style == 1 then
		return
	end
	local band = role(b, "band")
	box(b, "StyleBand", HALL_U + 0.4, SIDE_V - 0.05, 0.12, 0.4, HALL_D - 1.6, band, base)
	if front then
		box(b, "StyleBand", FRONT_U + 0.05, HALL_V, HALL_W - 0.6, 0.4, 0.12, band, front)
	end
end

-- Tarihî kemer süsü: kapının üstünde, duvarla kapı arasında kalan disk (üst kesimi görünür)
local function archTrim(b: Build, u: number, v: number, diameter: number, y: number)
	if b.style ~= 3 then
		return
	end
	local size = Vector3.new(0.08, diameter, diameter) * b.site.scale
	local cframe = at(b, u, y, v) * FACING_U
	Parts.shaped(b.model, "ArchTrim", size, cframe, b.site.tint(role(b, "band")), CYLINDER)
end

-- Kapı rengi: Tarihî'de vurgu (boyalı kapı), ötekilerde metal
local function door(b: Build, part: BasePart): BasePart
	if b.style == 3 then
		return accent(b, part)
	end
	return part
end

-- Arka şeritte peron: kaldırım, sarı kenar çizgisi, direkli saçak (ön kenarı vurgu rengi), banklar
local function platform(b: Build, posts: number, benches: number, ridge: boolean)
	local p = b.site.platform
	box(b, "Platform", p.u, p.v, p.width, 0.35, 3.2, role(b, "paving"))
	box(b, "PlatformEdge", p.u + 1.55, p.v, p.width, 0.37, 0.15, role(b, "edge"))
	local top = 4.4
	-- saçak direkleri arka kenarda: son sıraya uzun (körüklü) araç park edince ön kenara taşabilir
	Parts.shadow(box(b, "Canopy", p.u + 0.05, p.v, p.width, 0.3, 3.4, role(b, "trim"), top))
	accent(b, box(b, "CanopyEdge", p.u + 1.65, p.v, p.width, 0.45, 0.3, Palette.vacant, top - 0.1))
	if ridge then
		local cap = box(b, "CanopyRidge", p.u - 0.2, p.v, p.width - 1, 0.5, 1, Palette.vacant, top + 0.3)
		accent(b, cap)
	end
	local span = p.width - 2.4
	for k = 0, posts - 1 do
		local v = p.v - span / 2 + k * span / (posts - 1)
		box(b, "CanopyPost", p.u - 1.2, v, 0.35, top, 0.35, role(b, "metal"))
	end
	for k = 1, benches do
		local v = p.v - p.width / 2 + k * p.width / (benches + 1)
		box(b, "Bench", p.u - 0.9, v, 2.4, 0.45, 0.7, role(b, "wood"), 0.35)
	end
end

-- Saat kulesi: taş kaide, gövde, korniş, saat (yola bakan yüzde; full ise park bölmelerine bakan yüzde de) ve tepe:
-- beşik çatı ya da (dome) kubbe; ucunda altın top. Saat kulesi süsüyle ("face") kule 1,6 yükselir, kadran büyür ve
-- arkasına vurgu renginde halka gelir.
local function tower(b: Build, v: number, baseHeight: number, full: boolean, dome: boolean)
	local u, size = TOWER_U, TOWER_SIZE
	local flat = b.roof == "flat"
	local fancy = b.clock == "face"
	local height = if fancy then baseHeight + 1.6 else baseHeight
	box(b, "TowerBase", u, v, size + 0.5, 1.2, size + 0.5, role(b, "stone"))
	Parts.shadow(box(b, "Tower", u, v, size, height, size, role(b, "tower")))
	if dome then
		box(b, "Belfry", u, v, size + 0.12, 1.4, size + 0.12, role(b, "woodDark"), height - 2.2)
	end
	box(b, "TowerCornice", u, v, size + 0.5, 0.4, size + 0.5, role(b, "trim"), height)
	local top: number
	if dome and flat then
		accent(b, Parts.shadow(box(b, "Dome", u, v, size - 0.2, 1.2, size - 0.2, Palette.vacant, height + 0.4)))
		top = height + 1.6
	elseif dome then
		local diameter = size - 0.2
		accent(b, Parts.shadow(ball(b, "Dome", u, v, diameter, height + 0.4, Palette.vacant)))
		top = height + 0.4 + diameter / 2
	else
		gable(b, "TowerRoof", u, v, size + 0.6, size + 0.6, 2.2, height + 0.4, true)
		top = height + (if flat then 0.85 else 2.6)
	end
	ball(b, "Finial", u, v, 0.7, top + 0.3, role(b, "gold"))
	local clockY = height - (if dome then 3.6 else 1.9)
	local diameter = if fancy then 3 else 2.4
	clock(b, u + size / 2 + 0.1, v, clockY, diameter, true, fancy)
	if full then
		clock(b, u, v - size / 2 - 0.1, clockY, diameter, false, fancy)
	end
end

-- Kapı çizgisinde kemer: iki taş direk, vurgu renginde kiriş, direklerin üstünde altın toplar (grand: korniş ve
-- ortada büyük top). Direkler kapının dışında, otobüsler altından geçer.
local function arch(b: Build, height: number, grand: boolean)
	local a = b.site.arch
	for _, side in SIDES do
		Parts.shadow(box(b, "ArchPylon", a.u, a.v + side * a.half, 1, height, 1, role(b, "stone")))
	end
	local beamWidth = a.half * 2 + 1
	accent(b, Parts.shadow(box(b, "ArchBeam", a.u, a.v, beamWidth, 1.1, 1, Palette.vacant, height - 0.1)))
	local top = height + 1
	if grand then
		box(b, "ArchCornice", a.u, a.v, beamWidth + 0.6, 0.35, 1.3, role(b, "trim"), top)
		top += 0.35
		ball(b, "ArchStar", a.u, a.v, 1.2, top + 0.6, role(b, "gold"))
	end
	for _, side in SIDES do
		ball(b, "ArchFinial", a.u, a.v + side * a.half, 0.7, top + 0.35, role(b, "gold"))
	end
end

-- Giriş yanında çiçeklik ve yuvarlak çalı
local function planters(b: Build)
	for _, side in SIDES do
		local v = HALL_V + side * 2.6
		box(b, "Planter", FRONT_U + 0.8, v, 1.1, 0.6, 1.1, role(b, "stone"))
		ball(b, "Shrub", FRONT_U + 0.8, v, 1, 1, role(b, "shrub"))
	end
end

-- Yola bakan yüzde saçak (açık renk) ve altında vurgu şeridi
local function awning(b: Build, base: number)
	box(b, "Awning", FRONT_U + 0.7, HALL_V, 8, 0.25, 1.4, role(b, "trim"), base)
	accent(b, box(b, "AwningTrim", FRONT_U + 1.35, HALL_V, 8, 0.4, 0.12, Palette.vacant, base - 0.15))
end

-- ---------------------------------------------------------------- seviyeler (her biri sahibin tabelasını döndürür)

-- 1 · Kulübe: ahşap baraka, tek eğimli çatı, sürgülü kapı, sandık ve lamba (10 parça)
local function buildShed(b: Build): TextLabel
	local u, v = -17.4, 10.4 -- u −20,4…−14,4, v 6,9…13,9
	b.focus = Parts.shadow(box(b, "Shed", u, v, 7, 2.6, 6, role(b, "shed")))
	leanRoof(b, u, v, 7.8, 6.8, 1.1, 2.6)
	door(b, box(b, "Door", u + 3.07, v - 0.6, 3.4, 2.2, 0.15, role(b, "metal")))
	archTrim(b, u + 3.02, v - 0.6, 3.6, 0.8)
	if b.style == 2 then
		box(b, "StyleBand", u + 3.05, v, 6.6, 0.3, 0.1, role(b, "band"), 2.25)
	end
	window(b, u, v - 3.52, 1.4, 0.9, 1.2, true)
	box(b, "Crate", -13.2, 14.4, 1.1, 1.1, 1.1, role(b, "woodDark"))
	lamp(b, -12.4, 4.2)
	return ownerSign(b, u, v, 4.7, 9)
end

-- 2 · Atölye: krem iki kapılı garaj, beşik çatı, yanda küçük ofis, yakıt pompası (17 parça)
local function buildGarage(b: Build): TextLabel
	pad(b)
	local u, v, width, depth, height = -17.2, 10.1, 10.8, 8.4, 3.4 -- u −21,4…−13, v 4,7…15,5
	b.focus = Parts.shadow(box(b, "Garage", u, v, width, height, depth, role(b, "garage")))
	gable(b, "Roof", u, v, width + 0.8, depth + 0.8, 1.6, height, false)
	local front = u + depth / 2 + 0.07
	for _, dv in SIDES do
		door(b, box(b, "BayDoor", front, v + dv * 2.4, 3.6, 2.8, 0.15, role(b, "metal")))
	end
	box(b, "DoorBand", front + 0.02, v, width, 0.3, 0.12, role(b, "band"), 3)
	local officeU, officeV = -19.2, 3.75 -- yan duvara yaslı: v 2,8…4,7
	Parts.shadow(box(b, "Office", officeU, officeV, 1.9, 2.4, 3.4, role(b, "office")))
	box(b, "OfficeRoof", officeU, officeV, 2.3, 0.25, 3.8, role(b, "trim"), 2.4)
	window(b, officeU, officeV - 0.97, 1.6, 0.9, 1.2, true)
	window(b, -15, v - width / 2 - 0.02, 1.8, 1, 1.5, true)
	box(b, "Pump", -12.2, 14.6, 0.8, 1.6, 0.6, role(b, "pump"))
	lamp(b, -12.2, 3.4)
	return ownerSign(b, u, v, height + 1.6 + 1, 10)
end

-- 3 · Depo: üç kapılı geniş hal, düz çatıda cam ışıklık, arka şeritte saçaklı peron (26 parça)
local function buildHall(b: Build): TextLabel
	pad(b)
	platform(b, 3, 2, false)
	local height = 4.2
	b.focus = hall(b, height, role(b, "depot"), 0)
	local roof = Parts.shadow(box(b, "Roof", HALL_U, HALL_V, HALL_W + 0.6, 0.4, HALL_D + 0.6, Palette.vacant, height))
	roofPart(b, roof)
	box(b, "Clerestory", HALL_U, HALL_V, HALL_W - 1.8, 1.1, 3.6, role(b, "glass"), height + 0.4)
	accent(b, box(b, "ClerestoryCap", HALL_U, HALL_V, HALL_W - 1.4, 0.3, 4.2, Palette.vacant, height + 1.5))
	local front = FRONT_U + 0.07
	for _, dv in { -4, 0, 4 } do
		door(b, box(b, "BayDoor", front, HALL_V + dv, 3.2, 3.2, 0.15, role(b, "metal")))
	end
	box(b, "Lintel", front + 0.03, HALL_V, HALL_W, 0.35, 0.12, role(b, "band"), 3.45)
	styleBand(b, 3.05)
	lamp(b, LAMP_U, LAMP_V)
	return ownerSign(b, HALL_U, HALL_V, height + 1.8 + 1.2, 11)
end

-- 4 · İstasyon: beşik çatılı yolcu hali, giriş saçağı, çiçeklikler, saat kulesi, peron (43 parça)
local function buildStation(b: Build): TextLabel
	pad(b)
	platform(b, 3, 2, false)
	local height = 4.8
	b.focus = hall(b, height, role(b, "station"), 0.4)
	gable(b, "Roof", HALL_U, HALL_V, HALL_W + 0.6, HALL_D + 0.6, 2.6, height + 0.4, false)
	local front = FRONT_U + 0.07
	box(b, "Entrance", front, HALL_V, 2.8, 3.2, 0.15, role(b, "woodDark"))
	archTrim(b, FRONT_U + 0.06, HALL_V, 2.8, 3.2)
	for _, side in SIDES do
		window(b, front + 0.02, HALL_V + side * 4.2, 2.2, 2.4, 1.4, false)
	end
	awning(b, 3.6)
	planters(b)
	styleBand(b, 3.3, 4.1)
	tower(b, TOWER_VS[1], 11, true, false)
	lamp(b, LAMP_U, LAMP_V)
	return ownerSign(b, HALL_U + 0.6, HALL_V, height + 0.4 + 2.6 + 1.2, 11.5)
end

-- 5 · Otogar: tonoz çatılı hal (vurgu rengi, açık renk kaburgalar), cam cephe, uzun saat kulesi, kapıda kemer,
-- sırtlı peron saçağı (52 parça)
local function buildTerminal(b: Build): TextLabel
	pad(b)
	platform(b, 4, 3, true)
	local height = 5.2
	b.focus = hall(b, height, role(b, "terminal"), 0.45)
	-- tonoz: yarısı halin içinde kalan yatık silindir (ekseni v boyunca); kule köşesine varmadan biter
	local radius, crown = 4.8, height + 0.45 + 3.8
	local vaultV, vaultLength = 7.25, 8.2
	local axis = at(b, HALL_U, crown - radius, vaultV)
	local vaultSize = Vector3.new(vaultLength, radius * 2, radius * 2) * b.site.scale
	accent(b, Parts.shadow(Parts.shaped(b.model, "Vault", vaultSize, axis, Palette.vacant, CYLINDER)))
	for _, dv in { -3.25, 0, 3.25 } do
		local rib = at(b, HALL_U, crown - radius, vaultV + dv)
		local ribSize = Vector3.new(0.35, radius * 2 + 0.3, radius * 2 + 0.3) * b.site.scale
		Parts.shaped(b.model, "VaultRib", ribSize, rib, b.site.tint(role(b, "trim")), CYLINDER)
	end
	local front = FRONT_U + 0.07
	box(b, "GlassFront", front, HALL_V, 9.4, 3.6, 0.18, role(b, "glassBright"), 0.9)
	box(b, "Entrance", front + 0.05, HALL_V, 2.6, 2.8, 0.15, role(b, "woodDark"))
	awning(b, 4)
	planters(b)
	styleBand(b, 3.3, 4.6)
	tower(b, TOWER_VS[1], 14, true, false)
	arch(b, 7, false)
	lamp(b, LAMP_U, LAMP_V)
	return ownerSign(b, HALL_U + 0.6, HALL_V, crown + 1.2, 12)
end

-- 6 · Büyük otogar: sütunlu giriş ve alınlık, cam cephe, ışıklıklı düz çatı, kubbeli ikiz saat kulesi, büyük kemer,
-- yan çitlerde iki bayrak, sırtlı peron saçağı (64 parça)
local function buildGrand(b: Build): TextLabel
	pad(b)
	platform(b, 4, 3, true)
	local height = 6.2
	b.focus = hall(b, height, role(b, "grand"), 0.45)
	local attic = height + 0.45
	box(b, "Attic", HALL_U, HALL_V, HALL_W - 0.8, 0.8, HALL_D - 0.8, role(b, "stone"), attic)
	local roofTop = attic + 0.8
	box(b, "Skylight", HALL_U + 0.5, HALL_V, 7.4, 1, 3.2, role(b, "glassBright"), roofTop)
	accent(b, box(b, "SkylightCap", HALL_U + 0.5, HALL_V, 7.8, 0.3, 3.6, Palette.vacant, roofTop + 1))
	-- sütunlu giriş: dört sütun, üstünde düz saçak ve vurgu renginde alınlık
	local porchU = FRONT_U + 1
	for _, v in { 4, 7.4, 10.9, 14.3 } do
		column(b, "Column", porchU, v, 0.8, 5.4, 0, role(b, "trim"))
	end
	Parts.shadow(box(b, "Portico", porchU - 0.2, HALL_V, HALL_W - 0.2, 0.5, 2, role(b, "trim"), 5.4))
	gable(b, "Pediment", porchU - 0.2, HALL_V, 6, 2, 1.3, 5.9, true)
	local front = FRONT_U + 0.07
	box(b, "GlassFront", front, HALL_V, 10, 4.2, 0.18, role(b, "glassBright"), 1)
	box(b, "Entrance", front + 0.05, HALL_V, 2.6, 3, 0.15, role(b, "woodDark"))
	styleBand(b, 3.3)
	for _, v in TOWER_VS do
		tower(b, v, 15, false, true)
	end
	arch(b, 8.4, true)
	for _, spot in b.site.flags do
		box(b, "FlagPole", spot.u, spot.v, 0.2, 6.5, 0.2, role(b, "metal"))
		accent(b, box(b, "Flag", spot.u - 1, spot.v, 0.08, 1.1, 1.8, Palette.vacant, 5.2))
	end
	lamp(b, LAMP_U, LAMP_V)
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

-- ---------------------------------------------------------------- süsler ("Decor" modeli)

-- Yuvarlak ağaç: gövde ve top taç (büyük ölçekte tepesinde ikinci küçük top)
local function tree(b: Build, u: number, v: number, size: number, index: number)
	local trunkHeight = size * 0.9
	column(b, "TreeTrunk", u, v, size * 0.18, trunkHeight, 0, Palette.trunk)
	local leaves = Palette.leaves[(index - 1) % 4 + 1]
	Parts.shadow(ball(b, "TreeCrown", u, v, size, trunkHeight + size * 0.35, leaves))
	if b.site.scale > 1.5 then
		local top = Palette.leaves[index % 4 + 1]
		ball(b, "TreeCrown", u + size * 0.12, v - size * 0.1, size * 0.62, trunkHeight + size * 0.78, top)
	end
end

-- Çiçek tarhı: taş çerçeve, içinde yumuşak pembe ve sarı iki yarı
local function bed(b: Build, u: number, v: number, length: number, depth: number)
	box(b, "FlowerBed", u, v, length, 0.3, depth, role(b, "stone"))
	local half = (length - 0.3) / 2
	local inner = depth - 0.3
	box(b, "Flowers", u, v - half / 2, half, 0.14, inner, Palette.flowers[1], 0.3)
	box(b, "Flowers", u, v + half / 2, half, 0.14, inner, Palette.flowers[2], 0.3)
end

-- Bayrak direği: direk ve vurgu renginde bayrak (yola bakan yanında, −u'ya dalgalanır)
local function flag(b: Build, u: number, v: number, height: number)
	box(b, "FlagPole", u, v, 0.2, height, 0.2, role(b, "metal"))
	accent(b, box(b, "Flag", u - 1, v, 0.08, 1.1, 1.8, Palette.vacant, height - 1.3))
end

-- Yuvarlak çeşme: taş havuz, açık mavi su diski, ortada küçük fıskiye (neon yok)
local function fountain(b: Build, u: number, v: number, size: number)
	column(b, "FountainBasin", u, v, size, 0.5, 0, role(b, "stone"))
	column(b, "FountainWater", u, v, size - 0.4, 0.06, 0.46, WATER)
	column(b, "FountainJet", u, v, size * 0.16, 0.9, 0.5, SPRAY)
end

-- Bekleme saçağı: vurgu renginde çatı, arka kenarda iki direk, altında bank
local function canopy(b: Build, u: number, v: number, length: number, depth: number)
	local back = u + depth / 2 - 0.2
	for _, side in SIDES do
		box(b, "ShelterPost", back, v + side * (length / 2 - 0.3), 0.18, 2.1, 0.18, role(b, "metal"))
	end
	accent(b, Parts.shadow(box(b, "ShelterRoof", u, v, length, 0.18, depth, Palette.vacant, 2.1)))
	box(b, "ShelterBench", back - 0.2, v, length - 1.2, 0.3, 0.45, role(b, "wood"), 0.3)
end

-- Kulesiz seviyelerde küçük saat kulesi: taş kaide, gövde, yola bakan saat, tepede çatı ve altın top
local function clockTower(b: Build, u: number, v: number)
	local height = 6.2
	box(b, "ClockTowerBase", u, v, 1.6, 0.6, 1.6, role(b, "stone"))
	Parts.shadow(box(b, "ClockTower", u, v, 1.2, height, 1.2, role(b, "tower")))
	clock(b, u + 0.68, v, height - 0.9, 1, true, false)
	gable(b, "ClockTowerRoof", u, v, 1.6, 1.6, 1, height, true)
	ball(b, "ClockTowerFinial", u, v, 0.4, height + (if b.roof == "flat" then 0.65 else 1.2), role(b, "gold"))
end

local function decorate(b: Build, decor: { string })
	local spots = b.site.spots
	if TerminalPlan.has(decor, "agaclar") then
		for index, spot in spots.trees do
			tree(b, spot.u, spot.v, spot.size, index)
		end
	end
	if TerminalPlan.has(decor, "cicekler") then
		for _, spot in spots.beds do
			bed(b, spot.u, spot.v, spot.length, spot.depth)
		end
	end
	if TerminalPlan.has(decor, "bayraklar") then
		for index, spot in spots.flags do
			flag(b, spot.u, spot.v, 6.5 - (index - 1) * 0.5)
		end
	end
	if TerminalPlan.has(decor, "cesme") then
		fountain(b, spots.fountain.u, spots.fountain.v, spots.fountain.size)
	end
	if TerminalPlan.has(decor, "sacak") then
		local spot = spots.canopy
		canopy(b, spot.u, spot.v, spot.length, spot.depth)
	end
	if b.clock == "tower" then
		clockTower(b, spots.tower.u, spots.tower.v)
	end
end

-- ---------------------------------------------------------------- API

--- Seviye sayısı (Config.GARAGE_LEVELS ile aynı olmalı; denemeler denetler).
TerminalBuilding.LEVELS = #BUILDERS

--- Katalog sırasıyla süs anahtarları (Shared/TerminalCatalog.DECOR).
TerminalBuilding.DECOR_KEYS = table.freeze(DECOR_KEYS)

--- Varsayılan görünüm: otomatik renk, Klasik, süssüz (bugünkü görünüm).
function TerminalBuilding.defaultLook(): Look
	return { color = nil, style = 1, decor = {} }
end

--- Gelen görünümü doğrular (pcall gerektirmez): renk Color3 değilse nil, stil 1..#STYLES (değilse Klasik), süsler
--- yalnız katalog anahtarları, katalog sırasında ve tekrarsız. Tablo olmayan giriş varsayılan görünüm.
function TerminalBuilding.look(look: any): Look
	if typeof(look) ~= "table" then
		return TerminalBuilding.defaultLook()
	end
	local color = look.color
	return {
		color = if typeof(color) == "Color3" then color else nil,
		style = TerminalPlan.styleOf(look.style),
		decor = TerminalPlan.normalizeDecor(look.decor, DECOR_KEYS),
	}
end

--- Terminal modelinin ortak sözleşmesi (şehirde World/Depots, dünyada World/WorldDepots; istemci Systems/Terminal
--- paneli ve işaretleri okur): "Terminal" etiketi ve nitelikler OwnerName ("" sahipsiz), OwnerColor (şu anki vurgu
--- rengi), Level (bina seviyesi), Style (1..#STYLES), Decor (virgüllü süs anahtarları). DepotIndex kurulurken verilir.
function TerminalBuilding.describe(model: Model, ownerName: string, ownerColor: Color3, level: number, look: Look)
	model:SetAttribute("OwnerName", ownerName)
	model:SetAttribute("OwnerColor", ownerColor)
	model:SetAttribute("Level", level)
	model:SetAttribute("Style", look.style)
	model:SetAttribute("Decor", TerminalPlan.encodeDecor(look.decor))
	if not CollectionService:HasTag(model, TAG) then
		CollectionService:AddTag(model, TAG)
	end
end

--- Stilin rengi (renk rolü; bilinmeyen rol Palette.trim). Denemeler ve avlu kurucuları için.
function TerminalBuilding.color(style: number, name: string): Color3
	return STYLE_COLORS[TerminalPlan.styleOf(style)][name] or Palette.trim
end

--- Binayı (ve süs varsa "Decor" modelini) kurar; modellerin Parent'ını çağıran verir. level 1..LEVELS, style
--- 1..#STYLES (aralık dışı kırpılır), decor TerminalPlan.normalizeDecor'dan geçmiş liste. Vurgu parçaları
--- Palette.vacant renginde gelir: çağıran sahibin rengine boyar.
function TerminalBuilding.build(site: Site, level: number, style: number, decor: { string }): Result
	local clamped = TerminalPlan.levelOf(level)
	local styleIndex = TerminalPlan.styleOf(style)
	local model = Instance.new("Model")
	model.Name = "Building"
	model:SetAttribute("Level", clamped)
	model:SetAttribute("Style", styleIndex)
	local b: Build = {
		model = model,
		site = site,
		accents = {},
		colors = STYLE_COLORS[styleIndex],
		roof = TerminalPlan.roofOf(styleIndex),
		style = styleIndex,
		clock = TerminalPlan.clockMode(clamped, decor),
	}
	local label = BUILDERS[clamped](b)
	local focus = b.focus :: BasePart
	local decorModel: Model? = nil
	if #decor > 0 then
		local holder = Instance.new("Model")
		holder.Name = "Decor"
		holder:SetAttribute("Decor", TerminalPlan.encodeDecor(decor))
		b.model = holder
		decorate(b, decor)
		decorModel = holder
	end
	return { building = model, decor = decorModel, label = label, accents = b.accents, focus = focus }
end

return TerminalBuilding
