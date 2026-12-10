--!strict
-- Garajlar: City.DEPOTS'taki 16 arsa (yol boyunca 32 × içeri 46 stud). Her biri workspace.City.Depots altında
-- "Depot<n>" modeli (DepotIndex niteliği): asfalt avlu (4 sıra × 7 boyalı park bölmesi), yola bağlantı şeridi,
-- alçak çit ve kapı direkleri, üç lamba ("StreetLight"), küçük ofis ve çatısında kuş bakışı okunan eğik tabela
-- (TextLabel "OwnerLabel"). Ofisin çatısı ile tabela çerçevesi sahibin rengini alır.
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
local OFFICE_U, OFFICE_V = -16.5, 9.2 -- ofisin ortası
local SIDES = { -1, 1 }
local WINDOW = Parts.hex("#F7D08A") -- sıcak pencere (gece istemci yakar)
local BALL = Enum.PartType.Ball
local CYLINDER = Enum.PartType.Cylinder
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)

-- Tabela dünya eksenine hizalıdır: yüzü yukarı ve güneye eğik, yazının üstü kuzeyde (kuzey yukarı kamera okur)
local SIGN_TILT = math.rad(35)
local SIGN_NORMAL = Vector3.new(0, math.cos(SIGN_TILT), math.sin(SIGN_TILT))
local SIGN_UP = Vector3.new(0, math.sin(SIGN_TILT), -math.cos(SIGN_TILT))

type Plot = { x: number, z: number, ux: number, uz: number } -- arsa merkezi ve yola doğru birim vektör
type Sign = { label: TextLabel, accents: { Part } }
type Owner = { name: string?, color: Color3? }

local plots: { Plot } = {}
local signs: { [number]: Sign } = {}
local owners: { [number]: Owner } = {}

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

-- Avlu lambası: kısa direk, tepesinde küre; ışığı gece istemci yakar ("StreetLight")
local function lamp(model: Model, base: CFrame)
	local pole = base * CFrame.new(0, 1.7, 0) * UPRIGHT
	Parts.shaped(model, "LampPole", Vector3.new(3.4, 0.3, 0.3), pole, Palette.ink, CYLINDER)
	local size = Vector3.new(0.9, 0.9, 0.9)
	local head = Parts.shaped(model, "LampHead", size, base * CFrame.new(0, 3.7, 0), Palette.lampGlow, BALL)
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
	local accent = Style.mute(Palette.vacant) -- boş garaj maket renginde; sahibinin rengi canlı kalır
	if name and name ~= "" then
		sign.label.Text = name
		accent = color or Palette.gold
	else
		sign.label.Text = EMPTY_SIGN
	end
	for _, part in sign.accents do
		part.Color = accent
	end
end

local function buildDepot(folder: Folder, depot: City.Depot, frame: CFrame): Sign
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
	lamp(model, at(frame, OFFICE_U + 5.5, YARD_TOP, OFFICE_V - 6.1))

	-- ofis: gövde, vurgu rengi çatı, yola bakan yüzde kapı ve gece yanan iki pencere
	local front = OFFICE_U + 4.05
	Parts.shadow(block(model, frame, "Office", OFFICE_U, OFFICE_V, 10.4, 3, 8, Palette.wall))
	local roof = slab(model, frame, "Accent", OFFICE_U, OFFICE_V, 11.4, 9, YARD_TOP + 3.5, Palette.vacant)
	Parts.shadow(roof)
	block(model, frame, "Door", front, OFFICE_V - 2.6, 1.6, 2.1, 0.2, Palette.woodDark)
	for _, offset in { 0.4, 3.2 } do
		local pane = at(frame, front, YARD_TOP + 1.9, OFFICE_V + offset)
		local window = Parts.part(model, "Window", Vector3.new(2, 1, 0.2), pane, WINDOW)
		CollectionService:AddTag(window, "Window")
	end

	-- çatının üstünde eğik tabela, arkasında vurgu rengi çerçeve ve kuzey yanında destek
	local centre = at(frame, OFFICE_U, YARD_TOP + 4.7, OFFICE_V).Position
	local signFrame = CFrame.lookAt(centre, centre + SIGN_NORMAL, SIGN_UP)
	local board = Parts.part(model, "OwnerSign", Vector3.new(12, 3, 0.3), signFrame, Palette.ink)
	local label = Parts.sign(board, Enum.NormalId.Front, EMPTY_SIGN, Palette.cream, "OwnerLabel")
	local borderSize = Vector3.new(12.8, 3.8, 0.3)
	local border = Parts.part(model, "Accent", borderSize, signFrame * CFrame.new(0, 0, 0.2), Palette.vacant)
	local stand = CFrame.new(centre + Vector3.new(0, -0.45, -0.8))
	Parts.part(model, "SignStand", Vector3.new(10, 1.3, 0.4), stand, Palette.ink)

	model.PrimaryPart = yard
	model.Parent = folder
	return { label = label, accents = { roof, border } }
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

--- Garajları `parent` altındaki Depots klasörüne kurar.
function Depots.build(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Depots"
	local pace = Parts.pacer(1)
	for _, depot in City.DEPOTS do
		local frame = plotFrame(depot.index)
		if frame then
			signs[depot.index] = buildDepot(folder, depot, frame)
			applyOwner(depot.index)
		end
		pace()
	end
	folder.Parent = parent
end

return Depots
