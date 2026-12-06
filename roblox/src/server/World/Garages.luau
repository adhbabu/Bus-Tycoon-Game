--!strict
-- Garajlar: çevre yolunun dışında 8 arsa. Her biri asfalt avlu (3 sıra × 9 boyalı park bölmesi), çevre yolundan
-- bağlantı yolu ve kapı kemeri, alçak çit, tabelalı küçük ofis ("OwnerLabel") ve "Garajım" düğmesi.
--
-- Yerel çerçeve (u, v): u arsa merkezinden dışarı (şehirden uzağa), v yan yön. Avlu CityLayout.GARAGE_SIZE'dan
-- büyük çizilir (25 otobüs sığsın diye dışarı doğru uzar); arsa merkezi (yol ağındaki garaj düğümü) ön sıradadır.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Parts = require(script.Parent.Parts)
local Props = require(script.Parent.Props)

-- Sahipsiz garaj tabelası (dünya herkese ortak olduğundan iki dilde)
local EMPTY_SIGN = "BOŞ GARAJ · FREE GARAGE"

local Garages = {}

local SLOT_COUNT = 25
local ROWS = { -11, 24, 59 } -- sıraların (otobüs ortası) u konumu; ön sıra kapıya yakın
local COLUMN_PITCH = 9.6
local COLUMN_ORDER = { 0, -1, 1, -2, 2, -3, 3, -4, 4 } -- önce ortadaki bölmeler
local BUS_LENGTH = 30 -- bölme boyu (en uzun araç)
local YARD_NEAR = -CityLayout.GARAGE_SIZE / 2 -- avlunun yola bakan kenarı
local YARD_FAR = 78
local YARD_HALF = 46 -- avlunun yarı genişliği (v)
local ROAD_U = -(CityLayout.ROAD / 2 + CityLayout.GARAGE_GAP + CityLayout.GARAGE_SIZE / 2) -- yol ortası
local OFFICE_U, OFFICE_V = -23, 57 -- ofisin ortası (avlunun ön köşesinin yanında)
local OFFICE_SIZE = 14
local FACE_EXIT = CFrame.Angles(0, math.pi, 0) -- yerel −Z'yi dışarıdan yola (şehre) çevirir

type Sign = {
	labels: { TextLabel },
	accents: { BasePart },
}

local signs: { [number]: Sign } = {}

local function definition(index: number): CityLayout.GarageDef
	for _, garage in CityLayout.GARAGES do
		if garage.index == index then
			return garage
		end
	end
	error(`Garaj yok: {index}`)
end

-- Arsa çerçevesi: merkez yol yüksekliğinde, yerel X = v, yerel −Z = u (dışarı)
local function plotFrame(index: number): CFrame
	local garage = definition(index)
	local px, pz = CityLayout.garagePlot(garage)
	local origin = Vector3.new(px, CityLayout.ROAD_Y, pz)
	return CFrame.lookAt(origin, origin + Vector3.new(garage.outX, 0, garage.outZ))
end

local function at(frame: CFrame, u: number, y: number, v: number): CFrame
	return frame * CFrame.new(v, y, -u)
end

-- (v, y, u) boyutlarını yerel parça boyutuna çevirir
local function size(v: number, y: number, u: number): Vector3
	return Vector3.new(v, y, u)
end

--- 25 park yeri: ön sıradan başlayarak, ortadaki bölmeler önce. Konum otobüsün taban ortası (yol yüksekliği),
--- LookVector kapıya (şehre) bakar.
function Garages.parkingSlots(index: number): { CFrame }
	local frame = plotFrame(index)
	local slots: { CFrame } = {}
	for _, u in ROWS do
		for _, column in COLUMN_ORDER do
			if #slots < SLOT_COUNT then
				table.insert(slots, at(frame, u, 0, column * COLUMN_PITCH) * FACE_EXIT)
			end
		end
	end
	return slots
end

--- Ofis kapısının önü, avluya bakar (ayakta durma yüksekliği).
function Garages.spawnCFrame(index: number): CFrame
	local frame = plotFrame(index)
	local position = at(frame, OFFICE_U - OFFICE_SIZE / 2 - 5, 3.2, OFFICE_V - 2).Position
	local target = at(frame, 10, 3.2, 10).Position
	return CFrame.lookAt(position, target)
end

local function fence(model: Model, frame: CFrame, u0: number, v0: number, u1: number, v1: number)
	local height = 2.2
	local alongV = u0 == u1
	local length = if alongV then math.abs(v1 - v0) else math.abs(u1 - u0)
	local mu, mv = (u0 + u1) / 2, (v0 + v1) / 2
	local wall = if alongV then size(length, height, 0.4) else size(0.4, height, length)
	Parts.block(model, wall, at(frame, mu, height / 2, mv), Palette.wall)
	local cap = if alongV then size(length + 0.4, 0.3, 0.7) else size(0.7, 0.3, length + 0.4)
	Parts.block(model, cap, at(frame, mu, height + 0.15, mv), Palette.wood, "soft")
end

local function office(model: Model, frame: CFrame, index: number): Sign
	local base = at(frame, OFFICE_U, 0, OFFICE_V) * FACE_EXIT -- ön cephe (−Z) yola bakar
	local half = OFFICE_SIZE / 2
	local height = 9
	local body = Parts.block(
		model,
		Vector3.new(OFFICE_SIZE, height, OFFICE_SIZE),
		base * CFrame.new(0, height / 2, 0),
		Palette.wall
	)
	body.Name = "Office"
	local roof = Parts.block(
		model,
		Vector3.new(OFFICE_SIZE + 1.2, 0.9, OFFICE_SIZE + 1.2),
		base * CFrame.new(0, height + 0.25, 0),
		Palette.vacant,
		"soft"
	)
	roof.Name = "Accent"
	Parts.block(model, Vector3.new(3.2, 5, 0.3), base * CFrame.new(0, 2.5, -half - 0.1), Palette.woodDark, "decor")
	for _, x in { -4.5, 4.5 } do
		Parts.window(model, Vector3.new(3, 2.6, 0.3), base * CFrame.new(x, 5, -half - 0.1))
	end
	-- avluya bakan yan (yerel +X, yani −v)
	for _, z in { -3, 3 } do
		Parts.window(model, Vector3.new(0.3, 2.6, 3), base * CFrame.new(half + 0.1, 5, z))
	end

	-- çatıdaki tabela: önde sahip adı, arkada da
	local signY = height + 0.7 + 1.6
	local board =
		Parts.block(model, Vector3.new(12, 3, 0.5), base * CFrame.new(0, signY, -half + 0.6), Palette.ink, "soft")
	board.Name = "OwnerSign"
	local front = Parts.sign(board, Enum.NormalId.Front, EMPTY_SIGN, Palette.cream, "OwnerLabel")
	local back = Parts.sign(board, Enum.NormalId.Back, EMPTY_SIGN, Palette.cream, "OwnerLabelBack")
	local frameSize = Vector3.new(12.8, 3.6, 0.4)
	local border = Parts.block(model, frameSize, base * CFrame.new(0, signY, -half + 1.1), Palette.vacant, "soft")
	border.Name = "Accent"

	-- "Garajım" düğmesi kapının önünde
	local promptPart =
		Parts.block(model, Vector3.new(2, 4, 1), base * CFrame.new(0, 2, -half - 1.2), Palette.gold, "decor")
	promptPart.Name = "GarageEntrance"
	promptPart.Transparency = 1
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "GaragePrompt"
	prompt.ActionText = "Garajım / My garage" -- istemci oyuncunun dilinde yeniden yazar (Prompts)
	prompt.ObjectText = `Garaj {index}`
	prompt.HoldDuration = 0
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 12
	prompt:SetAttribute("GarageIndex", index)
	CollectionService:AddTag(prompt, "GaragePrompt")
	prompt.Parent = promptPart

	return { labels = { front, back }, accents = { roof, border } }
end

local function buildGarage(folder: Folder, index: number)
	local frame = plotFrame(index)
	local model = Instance.new("Model")
	model.Name = `Garage{index}`
	model:SetAttribute("GarageIndex", index)

	-- avlu, bağlantı yolu, ofis önü döşemesi
	local yardDepth = YARD_FAR - YARD_NEAR
	local yard = Parts.block(
		model,
		size(YARD_HALF * 2, 0.2, yardDepth),
		at(frame, (YARD_NEAR + YARD_FAR) / 2, -0.1, 0),
		Palette.yard
	)
	yard.Name = "Yard"
	local roadEdge = ROAD_U + CityLayout.ROAD / 2
	local driveLength = YARD_NEAR - roadEdge
	local drive =
		Parts.block(model, size(24, 0.2, driveLength), at(frame, (roadEdge + YARD_NEAR) / 2, -0.1, 0), Palette.asphalt)
	drive.Name = "Driveway"
	local padNear = roadEdge + Parts.SIDEWALK
	local padFar = OFFICE_U - OFFICE_SIZE / 2
	local padCenter = at(frame, (padNear + padFar) / 2, -0.1, OFFICE_V)
	Parts.block(model, size(OFFICE_SIZE + 4, 0.2, padFar - padNear), padCenter, Palette.yard)

	-- park bölmeleri: bölme çizgileri ve her sıranın arka çizgisi
	for _, u in ROWS do
		for k = 0, 9 do
			local v = (k - 4.5) * COLUMN_PITCH
			Parts.block(model, size(0.3, 0.05, BUS_LENGTH), at(frame, u, 0.025, v), Palette.marking, "decor")
		end
		local back = at(frame, u + BUS_LENGTH / 2, 0.025, 0)
		Parts.block(model, size(9 * COLUMN_PITCH + 0.3, 0.05, 0.3), back, Palette.marking, "decor")
	end

	-- alçak çit: arka, sol yan, sağ yan (ofisin önü açık)
	fence(model, frame, YARD_FAR, -YARD_HALF, YARD_FAR, YARD_HALF)
	fence(model, frame, YARD_NEAR, -YARD_HALF, YARD_FAR, -YARD_HALF)
	fence(model, frame, padFar, YARD_HALF, YARD_FAR, YARD_HALF)

	-- kapı kemeri (iki katlı otobüs altından geçer)
	local gateU = YARD_NEAR - 1
	for _, v in { -13, 13 } do
		Parts.column(model, at(frame, gateU, 0, v).Position, 14, 1.2, Palette.ink)
	end
	local beam = Parts.block(model, size(28, 1.6, 1.2), at(frame, gateU, 14.6, 0), Palette.gold, "soft")
	beam.Name = "GateBeam"
	Parts.sign(beam, Enum.NormalId.Front, `GARAJ {index}`, Palette.ink)
	Parts.sign(beam, Enum.NormalId.Back, `GARAJ {index}`, Palette.ink)

	-- lambalar ve saksılar
	Props.postLamp(model, at(frame, YARD_NEAR + 2, 0, -YARD_HALF + 2).Position)
	Props.postLamp(model, at(frame, YARD_FAR - 2, 0, YARD_HALF - 2).Position)
	local rng = Random.new(index * 97)
	for _, v in { -17, 17 } do
		Props.planter(model, at(frame, gateU - 3, 0, v).Position, rng)
	end

	signs[index] = office(model, frame, index)
	model.PrimaryPart = yard
	model.Parent = folder
end

function Garages.build(city: Folder)
	local folder = Parts.folder(city, "Garages")
	for _, garage in CityLayout.GARAGES do
		buildGarage(folder, garage.index)
	end
end

--- Tabela: sahip adı (yoksa "BOŞ GARAJ") ve ofis çatısı / tabela çerçevesi vurgu rengi.
function Garages.setOwner(index: number, ownerName: string?, color: Color3?)
	local sign = signs[index]
	if not sign then
		return
	end
	local owned = ownerName ~= nil and ownerName ~= ""
	local text = if ownerName and ownerName ~= "" then ownerName else EMPTY_SIGN
	local accent = if color then color elseif owned then Palette.gold else Palette.vacant
	for _, label in sign.labels do
		label.Text = text
	end
	for _, part in sign.accents do
		part.Color = accent
	end
end

return Garages
