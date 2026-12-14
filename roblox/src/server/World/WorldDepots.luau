--!strict
-- Dünya haritasının terminalleri (yalnız dünya sunucusu; City.DEPOTS = RegionLoader.DEPOT_SITES, büyük şehirlerin
-- yanında 16 arsa, şehir düğümünden 64 stud). Her biri workspace.City.Depots altında "Depot<n>" modeli ("Terminal"
-- etiketi; DepotIndex, DepotName, OwnerName, OwnerColor, Level, Style, Decor nitelikleri).
--
-- Sahipli terminal ("Yard" modeli + "Building" + süs varsa "Decor"): derli toplu bir koç terminali. Yumuşak gri asfalt
-- (u −58,5…25, v ±46,5) üstünde ince boyalı park bölmeleri: 2 sıra × 13 bölme (7 × 36; en geniş koç 5,04, en uzun
-- 33,6 stud), ön sırada 13, arka sırada 12 koç (World/TerminalPlan.worldSlots). Kenarlarda kaldırım ve bordür, önde
-- kapı aralığı (v ±8) bırakan kaldırım, iki lamba ve şehre uzanan giriş yolu. Arkada (u −58,5…−95,5) meydan: sağda
-- terminal binası (World/TerminalBuilding, şehir garajının binası 2,6 ölçekte; çerçevesi u −33'e kaydırılmış), solda
-- peron ve çimenli bahçe. Sahibin rengi yalnız vurgu parçalarında (çatı, saçak, bayrak…); gerisi maket tonlarında
-- (Style.mute). Süsler sabit yerlerde: bahçede ağaçlar, tarhlar ve çeşme; önde (kapının iki yanında) tarh, bekleme
-- saçağı, bayraklar ve köşe ağacı; kulesiz seviyelerde bahçenin önünde küçük saat kulesi. Hiçbiri park bölmelerine,
-- koçların giriş / çıkış yoluna (Systems/BusSim) ve kapıya girmez; koçun boyundan (8 stud) alçak hiçbir parça
-- bölmelerde değildir (sim denetler).
--
-- Sahipsiz terminal: arsanın ortasında küçük, nötr bir parsel (bordür, döşeme, tabela direği), şehre uzanan giriş
-- yolu ve küçük "BOŞ TERMİNAL · FREE TERMINAL" etiketi (BillboardGui "OwnerSign" / TextLabel "OwnerLabel", ışıktan
-- etkilenmez). Sahip gelince avlu kurulur, gidince parsele döner (görünüm de varsayılana döner).
--
-- Yükseklikler (mutlak): bordür 0,20, asfalt 0,22 (= bina tabanı), çizgi ve kaldırım 0,24, çimen 0,26, giriş yolu
-- 0,28; otoyollar (City.ROAD_Y = 0,3) avlunun üstünden geçer. Yerel çerçeve: merkez arsanın ortası (Y = City.ROAD_Y),
-- LookVector şehre (yola) bakar; u = şehre doğru, v = yan (yerel +X).
--
-- Systems/World'ün garaj sözleşmesini (build, parkingSlots, setOwner, setLevel, setLook, markPainted) uygular.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Style = require(ReplicatedStorage.Shared.Style)
local Parts = require(script.Parent.Parts)
local TerminalBuilding = require(script.Parent.TerminalBuilding)
local TerminalPlan = require(script.Parent.TerminalPlan)

local WorldDepots = {}

local EMPTY_SIGN = "BOŞ TERMİNAL · FREE TERMINAL"
local PLOT_DISTANCE = 64 -- arsa merkezinin şehir düğümüne uzaklığı (RegionLoader.PLOT_DISTANCE)
local SCALE = 2.6 -- bina ölçeği (şehir garajının binasına göre)
local SITE_SHIFT = 33 -- binanın çerçevesi: u_dünya = 2,6 · u_bina − 33
local SLAB = 0.2 -- döşeme kalınlığı
local CYLINDER = Enum.PartType.Cylinder
local BALL = Enum.PartType.Ball
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)
local SIDES = { -1, 1 }

-- Yüzeylerin mutlak yüksekliği (üst yüz)
local KERB_TOP = 0.2
local ASPHALT_TOP = 0.22
local PAVING_TOP = 0.24
local GRASS_TOP = 0.26
local DRIVE_TOP = 0.28

-- Avlunun ölçüleri (dünya stud'u, yerel u / v)
local FRONT = 25 -- ön kenar (kaldırımın yola bakan kenarı; koçların kapısı u 23'te)
local BACK = -95.5 -- meydanın arka kenarı
local HALF = 49.5 -- yarı en (yan kaldırımların dış kenarı)
local KERB = 0.8 -- bordür payı
local ASPHALT_BACK = -58.5 -- asfaltın arka kenarı (arka sıranın koçları −52,8'e, geri manevrada −58,8'e varır)
local ASPHALT_HALF = 46.5
local WALK_FRONT = 18 -- ön kaldırımın iç kenarı (ön sıranın burnu 16,8; çıkışta 18,8)
local GATE_HALF = 8 -- kapı aralığının yarısı (koçlar v ±2,4 şeritlerinden girer, çıkar)
local LINE = 0.5 -- boya çizgisi eni
local LINES_FRONT, LINES_MIDDLE, LINES_BACK = 17.5, -18, -54 -- enine çizgiler (ön sıranın önü, sıraların arası, arka)
local DRIVE_WIDTH = 10
local LAMP_U, LAMP_V = 21.5, 34 -- ön kaldırımın ortası
local GARDEN = { front = -69, back = -94, left = -45.5, right = 4 } -- çimenli bahçe (meydanın sol arkası)

-- Sahipsiz parsel
local LOT_HALF = 18
local LOT_SIGN_SIZE = UDim2.fromOffset(176, 34) -- ekranda sabit, küçük

-- Binanın yeri (bina birimi = şehir garajının çerçevesi; dünyada u = 2,6 · u − 33, v = 2,6 · v). Ana blok dünyada
-- u −91,8…−59, v 7…40,6; peron arka sıranın arkasında (u −59,3…−67,6, v −45,5…7: geri manevrada koçun ucu −58,8);
-- kemer kapı çizgisinde (u 23, direkler v ±11,7…14,3: kapıda dönen koçun arkası v ±11'e savrulur); 6. seviyenin bayrakları
-- ön kaldırımda (v ±30).
local function site(u: number): number
	return (u + SITE_SHIFT) / SCALE
end
local PLATFORM = { u = -11.7, v = -7.4, width = 20.2 }
local ARCH = { u = site(23), v = 0, half = 13 / SCALE }
local GRAND_FLAGS: { TerminalBuilding.Point } = {
	{ u = site(LAMP_U), v = -30 / SCALE },
	{ u = site(LAMP_U), v = 30 / SCALE },
}

-- Süslerin yerleri (dünya stud'unda yazılıp bina birimine çevrilir). Bahçe: üç ağaç, iki tarh, ortada çeşme; bahçenin
-- önünde (kulesiz seviyelerde) saat kulesi. Ön kaldırım (u 18…25; süsler u 19,3'ten: çıkan koçun burnu 18,8'e varır;
-- kapının iki yanında koçların giriş / çıkış bandı v ±14'e uzanır): sağda tarh ve köşe ağacı, solda bekleme saçağı ve
-- bayraklar.
local function spot(u: number, v: number): TerminalBuilding.Point
	return { u = site(u), v = v / SCALE }
end
local function tree(u: number, v: number, size: number): { u: number, v: number, size: number }
	local point = spot(u, v)
	return { u = point.u, v = point.v, size = size / SCALE }
end
local function bed(u: number, v: number, length: number, depth: number)
	local point = spot(u, v)
	return { u = point.u, v = point.v, length = length / SCALE, depth = depth / SCALE }
end
local FOUNTAIN = spot(-81.5, -21)
local CANOPY = spot(LAMP_U, -22.5)
local SPOTS: TerminalBuilding.Spots = {
	trees = {
		tree(-72.5, -43.5, 6),
		tree(-91.5, -43.5, 6),
		tree(-91.5, 1.5, 6),
		tree(LAMP_U, 47.9, 3),
	},
	beds = {
		bed(-81.5, -34, 8.8, 4.2),
		bed(-81.5, -8, 8.8, 4.2),
		bed(LAMP_U, 21.75, 12.5, 2.4),
	},
	flags = { spot(LAMP_U, -38), spot(LAMP_U, -42), spot(LAMP_U, -46) },
	fountain = { u = FOUNTAIN.u, v = FOUNTAIN.v, size = 11 / SCALE },
	canopy = { u = CANOPY.u, v = CANOPY.v, length = 12 / SCALE, depth = 3 / SCALE },
	tower = spot(-72.5, 1.5),
}

type Owner = { name: string?, color: Color3? }
type Shown = {
	building: Model,
	decor: Model?,
	label: TextLabel,
	accents: { BasePart },
	focus: BasePart,
	level: number,
	signature: string,
}
-- Avlu: sahipli ("full") ya da sahipsiz parsel ("vacant"); parselin etiketi ve PrimaryPart adayı
type Yard = { model: Model, kind: string, label: TextLabel?, centre: BasePart }

local owners: { [number]: Owner } = {}
local levels: { [number]: number } = {}
local looks: { [number]: TerminalBuilding.Look } = {}
local shown: { [number]: Shown } = {}
local yards: { [number]: Yard } = {}
local depotModels: { [number]: Model } = {}

-- Arsanın yerel çerçevesi: merkez arsada (Y = City.ROAD_Y), LookVector şehre bakar
local function plotFrame(index: number): CFrame?
	local depot = City.depot(index)
	if not depot then
		return nil
	end
	local length = math.sqrt(depot.dirX * depot.dirX + depot.dirZ * depot.dirZ)
	local ux, uz = 0, -1
	if length > 1e-3 then
		ux, uz = depot.dirX / length, depot.dirZ / length
	end
	local position = Vector3.new(depot.plotX, City.ROAD_Y, depot.plotZ)
	return CFrame.lookAt(position, position + Vector3.new(ux, 0, uz))
end

local function at(frame: CFrame, u: number, y: number, v: number): CFrame
	return frame * CFrame.new(v, y - City.ROAD_Y, -u)
end

-- Yatay döşeme: u1…u2 (yola doğru), v1…v2 (yan); üst yüzü mutlak `top` yüksekliğinde
local function slab(
	model: Model,
	frame: CFrame,
	name: string,
	u1: number,
	u2: number,
	v1: number,
	v2: number,
	top: number,
	color: Color3
): Part
	local cframe = at(frame, (u1 + u2) / 2, top - SLAB / 2, (v1 + v2) / 2)
	local size = Vector3.new(math.abs(v2 - v1), SLAB, math.abs(u2 - u1))
	return Parts.part(model, name, size, cframe, color)
end

-- Avlu lambası (2,6 ölçekte; ışığı gece istemci yakar, "StreetLight")
local function lamp(model: Model, frame: CFrame, u: number, v: number)
	local base = at(frame, u, ASPHALT_TOP, v)
	local pole = base * CFrame.new(0, 1.7 * SCALE, 0) * UPRIGHT
	local poleSize = Vector3.new(3.4, 0.3, 0.3) * SCALE
	Parts.shaped(model, "LampPole", poleSize, pole, Style.mute(Palette.ink), CYLINDER)
	local headSize = Vector3.new(0.9, 0.9, 0.9) * SCALE
	local head = base * CFrame.new(0, 3.7 * SCALE, 0)
	local part = Parts.shaped(model, "LampHead", headSize, head, Style.mute(Palette.lampGlow), BALL)
	local light = Instance.new("PointLight")
	light.Name = "Light"
	light.Enabled = false
	light.Range = 18 * SCALE
	light.Brightness = 1.3
	light.Color = Palette.lightWarm
	light.Shadows = false
	CollectionService:AddTag(light, "StreetLight")
	light.Parent = part
end

-- Giriş yolu: avlunun önünden şehir düğümüne (koçların yolu)
local function driveway(model: Model, frame: CFrame, from: number)
	local half = DRIVE_WIDTH / 2
	slab(model, frame, "Driveway", from, PLOT_DISTANCE - 1, -half, half, DRIVE_TOP, Style.world.major)
end

-- Sahipli terminalin avlusu
local function buildYard(frame: CFrame): Yard
	local model = Instance.new("Model")
	model.Name = "Yard"
	local asphalt = Style.mute(Palette.yard)
	local paving = Style.mute(Palette.paving)
	local marking = Style.mute(Palette.marking)
	slab(model, frame, "Kerb", BACK - KERB, FRONT + 0.3, -HALF - KERB, HALF + KERB, KERB_TOP, Style.mute(Palette.curb))
	local ground = slab(model, frame, "Asphalt", ASPHALT_BACK, FRONT, -ASPHALT_HALF, ASPHALT_HALF, ASPHALT_TOP, asphalt)
	-- kaldırımlar: iki yan, önde kapı aralığının iki yanı; arkada meydan
	for _, side in SIDES do
		local inner, outer = side * ASPHALT_HALF, side * HALF
		slab(model, frame, "Footpath", ASPHALT_BACK, FRONT, inner, outer, PAVING_TOP, paving)
		slab(model, frame, "Footpath", WALK_FRONT, FRONT, side * GATE_HALF, inner, PAVING_TOP, paving)
	end
	slab(model, frame, "Plaza", BACK, ASPHALT_BACK, -HALF, HALF, PAVING_TOP, paving)
	local grass = Style.mute(Palette.grass)
	slab(model, frame, "Garden", GARDEN.back, GARDEN.front, GARDEN.left, GARDEN.right, GRASS_TOP, grass)
	-- park bölmeleri: boyuna çizgiler (bölmelerin arası) ve enine çizgiler
	local plan = TerminalPlan.WORLD
	local edge = (plan.columns / 2) * plan.columnPitch
	for k = 0, plan.columns do
		local v = -edge + k * plan.columnPitch
		slab(model, frame, "BayLine", LINES_BACK, LINES_FRONT, v - LINE / 2, v + LINE / 2, PAVING_TOP, marking)
	end
	for _, u in { LINES_FRONT, LINES_MIDDLE, LINES_BACK } do
		slab(model, frame, "BayLine", u - LINE / 2, u + LINE / 2, -edge, edge, PAVING_TOP, marking)
	end
	for _, side in SIDES do
		lamp(model, frame, LAMP_U, side * LAMP_V)
	end
	driveway(model, frame, FRONT + 0.3)
	return { model = model, kind = "full", label = nil, centre = ground }
end

-- Sahipsiz parsel: bordür, döşeme, tabela direği ve küçük etiket
local function buildLot(frame: CFrame): Yard
	local model = Instance.new("Model")
	model.Name = "Yard"
	local kerbHalf = LOT_HALF + KERB
	slab(model, frame, "Kerb", -kerbHalf, kerbHalf, -kerbHalf, kerbHalf, KERB_TOP, Style.mute(Palette.curb))
	local lot = slab(model, frame, "Lot", -LOT_HALF, LOT_HALF, -LOT_HALF, LOT_HALF, PAVING_TOP, Style.world.urban)
	local ink = Style.mute(Palette.ink)
	local postHeight = 4
	local post = at(frame, LOT_HALF - 4, PAVING_TOP + postHeight / 2, 0)
	Parts.part(model, "SignPost", Vector3.new(0.6, postHeight, 0.6), post, ink)
	local boardFrame = at(frame, LOT_HALF - 4, PAVING_TOP + postHeight + 1.2, 0)
	local board = Parts.part(model, "SignBoard", Vector3.new(7, 2.4, 0.4), boardFrame, Style.mute(Palette.vacant))
	local gui = Instance.new("BillboardGui")
	gui.Name = "OwnerSign"
	gui.Size = LOT_SIGN_SIZE
	gui.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
	gui.LightInfluence = 0
	gui.MaxDistance = 2600
	gui.AlwaysOnTop = false
	local label = Instance.new("TextLabel")
	label.Name = "OwnerLabel"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Style.world.land
	label.BackgroundTransparency = 0.15
	label.BorderSizePixel = 0
	label.Font = Enum.Font.BuilderSansExtraBold
	label.TextScaled = true
	label.TextColor3 = Style.world.regionEdge
	label.Text = EMPTY_SIGN
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = label
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.PaddingTop = UDim.new(0, 5)
	padding.PaddingBottom = UDim.new(0, 5)
	padding.Parent = label
	label.Parent = gui
	gui.Adornee = board
	gui.Parent = board
	driveway(model, frame, kerbHalf)
	return { model = model, kind = "vacant", label = label, centre = lot }
end

local function isOwned(index: number): boolean
	local owner = owners[index]
	local name = if owner then owner.name else nil
	return name ~= nil and name ~= ""
end

local function lookOf(index: number): TerminalBuilding.Look
	return looks[index] or TerminalBuilding.defaultLook()
end

local function levelOf(index: number): number
	return TerminalPlan.levelOf(levels[index] or 1)
end

-- Vurgu rengi: görünümde seçilen, yoksa sahibin otomatik rengi, o da yoksa altın; sahipsiz: maket tonu
local function accentOf(index: number): Color3
	if not isOwned(index) then
		return Style.mute(Palette.vacant)
	end
	local owner = owners[index]
	return lookOf(index).color or (if owner then owner.color else nil) or Palette.gold
end

local function siteOf(frame: CFrame): TerminalBuilding.Site
	return {
		frame = frame * CFrame.new(0, 0, SITE_SHIFT),
		scale = SCALE,
		top = ASPHALT_TOP - City.ROAD_Y,
		tint = Style.mute,
		platform = PLATFORM,
		arch = ARCH,
		flags = GRAND_FLAGS,
		spots = SPOTS,
	}
end

local function clearBuilding(index: number)
	local old = shown[index]
	if old then
		old.building:Destroy()
		if old.decor then
			old.decor:Destroy()
		end
		shown[index] = nil
	end
end

-- Tabela, vurgu parçaları, PrimaryPart ve nitelikler
local function applyOwner(index: number)
	local depotModel = depotModels[index]
	local yard = yards[index]
	if not depotModel or not yard then
		return
	end
	local owner = owners[index]
	local name = if isOwned(index) and owner then owner.name or "" else ""
	local accent = accentOf(index)
	local built = shown[index]
	if built then
		built.label.Text = name
		for _, part in built.accents do
			part.Color = accent
		end
		-- PrimaryPart binanın ana gövdesidir: GetPivot terminalin binasının ortasını verir (istemci işaretleri ve
		-- kamera buna bakar). Sahipsiz parselde parselin ortası.
		depotModel.PrimaryPart = built.focus
	else
		depotModel.PrimaryPart = yard.centre
	end
	local level = if built then built.level else levelOf(index)
	TerminalBuilding.describe(depotModel, name, accent, level, lookOf(index))
end

-- Avluyu (sahipliğe göre) ve binayı istenen duruma getirir: yapı aynıysa yalnız boyar
local function refresh(index: number)
	local depotModel = depotModels[index]
	local frame = plotFrame(index)
	if not depotModel or not frame then
		return
	end
	local owned = isOwned(index)
	local kind = if owned then "full" else "vacant"
	local yard = yards[index]
	if not yard or yard.kind ~= kind then
		local fresh = if owned then buildYard(frame) else buildLot(frame)
		if yard then
			yard.model:Destroy()
		end
		fresh.model.Parent = depotModel
		yards[index] = fresh
	end
	if not owned then
		clearBuilding(index)
		applyOwner(index)
		return
	end
	local level = levelOf(index)
	local look = lookOf(index)
	local signature = TerminalPlan.signature(level, look.style, look.decor)
	local built = shown[index]
	if not built or built.signature ~= signature then
		-- yenisi önce kurulur: kurulum hata verirse eski bina yerinde kalır
		local result = TerminalBuilding.build(siteOf(frame), level, look.style, look.decor)
		clearBuilding(index)
		result.building.Parent = depotModel
		if result.decor then
			result.decor.Parent = depotModel
		end
		shown[index] = {
			building = result.building,
			decor = result.decor,
			label = result.label,
			accents = result.accents,
			focus = result.focus,
			level = level,
			signature = signature,
		}
	end
	applyOwner(index)
end

--- 25 park yeri: ön sıradan başlar (13 koç), sıra içinde ortadaki bölmeler önce. Konum koçun taban ortası
--- (Y = City.ROAD_Y), LookVector şehre bakar. Bilinmeyen terminalde boş liste.
function WorldDepots.parkingSlots(index: number): { CFrame }
	local slots: { CFrame } = {}
	local frame = plotFrame(index)
	if not frame then
		return slots
	end
	for _, slot in TerminalPlan.worldSlots() do
		table.insert(slots, frame * CFrame.new(slot.v, 0, -slot.u))
	end
	return slots
end

--- Sahip (adı yoksa terminal boş: küçük parsel) ve otomatik vurgu rengi. Sahibi giden terminal varsayılan görünüme
--- döner. Dünya kurulmadan çağrılırsa saklanır.
function WorldDepots.setOwner(index: number, ownerName: string?, color: Color3?)
	local wasOwned = isOwned(index)
	owners[index] = { name = ownerName, color = color }
	if wasOwned and not isOwned(index) then
		looks[index] = nil
	end
	refresh(index)
end

--- Bina seviyesi (1..LEVELS; aralık dışı kırpılır). Bina yalnız yapısı değişince yeniden kurulur.
function WorldDepots.setLevel(index: number, level: number)
	if not City.depot(index) then
		return
	end
	levels[index] = TerminalPlan.levelOf(level)
	refresh(index)
end

--- Terminalin görünümü (renk, cephe stili, süsler; geçersiz değerler ayıklanır). Stil ya da süs değişirse yalnız bina
--- ve süsler yeniden kurulur, yalnız renk değişirse boyanır; aynı görünüm hiçbir şey değiştirmez.
function WorldDepots.setLook(index: number, look: TerminalBuilding.Look)
	if not City.depot(index) then
		return
	end
	looks[index] = TerminalBuilding.look(look)
	refresh(index)
end

--- Kurulu binanın seviyesi (sahipsizde istenen seviye).
function WorldDepots.levelOf(index: number): number
	local built = shown[index]
	return if built then built.level else levelOf(index)
end

--- Terminalin şu anki (doğrulanmış) görünümü.
function WorldDepots.lookOf(index: number): TerminalBuilding.Look
	return lookOf(index)
end

--- Bina seviyesi sayısı.
WorldDepots.LEVELS = TerminalBuilding.LEVELS

--- Dünya haritasında maket boyası yok: terminal renklerini kendisi soluklaştırır.
function WorldDepots.markPainted() end

--- Terminalleri `parent` altındaki Depots klasörüne kurar.
function WorldDepots.build(parent: Instance)
	local folder = Parts.folder(parent, "Depots")
	for _, depot in City.DEPOTS do
		if not plotFrame(depot.index) then
			continue
		end
		local model = Instance.new("Model")
		model.Name = `Depot{depot.index}`
		model:SetAttribute("DepotIndex", depot.index)
		model:SetAttribute("DepotName", depot.name)
		depotModels[depot.index] = model
		refresh(depot.index)
		model.Parent = folder
	end
end

return WorldDepots
