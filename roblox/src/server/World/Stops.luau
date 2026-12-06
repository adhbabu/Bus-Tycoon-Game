--!strict
-- Otobüs durakları: her durak workspace.City.Stops altında durak kimliğiyle adlandırılmış bir Model ("BusStop"
-- etiketi, StopId / StopName / Waiting nitelikleri). Sağdan trafik: otobüs a→b yönünde giderken sağ şeritte durur,
-- sundurma o tarafın kaldırımında. PrimaryPart = "Platform": yolcuların beklediği yassı döşeme; LookVector yola,
-- boyu (Size.X) yol boyunca. Karşı kaldırımda da bir durak direği var.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Parts = require(script.Parent.Parts)

local Stops = {}

local EDGE = CityLayout.ROAD / 2 -- bordürün yol ortasına uzaklığı
local ROOF_Y = 4.9 -- sundurma çatısının altı (kaldırım üstünden)

-- Direk ve "DURAK" levhası (levha yol boyunca iki yöne de okunur)
local function pole(model: Model, frame: CFrame, x: number, z: number)
	local base = (frame * CFrame.new(x, 0, z)).Position
	Parts.column(model, base, 7.5, 0.3, Palette.ink, "solid")
	local plate = Parts.block(model, Vector3.new(2.4, 1.6, 0.2), frame * CFrame.new(x, 6.7, z), Palette.gold, "decor")
	plate.Name = "StopSign"
	Parts.sign(plate, Enum.NormalId.Front, "DURAK", Palette.ink)
	Parts.sign(plate, Enum.NormalId.Back, "DURAK", Palette.ink)
end

local function nameTag(parent: BasePart, name: string)
	local gui = Instance.new("BillboardGui")
	gui.Name = "NameTag"
	gui.Size = UDim2.fromScale(7, 1.6)
	gui.StudsOffset = Vector3.new(0, 1.6, 0)
	gui.MaxDistance = 250
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	local card = Instance.new("Frame")
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Palette.cream
	card.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = card
	local stroke = Instance.new("UIStroke")
	stroke.Color = Palette.gold
	stroke.Thickness = 2
	stroke.Parent = card
	local label = Instance.new("TextLabel")
	label.Name = "StopName"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(0.9, 0.8)
	label.Position = UDim2.fromScale(0.05, 0.1)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.Text = name
	label.TextColor3 = Palette.ink
	label.TextScaled = true
	label.Parent = card
	card.Parent = gui
	gui.Parent = parent
end

local function buildStop(folder: Folder, stop: CityLayout.StopDef): Model
	local sx, sz = CityLayout.stopPoint(stop)
	local ax, az = CityLayout.intersection(stop.a[1], stop.a[2])
	local bx, bz = CityLayout.intersection(stop.b[1], stop.b[2])
	local direction = Vector3.new(bx - ax, 0, bz - az).Unit
	-- yerel çerçeve: kaldırım yüksekliğinde, −Z gidiş yönü, +X gidişin sağı (durak tarafı)
	local origin = Vector3.new(sx, Parts.CURB_Y, sz)
	local frame = CFrame.lookAt(origin, origin + direction)

	local model = Instance.new("Model")
	model.Name = stop.id

	-- bekleme platformu: bordür boyunca, LookVector yola bakar
	local platformCFrame = frame * CFrame.new(EDGE + 1.8, 0.05, 0) * CFrame.Angles(0, math.pi / 2, 0)
	local platform = Parts.block(model, Vector3.new(10, 0.1, 3.2), platformCFrame, Palette.pavingDark)
	platform.Name = "Platform"
	local tactile = frame * CFrame.new(EDGE + 0.5, 0.13, 0)
	Parts.block(model, Vector3.new(0.5, 0.06, 10), tactile, Palette.markingYellow, "decor")

	-- sundurma: dört direk, çatı ve altın şerit, arka cam, bank
	local frontX, backX = EDGE + 2.3, EDGE + 7.3
	for _, z in { -4.4, 4.4 } do
		Parts.column(model, (frame * CFrame.new(frontX, 0, z)).Position, ROOF_Y, 0.35, Palette.ink)
		Parts.column(model, (frame * CFrame.new(backX, 0, z)).Position, ROOF_Y, 0.35, Palette.ink)
	end
	local midX = (frontX + backX) / 2
	local roof =
		Parts.block(model, Vector3.new(6.6, 0.4, 10.6), frame * CFrame.new(midX, ROOF_Y + 0.2, 0), Palette.teal, "soft")
	roof.Name = "Roof"
	Parts.block(model, Vector3.new(6.7, 0.3, 10.7), frame * CFrame.new(midX, ROOF_Y - 0.15, 0), Palette.gold, "decor")
	local glass = Parts.block(model, Vector3.new(0.2, 3.6, 8.4), frame * CFrame.new(backX, 2.3, 0), Palette.glassBright)
	glass.Material = Enum.Material.Glass
	glass.Transparency = 0.45
	Parts.block(model, Vector3.new(1.3, 0.25, 6), frame * CFrame.new(backX - 1.0, 1.45, 0), Palette.wood)
	Parts.block(model, Vector3.new(1.0, 1.3, 5), frame * CFrame.new(backX - 1.0, 0.65, 0), Palette.metal, "soft")
	nameTag(roof, stop.name)

	-- durak direkleri: sundurmanın ilerisinde ve karşı kaldırımda
	pole(model, frame, EDGE + 1.0, -6.5)
	pole(model, frame, -(EDGE + 1.5), 0)

	-- yolda sarı otobüs cebi çizgisi
	local bay = frame * CFrame.new(EDGE - 1.0, CityLayout.ROAD_Y + 0.025 - Parts.CURB_Y, 0)
	Parts.block(model, Vector3.new(0.5, 0.05, 22), bay, Palette.markingYellow, "decor")

	model.PrimaryPart = platform
	model:SetAttribute("StopId", stop.id)
	model:SetAttribute("StopName", stop.name)
	model:SetAttribute("Waiting", 0)
	CollectionService:AddTag(model, "BusStop")
	model.Parent = folder
	return model
end

--- Bütün durakları kurar; durak kimliği → Model.
function Stops.build(city: Folder): { [string]: Model }
	local folder = Parts.folder(city, "Stops")
	local models: { [string]: Model } = {}
	for _, stop in CityLayout.STOPS do
		models[stop.id] = buildStop(folder, stop)
	end
	return models
end

return Stops
