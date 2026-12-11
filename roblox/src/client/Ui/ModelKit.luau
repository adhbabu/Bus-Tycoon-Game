--!strict
-- Araç ve yolcu modelleri. shared/Models/BusModels tembel yüklenir; yoksa ya da hata verirse basit kutu
-- modellere düşülür (oyun yine çalışsın). Galeri önizlemesi için kamera çerçeveleme de burada.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Theme = require(script.Parent.Theme)

type BusModelsModule = {
	build: (modelId: string) -> Model,
	passenger: (seed: number) -> Model,
}

local ModelKit = {}

local loaded: BusModelsModule? = nil
local failed = false -- modül var ama require hata verdi: bir daha deneme

local PASSENGER_COLORS = {
	Color3.fromHex("E0533D"),
	Color3.fromHex("4FA3D9"),
	Color3.fromHex("3FA66B"),
	Color3.fromHex("F2C230"),
	Color3.fromHex("9B6BC9"),
	Color3.fromHex("F08A4B"),
	Color3.fromHex("5C6B7A"),
}
local SKIN_COLORS = {
	Color3.fromHex("F1C9A5"),
	Color3.fromHex("D9A47A"),
	Color3.fromHex("A9714B"),
	Color3.fromHex("7A4E2D"),
}

local function load(): BusModelsModule?
	if loaded or failed then
		return loaded
	end
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local folder = if shared then shared:FindFirstChild("Models") else nil
	local module = if folder then folder:FindFirstChild("BusModels") else nil
	if not module or not module:IsA("ModuleScript") then
		return nil -- henüz yok: sonraki çağrıda yine bakılır (FindFirstChild ucuz)
	end
	local ok, result = pcall(function(): any
		return (require :: any)(module)
	end)
	if ok and typeof(result) == "table" and typeof(result.build) == "function" then
		loaded = result :: BusModelsModule
	else
		failed = true
		warn(`[ModelKit] BusModels yüklenemedi, basit modeller kullanılacak: {result}`)
	end
	return loaded
end

local function part(name: string, size: Vector3, cframe: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	return p
end

--- Yedek otobüs: renkli kutu. Root alt-ortada, ön -Z.
local function fallbackBus(modelId: string): Model
	local def = Config.busModel(modelId)
	local length = if def then def.length else 14
	local color = Theme.hex(if def then def.color else nil, Theme.Colors.gold)
	local model = Instance.new("Model")
	model.Name = modelId
	local root = part("Root", Vector3.new(1, 0.2, 1), CFrame.new(0, 0.1, 0), color)
	root.Transparency = 1
	root.Parent = model
	local body = part("Body", Vector3.new(6, 5.5, length), CFrame.new(0, 3.35, 0), color)
	body.Parent = model
	local glass =
		part("Windshield", Vector3.new(5.4, 2, 0.2), CFrame.new(0, 4.3, -length / 2 - 0.05), Theme.Colors.text)
	glass.Parent = model
	model.PrimaryPart = root
	return model
end

--- Yedek yolcu: gövde + baş.
local function fallbackPassenger(seed: number): Model
	local index = math.abs(math.floor(seed))
	local shirt = PASSENGER_COLORS[index % #PASSENGER_COLORS + 1]
	local skin = SKIN_COLORS[(index // 3) % #SKIN_COLORS + 1]
	local model = Instance.new("Model")
	model.Name = "Yolcu"
	local root = part("Root", Vector3.new(0.4, 0.2, 0.4), CFrame.new(0, 0.1, 0), shirt)
	root.Transparency = 1
	root.Parent = model
	local body = part("Body", Vector3.new(1.2, 1.9, 0.7), CFrame.new(0, 0.95, 0), shirt)
	body.Parent = model
	local head = part("Head", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 2.35, 0), skin)
	head.Shape = Enum.PartType.Ball
	head.Parent = model
	model.PrimaryPart = root
	return model
end

--- Bütün parçaları sabit, çarpışmasız, ışın/temas dışı yapar (fizik ve kamera yükü olmasın).
function ModelKit.prepare(model: Model)
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
		end
	end
end

--- Ebeveynsiz araç modeli (PrimaryPart alt-ortada, ön -Z).
function ModelKit.bus(modelId: string): Model
	local module = load()
	local model: Model? = nil
	if module then
		local ok, result = pcall(module.build, modelId)
		if ok and typeof(result) == "Instance" and result:IsA("Model") then
			model = result
		end
	end
	local final = model or fallbackBus(modelId)
	if not final.PrimaryPart then
		local root = final:FindFirstChild("Root")
		if root and root:IsA("BasePart") then
			final.PrimaryPart = root
		end
	end
	ModelKit.prepare(final)
	return final
end

--- Ebeveynsiz yolcu figürü (~3 stud).
function ModelKit.passenger(seed: number): Model
	local module = load()
	local model: Model? = nil
	if module and typeof(module.passenger) == "function" then
		local ok, result = pcall(module.passenger, seed)
		if ok and typeof(result) == "Instance" and result:IsA("Model") then
			model = result
		end
	end
	local final = model or fallbackPassenger(seed)
	ModelKit.prepare(final)
	return final
end

--- Modelin pivotundan görünen en alt noktasına dikey uzaklık: zemine oturtmak için. Görünmez parçalar (ör.
--- pivottaki 1×1×1 "Root") sayılmaz; döndürülmüş parçaların dünya Y yarı-boyu da hesaba katılır.
function ModelKit.pivotLift(model: Model): number
	local bottom = math.huge
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") and descendant.Transparency < 1 then
			local cf, size = descendant.CFrame, descendant.Size
			local halfY = math.abs(cf.RightVector.Y) * size.X / 2
				+ math.abs(cf.UpVector.Y) * size.Y / 2
				+ math.abs(cf.LookVector.Y) * size.Z / 2
			bottom = math.min(bottom, cf.Position.Y - halfY)
		end
	end
	if bottom == math.huge then
		return 0
	end
	return model:GetPivot().Position.Y - bottom
end

--- ViewportFrame için kamera kurar; dönen işlev açıyı (radyan) değiştirir (yavaş dönüş için).
function ModelKit.preview(viewport: ViewportFrame, model: Model): (number) -> ()
	model:PivotTo(CFrame.new())
	model.Parent = viewport
	local boxCFrame, boxSize = model:GetBoundingBox()
	local center = boxCFrame.Position
	local radius = math.max(boxSize.Magnitude / 2, 1)
	local camera = Instance.new("Camera")
	camera.FieldOfView = 32
	local distance = radius / math.sin(math.rad(camera.FieldOfView / 2)) * 0.82
	local function setAngle(angle: number)
		local direction = Vector3.new(math.sin(angle), 0.42, math.cos(angle)).Unit
		camera.CFrame = CFrame.lookAt(center + direction * distance, center)
	end
	setAngle(math.rad(-35))
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	return setAngle
end

return ModelKit
