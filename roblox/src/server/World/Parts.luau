--!strict
-- Dünya kurucusunun parça yardımcıları. Her şey sabit (Anchored), çoğu düz plastik. Üç tür:
--   "solid": yürünür / çarpışır (zemin, yol, bina gövdesi, direk)
--   "soft":  çarpışmaz ama gölge düşürür (ağaç tacı, çatı, tente)
--   "decor": küçük süs; çarpışma, sorgu, dokunma ve gölge yok (pencere, yol çizgisi, lamba başı)

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Palette = require(ReplicatedStorage.Shared.Models.Palette)

local Parts = {}

-- Ortak yükseklikler ve ölçüler (CityLayout.ROAD_Y = 0.2 asfalt üstü)
Parts.CURB_Y = 0.8 -- kaldırım üst yüzü
Parts.LOT_Y = 1.0 -- ada içi (çimen / meydan) üst yüzü
Parts.SIDEWALK = 8 -- kaldırım genişliği
Parts.PIER_X = 0 -- iskelenin X konumu (sahil yolundaki yaya geçidi de burada)

-- Silindiri dik çevirir (Roblox silindirinin ekseni yerel X)
Parts.UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)

local function setup(part: BasePart, size: Vector3, cframe: CFrame, color: Color3, mode: string?)
	part.Anchored = true
	part.Material = Enum.Material.SmoothPlastic
	part.Color = color
	part.Size = size
	part.CFrame = cframe
	part.CanTouch = false
	if mode == "soft" or mode == "decor" then
		part.CanCollide = false
		part.CanQuery = false
	end
	if mode == "decor" then
		part.CastShadow = false
	end
end

function Parts.folder(parent: Instance, name: string): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

function Parts.model(parent: Instance, name: string): Model
	local model = Instance.new("Model")
	model.Name = name
	model.Parent = parent
	return model
end

function Parts.block(parent: Instance, size: Vector3, cframe: CFrame, color: Color3, mode: string?): Part
	local part = Instance.new("Part")
	setup(part, size, cframe, color, mode)
	part.Parent = parent
	return part
end

--- Kama: eğik yüz yerel −Z'ye (öne) iner, yüksek kenar arkada (+Z).
function Parts.wedge(parent: Instance, size: Vector3, cframe: CFrame, color: Color3, mode: string?): WedgePart
	local part = Instance.new("WedgePart")
	setup(part, size, cframe, color, mode)
	part.Parent = parent
	return part
end

--- Silindir; ekseni cframe'in yerel X'i.
function Parts.cylinder(
	parent: Instance,
	length: number,
	diameter: number,
	cframe: CFrame,
	color: Color3,
	mode: string?
): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Cylinder
	setup(part, Vector3.new(length, diameter, diameter), cframe, color, mode)
	part.Parent = parent
	return part
end

--- Dik silindir: taban ortası `base`, yükseklik `height`.
function Parts.column(
	parent: Instance,
	base: Vector3,
	height: number,
	diameter: number,
	color: Color3,
	mode: string?
): Part
	local cframe = CFrame.new(base + Vector3.new(0, height / 2, 0)) * Parts.UPRIGHT
	return Parts.cylinder(parent, height, diameter, cframe, color, mode)
end

--- Yatay disk: üst yüzü `top` yüksekliğinde.
function Parts.disc(
	parent: Instance,
	x: number,
	z: number,
	top: number,
	thickness: number,
	diameter: number,
	color: Color3,
	mode: string?
): Part
	return Parts.column(parent, Vector3.new(x, top - thickness, z), thickness, diameter, color, mode)
end

function Parts.ball(parent: Instance, center: Vector3, diameter: number, color: Color3, mode: string?): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	setup(part, Vector3.new(diameter, diameter, diameter), CFrame.new(center), color, mode)
	part.Parent = parent
	return part
end

function Parts.tag(instance: Instance, tag: string)
	CollectionService:AddTag(instance, tag)
end

--- Gece istemcinin yaktığı pencere: süs parçası + "Window" etiketi.
function Parts.window(parent: Instance, size: Vector3, cframe: CFrame, color: Color3?): Part
	local part = Parts.block(parent, size, cframe, color or Palette.glass, "decor")
	part.Name = "Window"
	Parts.tag(part, "Window")
	return part
end

--- Gece yanan ışık: kapalı başlar, "StreetLight" etiketli (istemci gece açar).
function Parts.light(parent: BasePart, range: number, brightness: number): PointLight
	local light = Instance.new("PointLight")
	light.Enabled = false
	light.Range = range
	light.Brightness = brightness
	light.Color = Palette.lightWarm
	light.Shadows = false
	Parts.tag(light, "StreetLight")
	light.Parent = parent
	return light
end

--- Parçanın bir yüzüne yazı (SurfaceGui + TextLabel). Etiketi döndürür.
function Parts.sign(part: BasePart, face: Enum.NormalId, text: string, color: Color3, labelName: string?): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Sign" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Name = labelName or "Text"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(0.92, 0.8)
	label.Position = UDim2.fromScale(0.04, 0.1)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.Parent = gui
	gui.Parent = part
	return label
end

--- Listeden tohumlu rastgele seçim.
function Parts.pick<T>(rng: Random, list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

return Parts
