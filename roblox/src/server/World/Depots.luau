--!strict
-- Garajlar: City.DEPOTS'taki 16 arsa (yol boyunca 32 × içeri 46 stud). Her biri workspace.City.Depots altında
-- "Depot<n>" modeli ("Terminal" etiketi; DepotIndex, OwnerName, OwnerColor, Level, Style, Decor nitelikleri): asfalt
-- avlu (4 sıra × 7 boyalı park bölmesi), yola bağlantı şeridi, alçak çit, kapı direkleri ve iki köşe lambası
-- ("StreetLight"). Avlunun arka sağ köşesinde garaj binası durur ("Building" modeli, Level ve Style nitelikleri;
-- World/TerminalBuilding kurar): sahibin garaj seviyesiyle büyür (Config.GARAGE_LEVELS, 6 seviye) ve terminalin
-- görünümünü (Shared/TerminalCatalog: renk, cephe stili, süsler) taşır. Süsler ayrı "Decor" modelinde, sabit yerlerde:
-- ön çit boyunca (kapının iki yanı) ağaç, tarh ve bekleme saçağı, sol çit boyunca bayraklar, halin önünde çeşme, tarh
-- ve ağaç; hiçbiri park bölmelerine, kapı aralığına ve yola girmez. Varsayılan görünüm (Klasik, otomatik renk, süssüz)
-- bugünkü garajın aynısıdır. Çatının ve vurgu parçalarının rengi sahibin rengidir (görünümde renk seçildiyse o);
-- çatının üstünde kuş bakışı okunan eğik tabela (TextLabel "OwnerLabel") sahibin adını yazar. Seviye, stil ya da süs
-- değişince (setLevel / setLook) yalnız bina ve süsler yeniden kurulur; yalnız renk değişirse parçalar boyanır. Boş
-- garaj 1. seviyede, varsayılan görünümde durur.
--
-- Yerel çerçeve: merkez arsanın ortası (Y = City.ROAD_Y), LookVector yola bakar. u = yola doğru uzaklık,
-- v = yan (yerel +X). Park yerleri ve inPlot yalnız City.DEPOTS'tan hesaplanır: dünya kurulmadan da çalışır.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Style = require(ReplicatedStorage.Shared.Style)
local Parts = require(script.Parent.Parts)
local TerminalBuilding = require(script.Parent.TerminalBuilding)
local TerminalPlan = require(script.Parent.TerminalPlan)

local Depots = {}

-- Sahipsiz garaj tabelası (dünya herkese ortak olduğundan iki dilde)
local EMPTY_SIGN = "BOŞ GARAJ · FREE GARAGE"

local HALF_WIDTH = 16 -- arsanın yarı eni (yol boyunca)
local HALF_DEPTH = 23 -- yarı derinliği (yoldan içeri)
local ROAD_U = 27 -- yol düğümünün arsa merkezine uzaklığı
local BAYS = TerminalPlan.CITY.bays -- sıra başına bölme
local ROWS = TerminalPlan.CITY.rows
local BAY_PITCH = TerminalPlan.CITY.bayPitch -- bölme eni (en geniş otobüs 3,6 stud)
local ROW_PITCH = TerminalPlan.CITY.rowPitch -- bölme boyu
local FRONT_EDGE = TerminalPlan.CITY.frontEdge -- ön sıranın yola bakan kenarı (u)
local LAST_BAYS = 4 -- son sıranın sağ üç bölmesi yok: orada bina durur
local YARD_TOP = 0.02 -- avlunun üstü yol yüzeyinin bu kadar üstünde: altından geçen mahalle yolunu örter
local SLAB = 0.6 -- döşeme kalınlığı
local FENCE = 0.9 -- çit yüksekliği
local GATE = 12 -- kapı aralığı
local SIDES = { -1, 1 }
local BALL = Enum.PartType.Ball
local CYLINDER = Enum.PartType.Cylinder
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)

-- Binanın yeri (TerminalBuilding'in ölçüleri bu arsanın çerçevesindedir): peron arka şeritte, son sıranın arkasında
-- (u −22,6…−19,4, v −15,6…2,7); kemer kapı çizgisinde, kapı direklerinin hemen dışında; 6. seviyenin bayrakları yan
-- çitlerde.
local PLATFORM = { u = -21, v = -6.45, width = 18.3 }
local ARCH = { u = 22.2, v = 0, half = 7 }
local GRAND_FLAGS: { TerminalBuilding.Point } = { { u = 16, v = -15.55 }, { u = 16, v = 15.55 } }

-- Süslerin yerleri. Ön şerit (ön sıranın kenarı u 21,5 ile ön çit u 22,7 arası) kapının iki yanında: sağda tarh ve
-- köşe ağacı, solda bekleme saçağı ve köşe ağacı. Halin önü (u −11,8…−8,5; son sıranın bölmeleri v < 2,15'te, ikinci
-- sıra u > −8,5'te): ağaç, çeşme, tarh ve (kulesiz seviyelerde) küçük saat kulesi; 6. seviyenin sütunları ve
-- çiçeklikleri arasında kalır. Bayraklar sol çit boyunca (bölmelerin kenarı v −15,05, çit −15,85).
local SPOTS: TerminalBuilding.Spots = {
	trees = {
		{ u = 22.1, v = 12.6, size = 1.2 },
		{ u = 22.1, v = -13.4, size = 1.2 },
		{ u = -9.6, v = 3, size = 1.4 },
	},
	beds = {
		{ u = 22.1, v = 9.7, length = 3.4, depth = 0.8 },
		{ u = -9.9, v = 12.05, length = 2.1, depth = 0.9 },
	},
	flags = { { u = 12, v = -15.5 }, { u = 9, v = -15.5 }, { u = 6, v = -15.5 } },
	fountain = { u = -9.7, v = 9.15, size = 2 },
	canopy = { u = 22.15, v = -10.3, length = 4.2, depth = 1.1 },
	tower = { u = -10.1, v = 14 },
}

type Plot = { x: number, z: number, ux: number, uz: number } -- arsa merkezi ve yola doğru birim vektör
type Owner = { name: string?, color: Color3? }
-- Kurulu bina: TerminalBuilding'in sonucu ve yapısının imzası (seviye | stil | süsler)
type Shown = {
	building: Model,
	decor: Model?,
	label: TextLabel,
	accents: { BasePart },
	level: number,
	signature: string,
}

local plots: { Plot } = {}
local owners: { [number]: Owner } = {}
local levels: { [number]: number } = {} -- istenen seviye (kurulmadan önce de saklanır)
local looks: { [number]: TerminalBuilding.Look } = {} -- istenen görünüm (yoksa varsayılan)
local shown: { [number]: Shown } = {} -- kurulu bina
local depotModels: { [number]: Model } = {}
local painted = false -- dünyanın maket boyası (World) uygulandı mı: sonra kurulan bina kendi rengini soluklaştırır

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

local function tint(color: Color3): Color3
	return if painted then Style.mute(color) else color
end

-- Avlu lambası: kısa direk, tepesinde küre; ışığı gece istemci yakar ("StreetLight")
local function lamp(model: Model, base: CFrame)
	local pole = base * CFrame.new(0, 1.7, 0) * UPRIGHT
	Parts.shaped(model, "LampPole", Vector3.new(3.4, 0.3, 0.3), pole, tint(Palette.ink), CYLINDER)
	local size = Vector3.new(0.9, 0.9, 0.9)
	local head = Parts.shaped(model, "LampHead", size, base * CFrame.new(0, 3.7, 0), tint(Palette.lampGlow), BALL)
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

local function lookOf(index: number): TerminalBuilding.Look
	return looks[index] or TerminalBuilding.defaultLook()
end

-- Sahibin adı ("" sahipsiz) ve vurgu rengi: görünümde seçilen renk, yoksa sahibin otomatik rengi, o da yoksa altın.
-- Boş garaj maket renginde (Style.mute(Palette.vacant)); sahibin rengi canlı kalır.
local function accentOf(index: number): (string, Color3)
	local owner = owners[index]
	local name = if owner then owner.name else nil
	if name and name ~= "" then
		local chosen = lookOf(index).color
		return name, chosen or (if owner then owner.color else nil) or Palette.gold
	end
	return "", Style.mute(Palette.vacant)
end

-- Tabelayı, vurgu parçalarını ve modelin niteliklerini sahibine ve görünüme göre günceller
local function applyOwner(index: number)
	local built = shown[index]
	local depotModel = depotModels[index]
	if not built or not depotModel then
		return
	end
	local name, accent = accentOf(index)
	built.label.Text = if name ~= "" then name else EMPTY_SIGN
	for _, part in built.accents do
		part.Color = accent
	end
	TerminalBuilding.describe(depotModel, name, accent, built.level, lookOf(index))
end

-- Binanın yeri (maket boyası `painted` ile değişir: tint her çağrıda bakar)
local function siteOf(frame: CFrame): TerminalBuilding.Site
	return {
		frame = frame,
		scale = 1,
		top = YARD_TOP,
		tint = tint,
		platform = PLATFORM,
		arch = ARCH,
		flags = GRAND_FLAGS,
		spots = SPOTS,
	}
end

-- Garajın binasını ve süslerini (yeniden) kurar: eskisi kalkar, yenisi "Building" (ve süs varsa "Decor") modeli
-- olarak gelir; tabela ve vurgu parçaları sahibine boyanır.
local function raise(index: number)
	local depotModel = depotModels[index]
	local frame = plotFrame(index)
	if not depotModel or not frame then
		return
	end
	local level = TerminalPlan.levelOf(levels[index] or 1)
	local look = lookOf(index)
	-- yenisi önce kurulur: kurulum hata verirse eski bina yerinde kalır
	local result = TerminalBuilding.build(siteOf(frame), level, look.style, look.decor)
	local old = shown[index]
	if old then
		old.building:Destroy()
		if old.decor then
			old.decor:Destroy()
		end
	end
	result.building.Parent = depotModel
	if result.decor then
		result.decor.Parent = depotModel
	end
	-- PrimaryPart binanın ana gövdesidir (kulübe / atölye / hal): GetPivot terminalin binasının ortasını verir (istemci
	-- işaretleri ve kamera buna bakar). Bina her yeniden kuruluşta yenilenir, PrimaryPart da.
	depotModel.PrimaryPart = result.focus
	shown[index] = {
		building = result.building,
		decor = result.decor,
		label = result.label,
		accents = result.accents,
		level = level,
		signature = TerminalPlan.signature(level, look.style, look.decor),
	}
	applyOwner(index)
end

-- Bina istenen yapıda değilse yeniden kurar; yapı aynıysa yalnız boyar (renk / sahip değişimi)
local function refresh(index: number)
	if not depotModels[index] then
		return
	end
	local look = lookOf(index)
	local signature = TerminalPlan.signature(levels[index] or 1, look.style, look.decor)
	local built = shown[index]
	if built and built.signature == signature then
		applyOwner(index)
	else
		raise(index)
	end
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
		local rows = if k <= LAST_BAYS then ROWS else ROWS - 1
		local length = rows * ROW_PITCH
		local lineV = (k - BAYS / 2) * BAY_PITCH
		slab(model, frame, "BayLine", FRONT_EDGE - length / 2, lineV, 0.2, length, lineTop, Palette.marking)
	end
	for row = 0, ROWS do
		local bays = if row < ROWS then BAYS else LAST_BAYS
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

	model.PrimaryPart = yard -- bina kurulunca binanın gövdesi olur (raise)
	CollectionService:AddTag(model, "Terminal")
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
	for _, slot in TerminalPlan.citySlots() do
		table.insert(slots, at(frame, slot.u, 0, slot.v))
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

--- Tabela: sahip adı (yoksa "BOŞ GARAJ · FREE GARAGE") ve otomatik vurgu rengi (sahipsiz: nötr; renk verilmezse
--- altın; görünümde renk seçildiyse o). Sahibi giden garaj varsayılan görünüme döner. Dünya kurulmadan çağrılırsa
--- saklanır, kurulunca uygulanır.
function Depots.setOwner(index: number, ownerName: string?, color: Color3?)
	local before = owners[index]
	local wasOwned = before ~= nil and before.name ~= nil and before.name ~= ""
	owners[index] = { name = ownerName, color = color }
	if wasOwned and (ownerName == nil or ownerName == "") and looks[index] ~= nil then
		looks[index] = nil
		refresh(index)
		return
	end
	applyOwner(index)
end

--- Garaj binasının seviyesi (1..Depots.LEVELS; aralık dışı değer kırpılır). Bina yalnız yapısı değişince yeniden
--- kurulur. Dünya kurulmadan çağrılırsa saklanır, kurulunca o seviyede kurulur.
function Depots.setLevel(index: number, level: number)
	if not plots[index] then
		return
	end
	levels[index] = TerminalPlan.levelOf(level)
	refresh(index)
end

--- Terminalin görünümü (Lib/WorldApi.GarageLook: renk, cephe stili, süsler; geçersiz değerler ayıklanır). Stil ya da
--- süs değişirse yalnız bina ve süsler yeniden kurulur, yalnız renk değişirse boyanır; aynı görünüm hiçbir şey
--- değiştirmez. Dünya kurulmadan çağrılırsa saklanır.
function Depots.setLook(index: number, look: TerminalBuilding.Look)
	if not plots[index] then
		return
	end
	looks[index] = TerminalBuilding.look(look)
	refresh(index)
end

--- Kurulu binanın seviyesi (dünya kurulmadıysa istenen seviye; bilinmeyen garajda 1).
function Depots.levelOf(index: number): number
	local built = shown[index]
	return if built then built.level else levels[index] or 1
end

--- Terminalin şu anki (doğrulanmış) görünümü.
function Depots.lookOf(index: number): TerminalBuilding.Look
	return lookOf(index)
end

--- Bina seviyesi sayısı (Config.GARAGE_LEVELS ile aynı olmalı; testler denetler).
Depots.LEVELS = TerminalBuilding.LEVELS

--- Dünyanın maket boyası (World) uygulandı: bundan sonra kurulan binalar renklerini kendileri soluklaştırır.
function Depots.markPainted()
	painted = true
end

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
